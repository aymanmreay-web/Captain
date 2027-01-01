-- Captain كابتن — 0030: الإغلاق الأمني الشامل + تقييد المعدل + تأمين الأقسام الفرعية + ترقيم الشوارع
-- Addresses all critical, medium, and minor DB findings from the security audit:
--   1. [CRITICAL] user_permission_overrides: manager-only writes (close self-escalation)
--   2. [CRITICAL] supervisor_representatives & user_devices: tighten write scope
--   3. [CRITICAL] list_companies_for_request & request_account: close join_code bypass completely
--   4. [CRITICAL] cash_handovers: immutable amount/parties + server-side state transitions
--   5. [CRITICAL] companies: column protection trigger (block status un-suspend & short join_code)
--   6. [MEDIUM]   join_code: min 6 chars, enabled/expiry columns, rate-limiting on lookup & request
--   7. [MEDIUM]   customer_visit_codes: revoke SELECT on code_hash/code_salt + restrict issue_visit_code
--   8. [MEDIUM]   tracking_points & audit_log partitions: ENABLE + FORCE RLS, revoke DELETE/UPDATE/TRUNCATE
--   9. [MEDIUM]   attachments & item_price_history: close uploaded_by IS NULL and restrict price history
--  10. [MEDIUM]   platform_dedupe_streets: add spatial proximity check so parallel streets are preserved
--  11. [DATA]     Backfill smart_code (M-01 / S-01 / D-01) for any streets missing it
--  12. [RELEASES] Unique index on app_releases (platform, version_code) for idempotent CI & Admin sync
-- NOTE: Does NOT modify East Homs («حمص الشرقية») boundaries.
begin;

-- =====================================================================
-- 1) [CRITICAL] user_permission_overrides — manager-only writes
-- =====================================================================
drop policy if exists user_permission_overrides_scope on public.user_permission_overrides;
drop policy if exists user_permission_overrides_read on public.user_permission_overrides;
drop policy if exists user_permission_overrides_write on public.user_permission_overrides;

create policy user_permission_overrides_read on public.user_permission_overrides
  for select to authenticated
  using (
    company_id = private.current_company_id()
    and (
      private.is_manager()
      or user_id = auth.uid()
      or user_id in (select private.supervisor_team_ids())
    )
  );

create policy user_permission_overrides_write on public.user_permission_overrides
  for all to authenticated
  using (company_id = private.current_company_id() and private.is_manager())
  with check (company_id = private.current_company_id() and private.is_manager());

-- Tighten supervisor_representatives (team reads, manager writes)
drop policy if exists supervisor_representatives_scope on public.supervisor_representatives;
drop policy if exists supervisor_representatives_read on public.supervisor_representatives;
drop policy if exists supervisor_representatives_write on public.supervisor_representatives;

create policy supervisor_representatives_read on public.supervisor_representatives
  for select to authenticated
  using (
    company_id = private.current_company_id()
    and (
      private.is_manager()
      or representative_id = auth.uid()
      or representative_id in (select private.supervisor_team_ids())
    )
  );

create policy supervisor_representatives_write on public.supervisor_representatives
  for all to authenticated
  using (company_id = private.current_company_id() and private.is_manager())
  with check (company_id = private.current_company_id() and private.is_manager());

-- Tighten user_devices (self or manager writes own/company devices)
drop policy if exists user_devices_scope on public.user_devices;
drop policy if exists user_devices_read on public.user_devices;
drop policy if exists user_devices_write on public.user_devices;

create policy user_devices_read on public.user_devices
  for select to authenticated
  using (
    company_id = private.current_company_id()
    and (
      private.is_manager()
      or user_id = auth.uid()
      or user_id in (select private.supervisor_team_ids())
    )
  );

create policy user_devices_write on public.user_devices
  for all to authenticated
  using (company_id = private.current_company_id() and (private.is_manager() or user_id = auth.uid()))
  with check (company_id = private.current_company_id() and (private.is_manager() or user_id = auth.uid()));

-- =====================================================================
-- 2) [CRITICAL] companies column protection + join_code hardening
-- =====================================================================
alter table public.companies
  add column if not exists join_code_enabled boolean not null default true,
  add column if not exists join_code_expires_at timestamptz;

