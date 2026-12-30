-- Captain كابتن — 0010: clean real-app start + account approval + core RPCs.
--
-- WHAT THIS DOES
--   1. Deletes ALL demo/company data: every row with company_id IS NOT NULL in
--      every public base table, all companies, platform_admins, and the demo
--      auth users (09%@captain.local). Reference data is KEPT: geography
--      (cities/sections/neighborhoods with company_id IS NULL: 122
--      neighborhoods, 68 with boundaries), roles, permissions,
--      subscription_plans, report_catalog, print_templates (company_id IS
--      NULL), contact_roles (company_id IS NULL), visit_outcomes,
--      app_settings, audit_action_labels.
--   2. Creates account_requests (self-signup -> manager approval flow) + RLS.
--   3. Creates SECURITY DEFINER RPCs (auth.uid() checked, EXECUTE granted to
--      authenticated only, revoked from anon/public):
--        register_company(p_company_name, p_manager_name, p_phone) -> jsonb
--        my_context() -> jsonb
--        list_companies_for_request() -> jsonb
--        request_account(p_full_name, p_phone, p_email, p_requested_role,
--                        p_company_id default null) -> jsonb
--        approve_account_request(p_request, p_role_code,
--                                p_section_id default null) -> jsonb
--        reject_account_request(p_request) -> jsonb
--        issue_visit_code(p_customer) -> jsonb   (clear code returned ONCE)
--        verify_visit_code(p_customer, p_code) -> jsonb {valid, code_id}
--        create_invoice(p_customer, p_items, p_client_uuid, p_discount)
--          -> jsonb (atomic, server number/prices, stock + ledger movement,
--             idempotent by client_uuid)
--        record_payment(p_customer, p_amount, p_method, p_client_uuid)
--          -> jsonb (server receipt number, credit ledger movement,
--             idempotent by client_uuid)
--   4. Fixes uq_item_units_is_default_sale_unit (was UNIQUE on the boolean
--      column alone, allowing only one true AND one false row globally) and
--      tightens customer_visit_codes RLS (was company-wide `true`).
--
-- OWNER RULES ENCODED
--   * The first registrant creates the company and becomes general_manager
--     immediately. Once a company exists, a non-admin self-signup cannot
--     self-activate: they file request_account(...) and the company manager
--     approves/rejects from administration. (Platform admin may still create
--     companies for future onboarding.)
--   * Sole admin email: aymanmreay@gmail.com. On register_company, or on
--     first my_context() after Google/email sign-in with that email, the user
--     is added to platform_admins (platform_role='owner'). If a company
--     already exists and the admin has no profile, register_company attaches
--     him as general_manager of the earliest company instead of creating a
--     second one. His password is set by himself at sign-up or via Google;
--     no password exists in code or seed data.
--
-- WARNING: the cleanup section is destructive by design. Do NOT re-run this
-- migration after real companies exist (it would delete their data). The demo
-- auth-user deletion is pattern-guarded (09%@captain.local) so real users
-- survive a re-run, but company data would not.
begin;

-- =====================================================================
-- 1) CLEANUP — delete demo/company data, keep reference data
-- =====================================================================
set local session_replication_role = replica;  -- FK order does not matter

do $$
declare r record;
begin
  for r in
    select c.relname as table_name
    from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    join pg_attribute a on a.attrelid = c.oid and a.attname = 'company_id'
                       and not a.attisdropped
    where n.nspname = 'public'
      and c.relkind in ('r', 'p')          -- tables + partitioned parents
      and not c.relispartition             -- partitions go via their parent
  loop
    execute format('delete from public.%I where company_id is not null',
                   r.table_name);
  end loop;
end $$;

delete from public.companies;
delete from public.platform_admins;
-- demo auth users only (seeded by 0005); identities/sessions cascade
delete from auth.users where email like '09%@captain.local';

set local session_replication_role = origin;

