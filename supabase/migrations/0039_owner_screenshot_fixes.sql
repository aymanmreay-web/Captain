-- إصلاحات لقطات المالك 2027-01-01: جوال إلزامي صحيح، موافقة بلا انهيار،
-- صفة مسؤول محل لا تكون فارغة، ومدينة شركة ررعد حمص كما في عنوانها.
-- لا مساس بحدود أي حي.

create or replace function private.normalize_sy_phone(p_phone text)
returns text language sql immutable set search_path to 'public','private' as $$
  select case
    when d like '00963%' then '0'||substr(d,6)
    when d like '963%' and length(d)=12 then '0'||substr(d,4)
    else d end
  from (select regexp_replace(coalesce(p_phone,''),'[^0-9]','','g') as d) x
$$;

-- طلب الانضمام: جوال صحيح إلزامي، يخزن مطبعًا
create or replace function public.request_account_by_code(
  p_join_code text, p_full_name text, p_phone text,
  p_email text default null, p_requested_role text default 'representative')
returns jsonb language plpgsql security definer set search_path to 'public','private' as $$
declare
  v_uid uuid := auth.uid();
  v_norm text := upper(regexp_replace(coalesce(p_join_code,''),'\s+','','g'));
  v_phone text := private.normalize_sy_phone(p_phone);
  v_co record; v_req record; v_email text;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode='42501'; end if;
  perform private.check_join_code_rate_limit('request');
  if exists (select 1 from public.profiles where id=v_uid and deleted_at is null) then
    raise exception 'already_active' using errcode='22023'; end if;
  if length(v_norm) < 6 then raise exception 'join_code_required' using errcode='22023'; end if;
  if v_phone !~ '^09[0-9]{8}$' then raise exception 'invalid_phone' using errcode='22023'; end if;
  select id,name,status,join_code_enabled,join_code_expires_at into v_co
    from public.companies where upper(join_code)=v_norm limit 1;
  if not found or v_co.status<>'active' or not coalesce(v_co.join_code_enabled,true)
     or (v_co.join_code_expires_at is not null and v_co.join_code_expires_at<now()) then
    raise exception 'invalid_company_code' using errcode='22023'; end if;
  if coalesce(btrim(p_full_name),'')='' then raise exception 'full_name_required' using errcode='22023'; end if;
  if coalesce(p_requested_role,'representative') not in ('supervisor','representative') then
    p_requested_role:='representative'; end if;
  select coalesce(nullif(btrim(p_email),''),email) into v_email from auth.users where id=v_uid;
  select * into v_req from public.account_requests where user_id=v_uid and status='pending';
  if found then
    update public.account_requests set company_id=v_co.id, full_name=btrim(p_full_name),
      phone=v_phone, email=v_email, requested_role=p_requested_role, updated_at=now()
     where id=v_req.id returning * into v_req;
  else
    insert into public.account_requests(user_id,company_id,full_name,phone,email,requested_role)
    values (v_uid,v_co.id,btrim(p_full_name),v_phone,v_email,p_requested_role)
    returning * into v_req;
  end if;
  return jsonb_build_object('ok',true,'id',v_req.id,'company_id',v_co.id,
    'company_name',v_co.name,'status','pending');
end $$;

-- الموافقة: المدير يكمل الجوال الناقص من بطاقة الطلب، ولا انهيار null
drop function if exists public.approve_account_request(uuid, text, uuid);
create or replace function public.approve_account_request(
  p_request uuid, p_role_code text, p_section_id uuid default null, p_phone text default null)
returns jsonb language plpgsql security definer set search_path to 'public','private' as $$
declare
  v_uid uuid := auth.uid(); v_company uuid; v_req record; v_role uuid;
  v_phone text;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode='42501'; end if;
  if private.current_role_code() is distinct from 'general_manager' then
    raise exception 'manager_only' using errcode='42501'; end if;
  v_company := private.current_company_id();
  select * into v_req from public.account_requests
   where id=p_request and company_id=v_company for update;
  if not found then raise exception 'request_not_found' using errcode='22023'; end if;
  if v_req.status<>'pending' then raise exception 'request_not_pending' using errcode='22023'; end if;
  v_phone := private.normalize_sy_phone(coalesce(nullif(btrim(coalesce(p_phone,'')),''), v_req.phone));
  if v_phone !~ '^09[0-9]{8}$' then raise exception 'phone_required' using errcode='22023'; end if;
  select id into v_role from public.roles
   where code=coalesce(p_role_code,v_req.requested_role) and is_active;
  if v_role is null then raise exception 'invalid_role' using errcode='22023'; end if;
  if p_section_id is not null and not exists (
       select 1 from public.sections where id=p_section_id
        and (company_id is null or company_id=v_company)) then
    raise exception 'invalid_section' using errcode='22023'; end if;
  if exists (select 1 from public.profiles where id=v_req.user_id) then
    raise exception 'profile_already_exists' using errcode='22023'; end if;
  if exists (select 1 from public.profiles
              where company_id=v_company and phone=v_phone and deleted_at is null) then
    raise exception 'phone_already_used_in_company' using errcode='22023'; end if;
  insert into public.profiles(id,company_id,role_id,full_name,phone,email,section_id,created_by)
  values (v_req.user_id,v_company,v_role,v_req.full_name,v_phone,v_req.email,p_section_id,v_uid);
  update public.account_requests
     set status='approved', phone=v_phone, reviewed_by=v_uid, reviewed_at=now(), updated_at=now()
   where id=v_req.id;
  return jsonb_build_object('id',v_req.id,'status','approved','user_id',v_req.user_id,
    'company_id',v_company,'role_code',coalesce(p_role_code,v_req.requested_role),
    'section_id',p_section_id);
end $$;
revoke execute on function public.approve_account_request(uuid,text,uuid,text) from public, anon;
grant execute on function public.approve_account_request(uuid,text,uuid,text) to authenticated;

-- صفة مسؤول المحل: لا null أبدًا، الافتراضي مالك المحل
create or replace function private.fill_customer_contact_role()
returns trigger language plpgsql security definer set search_path to 'public','private' as $$
begin
  if new.contact_role_id is null then
    select id into new.contact_role_id from public.contact_roles
     where name_ar='مالك المحل' order by sort_order limit 1;
  end if;
  return new;
end $$;
drop trigger if exists trg_fill_customer_contact_role on public.customer_contacts;
create trigger trg_fill_customer_contact_role
  before insert or update of contact_role_id on public.customer_contacts
  for each row execute function private.fill_customer_contact_role();

-- شركة عنوانها حمص المشرفة ومدينتها دمشق خطأ إعداد: حمص رئيسية وأولى
update public.company_settings s
   set default_city_name='حمص',
       operating_cities='["حمص","دمشق"]'::jsonb
  from public.companies c
 where s.company_id=c.id and c.name='شركة ررعد' and c.address like '%حمص%';