create or replace function private.trg_companies_protect_columns()
returns trigger
language plpgsql
security definer
set search_path to 'public','private'
as $$
begin
  if current_user in ('postgres','supabase_admin') or private.is_platform_admin() then
    return new;
  end if;

  if new.id is distinct from old.id
     or new.status is distinct from old.status
     or new.slug is distinct from old.slug
     or new.created_at is distinct from old.created_at
     or new.deleted_at is distinct from old.deleted_at then
    raise exception 'forbidden_company_column_update' using errcode='42501';
  end if;

  if new.join_code is distinct from old.join_code then
    new.join_code := upper(regexp_replace(coalesce(new.join_code,''), '\s+', '', 'g'));
    if length(new.join_code) < 6 or length(new.join_code) > 20 then
      raise exception 'invalid_join_code_length' using errcode='22023';
    end if;
  end if;

  return new;
end $$;

drop trigger if exists trg_companies_protect_columns on public.companies;
create trigger trg_companies_protect_columns
  before update on public.companies
  for each row execute function private.trg_companies_protect_columns();

-- Restrict set_company_join_code to 6..20 chars
create or replace function public.set_company_join_code(
  p_new_code text,
  p_company_id uuid default null
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
declare
  v_cid uuid;
  v_code text := upper(regexp_replace(coalesce(p_new_code,''), '\s+', '', 'g'));
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode='42501'; end if;
  if private.is_platform_admin() and p_company_id is not null then
    v_cid := p_company_id;
  elsif private.is_manager() then
    v_cid := private.current_company_id();
  else
    raise exception 'manager_only' using errcode='42501';
  end if;
  if length(v_code) < 6 or length(v_code) > 20 then
    raise exception 'invalid_join_code_length' using errcode='22023';
  end if;
  if exists (select 1 from public.companies where upper(join_code) = v_code and id <> v_cid) then
    raise exception 'join_code_already_used' using errcode='23505';
  end if;
  update public.companies set join_code = v_code, updated_at = now() where id = v_cid;
  return jsonb_build_object('ok', true, 'company_id', v_cid, 'join_code', v_code);
end $$;

-- =====================================================================
-- 3) [CRITICAL] Close join_code bypass + rate-limit lookup/request
-- =====================================================================
-- Disable list_companies_for_request so companies are never enumerated
revoke execute on function public.list_companies_for_request() from public, anon, authenticated;

-- Disable legacy request_account (must use request_account_by_code with valid join_code)
revoke execute on function public.request_account(text,text,text,text,uuid) from public, anon, authenticated;

-- Rate-limiting table (private schema, no client access)
create table if not exists private.join_code_attempts (
  id bigserial primary key,
  caller_key text not null,
  action text not null default 'lookup',
  attempted_at timestamptz not null default now()
);
create index if not exists ix_join_code_attempts_key_time
  on private.join_code_attempts (caller_key, attempted_at desc);

revoke all on table private.join_code_attempts from public, anon, authenticated;

create or replace function private.check_join_code_rate_limit(p_action text default 'lookup')
returns void
language plpgsql security definer
set search_path to 'public','private'
as $$
declare
  v_hdr text;
  v_key text;
  v_cnt int;
begin
  begin
    v_hdr := current_setting('request.headers', true);
  exception when others then
    v_hdr := null;
  end;
  v_key := coalesce(
    auth.uid()::text,
    case when v_hdr is not null then (v_hdr::jsonb->>'x-forwarded-for') else null end,
    case when v_hdr is not null then (v_hdr::jsonb->>'cf-connecting-ip') else null end,
    'anon-shared'
  );
  -- Periodic opportunistic cleanup
  delete from private.join_code_attempts where attempted_at < now() - interval '1 hour';

  select count(*) into v_cnt
    from private.join_code_attempts
   where caller_key = v_key
     and action = p_action
     and attempted_at > now() - interval '15 minutes';

  if v_cnt >= 10 then
    raise exception 'rate_limit_exceeded' using errcode='42901';
  end if;

  insert into private.join_code_attempts (caller_key, action) values (v_key, p_action);
end $$;

