-- 0012: أسعار مكررة لكل وحدة بيع لنفس المادة (طرد/كرتون/علبة/كرتونة/قطعة)
-- العيب: حفظ المادة لم يكتب item_units أصلًا فضاع معامل التحويل (كرتونة=12
-- قطعة أُخذت 1). الآن لكل وحدة معاملها وأسعارها، والفاتورة تسعّر بوحدة البيع
-- المختارة وتخصم من المخزون بالكمية الأساسية (quantity × conversion_factor).
begin;

alter table public.item_units
  add column if not exists wholesale_price numeric(12,2) check (wholesale_price >= 0),
  add column if not exists half_wholesale_price numeric(12,2) check (half_wholesale_price >= 0),
  add column if not exists consumer_price numeric(12,2) check (consumer_price >= 0);

create unique index if not exists uq_item_units_item_unit
  on public.item_units (item_id, unit_id);

-- وحدات قياسية لكل شركة قائمة
insert into public.units_of_measure (company_id, name_ar, sort_order)
select c.id, u.name_ar, u.ord
from public.companies c
cross join (values ('طرد',1),('كرتون',2),('كرتونة',3),('علبة',4),('قطعة',5)) as u(name_ar,ord)
where not exists (
  select 1 from public.units_of_measure x
  where x.company_id=c.id and x.name_ar=u.name_ar);

-- مواد بلا وحدات: وحدة افتراضية بمعامل 1 وأسعار المادة الحالية
insert into public.item_units
  (company_id, item_id, unit_id, conversion_factor, is_default_sale_unit,
   wholesale_price, half_wholesale_price, consumer_price)
select i.company_id, i.id, i.base_unit_id, 1, true,
       i.wholesale_price, i.half_wholesale_price, i.consumer_price
from public.items i
where i.deleted_at is null
  and not exists (select 1 from public.item_units iu where iu.item_id=i.id)
on conflict (item_id, unit_id) do nothing;

-- create_invoice: السعر من وحدة البيع المختارة، والاحتياط تناسبي بالمعامل
create or replace function public.create_invoice(
  p_customer uuid, p_items jsonb, p_client_uuid uuid,
  p_discount numeric default 0)