-- =====================================================================
-- 2) FIX broken item_units unique index + tighten visit-code RLS
-- =====================================================================
drop index if exists public.uq_item_units_is_default_sale_unit;
create unique index if not exists uq_item_units_default_per_item
  on public.item_units (item_id) where is_default_sale_unit;

drop policy if exists customer_visit_codes_scope on public.customer_visit_codes;
create policy customer_visit_codes_scope on public.customer_visit_codes
  for all to authenticated
  using (company_id = private.current_company_id()
         and (private.is_manager() or private.can_see_customer(customer_id)))
  with check (company_id = private.current_company_id()
         and (private.is_manager() or private.can_see_customer(customer_id)));

-- private.uuid_v7 called extensions.gen_random_bytes unqualified; under the
-- restricted search_path of SECURITY DEFINER functions/triggers (e.g.
-- log_subscription_event) that fails with 42883. Qualify it.
create or replace function private.uuid_v7()
returns uuid
language plpgsql
set search_path to 'public','private','extensions'
as $$
declare
  ts_ms bigint := (extract(epoch from clock_timestamp())*1000)::bigint;
  b bytea := extensions.gen_random_bytes(16);
begin
  b := set_byte(b,0,((ts_ms>>40) & 255)::int);
  b := set_byte(b,1,((ts_ms>>32) & 255)::int);
  b := set_byte(b,2,((ts_ms>>24) & 255)::int);
  b := set_byte(b,3,((ts_ms>>16) & 255)::int);
  b := set_byte(b,4,((ts_ms>>8) & 255)::int);
  b := set_byte(b,5,(ts_ms & 255)::int);
  b := set_byte(b,6,(get_byte(b,6) & 15) | 112); -- version 7
  b := set_byte(b,8,(get_byte(b,8) & 63) | 128); -- variant
  return encode(b,'hex')::uuid;
end $$;

-- Section-wide customer visibility only for free_in_section reps; a
-- fixed_plans representative sees only customers assigned to him (or, for a
-- supervisor, to his team). Previously section match alone exposed every
-- customer in the section to every representative in it.
create or replace function private.can_see_customer(p_customer uuid)
returns boolean
language sql stable security definer
set search_path to 'public','private'
as $$
  select private.is_manager()
      or exists(select 1 from public.customer_rep_accounts a
                 where a.customer_id=p_customer
                   and (a.representative_id=auth.uid()
                        or a.representative_id in
                             (select private.supervisor_team_ids())))
      or exists(select 1 from public.customers c
                 join public.neighborhoods n on n.id=c.neighborhood_id
                 join public.profiles pr on pr.id=auth.uid()
                 where c.id=p_customer and pr.section_id is not null
                   and n.section_id=pr.section_id
                   and pr.tour_mode='free_in_section'
                   and private.current_role_code()='representative')
$$;

-- =====================================================================
-- 3) account_requests — self-signup awaiting manager approval
-- =====================================================================
create table if not exists public.account_requests (
  id             uuid primary key default private.uuid_v7(),
  user_id        uuid not null references auth.users(id) on delete cascade,
  company_id     uuid references public.companies(id) on delete cascade,
  full_name      text not null,
  phone          text check (phone is null or phone ~ '^09[0-9]{8}$'),
  email          text,
  requested_role text not null default 'representative'
                 check (requested_role in
                        ('general_manager','supervisor','representative')),
  status         text not null default 'pending'
                 check (status in ('pending','approved','rejected')),
  reviewed_by    uuid,
  reviewed_at    timestamptz,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);
-- one pending request per user
create unique index if not exists uq_account_requests_one_pending
  on public.account_requests (user_id) where status = 'pending';
create index if not exists idx_account_requests_company_status
  on public.account_requests (company_id, status);

alter table public.account_requests enable row level security;
drop policy if exists account_requests_select on public.account_requests;
create policy account_requests_select on public.account_requests
  for select to authenticated
  using (user_id = auth.uid()
         or (company_id = private.current_company_id()
             and private.is_manager()));
-- no direct insert/update/delete policies: writes go through the RPCs below
revoke all on public.account_requests from public, anon;
grant select on public.account_requests to authenticated;

