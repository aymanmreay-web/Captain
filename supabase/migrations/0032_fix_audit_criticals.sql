-- Captain كابتن — 0032: إصلاح الثغرات الحرجة المكتشفة في الاختبار الحي (بعد 0030)
--   1. [CRITICAL] Fix trg_companies_protect_columns & trg_cash_handovers_freeze:
--                 Remove SECURITY DEFINER (was making current_user ALWAYS 'postgres'!)
--                 and enforce checks whenever auth.uid() is not null.
--   2. [CRITICAL] confirm_cash_handover: forbid sender from confirming own handover even if manager.
--   3. [CRITICAL] Rate limit lookup_company_by_code / request_account_by_code:
--                 Mark VOLATILE, parse real client IP from cf-connecting-ip / x-forwarded-for,
--                 add global anon cap (30 / 15m), raise SQLSTATE P0001 on breach.
--   4. [MEDIUM]   Revoke EXECUTE on next_invoice_number / next_receipt_number from public, anon.
--   5. [MEDIUM]   Tighten tracking_points child partitions to match parent policy exactly.
--   6. [MEDIUM]   Fix verify_visit_code to use explicit extensions.digest and safe error handling.
--   7. [MINOR]    Fix smart_code padding above 99 streets per neighborhood/type (001..999).
begin;

-- =====================================================================
-- 1) [CRITICAL] companies protection trigger — SECURITY INVOKER!
-- =====================================================================
create or replace function private.trg_companies_protect_columns()
returns trigger
language plpgsql
security invoker
set search_path to 'public','private'
as $$
begin
  -- Allow only trusted DB owner migrations with NO active JWT user
  if auth.uid() is null and current_user in ('postgres','supabase_admin') then
    return new;
  end if;

  -- Platform admins may update any column
  if auth.uid() is not null and private.is_platform_admin() then
    return new;
  end if;

  -- Block company managers / other users from sensitive columns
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

-- =====================================================================
-- 2) [CRITICAL] cash_handovers freeze trigger — SECURITY INVOKER!
-- =====================================================================
create or replace function private.trg_cash_handovers_freeze()
returns trigger
language plpgsql
security invoker
set search_path to 'public','private'
as $$
begin
  -- Allow only trusted DB owner migrations with NO active JWT user
  if auth.uid() is null and current_user in ('postgres','supabase_admin') then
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

-- Prevent sender from confirming their own cash handover (even if manager!)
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
  if v_row.from_user_id = v_uid then
    raise exception 'cannot_confirm_own_handover' using errcode='42501';
  end if;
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

-- =====================================================================
-- 3) [CRITICAL] Reliable HTTP rate limit (per-caller + global anon cap)
-- =====================================================================
create or replace function private.check_join_code_rate_limit(p_action text default 'lookup')
returns void
language plpgsql
volatile
security definer
set search_path to 'public','private'
as $$
declare
  v_hdr_txt text;
  v_hdr jsonb;
  v_ip text;
  v_key text;
  v_cnt int;
  v_anon_global int;
begin
  begin
    v_hdr_txt := current_setting('request.headers', true);
    if v_hdr_txt is not null and v_hdr_txt <> '' then
      v_hdr := v_hdr_txt::jsonb;
    end if;
  exception when others then
    v_hdr := null;
  end;

  v_ip := coalesce(
    nullif(btrim(split_part(coalesce(v_hdr->>'cf-connecting-ip',''), ',', 1)), ''),
    nullif(btrim(split_part(coalesce(v_hdr->>'x-real-ip',''), ',', 1)), ''),
    nullif(btrim(split_part(coalesce(v_hdr->>'x-forwarded-for',''), ',', 1)), '')
  );

  v_key := coalesce(auth.uid()::text, v_ip, 'anon-global');

  delete from private.join_code_attempts where attempted_at < now() - interval '1 hour';

  select count(*) into v_cnt
    from private.join_code_attempts
   where caller_key = v_key
     and action = p_action
     and attempted_at > now() - interval '15 minutes';

  if v_cnt >= 10 then
    raise exception 'rate_limit_exceeded' using errcode='P0001', hint='Too many attempts. Wait 15 minutes.';
  end if;

  -- Global unauthenticated cap prevents header-spoofing bypass
  if auth.uid() is null then
    select count(*) into v_anon_global
      from private.join_code_attempts
     where action = p_action
       and attempted_at > now() - interval '15 minutes';
    if v_anon_global >= 30 then
      raise exception 'rate_limit_exceeded' using errcode='P0001', hint='Global rate limit reached. Wait 15 minutes.';
    end if;
  end if;

  insert into private.join_code_attempts (caller_key, action) values (v_key, p_action);