returns jsonb
language plpgsql security definer
set search_path to 'public','private','extensions'
as $$
declare
  v_uid uuid := auth.uid(); v_company uuid; v_existing record;
  v_customer record; v_account record; v_warehouse uuid;
  v_subtotal numeric := 0; v_discount numeric := coalesce(p_discount,0);
  v_total numeric; v_number bigint; v_invoice uuid;
  it jsonb; v_item record; v_unit record; v_qty numeric; v_level text;
  v_price numeric; v_base_qty numeric; v_ord int := 0; v_def_factor numeric;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode='42501'; end if;
  v_company := private.current_company_id();
  if v_company is null then raise exception 'no_profile' using errcode='42501'; end if;
  if p_client_uuid is null then
    raise exception 'client_uuid_required' using errcode='22023';
  end if;

  select * into v_existing from public.invoices where client_uuid=p_client_uuid;
  if found then
    if v_existing.company_id <> v_company then
      raise exception 'client_uuid_conflict' using errcode='23505';
    end if;
    return jsonb_build_object('id', v_existing.id,
      'invoice_number', v_existing.invoice_number,
      'customer_id', v_existing.customer_id, 'subtotal', v_existing.subtotal,
      'discount_amount', v_existing.discount_amount, 'total', v_existing.total,
      'status', v_existing.status, 'idempotent_replay', true);
  end if;

  select c.*, cc.default_price_level as cat_level into v_customer
    from public.customers c
    left join public.customer_categories cc on cc.id=c.category_id
   where c.id=p_customer and c.company_id=v_company and c.deleted_at is null;
  if not found then raise exception 'customer_not_found' using errcode='22023'; end if;
  if not (private.is_manager() or private.can_see_customer(p_customer)) then
    raise exception 'customer_not_visible' using errcode='42501';
  end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array'
     or jsonb_array_length(p_items) = 0 then
    raise exception 'items_required' using errcode='22023';
  end if;
  if v_discount < 0 then
    raise exception 'invalid_discount' using errcode='22023';
  end if;

  select * into v_account from public.customer_rep_accounts
   where company_id=v_company and customer_id=p_customer and is_active
   order by (representative_id = v_uid) desc, opened_at limit 1;
  if not found then
    insert into public.customer_rep_accounts
      (company_id, customer_id, representative_id, created_by)
    values (v_company, p_customer, v_uid, v_uid) returning * into v_account;
  end if;

  select id into v_warehouse from public.warehouses
   where company_id=v_company and is_active and deleted_at is null
   order by is_main desc, created_at limit 1;
  if v_warehouse is null then
    raise exception 'no_warehouse' using errcode='22023';
  end if;

  insert into public.invoice_number_counters (company_id) values (v_company)
    on conflict (company_id) do nothing;
  update public.invoice_number_counters
     set last_number = greatest(last_number, starting_number-1) + 1,
         updated_at = now()
   where company_id=v_company returning last_number into v_number;

  insert into public.invoices
    (company_id, invoice_number, kind, customer_id,
     customer_rep_account_id, representative_id, settlement_type,
     subtotal, discount_amount, total, status, client_uuid, created_by)
  values (v_company, v_number, 'sale', p_customer, v_account.id,
          v_account.representative_id, 'credit', 0, 0, 0, 'issued',
          p_client_uuid, v_uid)
  returning id into v_invoice;

  for it in select value from jsonb_array_elements(p_items) loop
    v_ord := v_ord + 1;
    v_qty := (it->>'quantity')::numeric;
    if v_qty is null or v_qty <= 0 then
      raise exception 'invalid_quantity' using errcode='22023';
    end if;
    select * into v_item from public.items
     where id=(it->>'item_id')::uuid and company_id=v_company
       and deleted_at is null;
    if not found then raise exception 'item_not_found' using errcode='22023'; end if;

    if nullif(it->>'item_unit_id','') is not null then
      select * into v_unit from public.item_units
       where id=(it->>'item_unit_id')::uuid and item_id=v_item.id
         and company_id=v_company and is_active;
      if not found then raise exception 'item_unit_not_found' using errcode='22023'; end if;
    else
      select * into v_unit from public.item_units
       where item_id=v_item.id and company_id=v_company and is_active
       order by is_default_sale_unit desc, created_at limit 1;
      if not found then
        insert into public.item_units
          (company_id, item_id, unit_id, conversion_factor, is_default_sale_unit,
           wholesale_price, half_wholesale_price, consumer_price)
        values (v_company, v_item.id, v_item.base_unit_id, 1, true,
                v_item.wholesale_price, v_item.half_wholesale_price, v_item.consumer_price)
        returning * into v_unit;
      end if;
    end if;

    v_level := coalesce(nullif(it->>'price_level',''),
                        v_customer.cat_level, 'half_wholesale');
    if v_level in ('half','half_wholesale') then v_level := 'half_wholesale'; end if;
    if v_level not in ('wholesale','half_wholesale','consumer') then
      raise exception 'invalid_price_level' using errcode='22023';
    end if;
    select coalesce(max(conversion_factor) filter (where is_default_sale_unit),1)
      into v_def_factor
      from public.item_units where item_id=v_item.id and company_id=v_company;
    v_price := coalesce(
      case v_level when 'wholesale' then v_unit.wholesale_price
                   when 'consumer'  then v_unit.consumer_price
                   else v_unit.half_wholesale_price end,
      round((case v_level when 'wholesale' then v_item.wholesale_price
                          when 'consumer'  then v_item.consumer_price
                          else v_item.half_wholesale_price end)
            * v_unit.conversion_factor / nullif(v_def_factor,0), 2));
    v_base_qty := v_qty * v_unit.conversion_factor;
    v_subtotal := v_subtotal + round(v_qty * v_price, 2);

    insert into public.invoice_items
      (company_id, invoice_id, item_id, item_unit_id, quantity,
       base_quantity, unit_price, price_level, discount_amount,
       line_total, sort_order)
    values (v_company, v_invoice, v_item.id, v_unit.id, v_qty, v_base_qty,
            v_price, v_level, 0, round(v_qty * v_price, 2), v_ord);

    insert into public.inventory_movements
      (company_id, item_id, location_type, warehouse_id, movement_type,
       quantity, unit_id, reference_type, reference_id, invoice_id, created_by)
    values (v_company, v_item.id, 'warehouse', v_warehouse, 'sale_out',
            -v_base_qty, v_unit.unit_id, 'invoice', v_invoice, v_invoice,
            v_uid);
  end loop;

  if v_discount > v_subtotal then
    raise exception 'discount_exceeds_subtotal' using errcode='22023';
  end if;
  v_total := v_subtotal - v_discount;

  update public.invoices
     set subtotal=v_subtotal, discount_amount=v_discount, total=v_total,
         settlement_type = case when v_total > 0 then 'credit'
                                else 'immediate' end
   where id=v_invoice;

  insert into public.account_transactions
    (company_id, customer_rep_account_id, customer_id, representative_id,
     type, amount, invoice_id, client_uuid, created_by)
  values (v_company, v_account.id, p_customer, v_account.representative_id,
          'credit_invoice', v_total, v_invoice, p_client_uuid, v_uid);

  return jsonb_build_object('id', v_invoice, 'invoice_number', v_number,
    'customer_id', p_customer, 'subtotal', v_subtotal,
    'discount_amount', v_discount, 'total', v_total, 'status', 'issued',
    'idempotent_replay', false);
end $$;

commit;
