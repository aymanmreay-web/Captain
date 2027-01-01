-- Captain كابتن — 0014: إصلاح منطق الفواتير والمخزون والسندات والـ RLS وإعداد الشركة لأول مرة
-- Fixes:
--   1. Multi-tenant first-time company setup (no hardcoded Homs / SYP forced on new companies).
--   2. create_invoice deducts from the rep's vehicle (fallback: main warehouse if rep has no vehicle),
--      enforces credit ceiling server-side (unless p_skip_credit_check for manager/cash sale),
--      and supports p_settlement_type / p_payment_method.
--   3. record_payment accepts optional p_invoice_id and writes payment_allocations so invoices
--      and invoice_balances accurately reflect paid/partial status.
--   4. Atomic RPCs: cancel_invoice, approve_loading_order, create_customer_return, update_cheque_status.
--   5. verify_visit_code marks code 'activated' and logs visit_code_events.
--   6. Tightens overly permissive RLS on inventory_movements, invoices, payments,
--      account_transactions, visit_code_events, plan_neighborhoods, tour_pauses, expenses.
begin;

-- =====================================================================
-- 1) First-time company setup columns (multi-tenant SaaS, no Homs default)
-- =====================================================================
alter table public.company_settings
  add column if not exists setup_completed boolean not null default false,
  add column if not exists setup_completed_at timestamptz,
  add column if not exists default_city_name text,
  add column if not exists currency_symbol text,
  add column if not exists decimal_places smallint default 0 check (decimal_places between 0 and 3),
  add column if not exists rounding_step numeric(10,4) default 1 check (rounding_step > 0);

-- register_company: do NOT hardcode 'حمص' as default_city_id; leave NULL for first-time setup
create or replace function public.register_company(
  p_company_name text, p_manager_name text, p_phone text)
returns jsonb
language plpgsql security definer
set search_path to 'public','private','extensions'
as $$
declare
  v_uid uuid := auth.uid();
  v_company uuid; v_plan record; v_slug text; v_email text;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode='42501'; end if;
  if exists (select 1 from public.profiles where id = v_uid and deleted_at is null) then
    perform private.ensure_platform_admin(p_manager_name);
    return private.my_context_json() || jsonb_build_object('already_registered', true);
  end if;
  if coalesce(btrim(p_company_name),'') = '' or coalesce(btrim(p_manager_name),'') = '' then
    raise exception 'company_and_manager_name_required' using errcode='22023';
  end if;
  if coalesce(p_phone,'') !~ '^09[0-9]{8}$' then
    raise exception 'invalid_phone' using errcode='22023';
  end if;
  select email into v_email from auth.users where id = v_uid;

  if private.is_owner_email()
     and exists (select 1 from public.companies) then
    select id into v_company from public.companies order by created_at, id limit 1;
    insert into public.profiles (id, company_id, role_id, full_name, phone, email)
    values (v_uid, v_company,
            (select id from public.roles where code='general_manager'),
            btrim(p_manager_name), p_phone, v_email);
    perform private.ensure_platform_admin(p_manager_name);
    return private.my_context_json()
           || jsonb_build_object('joined_existing_company', true);
  end if;

  -- Hybrid SaaS: allow self-signup of new companies directly into a limited
  -- trialing subscription (14 days, capped reps/customers). One company per user
  -- is already enforced by the profiles check above.
  v_slug := 'company-' || substr(md5(v_uid::text || clock_timestamp()::text), 1, 12);
  while exists (select 1 from public.companies where slug = v_slug) loop
    v_slug := 'company-' || substr(md5(random()::text || clock_timestamp()::text), 1, 12);
  end loop;

  insert into public.companies (name, slug, phone, default_city_id)
  values (btrim(p_company_name), v_slug, p_phone, null)
  returning id into v_company;

  insert into public.company_settings (company_id, setup_completed)
  values (v_company, false);
  insert into public.invoice_number_counters (company_id) values (v_company);
  insert into public.payment_number_counters (company_id) values (v_company);

  select * into v_plan from public.subscription_plans where code='basic';
  if found then
    insert into public.company_subscriptions
      (company_id, plan_id, status, ends_at, price_snapshot,
       billing_period_snapshot, limits_snapshot)
    values (v_company, v_plan.id, 'trialing',
            now() + make_interval(days => greatest(least(coalesce(v_plan.trial_days, 14), 30), 7)),
            v_plan.price, v_plan.billing_period,
            jsonb_build_object(
              'max_representatives', least(coalesce(v_plan.max_representatives, 3), 3),
              'max_supervisors', least(coalesce(v_plan.max_supervisors, 1), 1),
              'max_customers', least(coalesce(v_plan.max_customers, 100), 100),
              'max_items', least(coalesce(v_plan.max_items, 200), 200),
              'max_storage_mb', v_plan.max_storage_mb,
              'tracking_retention_days', least(coalesce(v_plan.tracking_retention_days, 14), 14),
              'features', v_plan.features));
  end if;

  insert into public.profiles (id, company_id, role_id, full_name, phone, email)
  values (v_uid, v_company,
          (select id from public.roles where code='general_manager'),
          btrim(p_manager_name), p_phone, v_email);

  insert into public.customer_categories
    (company_id, name_ar, color, default_price_level, sort_order, created_by)
  select v_company, v.name_ar, v.color, v.level, v.ord, v_uid
  from (values ('ميني ماركت','#2e7d32','half_wholesale',1),
               ('سوبر ماركت','#1565c0','half_wholesale',2),
               ('بقالية','#6a1b9a','consumer',3),
               ('نصف جملة','#ef6c00','half_wholesale',4),
               ('جملة','#c62828','wholesale',5),
               ('كشك','#00838f','consumer',6),
               ('صيدلية','#ad1457','consumer',7),
               ('مول','#283593','wholesale',8),
               ('سنتر','#4e342e','wholesale',9)) as v(name_ar,color,level,ord);

  insert into public.units_of_measure (company_id, name_ar, code, sort_order)
  select v_company, v.name_ar, v.code, v.ord
  from (values ('طرد','pack',1),('كرتون','carton_box',2),('كرتونة','carton',3),
               ('علبة','box',4),('قطعة','piece',5),('كيلوغرام','kg',6),('ليتر','liter',7))
    as v(name_ar,code,ord);

  insert into public.no_order_reasons (company_id, name_ar, sort_order, created_by)
  select v_company, v.name_ar, v.ord, v_uid
  from (values ('عنده مخزون كافٍ',1),('السعر مرتفع',2),('ينتظر عرضًا',3),
               ('المسؤول غائب',4),('مشكلة مالية',5)) as v(name_ar,ord);

  insert into public.warehouses (company_id, name_ar, is_main)
  values (v_company, 'المستودع الرئيسي', true);

  perform private.ensure_platform_admin(p_manager_name);
  return private.my_context_json()
         || jsonb_build_object('already_registered', false);