end $$;

create or replace function public.lookup_company_by_code(p_code text)
returns jsonb
language plpgsql
volatile
security definer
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

-- =====================================================================
-- 4) [MEDIUM] Close invoice & receipt counters to anon
-- =====================================================================
revoke execute on function public.next_invoice_number(uuid) from public, anon;
revoke execute on function public.next_receipt_number(uuid) from public, anon;
grant execute on function public.next_invoice_number(uuid) to authenticated;
grant execute on function public.next_receipt_number(uuid) to authenticated;

-- =====================================================================
-- 5) [MEDIUM] Tighten tracking_points child partitions to match parent
-- =====================================================================
do $$
declare r record;
begin
  for r in
    select c.relname
      from pg_inherits i
      join pg_class c on c.oid = i.inhrelid
      join pg_class p on p.oid = i.inhparent
      join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public' and p.relname = 'tracking_points'
  loop
    execute format('drop policy if exists %I on public.%I', r.relname || '_scope', r.relname);
    execute format('drop policy if exists %I on public.%I', r.relname || '_insert', r.relname);
    execute format(
      'create policy %I on public.%I for select to authenticated using (company_id = private.current_company_id() and (private.is_manager() or representative_id = auth.uid() or representative_id in (select private.supervisor_team_ids())))',
      r.relname || '_scope', r.relname
    );
    execute format(
      'create policy %I on public.%I for insert to authenticated with check (company_id = private.current_company_id() and (private.is_manager() or representative_id = auth.uid()))',
      r.relname || '_insert', r.relname
    );
  end loop;
end $$;

-- =====================================================================
-- 6) [MEDIUM] Fix verify_visit_code (explicit extensions.digest + safe return)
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
    v_valid := encode(extensions.digest(convert_to(v_row.code_salt || v_norm, 'UTF8'), 'sha256'), 'hex')
               = v_row.code_hash;
  end if;
  return jsonb_build_object('valid', v_valid,
    'code_id', case when v_valid then v_row.id else null end,
    'customer_id', p_customer);
end $$;

revoke execute on function public.verify_visit_code(uuid, text) from public, anon;
grant execute on function public.verify_visit_code(uuid, text) to authenticated;

-- =====================================================================
-- 7) [MINOR] Clean smart_code padding for > 99 streets per neighborhood/type
-- =====================================================================
create or replace function public.platform_renumber_streets(
  p_scope text default 'neighborhood',
  p_target_id uuid default null
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
declare
  v_updated int := 0;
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
  ranked as (
    select
      st.id,
      st.street_type,
      row_number() over (
        partition by st.neighborhood_id, st.street_type
        order by st.length_m desc, coalesce(st.name_ar,'~'), st.created_at, st.id
      ) as rn,
      count(*) over (partition by st.neighborhood_id, st.street_type) as total_cnt
    from public.streets st
    where st.company_id is null
      and st.deleted_at is null
      and st.neighborhood_id in (select id from target_nbs)
  )
  update public.streets st
     set smart_code = case r.street_type
           when 'main' then 'M-' || lpad(r.rn::text, greatest(2, length(r.total_cnt::text)), '0')
           when 'dirt' then 'D-' || lpad(r.rn::text, greatest(2, length(r.total_cnt::text)), '0')
           else 'S-' || lpad(r.rn::text, greatest(2, length(r.total_cnt::text)), '0')
         end,
         updated_at = now()
    from ranked r
   where st.id = r.id;

  get diagnostics v_updated = row_count;
  return jsonb_build_object('ok', true, 'updated', v_updated);
end $$;

commit;