-- Update lookup_company_by_code with rate-limit, enabled check, and expiry check
create or replace function public.lookup_company_by_code(p_code text)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
declare
  v_norm text := upper(regexp_replace(coalesce(p_code,''), '\s+', '', 'g'));
  v_co record;
begin
  perform private.check_join_code_rate_limit('lookup');
  if length(v_norm) < 6 then
    return jsonb_build_object('found', false);
  end if;
  select id, name, status, join_code_enabled, join_code_expires_at into v_co
    from public.companies
   where upper(join_code) = v_norm
   limit 1;
  if not found
     or v_co.status <> 'active'
     or not coalesce(v_co.join_code_enabled, true)
     or (v_co.join_code_expires_at is not null and v_co.join_code_expires_at < now()) then
    return jsonb_build_object('found', false);
  end if;
  return jsonb_build_object('found', true, 'id', v_co.id, 'name', v_co.name);
end $$;

-- Update request_account_by_code with rate-limit, enabled check, expiry check, and safe role clamping
create or replace function public.request_account_by_code(
  p_join_code text,
  p_full_name text,
  p_phone text,
  p_email text default null,
  p_requested_role text default 'representative'
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
declare
  v_uid uuid := auth.uid();
  v_norm text := upper(regexp_replace(coalesce(p_join_code,''), '\s+', '', 'g'));
  v_co record;
  v_req record;
  v_email text;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode='42501'; end if;
  perform private.check_join_code_rate_limit('request');
  if exists (select 1 from public.profiles where id = v_uid and deleted_at is null) then
    raise exception 'already_active' using errcode='22023';
  end if;
  if length(v_norm) < 6 then
    raise exception 'join_code_required' using errcode='22023';
  end if;
  select id, name, status, join_code_enabled, join_code_expires_at into v_co
    from public.companies
   where upper(join_code) = v_norm
   limit 1;
  if not found
     or v_co.status <> 'active'
     or not coalesce(v_co.join_code_enabled, true)
     or (v_co.join_code_expires_at is not null and v_co.join_code_expires_at < now()) then
    raise exception 'invalid_company_code' using errcode='22023';
  end if;
  if coalesce(btrim(p_full_name),'') = '' then
    raise exception 'full_name_required' using errcode='22023';
  end if;
  if coalesce(p_requested_role,'representative') not in ('supervisor','representative') then
    p_requested_role := 'representative';
  end if;
  select coalesce(nullif(btrim(p_email),''), email) into v_email from auth.users where id = v_uid;

  select * into v_req from public.account_requests where user_id = v_uid and status = 'pending';
  if found then
    update public.account_requests
       set company_id = v_co.id,
           full_name = btrim(p_full_name),
           phone = nullif(btrim(coalesce(p_phone,'')),''),
           email = v_email,
           requested_role = p_requested_role,
           updated_at = now()
     where id = v_req.id
     returning * into v_req;
  else
    insert into public.account_requests (user_id, company_id, full_name, phone, email, requested_role)
    values (v_uid, v_co.id, btrim(p_full_name), nullif(btrim(coalesce(p_phone,'')),''), v_email, p_requested_role)
    returning * into v_req;
  end if;

  return jsonb_build_object(
    'ok', true,
    'id', v_req.id,
    'company_id', v_co.id,
    'company_name', v_co.name,
    'status', 'pending'
  );
end $$;

-- =====================================================================
-- 4) [CRITICAL] cash_handovers — freeze amount/parties + RPC transitions
-- =====================================================================
drop policy if exists cash_handovers_insert on public.cash_handovers;
drop policy if exists cash_handovers_update on public.cash_handovers;

create policy cash_handovers_insert on public.cash_handovers
  for insert to authenticated
  with check (
    company_id = private.current_company_id()
    and status = 'pending'
    and confirmed_at is null
    and (private.is_manager() or from_user_id = auth.uid())
  );

-- No direct UPDATE by non-managers; state changes must go through RPCs
create policy cash_handovers_update on public.cash_handovers
  for update to authenticated
  using (company_id = private.current_company_id() and private.is_manager())
  with check (company_id = private.current_company_id() and private.is_manager());