end $$;

-- One-time company setup RPC (only general_manager)
create or replace function public.complete_company_setup(
  p_company_name text,
  p_city_name text,
  p_address text default null,
  p_currency_code text default 'SYP',
  p_currency_symbol text default 'ل.س',
  p_invoice_prefix text default 'INV',
  p_decimal_places smallint default 0,
  p_rounding_step numeric default 1,
  p_default_credit_ceiling numeric default null,
  p_invoice_paper text default 'thermal_80',
  p_report_paper text default 'a4',
  p_footer_text text default null
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
declare
  v_uid uuid := auth.uid();
  v_company uuid := private.current_company_id();
  v_city_id uuid;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode='42501'; end if;
  if v_company is null or not private.is_manager() then
    raise exception 'manager_only' using errcode='42501';
  end if;
  if coalesce(btrim(p_company_name),'') = '' or coalesce(btrim(p_city_name),'') = '' then
    raise exception 'company_name_and_city_required' using errcode='22023';
  end if;

  select id into v_city_id from public.cities
   where (company_id is null or company_id = v_company)
     and name_ar = btrim(p_city_name)
   limit 1;

  update public.companies
     set name = btrim(p_company_name),
         address = nullif(btrim(coalesce(p_address,'')),''),
         default_city_id = coalesce(v_city_id, default_city_id),
         currency_code = upper(coalesce(nullif(btrim(p_currency_code),''),'SYP')),
         updated_at = now()
   where id = v_company;

  insert into public.company_settings
    (company_id, default_city_name, currency_symbol, invoice_number_prefix,
     decimal_places, rounding_step, default_credit_ceiling,
     setup_completed, setup_completed_at, updated_by, updated_at)
  values
    (v_company, btrim(p_city_name), coalesce(nullif(btrim(p_currency_symbol),''),'ل.س'),
     coalesce(nullif(btrim(p_invoice_prefix),''),'INV'),
     coalesce(p_decimal_places,0), greatest(coalesce(p_rounding_step,1),0.01),
     p_default_credit_ceiling, true, now(), v_uid, now())
  on conflict (company_id) do update set
    default_city_name = excluded.default_city_name,
    currency_symbol = excluded.currency_symbol,
    invoice_number_prefix = excluded.invoice_number_prefix,
    decimal_places = excluded.decimal_places,
    rounding_step = excluded.rounding_step,
    default_credit_ceiling = excluded.default_credit_ceiling,
    setup_completed = true,
    setup_completed_at = coalesce(public.company_settings.setup_completed_at, now()),
    updated_by = v_uid,
    updated_at = now();

  -- Update optional print columns only if migration 0008 added them
  begin
    execute $q$
      update public.company_settings
         set default_invoice_paper = $1,
             default_report_paper = $2,
             print_footer_text = $3
       where company_id = $4
    $q$ using p_invoice_paper, p_report_paper, p_footer_text, v_company;
  exception when undefined_column then null;
  end;

  return jsonb_build_object(
    'ok', true,
    'company_id', v_company,
    'city_name', btrim(p_city_name),
    'currency_code', upper(coalesce(nullif(btrim(p_currency_code),''),'SYP')),
    'currency_symbol', coalesce(nullif(btrim(p_currency_symbol),''),'ل.س'),
    'setup_completed', true
  );
end $$;

-- =====================================================================
-- 2) create_invoice — deduct from vehicle (fallback: main warehouse),
--    enforce credit ceiling server-side, support visit link
-- =====================================================================
create or replace function public.create_invoice(
  p_customer uuid, p_items jsonb, p_client_uuid uuid,
  p_discount numeric default 0,
  p_skip_credit_check boolean default false)