-- =====================================================================
-- 4) helpers
-- =====================================================================
create or replace function private.is_owner_email()
returns boolean
language sql stable security definer
set search_path to 'public','private'
as $$
  select exists (select 1 from auth.users u
                 where u.id = auth.uid()
                   and lower(coalesce(u.email,'')) = 'aymanmreay@gmail.com')
$$;

create or replace function private.ensure_platform_admin(p_full_name text)
returns void
language plpgsql security definer
set search_path to 'public','private'
as $$
begin
  if private.is_owner_email() then
    insert into public.platform_admins (user_id, full_name, email, platform_role)
    select auth.uid(),
           coalesce(nullif(btrim(p_full_name),''),
                    (select raw_user_meta_data->>'full_name'
                     from auth.users where id = auth.uid()),
                    'المالك'),
           'aymanmreay@gmail.com', 'owner'
    on conflict (user_id) do update
      set is_active = true, platform_role = 'owner',
          email = excluded.email, updated_at = now();
  end if;
end $$;

create or replace function private.my_context_json()
returns jsonb
language plpgsql stable security definer
set search_path to 'public','private'
as $$
declare
  v_uid uuid := auth.uid();
  v_profile record; v_company record; v_req record;
begin
  select p.*, r.code as role_code, r.name_ar as role_name_ar
    into v_profile
    from public.profiles p join public.roles r on r.id = p.role_id
   where p.id = v_uid and p.deleted_at is null;
  if found then
    select * into v_company from public.companies where id = v_profile.company_id;
    return jsonb_build_object(
      'has_profile', true,
      'status', case when v_profile.is_active then 'active' else 'inactive' end,
      'is_platform_admin', private.is_platform_admin(),
      'profile', jsonb_build_object(
        'id', v_profile.id, 'company_id', v_profile.company_id,
        'full_name', v_profile.full_name, 'phone', v_profile.phone,
        'email', v_profile.email, 'section_id', v_profile.section_id,
        'is_active', v_profile.is_active),
      'company', jsonb_build_object(
        'id', v_company.id, 'name', v_company.name, 'slug', v_company.slug,
        'phone', v_company.phone, 'status', v_company.status,
        'currency_code', v_company.currency_code,
        'timezone', v_company.timezone),
      'role', jsonb_build_object('code', v_profile.role_code,
                                 'name_ar', v_profile.role_name_ar));
  end if;

  select * into v_req from public.account_requests
   where user_id = v_uid order by created_at desc limit 1;
  return jsonb_build_object(
    'has_profile', false,
    'status', coalesce(v_req.status, 'none'),
    'is_platform_admin', private.is_platform_admin(),
    'needs_company_registration',
      private.is_owner_email()
      or not exists (select 1 from public.companies),
    'profile', null, 'company', null, 'role', null,
    'account_request', case when v_req.id is null then null else
      jsonb_build_object('id', v_req.id, 'company_id', v_req.company_id,
        'full_name', v_req.full_name, 'phone', v_req.phone,
        'email', v_req.email, 'requested_role', v_req.requested_role,
        'status', v_req.status, 'created_at', v_req.created_at,
        'reviewed_at', v_req.reviewed_at) end);
end $$;