create or replace function private.trg_cash_handovers_freeze()
returns trigger
language plpgsql
security definer
set search_path to 'public','private'
as $$
begin
  if current_user in ('postgres','supabase_admin') then
    return new;
  end if;
  if new.company_id is distinct from old.company_id
     or new.from_user_id is distinct from old.from_user_id
     or new.to_user_id is distinct from old.to_user_id
     or new.amount is distinct from old.amount
     or new.handover_date is distinct from old.handover_date
     or new.created_at is distinct from old.created_at then
    raise exception 'cash_handover_immutable_fields' using errcode='42501';
  end if;
  return new;
end $$;

drop trigger if exists trg_cash_handovers_freeze on public.cash_handovers;
create trigger trg_cash_handovers_freeze
  before update on public.cash_handovers
  for each row execute function private.trg_cash_handovers_freeze();

create or replace function public.confirm_cash_handover(
  p_handover_id uuid,
  p_discrepancy_amount numeric default null,
  p_note text default null
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
declare
  v_uid uuid := auth.uid();
  v_co uuid := private.current_company_id();
  v_row record;
begin
  if v_uid is null or v_co is null then raise exception 'not_authenticated' using errcode='42501'; end if;
  select * into v_row from public.cash_handovers where id = p_handover_id and company_id = v_co for update;
  if not found then raise exception 'handover_not_found' using errcode='22023'; end if;
  if not (private.is_manager() or v_row.to_user_id = v_uid) then
    raise exception 'forbidden' using errcode='42501';
  end if;
  if v_row.status <> 'pending' then
    raise exception 'invalid_handover_transition' using errcode='22023';
  end if;
  update public.cash_handovers
     set status = 'confirmed',
         confirmed_at = now(),
         discrepancy_amount = coalesce(p_discrepancy_amount, discrepancy_amount),
         note = coalesce(nullif(btrim(p_note),''), note),
         updated_at = now()
   where id = v_row.id;
  return jsonb_build_object('ok', true, 'id', v_row.id, 'status', 'confirmed');
end $$;

create or replace function public.dispute_cash_handover(
  p_handover_id uuid,
  p_note text default null
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
declare
  v_uid uuid := auth.uid();
  v_co uuid := private.current_company_id();
  v_row record;
begin
  if v_uid is null or v_co is null then raise exception 'not_authenticated' using errcode='42501'; end if;
  select * into v_row from public.cash_handovers where id = p_handover_id and company_id = v_co for update;
  if not found then raise exception 'handover_not_found' using errcode='22023'; end if;
  if not (private.is_manager() or v_row.to_user_id = v_uid) then
    raise exception 'forbidden' using errcode='42501';
  end if;
  if v_row.status <> 'pending' then
    raise exception 'invalid_handover_transition' using errcode='22023';
  end if;
  update public.cash_handovers
     set status = 'disputed',
         note = coalesce(nullif(btrim(p_note),''), note),
         updated_at = now()
   where id = v_row.id;
  return jsonb_build_object('ok', true, 'id', v_row.id, 'status', 'disputed');
end $$;

create or replace function public.cancel_cash_handover(
  p_handover_id uuid,
  p_note text default null
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
declare
  v_uid uuid := auth.uid();
  v_co uuid := private.current_company_id();
  v_row record;
begin
  if v_uid is null or v_co is null then raise exception 'not_authenticated' using errcode='42501'; end if;
  select * into v_row from public.cash_handovers where id = p_handover_id and company_id = v_co for update;
  if not found then raise exception 'handover_not_found' using errcode='22023'; end if;
  if not (private.is_manager() or v_row.from_user_id = v_uid) then
    raise exception 'forbidden' using errcode='42501';
  end if;
  if v_row.status <> 'pending' then
    raise exception 'invalid_handover_transition' using errcode='22023';
  end if;
  update public.cash_handovers
     set status = 'cancelled',
         note = coalesce(nullif(btrim(p_note),''), note),
         updated_at = now()
   where id = v_row.id;
  return jsonb_build_object('ok', true, 'id', v_row.id, 'status', 'cancelled');
end $$;

revoke execute on function public.confirm_cash_handover(uuid,numeric,text) from public, anon;
revoke execute on function public.dispute_cash_handover(uuid,text) from public, anon;
revoke execute on function public.cancel_cash_handover(uuid,text) from public, anon;
grant execute on function public.confirm_cash_handover(uuid,numeric,text) to authenticated;
grant execute on function public.dispute_cash_handover(uuid,text) to authenticated;
grant execute on function public.cancel_cash_handover(uuid,text) to authenticated;

-- =====================================================================
-- 5) [MEDIUM] customer_visit_codes — hide hash/salt + restrict issuing
-- =====================================================================
revoke select on table public.customer_visit_codes from public, anon, authenticated;
grant select (
  id, company_id, customer_id, short_reference, status,
  generated_by, generated_at, printed_at, delivered_by, delivered_at,
  activated_at, rotated_by, rotated_at, rotation_reason, successor_code_id,
  created_at, updated_at
) on table public.customer_visit_codes to authenticated;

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
  if not (private.is_manager() or private.has_permission('visit_code.rotate') or private.has_permission('visit_code.issue')) then
    raise exception 'forbidden' using errcode='42501';
  end if;
  select * into v_customer from public.customers
   where id=p_customer and company_id=v_company and deleted_at is null;
  if not found then raise exception 'customer_not_found' using errcode='22023'; end if;

  b := gen_random_bytes(8);
  for i in 0..7 loop
    v_raw := v_raw || substr(v_alphabet, (get_byte(b,i) % length(v_alphabet)) + 1, 1);
  end loop;
  v_code := substr(v_raw,1,4) || '-' || substr(v_raw,5,4);
  v_salt := encode(gen_random_bytes(16), 'hex');
  v_ref  := 'VC-' || upper(substr(encode(digest(v_id::text,'sha256'),'hex'),1,8));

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

-- =====================================================================
-- 6) [MEDIUM] tracking_points & audit_log partitions — FORCE RLS + revoke DELETE
-- =====================================================================
do $$
declare
  r record;
begin
  -- tracking_points child partitions
  for r in
    select c.relname
      from pg_inherits i
      join pg_class c on c.oid = i.inhrelid
      join pg_class p on p.oid = i.inhparent
      join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public' and p.relname = 'tracking_points'
  loop
    execute format('alter table public.%I enable row level security', r.relname);
    execute format('alter table public.%I force row level security', r.relname);
    execute format('revoke all on table public.%I from public, anon, authenticated', r.relname);
    execute format('grant select, insert on table public.%I to authenticated', r.relname);
    execute format('drop policy if exists %I on public.%I', r.relname || '_scope', r.relname);
    execute format(
      'create policy %I on public.%I for select to authenticated using (company_id = private.current_company_id())',
      r.relname || '_scope', r.relname
    );
    execute format('drop policy if exists %I on public.%I', r.relname || '_insert', r.relname);
    execute format(
      'create policy %I on public.%I for insert to authenticated with check (company_id = private.current_company_id())',
      r.relname || '_insert', r.relname
    );
  end loop;

  -- audit_log child partitions (append-only, manager read only, zero DELETE/UPDATE)
  for r in
    select c.relname
      from pg_inherits i
      join pg_class c on c.oid = i.inhrelid
      join pg_class p on p.oid = i.inhparent
      join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public' and p.relname = 'audit_log'
  loop
    execute format('alter table public.%I enable row level security', r.relname);
    execute format('alter table public.%I force row level security', r.relname);
    execute format('revoke all on table public.%I from public, anon, authenticated', r.relname);
    execute format('grant select on table public.%I to authenticated', r.relname);
    execute format('drop policy if exists %I on public.%I', r.relname || '_mgr_read', r.relname);
    execute format(
      'create policy %I on public.%I for select to authenticated using (company_id = private.current_company_id() and private.is_manager())',
      r.relname || '_mgr_read', r.relname
    );
  end loop;
end $$;

-- =====================================================================
-- 7) [MEDIUM] Tighten attachments & item_price_history
-- =====================================================================
drop policy if exists attachments_insert on public.attachments;
create policy attachments_insert on public.attachments
  for insert to authenticated
  with check (company_id = private.current_company_id() and uploaded_by = auth.uid());