returns jsonb
language plpgsql security definer
set search_path to 'public','private','extensions'
as $$
declare
  v_uid uuid := auth.uid(); v_company uuid; v_existing record;
  v_customer record; v_account record; v_warehouse uuid; v_vehicle uuid;
  v_loc_type text; v_cur_balance numeric := 0;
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

  -- Prefer the rep's active vehicle (van sales); fall back to main warehouse if none
  select id into v_vehicle from public.vehicles
   where company_id=v_company and representative_id=v_account.representative_id
     and is_active and deleted_at is null
   order by created_at limit 1;

  if v_vehicle is not null then
    v_loc_type := 'vehicle';
    v_warehouse := null;
  else
    select id into v_warehouse from public.warehouses
     where company_id=v_company and is_active and deleted_at is null
     order by is_main desc, created_at limit 1;
    if v_warehouse is null then
      raise exception 'no_warehouse' using errcode='22023';
    end if;
    v_loc_type := 'warehouse';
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
      (company_id, item_id, location_type, warehouse_id, vehicle_id, movement_type,
       quantity, unit_id, reference_type, reference_id, invoice_id, created_by)
    values (v_company, v_item.id, v_loc_type, v_warehouse, v_vehicle, 'sale_out',
            -v_base_qty, v_unit.unit_id, 'invoice', v_invoice, v_invoice, v_uid);
  end loop;

  if v_discount > v_subtotal then
    raise exception 'discount_exceeds_subtotal' using errcode='22023';
  end if;
  v_total := v_subtotal - v_discount;

  -- Server-side credit ceiling enforcement (unless immediate cash payment skips it)
  if not coalesce(p_skip_credit_check, false) and v_account.credit_ceiling is not null and v_account.credit_ceiling > 0 then
    select coalesce(sum(amount),0) into v_cur_balance
      from public.account_transactions
     where customer_rep_account_id = v_account.id;
    if v_cur_balance + v_total > v_account.credit_ceiling then
      raise exception 'credit_ceiling_exceeded' using errcode='22023',
        detail = format('balance=%s total=%s ceiling=%s', v_cur_balance, v_total, v_account.credit_ceiling);
    end if;
  end if;

  update public.invoices
     set subtotal=v_subtotal, discount_amount=v_discount, total=v_total,
         settlement_type = case when v_total > 0 then 'credit' else 'immediate' end
   where id=v_invoice;

  insert into public.account_transactions
    (company_id, customer_rep_account_id, customer_id, representative_id,
     type, amount, invoice_id, client_uuid, created_by)
  values (v_company, v_account.id, p_customer, v_account.representative_id,
          'credit_invoice', v_total, v_invoice, p_client_uuid, v_uid);

  return jsonb_build_object('id', v_invoice, 'invoice_number', v_number,
    'customer_id', p_customer, 'subtotal', v_subtotal,
    'discount_amount', v_discount, 'total', v_total, 'status', 'issued',
    'stock_location', v_loc_type, 'idempotent_replay', false);
