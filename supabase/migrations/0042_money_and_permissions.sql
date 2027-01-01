begin;
-- فاتورة + قبض في معاملة واحدة
create or replace function public.create_sale(
  p_customer uuid, p_items jsonb, p_client_uuid uuid, p_payment_uuid uuid,
  p_method text default null, p_paid numeric default null)
returns jsonb language plpgsql security definer set search_path to 'public','private','extensions' as $$
declare v_inv jsonb; v_pay jsonb; v_paid numeric; v_ceiling numeric; v_balance numeric; v_account uuid;
begin
  v_inv := public.create_invoice(p_customer, p_items, p_client_uuid, 0, true);
  if coalesce((v_inv->>'idempotent_replay')::boolean,false) then return v_inv; end if;
  v_paid := case when p_method is null then 0 else coalesce(p_paid,(v_inv->>'total')::numeric) end;
  if v_paid < 0 or v_paid > (v_inv->>'total')::numeric then
    raise exception 'invalid_paid_amount' using errcode='22023'; end if;
  if v_paid > 0 then
    v_pay := public.record_payment(p_customer, v_paid, p_method, p_payment_uuid, (v_inv->>'id')::uuid);
  end if;
  select a.id, a.credit_ceiling into v_account, v_ceiling
    from public.invoices i join public.customer_rep_accounts a on a.id=i.customer_rep_account_id
   where i.id=(v_inv->>'id')::uuid for update of a;
  if coalesce(v_ceiling,0) > 0 and v_paid < (v_inv->>'total')::numeric then
    select coalesce(sum(amount),0) into v_balance from public.account_transactions
     where customer_rep_account_id=v_account;
    if v_balance > v_ceiling then
      raise exception 'credit_ceiling_exceeded' using errcode='22023'; end if;
  end if;
  return v_inv || jsonb_build_object('paid',v_paid,'receipt_number',v_pay->>'receipt_number');
end $$;
revoke execute on function public.create_sale(uuid,jsonb,uuid,uuid,text,numeric) from public, anon;
grant execute on function public.create_sale(uuid,jsonb,uuid,uuid,text,numeric) to authenticated;
-- منع تجاوز السقف بالاستدعاء المباشر
revoke execute on function public.create_invoice(uuid,jsonb,uuid,numeric,boolean) from public, anon, authenticated;

-- المرتجع: مقيد بالفاتورة وسعرها وكميتها
create or replace function public.create_customer_return(
  p_customer uuid, p_invoice uuid, p_items jsonb, p_note text default null, p_client_uuid uuid default null)
returns jsonb language plpgsql security definer set search_path to 'public','private' as $$
declare
  v_uid uuid := auth.uid(); v_company uuid := private.current_company_id();
  v_doc uuid := coalesce(p_client_uuid, private.uuid_v7());
  v_inv record; v_item record; it jsonb; v_qty numeric; v_sold numeric; v_amount numeric;
  v_done numeric; v_credit numeric := 0; v_vehicle uuid; v_wh uuid; v_account uuid; v_rep uuid;
begin
  if v_uid is null or v_company is null then raise exception 'not_authenticated' using errcode='42501'; end if;
  if exists (select 1 from public.stock_return_documents where client_uuid=v_doc and company_id=v_company) then
    return jsonb_build_object('id',v_doc,'idempotent_replay',true); end if;
  if not (private.is_manager() or private.can_see_customer(p_customer)) then
    raise exception 'customer_not_visible' using errcode='42501'; end if;
  select * into v_inv from public.invoices where id=p_invoice and company_id=v_company
     and customer_id=p_customer and status<>'cancelled' for update;
  if not found then raise exception 'return_requires_valid_invoice' using errcode='22023'; end if;
  select id into v_vehicle from public.vehicles where company_id=v_company and representative_id=v_uid
     and is_active and deleted_at is null order by created_at limit 1;
  if v_vehicle is null then
    select id into v_wh from public.warehouses where company_id=v_company and is_active
       and deleted_at is null order by is_main desc, created_at limit 1;
  end if;
  insert into public.stock_return_documents(id,company_id,document_type,vehicle_id,warehouse_id,
     customer_id,invoice_id,created_by,status,note,client_uuid)
  values (v_doc,v_company,'customer_return',v_vehicle,v_wh,p_customer,p_invoice,v_uid,'approved',p_note,v_doc);
  for it in select value from jsonb_array_elements(p_items) loop
    v_qty := (it->>'quantity')::numeric;
    if v_qty is null or v_qty<=0 then raise exception 'invalid_quantity' using errcode='22023'; end if;
    select * into v_item from public.items where id=(it->>'item_id')::uuid and company_id=v_company;
    if not found then raise exception 'item_not_found' using errcode='22023'; end if;
    select coalesce(sum(base_quantity),0), coalesce(sum(line_total),0) into v_sold, v_amount
      from public.invoice_items where invoice_id=p_invoice and item_id=v_item.id;
    select coalesce(sum(ri.quantity),0) into v_done from public.stock_return_items ri
      join public.stock_return_documents d on d.id=ri.stock_return_document_id
     where d.invoice_id=p_invoice and ri.item_id=v_item.id;
    if v_done+v_qty > v_sold then raise exception 'return_exceeds_sold' using errcode='22023'; end if;
    v_credit := v_credit + round(v_qty*v_amount/v_sold
                 * coalesce(v_inv.total/nullif(v_inv.subtotal,0),1), 2);
    insert into public.stock_return_items(company_id,stock_return_document_id,item_id,quantity,condition,note)
    values (v_company,v_doc,v_item.id,v_qty,coalesce(it->>'condition','good'),p_note);
    insert into public.inventory_movements(company_id,item_id,location_type,warehouse_id,vehicle_id,
       movement_type,quantity,unit_id,reference_type,reference_id,invoice_id,note,created_by)
    values (v_company,v_item.id,case when v_vehicle is null then 'warehouse' else 'vehicle' end,
       v_wh,v_vehicle,'return_in',v_qty,v_item.base_unit_id,'return_document',v_doc,p_invoice,p_note,v_uid);
  end loop;
  v_account := v_inv.customer_rep_account_id; v_rep := v_inv.representative_id;
  if v_credit>0 and v_account is not null then
    insert into public.account_transactions(company_id,customer_rep_account_id,customer_id,
       representative_id,type,amount,invoice_id,note,created_by)
    values (v_company,v_account,p_customer,v_rep,'return_credit',-v_credit,p_invoice,
       coalesce(p_note,'مرتجع عميل'),v_uid);
  end if;
  return jsonb_build_object('id',v_doc,'credit_amount',v_credit,'idempotent_replay',false);
end $$;

-- حالة الشيك للمدير فقط، وإنشاء الخطط لصاحب الصلاحية فقط
create or replace function private.guard_manager_actions() returns trigger
language plpgsql security definer set search_path to 'public','private' as $$
begin
  if auth.uid() is not null then
    if tg_table_name='cheques' then
      if new.status is distinct from old.status and not private.is_manager() then
        raise exception 'manager_only' using errcode='42501'; end if;
    elsif not (private.is_manager() or private.has_permission('plan.manage')) then
      raise exception 'plan_manage_forbidden' using errcode='42501';
    end if;
  end if;
  return new;
end $$;
drop trigger if exists trg_guard_cheque on public.cheques;
create trigger trg_guard_cheque before update on public.cheques
  for each row execute function private.guard_manager_actions();
drop trigger if exists trg_guard_plan on public.distribution_plans;
create trigger trg_guard_plan before insert on public.distribution_plans
  for each row execute function private.guard_manager_actions();
commit;