-- =====================================================================
-- 5) register_company — first registrant (or platform admin) creates the
--    company and becomes general_manager immediately; idempotent.
-- =====================================================================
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

  -- Owner signing in (e.g. Google) after his company already exists:
  -- attach as general_manager of the earliest company, do not duplicate.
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

  -- Once a company exists, non-admin self-signups must be approved first.
  if exists (select 1 from public.companies)
     and not private.is_owner_email()
     and not private.is_platform_admin() then
    raise exception 'registration_requires_approval' using errcode='42501';
  end if;

  v_slug := 'company-' || substr(md5(v_uid::text || clock_timestamp()::text), 1, 12);
  while exists (select 1 from public.companies where slug = v_slug) loop
    v_slug := 'company-' || substr(md5(random()::text || clock_timestamp()::text), 1, 12);
  end loop;

  insert into public.companies (name, slug, phone, default_city_id)
  values (btrim(p_company_name), v_slug, p_phone,
          (select id from public.cities
            where name_ar='حمص' and company_id is null limit 1))
  returning id into v_company;

  insert into public.company_settings (company_id) values (v_company);
  insert into public.invoice_number_counters (company_id) values (v_company);
  insert into public.payment_number_counters (company_id) values (v_company);

  select * into v_plan from public.subscription_plans where code='basic';
  if found then
    insert into public.company_subscriptions
      (company_id, plan_id, status, ends_at, price_snapshot,
       billing_period_snapshot, limits_snapshot)
    values (v_company, v_plan.id, 'trialing',
            now() + make_interval(days => v_plan.trial_days),
            v_plan.price, v_plan.billing_period,
            jsonb_build_object(
              'max_representatives', v_plan.max_representatives,
              'max_supervisors', v_plan.max_supervisors,
              'max_customers', v_plan.max_customers,
              'max_items', v_plan.max_items,
              'max_storage_mb', v_plan.max_storage_mb,
              'tracking_retention_days', v_plan.tracking_retention_days,
              'features', v_plan.features));
  end if;

  -- manager profile first: created_by columns FK to profiles
  insert into public.profiles (id, company_id, role_id, full_name, phone, email)
  values (v_uid, v_company,
          (select id from public.roles where code='general_manager'),
          btrim(p_manager_name), p_phone, v_email);

  -- approved customer categories (owner list)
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
  from (values ('قطعة','piece',1),('كرتونة','carton',2),
               ('كيلوغرام','kg',3),('ليتر','liter',4)) as v(name_ar,code,ord);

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

-- =====================================================================
-- 6) my_context — profile/company/role, or account-request status.
--    First owner sign-in (Google/email) also registers platform admin.
-- =====================================================================
create or replace function public.my_context()
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
begin
  if auth.uid() is null then
    raise exception 'not_authenticated' using errcode='42501';
  end if;
  perform private.ensure_platform_admin(null);
  return private.my_context_json();
end $$;

create or replace function public.list_companies_for_request()
returns jsonb
language plpgsql stable security definer
set search_path to 'public','private'
as $$
begin
  if auth.uid() is null then
    raise exception 'not_authenticated' using errcode='42501';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name)
                                     order by created_at)
                     from public.companies where status='active'),
                  '[]'::jsonb);
end $$;

-- =====================================================================
-- 7) request / approve / reject account
-- =====================================================================
create or replace function public.request_account(
  p_full_name text, p_phone text, p_email text, p_requested_role text,
  p_company_id uuid default null)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
declare
  v_uid uuid := auth.uid(); v_company uuid := p_company_id; v_req record;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode='42501'; end if;
  if exists (select 1 from public.profiles where id=v_uid and deleted_at is null) then
    raise exception 'already_active' using errcode='22023';
  end if;
  if coalesce(btrim(p_full_name),'')='' then
    raise exception 'full_name_required' using errcode='22023';
  end if;
  if coalesce(p_phone,'') !~ '^09[0-9]{8}$' then
    raise exception 'invalid_phone' using errcode='22023';
  end if;
  if coalesce(p_requested_role,'representative')
       not in ('general_manager','supervisor','representative') then
    raise exception 'invalid_role' using errcode='22023';
  end if;
  if v_company is null then
    select id into v_company from public.companies
     where status='active' order by created_at, id limit 1;
  end if;
  if v_company is null
     or not exists (select 1 from public.companies
                     where id=v_company and status='active') then
    raise exception 'no_company_to_join' using errcode='22023';
  end if;

  select * into v_req from public.account_requests
   where user_id=v_uid and status='pending';
  if found then
    update public.account_requests
       set company_id=v_company, full_name=btrim(p_full_name), phone=p_phone,
           email=coalesce(nullif(btrim(p_email),''),
                          (select email from auth.users where id=v_uid)),
           requested_role=coalesce(p_requested_role,'representative'),
           updated_at=now()
     where id=v_req.id returning * into v_req;
  else
    insert into public.account_requests
      (user_id, company_id, full_name, phone, email, requested_role)
    values (v_uid, v_company, btrim(p_full_name), p_phone,
            coalesce(nullif(btrim(p_email),''),
                     (select email from auth.users where id=v_uid)),
            coalesce(p_requested_role,'representative'))
    returning * into v_req;
  end if;
  return jsonb_build_object('id', v_req.id, 'company_id', v_req.company_id,
    'full_name', v_req.full_name, 'phone', v_req.phone, 'email', v_req.email,
    'requested_role', v_req.requested_role, 'status', v_req.status,
    'created_at', v_req.created_at);