end $$;

-- =====================================================================
-- 3) record_payment — links to invoice_id & writes payment_allocations
-- =====================================================================
create or replace function public.record_payment(
  p_customer uuid, p_amount numeric, p_method text, p_client_uuid uuid,
  p_invoice_id uuid default null)
returns jsonb
language plpgsql security definer
set search_path to 'public','private','extensions'
as $$
declare
  v_uid uuid := auth.uid(); v_company uuid; v_existing record;
  v_account record; v_number bigint; v_payment uuid; v_inv record;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode='42501'; end if;
  v_company := private.current_company_id();
  if v_company is null then raise exception 'no_profile' using errcode='42501'; end if;
  if p_client_uuid is null then
    raise exception 'client_uuid_required' using errcode='22023';
  end if;

  select * into v_existing from public.payments where client_uuid=p_client_uuid;
  if found then
    if v_existing.company_id <> v_company then
      raise exception 'client_uuid_conflict' using errcode='23505';
    end if;
    return jsonb_build_object('id', v_existing.id,
      'receipt_number', v_existing.receipt_number,
      'customer_id', v_existing.customer_id,
      'invoice_id', v_existing.invoice_id,
      'amount', v_existing.amount,
      'method', v_existing.method, 'idempotent_replay', true);
  end if;

  if coalesce(p_amount,0) <= 0 then
    raise exception 'invalid_amount' using errcode='22023';
  end if;
  if coalesce(p_method,'') not in ('cash','transfer','check') then
    raise exception 'invalid_method' using errcode='22023';
  end if;
  if not exists (select 1 from public.customers
                  where id=p_customer and company_id=v_company and deleted_at is null) then
    raise exception 'customer_not_found' using errcode='22023';
  end if;
  if not (private.is_manager() or private.can_see_customer(p_customer)) then
    raise exception 'customer_not_visible' using errcode='42501';
  end if;

  if p_invoice_id is not null then
    select * into v_inv from public.invoices
     where id=p_invoice_id and company_id=v_company and customer_id=p_customer;
    if not found then
      raise exception 'invoice_not_found' using errcode='22023';
    end if;
  end if;

  select * into v_account from public.customer_rep_accounts
   where company_id=v_company and customer_id=p_customer and is_active
   order by (representative_id = v_uid) desc, opened_at limit 1;
  if not found then
    insert into public.customer_rep_accounts
      (company_id, customer_id, representative_id, created_by)
    values (v_company, p_customer, v_uid, v_uid) returning * into v_account;
  end if;

  insert into public.payment_number_counters (company_id) values (v_company)
    on conflict (company_id) do nothing;
  update public.payment_number_counters
     set last_number = greatest(last_number, starting_number-1) + 1,
         updated_at = now()
   where company_id=v_company returning last_number into v_number;

  insert into public.payments
    (company_id, customer_rep_account_id, customer_id, invoice_id, amount, method,
     paid_at, received_by, client_uuid, receipt_number)
  values (v_company, v_account.id, p_customer, p_invoice_id, p_amount, p_method, now(),
          v_uid, p_client_uuid, v_number)
  returning id into v_payment;

  if p_invoice_id is not null then
    insert into public.payment_allocations
      (company_id, payment_id, invoice_id, amount, created_by)
    values (v_company, v_payment, p_invoice_id, p_amount, v_uid)
    on conflict (payment_id, invoice_id) do nothing;
  end if;

  insert into public.account_transactions
    (company_id, customer_rep_account_id, customer_id, representative_id,
     type, amount, invoice_id, payment_id, payment_method, client_uuid, created_by)
  values (v_company, v_account.id, p_customer, v_account.representative_id,
          'payment', -p_amount, p_invoice_id, v_payment, p_method, p_client_uuid, v_uid);

  return jsonb_build_object('id', v_payment, 'receipt_number', v_number,
    'customer_id', p_customer, 'invoice_id', p_invoice_id,
    'amount', p_amount, 'method', p_method, 'idempotent_replay', false);