drop policy if exists item_price_history_read on public.item_price_history;
create policy item_price_history_read on public.item_price_history
  for select to authenticated
  using (
    company_id = private.current_company_id()
    and (private.is_manager() or private.has_permission('items.view_cost') or private.has_permission('items.manage'))
  );

-- =====================================================================
-- 8) [MINOR] Safer platform_dedupe_streets (preserve parallel streets)
-- =====================================================================
create or replace function public.platform_dedupe_streets(
  p_scope text default 'neighborhood',
  p_target_id uuid default null
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private','extensions'
as $$
declare
  v_deleted int := 0;
begin
  if auth.uid() is null or not private.is_platform_admin() then
    raise exception 'platform_admin_only' using errcode='42501';
  end if;

  with target_nbs as (
    select n.id
      from public.neighborhoods n
      join public.sections s on s.id = n.section_id
     where n.deleted_at is null
       and (
         (p_scope = 'neighborhood' and n.id = p_target_id) or
         (p_scope = 'section' and n.section_id = p_target_id) or
         (p_scope = 'city' and s.city_id = p_target_id) or
         (p_scope = 'all')
       )
  ),
  dups_osm as (
    select id,
           row_number() over (
             partition by neighborhood_id, osm_id
             order by (name_ar is not null) desc, length_m desc, created_at asc
           ) as rn
      from public.streets
     where company_id is null
       and deleted_at is null
       and osm_id is not null
       and neighborhood_id in (select id from target_nbs)
  ),
  -- Only treat same-name streets as duplicates if their geometries are within 15m of each other
  dups_name as (
    select b.id
      from public.streets a
      join public.streets b
        on a.neighborhood_id = b.neighborhood_id
       and a.id <> b.id
       and a.created_at <= b.created_at
       and (a.created_at < b.created_at or a.id < b.id)
       and lower(btrim(coalesce(a.name_ar,''))) = lower(btrim(coalesce(b.name_ar,'')))
       and coalesce(btrim(a.name_ar),'') <> ''
       and abs(coalesce(a.length_m,0) - coalesce(b.length_m,0)) <= 10
       and a.geometry is not null and b.geometry is not null
       and ST_DWithin(a.geometry::geography, b.geometry::geography, 15)
     where a.company_id is null and b.company_id is null
       and a.deleted_at is null and b.deleted_at is null
       and a.neighborhood_id in (select id from target_nbs)
  ),
  to_del as (
    select id from dups_osm where rn > 1
    union
    select id from dups_name
  )
  update public.streets
     set deleted_at = now(), is_active = false, updated_at = now()
   where id in (select id from to_del);

  get diagnostics v_deleted = row_count;
  perform public.platform_renumber_streets(p_scope, p_target_id);
  return jsonb_build_object('ok', true, 'removed_duplicates', v_deleted);
end $$;

-- =====================================================================
-- 9) [DATA] Backfill smart_code for all global streets missing it
-- =====================================================================
with ranked as (
  select
    st.id,
    st.street_type,
    row_number() over (
      partition by st.neighborhood_id, st.street_type
      order by st.length_m desc, coalesce(st.name_ar,'~'), st.created_at, st.id
    ) as rn
  from public.streets st
  where st.company_id is null
    and st.deleted_at is null
    and st.neighborhood_id is not null
)
update public.streets st
   set smart_code = case r.street_type
         when 'main' then 'M-' || lpad(r.rn::text, 2, '0')
         when 'dirt' then 'D-' || lpad(r.rn::text, 2, '0')
         else 'S-' || lpad(r.rn::text, 2, '0')
       end,
       updated_at = now()
  from ranked r
 where st.id = r.id
   and (st.smart_code is null or btrim(st.smart_code) = '');

-- =====================================================================
-- 10) [RELEASES] Unique index for idempotent CI & Admin sync
-- =====================================================================
create unique index if not exists uq_app_releases_platform_ver
  on public.app_releases (platform, version_code);

-- Ensure platform admin can manage app_releases cleanly
drop policy if exists app_releases_platform_all on public.app_releases;
create policy app_releases_platform_all on public.app_releases
  for all to authenticated
  using (private.is_platform_admin())
  with check (private.is_platform_admin());

commit;