end $$;

create or replace function public.approve_account_request(
  p_request uuid, p_role_code text, p_section_id uuid default null)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
declare
  v_uid uuid := auth.uid(); v_company uuid; v_req record; v_role uuid;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode='42501'; end if;
  if private.current_role_code() is distinct from 'general_manager' then
    raise exception 'manager_only' using errcode='42501';
  end if;
  v_company := private.current_company_id();
  select * into v_req from public.account_requests
   where id=p_request and company_id=v_company for update;
  if not found then raise exception 'request_not_found' using errcode='22023'; end if;
  if v_req.status <> 'pending' then
    raise exception 'request_not_pending' using errcode='22023';
  end if;
  select id into v_role from public.roles
   where code=coalesce(p_role_code, v_req.requested_role) and is_active;
  if v_role is null then raise exception 'invalid_role' using errcode='22023'; end if;
  if p_section_id is not null and not exists (
       select 1 from public.sections
        where id=p_section_id and (company_id is null or company_id=v_company)) then
    raise exception 'invalid_section' using errcode='22023';
  end if;
  if exists (select 1 from public.profiles where id=v_req.user_id) then
    raise exception 'profile_already_exists' using errcode='22023';
  end if;
  if v_req.phone is not null and exists (
       select 1 from public.profiles
        where company_id=v_company and phone=v_req.phone and deleted_at is null) then
    raise exception 'phone_already_used_in_company' using errcode='22023';
  end if;

  insert into public.profiles
    (id, company_id, role_id, full_name, phone, email, section_id, created_by)
  values (v_req.user_id, v_company, v_role, v_req.full_name, v_req.phone,
          v_req.email, p_section_id, v_uid);
  update public.account_requests
     set status='approved', reviewed_by=v_uid, reviewed_at=now(), updated_at=now()
   where id=v_req.id;
  return jsonb_build_object('id', v_req.id, 'status','approved',
    'user_id', v_req.user_id, 'company_id', v_company,
    'role_code', coalesce(p_role_code, v_req.requested_role),
    'section_id', p_section_id);
end $$;

create or replace function public.reject_account_request(p_request uuid)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
declare v_uid uuid := auth.uid(); v_req record;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode='42501'; end if;
  if private.current_role_code() is distinct from 'general_manager' then
    raise exception 'manager_only' using errcode='42501';
  end if;
  update public.account_requests
     set status='rejected', reviewed_by=v_uid, reviewed_at=now(), updated_at=now()
   where id=p_request and company_id=private.current_company_id()
     and status='pending'
   returning * into v_req;
  if not found then
    raise exception 'request_not_found_or_not_pending' using errcode='22023';
  end if;
  return jsonb_build_object('id', v_req.id, 'status','rejected',
                            'user_id', v_req.user_id);
end $$;