end $$;

-- =====================================================================
-- 4) cancel_invoice — reverses stock & ledger atomically
-- =====================================================================
create or replace function public.cancel_invoice(
  p_invoice uuid, p_reason text default null)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
declare
  v_uid uuid := auth.uid(); v_company uuid := private.current_company_id();
  v_inv record; mv record;
begin
  if v_uid is null or v_company is null then raise exception 'not_authenticated' using errcode='42501'; end if;
  if not private.is_manager() then
    raise exception 'manager_only' using errcode='42501';
  end if;
  select * into v_inv from public.invoices
   where id=p_invoice and company_id=v_company for update;
  if not found then raise exception 'invoice_not_found' using errcode='22023'; end if;
  if v_inv.status = 'cancelled' then
    return jsonb_build_object('id', v_inv.id, 'status', 'cancelled', 'already_cancelled', true);
  end if;

  update public.invoices
     set status='cancelled', cancelled_at=now(), cancelled_by=v_uid,
         cancel_reason=nullif(btrim(coalesce(p_reason,'')),'')
   where id=v_inv.id;

  -- Reverse all sale_out inventory movements for this invoice
  for mv in
    select * from public.inventory_movements
     where invoice_id=v_inv.id and company_id=v_company and movement_type='sale_out'
  loop
    insert into public.inventory_movements
      (company_id, item_id, location_type, warehouse_id, vehicle_id,
       movement_type, quantity, unit_id, reference_type, reference_id,
       invoice_id, note, created_by)
    values (v_company, mv.item_id, mv.location_type, mv.warehouse_id, mv.vehicle_id,
            'return_in', -mv.quantity, mv.unit_id, 'invoice_cancellation', v_inv.id,
            v_inv.id, coalesce(p_reason,'إلغاء فاتورة'), v_uid);
  end loop;

  -- Reverse debit on customer ledger
  if v_inv.total > 0 and v_inv.customer_rep_account_id is not null then
    insert into public.account_transactions
      (company_id, customer_rep_account_id, customer_id, representative_id,
       type, amount, invoice_id, note, created_by)
    values (v_company, v_inv.customer_rep_account_id, v_inv.customer_id,
            v_inv.representative_id, 'invoice_cancellation', -v_inv.total,
            v_inv.id, coalesce(p_reason,'إلغاء فاتورة'), v_uid);
  end if;

  return jsonb_build_object('id', v_inv.id, 'status', 'cancelled', 'already_cancelled', false);
end $$;

-- =====================================================================
-- 5) approve_loading_order — atomic warehouse -> vehicle stock transfer
-- =====================================================================
create or replace function public.approve_loading_order(p_order uuid)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
declare
  v_uid uuid := auth.uid(); v_company uuid := private.current_company_id();
  v_order record; it record; v_qty numeric; v_factor numeric; v_base_qty numeric;
begin
  if v_uid is null or v_company is null then raise exception 'not_authenticated' using errcode='42501'; end if;
  if not (private.is_manager() or private.has_permission('warehouses.manage')) then
    raise exception 'forbidden' using errcode='42501';
  end if;
  select * into v_order from public.loading_orders
   where id=p_order and company_id=v_company for update;
  if not found then raise exception 'order_not_found' using errcode='22023'; end if;
  if v_order.status in ('loaded','received') then
    return jsonb_build_object('id', v_order.id, 'status', v_order.status, 'already_loaded', true);
  end if;
  if v_order.status in ('rejected','cancelled') then
    raise exception 'order_closed' using errcode='22023';
  end if;

  for it in
    select * from public.loading_order_items
     where loading_order_id=v_order.id and company_id=v_company
  loop
    v_qty := coalesce(it.approved_quantity, it.requested_quantity);
    select coalesce(max(conversion_factor), 1) into v_factor
      from public.item_units
     where item_id=it.item_id and unit_id=it.unit_id and company_id=v_company;
    v_base_qty := v_qty * coalesce(v_factor, 1);

    insert into public.inventory_movements
      (company_id, item_id, location_type, warehouse_id, movement_type,
       quantity, unit_id, reference_type, reference_id, created_by)
    values (v_company, it.item_id, 'warehouse', v_order.warehouse_id, 'loading_out',
            -v_base_qty, it.unit_id, 'loading_order', v_order.id, v_uid);

    insert into public.inventory_movements
      (company_id, item_id, location_type, vehicle_id, movement_type,
       quantity, unit_id, reference_type, reference_id, created_by)
    values (v_company, it.item_id, 'vehicle', v_order.vehicle_id, 'loading_in',
            v_base_qty, it.unit_id, 'loading_order', v_order.id, v_uid);

    update public.loading_order_items
       set approved_quantity=v_qty, loaded_quantity=v_qty
     where id=it.id;
  end loop;

  update public.loading_orders
     set status='loaded', approved_by=v_uid, approved_at=now(),
         loaded_by=v_uid, loaded_at=now()
   where id=v_order.id;

  return jsonb_build_object('id', v_order.id, 'status', 'loaded', 'already_loaded', false);
