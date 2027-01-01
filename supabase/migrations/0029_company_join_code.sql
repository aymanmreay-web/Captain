-- Captain كابتن — 0029: كود الانضمام الفريد لكل شركة (join_code) لضبط تسجيل الموظفين
-- يضمن عدم اختلاط الشركات أبداً: كل موظف جديد يجب أن يدخل كود شركته (سواء بالبريد أو بـ Google)،
-- ويصل طلبه مباشرةً إلى مدير شركته (general_manager) ليوافق عليه.
begin;

-- 1) Add unique join_code to companies
alter table public.companies
  add column if not exists join_code text;

create unique index if not exists uq_companies_join_code
  on public.companies (upper(join_code))
  where join_code is not null;

-- Helper to generate a clean human-friendly 6-char code (e.g. CAP-4K9M)
create or replace function private.gen_company_join_code()
returns text
language plpgsql
set search_path to 'public','private','extensions'
as $$
declare
  v_alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_code text;
  b bytea;
  i int;
begin
  loop
    v_code := '';
    b := extensions.gen_random_bytes(6);
    for i in 0..5 loop
      v_code := v_code || substr(v_alphabet, (get_byte(b, i) % length(v_alphabet)) + 1, 1);
    end loop;
    v_code := substr(v_code, 1, 3) || '-' || substr(v_code, 4, 3);
    exit when not exists (select 1 from public.companies where upper(join_code) = v_code);
  end loop;
  return v_code;
end $$;

-- Backfill any existing companies without a join_code
do $$
declare r record;
begin
  for r in select id from public.companies where join_code is null loop
    update public.companies set join_code = private.gen_company_join_code() where id = r.id;
  end loop;
end $$;

-- 2) Expose join_code in my_context_json() for general_manager / platform admin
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
        'timezone', v_company.timezone,
        'join_code', case when v_profile.role_code = 'general_manager' or private.is_platform_admin()
                          then v_company.join_code else null end),
      'role', jsonb_build_object('code', v_profile.role_code,
                                 'name_ar', v_profile.role_name_ar));
  end if;

  select * into v_req from public.account_requests
   where user_id = v_uid order by created_at desc limit 1;
  return jsonb_build_object(
    'has_profile', false,
    'status', coalesce(v_req.status, 'none'),
    'is_platform_admin', private.is_platform_admin(),
    'needs_company_registration', false,
    'profile', null, 'company', null, 'role', null,
    'account_request', case when v_req.id is null then null else
      jsonb_build_object('id', v_req.id, 'company_id', v_req.company_id,
        'full_name', v_req.full_name, 'phone', v_req.phone,
        'email', v_req.email, 'requested_role', v_req.requested_role,
        'status', v_req.status, 'created_at', v_req.created_at,
        'reviewed_at', v_req.reviewed_at) end);
end $$;

-- 3) Ensure newly registered companies always get a join_code
create or replace function private.trg_company_default_join_code()
returns trigger
language plpgsql
set search_path to 'public','private','extensions'
as $$
begin
  if new.join_code is null or btrim(new.join_code) = '' then
    new.join_code := private.gen_company_join_code();
  else
    new.join_code := upper(btrim(new.join_code));
  end if;
  return new;
end $$;

drop trigger if exists trg_companies_join_code on public.companies;
create trigger trg_companies_join_code
  before insert on public.companies
  for each row execute function private.trg_company_default_join_code();

-- 4) Manager (or platform admin) can customize their company's join_code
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
  if length(v_code) < 4 or length(v_code) > 20 then
    raise exception 'invalid_join_code_length' using errcode='22023';
  end if;
  if exists (select 1 from public.companies where upper(join_code) = v_code and id <> v_cid) then
    raise exception 'join_code_already_used' using errcode='23505';
  end if;
  update public.companies set join_code = v_code, updated_at = now() where id = v_cid;
  return jsonb_build_object('ok', true, 'company_id', v_cid, 'join_code', v_code);
end $$;

-- 5) Safe company lookup by join_code (never exposes other companies)
create or replace function public.lookup_company_by_code(p_code text)
returns jsonb
language plpgsql stable security definer
set search_path to 'public','private'
as $$
declare
  v_norm text := upper(regexp_replace(coalesce(p_code,''), '\s+', '', 'g'));
  v_co record;
begin
  if v_norm = '' then
    return jsonb_build_object('found', false);
  end if;
  select id, name, status into v_co
    from public.companies
   where upper(join_code) = v_norm
   limit 1;
  if not found or v_co.status <> 'active' then
    return jsonb_build_object('found', false);
  end if;
  return jsonb_build_object('found', true, 'id', v_co.id, 'name', v_co.name);
end $$;

-- 6) Employee requests to join a specific company using its join_code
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
  if exists (select 1 from public.profiles where id = v_uid and deleted_at is null) then
    raise exception 'already_active' using errcode='22023';
  end if;
  if v_norm = '' then
    raise exception 'join_code_required' using errcode='22023';
  end if;
  select id, name, status into v_co from public.companies where upper(join_code) = v_norm limit 1;
  if not found or v_co.status <> 'active' then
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

revoke execute on function public.set_company_join_code(text,uuid) from public, anon;
grant execute on function public.set_company_join_code(text,uuid) to authenticated;

revoke execute on function public.lookup_company_by_code(text) from public;
grant execute on function public.lookup_company_by_code(text) to anon, authenticated;

revoke execute on function public.request_account_by_code(text,text,text,text,text) from public, anon;
grant execute on function public.request_account_by_code(text,text,text,text,text) to authenticated;

commit;