-- =====================================================================
-- 8) visit codes — clear code returned once; only hash+salt stored
-- =====================================================================
create or replace function public.issue_visit_code(p_customer uuid)
returns jsonb
language plpgsql security definer
set search_path to 'public','private','extensions'
as $$
declare
  v_uid uuid := auth.uid(); v_company uuid; v_customer record;
  v_alphabet constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  v_raw text := ''; v_code text; v_salt text; v_id uuid := private.uuid_v7();
  v_ref text; i int; b bytea;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode='42501'; end if;
  v_company := private.current_company_id();
  if v_company is null then raise exception 'no_profile' using errcode='42501'; end if;
  select * into v_customer from public.customers
   where id=p_customer and company_id=v_company and deleted_at is null;
  if not found then raise exception 'customer_not_found' using errcode='22023'; end if;
  if not (private.is_manager() or private.can_see_customer(p_customer)) then
    raise exception 'customer_not_visible' using errcode='42501';
  end if;

  b := gen_random_bytes(8);
  for i in 0..7 loop
    v_raw := v_raw || substr(v_alphabet, (get_byte(b,i) % length(v_alphabet)) + 1, 1);
  end loop;
  v_code := substr(v_raw,1,4) || '-' || substr(v_raw,5,4);
  v_salt := encode(gen_random_bytes(16), 'hex');
  v_ref  := 'VC-' || upper(substr(encode(digest(v_id::text,'sha256'),'hex'),1,8));

  -- rotate first (unique active code per customer), insert successor, then
  -- link successor_code_id (FK target must exist before it is referenced)
  update public.customer_visit_codes
     set status='rotated', rotated_by=v_uid, rotated_at=now(),
         rotation_reason='reissued', updated_at=now()
   where customer_id=p_customer
     and status in ('generated','printed','delivered','activated');

  insert into public.customer_visit_codes
    (id, company_id, customer_id, code_hash, code_salt, short_reference,
     status, generated_by)
  values (v_id, v_company, p_customer,
          encode(digest(v_salt || v_raw, 'sha256'), 'hex'),
          v_salt, v_ref, 'generated', v_uid);

  update public.customer_visit_codes
     set successor_code_id=v_id
   where customer_id=p_customer and status='rotated'
     and successor_code_id is null and rotated_by=v_uid;

  insert into public.visit_code_events
    (company_id, customer_id, visit_code_id, actor_id, event_type)
  values (v_company, p_customer, v_id, v_uid, 'generated');

  return jsonb_build_object('code_id', v_id, 'customer_id', p_customer,
    'code', v_code, 'short_reference', v_ref, 'status', 'generated');
end $$;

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
                  where id=p_customer and company_id=v_company
                    and deleted_at is null) then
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
    v_valid := encode(digest(v_row.code_salt || v_norm, 'sha256'), 'hex')
               = v_row.code_hash;
  end if;
  return jsonb_build_object('valid', v_valid,
    'code_id', case when v_valid then v_row.id else null end,
    'customer_id', p_customer);
end $$;

-- =====================================================================
-- 9) create_invoice — atomic, server number + prices, idempotent
--    p_items: [{"item_id":uuid,"quantity":n,
--               "item_unit_id":uuid?,"price_level":text?}, ...]
-- =====================================================================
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
  v_price numeric; v_base_qty numeric; v_ord int := 0;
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
      raise exception 'client_uuid_conflict' using errcode='22023';
    end if;
    return jsonb_build_object('id', v_existing.id,
      'invoice_number', v_existing.invoice_number,
      'customer_id', v_existing.customer_id,
      'subtotal', v_existing.subtotal,
      'discount_amount', v_existing.discount_amount,
      'total', v_existing.total, 'status', v_existing.status,
      'idempotent_replay', true);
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

  -- customer<->representative account (prefer caller's own account)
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
          (company_id, item_id, unit_id, conversion_factor, is_default_sale_unit)
        values (v_company, v_item.id, v_item.base_unit_id, 1, true)
        returning * into v_unit;
      end if;
    end if;

    v_level := coalesce(nullif(it->>'price_level',''),
                        v_customer.cat_level, 'half_wholesale');
    if v_level not in ('wholesale','half_wholesale','consumer') then
      raise exception 'invalid_price_level' using errcode='22023';
    end if;
    v_price := case v_level when 'wholesale' then v_item.wholesale_price
                            when 'consumer'  then v_item.consumer_price
                            else v_item.half_wholesale_price end;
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

  -- debit ledger movement (positive amount = customer owes more)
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

-- =====================================================================
-- 10) record_payment — server receipt number, credit movement, idempotent
-- =====================================================================
create or replace function public.record_payment(
  p_customer uuid, p_amount numeric, p_method text, p_client_uuid uuid)