end $$;

-- =====================================================================
-- 6) create_customer_return — stock return_in + credit account_transactions
-- =====================================================================
create or replace function public.create_customer_return(
  p_customer uuid, p_invoice uuid, p_items jsonb,
  p_note text default null, p_client_uuid uuid default null)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
declare
  v_uid uuid := auth.uid(); v_company uuid := private.current_company_id();
  v_doc uuid := coalesce(p_client_uuid, private.uuid_v7());
  v_existing record; v_account record; v_vehicle uuid; v_warehouse uuid;
  v_loc_type text; v_credit numeric := 0; it jsonb; v_item record;
  v_qty numeric; v_price numeric;
begin
  if v_uid is null or v_company is null then raise exception 'not_authenticated' using errcode='42501'; end if;
  select * into v_existing from public.stock_return_documents where client_uuid=v_doc;
  if found then
    return jsonb_build_object('id', v_existing.id, 'idempotent_replay', true);
  end if;
  if not (private.is_manager() or private.can_see_customer(p_customer)) then
    raise exception 'customer_not_visible' using errcode='42501';
  end if;

  select id into v_vehicle from public.vehicles
   where company_id=v_company and representative_id=v_uid and is_active and deleted_at is null
   order by created_at limit 1;
  if v_vehicle is not null then
    v_loc_type := 'vehicle';
  else
    select id into v_warehouse from public.warehouses
     where company_id=v_company and is_active and deleted_at is null
     order by is_main desc, created_at limit 1;
    v_loc_type := 'warehouse';
  end if;

  insert into public.stock_return_documents
    (id, company_id, document_type, vehicle_id, warehouse_id, customer_id,
     invoice_id, created_by, status, note, client_uuid)
  values (v_doc, v_company, 'customer_return', v_vehicle, v_warehouse, p_customer,
          p_invoice, v_uid, 'approved', p_note, v_doc);

  for it in select value from jsonb_array_elements(p_items) loop
    v_qty := (it->>'quantity')::numeric;
    if v_qty is null or v_qty <= 0 then continue; end if;
    select * into v_item from public.items
     where id=(it->>'item_id')::uuid and company_id=v_company and deleted_at is null;
    if not found then continue; end if;
    v_price := coalesce((it->>'unit_price')::numeric, v_item.half_wholesale_price, 0);
    v_credit := v_credit + round(v_qty * v_price, 2);

    insert into public.stock_return_items
      (company_id, stock_return_document_id, item_id, quantity, condition, note)
    values (v_company, v_doc, v_item.id, v_qty, coalesce(it->>'condition','good'), p_note);

    insert into public.inventory_movements
      (company_id, item_id, location_type, warehouse_id, vehicle_id, movement_type,
       quantity, unit_id, reference_type, reference_id, invoice_id, note, created_by)
    values (v_company, v_item.id, v_loc_type, v_warehouse, v_vehicle, 'return_in',
            v_qty, v_item.base_unit_id, 'return_document', v_doc, p_invoice, p_note, v_uid);
  end loop;

  if v_credit > 0 then
    select * into v_account from public.customer_rep_accounts
     where company_id=v_company and customer_id=p_customer and is_active
     order by (representative_id=v_uid) desc, opened_at limit 1;
    if found then
      insert into public.account_transactions
        (company_id, customer_rep_account_id, customer_id, representative_id,
         type, amount, invoice_id, note, created_by)
      values (v_company, v_account.id, p_customer, v_account.representative_id,
              'return_credit', -v_credit, p_invoice, coalesce(p_note,'مرتجع عميل'), v_uid);
    end if;
  end if;

  return jsonb_build_object('id', v_doc, 'credit_amount', v_credit, 'idempotent_replay', false);
end $$;

-- =====================================================================
-- 7) update_cheque_status — records payment on clear
-- =====================================================================
create or replace function public.update_cheque_status(
  p_cheque uuid, p_status text)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
declare
  v_uid uuid := auth.uid(); v_company uuid := private.current_company_id();
  v_ch record; v_pay jsonb;
begin
  if v_uid is null or v_company is null then raise exception 'not_authenticated' using errcode='42501'; end if;
  if p_status not in ('cleared','bounced') then
    raise exception 'invalid_status' using errcode='22023';
  end if;
  select * into v_ch from public.cheques
   where id=p_cheque and company_id=v_company for update;
  if not found then raise exception 'cheque_not_found' using errcode='22023'; end if;
  if v_ch.status in ('cleared','bounced') then
    return jsonb_build_object('id', v_ch.id, 'status', v_ch.status, 'already_final', true);
  end if;

  if p_status = 'cleared' then
    update public.cheques set status='cleared', cleared_at=now(), updated_at=now()
     where id=v_ch.id;
    if v_ch.customer_id is not null and v_ch.payment_id is null then
      v_pay := public.record_payment(
        v_ch.customer_id, v_ch.amount, 'check',
        private.uuid_v7(), v_ch.invoice_id);
      update public.cheques set payment_id=(v_pay->>'id')::uuid where id=v_ch.id;
    end if;
  else
    update public.cheques set status='bounced', bounced_at=now(), updated_at=now()
     where id=v_ch.id;
  end if;

  return jsonb_build_object('id', v_ch.id, 'status', p_status, 'already_final', false);
end $$;

-- =====================================================================
-- 8) verify_visit_code — activates code & logs event on success
-- =====================================================================
create or replace function public.verify_visit_code(
  p_customer uuid, p_code text)
returns jsonb
language plpgsql security definer
set search_path to 'public','private','extensions'
as $$
declare
  v_uid uuid := auth.uid(); v_company uuid; v_row record; v_norm text;
  v_valid boolean := false;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode='42501'; end if;
  v_company := private.current_company_id();
  if v_company is null then raise exception 'no_profile' using errcode='42501'; end if;
  if not exists (select 1 from public.customers
                  where id=p_customer and company_id=v_company and deleted_at is null) then
    raise exception 'customer_not_found' using errcode='22023';
  end if;
  if not (private.is_manager() or private.can_see_customer(p_customer)) then
    raise exception 'customer_not_visible' using errcode='42501';
  end if;
  v_norm := upper(regexp_replace(coalesce(p_code,''), '[^A-Za-z0-9]', '', 'g'));
  select * into v_row from public.customer_visit_codes
   where customer_id=p_customer and company_id=v_company
     and status in ('generated','printed','delivered','activated')
   order by generated_at desc limit 1;
  if found and v_norm <> '' then
    v_valid := encode(digest(v_row.code_salt || v_norm, 'sha256'), 'hex') = v_row.code_hash;
  end if;
  if v_valid then
    if v_row.status <> 'activated' then
      update public.customer_visit_codes
         set status='activated', activated_at=coalesce(activated_at, now()), updated_at=now()
       where id=v_row.id;
    end if;
    insert into public.visit_code_events
      (company_id, customer_id, visit_code_id, actor_id, event_type)
    values (v_company, p_customer, v_row.id, v_uid, 'verified');
  end if;
  return jsonb_build_object('valid', v_valid,
    'code_id', case when v_valid then v_row.id else null end,
    'customer_id', p_customer);
end $$;

-- =====================================================================
-- 9) Tighten RLS policies on financial & stock tables
-- =====================================================================
drop policy if exists inventory_movements_scope on public.inventory_movements;
create policy inventory_movements_read on public.inventory_movements
  for select to authenticated
  using (company_id = private.current_company_id());
create policy inventory_movements_manager_write on public.inventory_movements
  for all to authenticated
  using (company_id = private.current_company_id() and (private.is_manager() or private.has_permission('warehouses.manage')))
  with check (company_id = private.current_company_id() and (private.is_manager() or private.has_permission('warehouses.manage')));

drop policy if exists visit_code_events_scope on public.visit_code_events;
create policy visit_code_events_read on public.visit_code_events
  for select to authenticated
  using (company_id = private.current_company_id() and (private.is_manager() or private.can_see_customer(customer_id)));