returns jsonb
language plpgsql security definer
set search_path to 'public','private','extensions'
as $$
declare
  v_uid uuid := auth.uid(); v_company uuid; v_existing record;
  v_account record; v_number bigint; v_payment uuid;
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
      raise exception 'client_uuid_conflict' using errcode='22023';
    end if;
    return jsonb_build_object('id', v_existing.id,
      'receipt_number', v_existing.receipt_number,
      'customer_id', v_existing.customer_id, 'amount', v_existing.amount,
      'method', v_existing.method, 'idempotent_replay', true);
  end if;

  if coalesce(p_amount,0) <= 0 then
    raise exception 'invalid_amount' using errcode='22023';
  end if;
  if coalesce(p_method,'') not in ('cash','transfer','check') then
    raise exception 'invalid_method' using errcode='22023';
  end if;
  if not exists (select 1 from public.customers
                  where id=p_customer and company_id=v_company
                    and deleted_at is null) then
    raise exception 'customer_not_found' using errcode='22023';
  end if;
  if not (private.is_manager() or private.can_see_customer(p_customer)) then
    raise exception 'customer_not_visible' using errcode='42501';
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
    (company_id, customer_rep_account_id, customer_id, amount, method,
     paid_at, received_by, client_uuid, receipt_number)
  values (v_company, v_account.id, p_customer, p_amount, p_method, now(),
          v_uid, p_client_uuid, v_number)
  returning id into v_payment;

  -- credit ledger movement (negative amount = customer owes less)
  insert into public.account_transactions
    (company_id, customer_rep_account_id, customer_id, representative_id,
     type, amount, payment_id, payment_method, client_uuid, created_by)
  values (v_company, v_account.id, p_customer, v_account.representative_id,
          'payment', -p_amount, v_payment, p_method, p_client_uuid, v_uid);

  return jsonb_build_object('id', v_payment, 'receipt_number', v_number,
    'customer_id', p_customer, 'amount', p_amount, 'method', p_method,
    'idempotent_replay', false);
end $$;

-- =====================================================================
-- 11) grants — authenticated only
-- =====================================================================
revoke execute on function public.register_company(text,text,text)
  from public, anon;
revoke execute on function public.my_context() from public, anon;
revoke execute on function public.list_companies_for_request()
  from public, anon;
revoke execute on function public.request_account(text,text,text,text,uuid)
  from public, anon;
revoke execute on function public.approve_account_request(uuid,text,uuid)
  from public, anon;
revoke execute on function public.reject_account_request(uuid)
  from public, anon;
revoke execute on function public.issue_visit_code(uuid) from public, anon;
revoke execute on function public.verify_visit_code(uuid,text)
  from public, anon;
revoke execute on function public.create_invoice(uuid,jsonb,uuid,numeric)
  from public, anon;
revoke execute on function public.record_payment(uuid,numeric,text,uuid)
  from public, anon;

grant execute on function public.register_company(text,text,text)
  to authenticated;
grant execute on function public.my_context() to authenticated;
grant execute on function public.list_companies_for_request()
  to authenticated;
grant execute on function public.request_account(text,text,text,text,uuid)
  to authenticated;
grant execute on function public.approve_account_request(uuid,text,uuid)
  to authenticated;
grant execute on function public.reject_account_request(uuid)
  to authenticated;
grant execute on function public.issue_visit_code(uuid) to authenticated;
grant execute on function public.verify_visit_code(uuid,text)
  to authenticated;
grant execute on function public.create_invoice(uuid,jsonb,uuid,numeric)
  to authenticated;
grant execute on function public.record_payment(uuid,numeric,text,uuid)
  to authenticated;

commit;