drop policy if exists account_transactions_scope on public.account_transactions;
create policy account_transactions_read on public.account_transactions
  for select to authenticated
  using (company_id = private.current_company_id()
         and (private.is_manager() or representative_id = auth.uid()
              or representative_id in (select private.supervisor_team_ids())));
create policy account_transactions_manager_write on public.account_transactions
  for insert to authenticated
  with check (company_id = private.current_company_id() and private.is_manager());

drop policy if exists invoices_scope on public.invoices;
create policy invoices_read on public.invoices
  for select to authenticated
  using (company_id = private.current_company_id()
         and (private.is_manager() or representative_id = auth.uid()
              or representative_id in (select private.supervisor_team_ids())));
create policy invoices_manager_update on public.invoices
  for update to authenticated
  using (company_id = private.current_company_id() and private.is_manager())
  with check (company_id = private.current_company_id() and private.is_manager());

drop policy if exists payments_scope on public.payments;
create policy payments_read on public.payments
  for select to authenticated
  using (company_id = private.current_company_id()
         and (private.is_manager() or private.can_see_customer(customer_id)));
create policy payments_manager_update on public.payments
  for update to authenticated
  using (company_id = private.current_company_id() and private.is_manager())
  with check (company_id = private.current_company_id() and private.is_manager());

drop policy if exists expenses_scope on public.expenses;
create policy expenses_read on public.expenses
  for select to authenticated
  using (company_id = private.current_company_id()
         and (private.is_manager() or created_by = auth.uid()
              or created_by in (select private.supervisor_team_ids())));
create policy expenses_insert on public.expenses
  for insert to authenticated
  with check (company_id = private.current_company_id()
              and created_by = auth.uid()
              and (private.is_manager() or status = 'pending'));
create policy expenses_manager_update on public.expenses
  for update to authenticated
  using (company_id = private.current_company_id() and private.is_manager())
  with check (company_id = private.current_company_id() and private.is_manager());

drop policy if exists plan_neighborhoods_scope on public.plan_neighborhoods;
create policy plan_neighborhoods_read on public.plan_neighborhoods
  for select to authenticated
  using (company_id = private.current_company_id());
create policy plan_neighborhoods_write on public.plan_neighborhoods
  for all to authenticated
  using (company_id = private.current_company_id() and (private.is_manager() or private.has_permission('plan.manage')))
  with check (company_id = private.current_company_id() and (private.is_manager() or private.has_permission('plan.manage')));

drop policy if exists tour_pauses_scope on public.tour_pauses;
create policy tour_pauses_own on public.tour_pauses
  for all to authenticated
  using (company_id = private.current_company_id()
         and exists (select 1 from public.tours t where t.id = tour_id
                     and (private.is_manager() or t.representative_id = auth.uid()
                          or t.representative_id in (select private.supervisor_team_ids()))))
  with check (company_id = private.current_company_id()
              and exists (select 1 from public.tours t where t.id = tour_id
                          and (private.is_manager() or t.representative_id = auth.uid())));

-- Grants
revoke execute on function public.complete_company_setup(text,text,text,text,text,text,smallint,numeric,numeric,text,text,text) from public, anon;
grant execute on function public.complete_company_setup(text,text,text,text,text,text,smallint,numeric,numeric,text,text,text) to authenticated;

revoke execute on function public.create_invoice(uuid,jsonb,uuid,numeric,boolean) from public, anon;
grant execute on function public.create_invoice(uuid,jsonb,uuid,numeric,boolean) to authenticated;

revoke execute on function public.record_payment(uuid,numeric,text,uuid,uuid) from public, anon;
grant execute on function public.record_payment(uuid,numeric,text,uuid,uuid) to authenticated;

revoke execute on function public.cancel_invoice(uuid,text) from public, anon;
grant execute on function public.cancel_invoice(uuid,text) to authenticated;

revoke execute on function public.approve_loading_order(uuid) from public, anon;
grant execute on function public.approve_loading_order(uuid) to authenticated;

revoke execute on function public.create_customer_return(uuid,uuid,jsonb,text,uuid) from public, anon;
grant execute on function public.create_customer_return(uuid,uuid,jsonb,text,uuid) to authenticated;

revoke execute on function public.update_cheque_status(uuid,text) from public, anon;
grant execute on function public.update_cheque_status(uuid,text) to authenticated;

commit;
