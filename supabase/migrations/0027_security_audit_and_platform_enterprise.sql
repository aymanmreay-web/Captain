-- Captain كابتن — 0027: إصلاحات التدقيق الأمني الكاملة + ميزات لوحة الإدارة المتقدمة
-- Security Audit Fixes:
--   1. [CRITICAL] customer_visit_codes: SELECT-only RLS + SECURITY DEFINER mark_visit_code_delivered RPC
--   2. [MEDIUM]   item_price_history: SELECT-only for company users
--   3. [MEDIUM]   attachments: restrict UPDATE/DELETE to uploader or manager
--   4. [MEDIUM]   company_neighborhood_customizations: restrict WRITE to manager / plan.manage
--   5. [MEDIUM]   cash_handovers: enforce from_user_id = auth.uid() on INSERT
--   6. [MEDIUM]   item_costs: split read (items.view_cost) from write (items.manage / manager)
--   7. [MEDIUM]   request_account: require explicit p_company_id (no silent fallback to oldest company)
-- Enterprise Platform Admin Features:
--   8. sections.is_primary + sections_geo updated + platform_set_section_primary
--   9. platform_fit_section_to_neighborhoods (exact union of all mapped neighborhoods in section)
--  10. streets.street_type ('main','sub','dirt') + platform_import_streets_batch + delete/update
--  11. platform_list_company_users + platform_update_user_profile (full user control across companies)
begin;

-- =====================================================================
-- 1) [CRITICAL] customer_visit_codes — close direct PATCH bypass
-- =====================================================================
drop policy if exists customer_visit_codes_scope on public.customer_visit_codes;
create policy customer_visit_codes_read on public.customer_visit_codes
  for select to authenticated
  using (company_id = private.current_company_id()
         and (private.is_manager() or private.can_see_customer(customer_id)));

create or replace function public.mark_visit_code_delivered(p_code_id uuid)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
declare
  v_uid uuid := auth.uid();
  v_company uuid := private.current_company_id();
  v_row record;
begin
  if v_uid is null or v_company is null then
    raise exception 'not_authenticated' using errcode='42501';
  end if;
  select * into v_row from public.customer_visit_codes
   where id = p_code_id and company_id = v_company for update;
  if not found then
    raise exception 'visit_code_not_found' using errcode='22023';
  end if;
  if not (private.is_manager() or private.can_see_customer(v_row.customer_id)) then
    raise exception 'forbidden' using errcode='42501';
  end if;
  if v_row.status in ('generated','printed') then
    update public.customer_visit_codes
       set status = 'delivered',
           delivered_by = v_uid,
           delivered_at = now(),
           updated_at = now()
     where id = v_row.id;
    insert into public.visit_code_events
      (company_id, customer_id, visit_code_id, actor_id, event_type)
    values (v_company, v_row.customer_id, v_row.id, v_uid, 'delivered');
  end if;
  return jsonb_build_object('ok', true, 'id', v_row.id, 'status', 'delivered');
end $$;

revoke execute on function public.mark_visit_code_delivered(uuid) from public, anon;
grant execute on function public.mark_visit_code_delivered(uuid) to authenticated;

-- =====================================================================
-- 2) [MEDIUM] Tighten RLS on sensitive tables
-- =====================================================================
drop policy if exists item_price_history_scope on public.item_price_history;
create policy item_price_history_read on public.item_price_history
  for select to authenticated
  using (company_id = private.current_company_id());
create policy item_price_history_manager_write on public.item_price_history
  for insert to authenticated
  with check (company_id = private.current_company_id() and (private.is_manager() or private.has_permission('items.manage')));

drop policy if exists attachments_scope on public.attachments;
create policy attachments_read on public.attachments
  for select to authenticated
  using (company_id = private.current_company_id() or private.is_platform_admin());
create policy attachments_insert on public.attachments
  for insert to authenticated
  with check (company_id = private.current_company_id() and (uploaded_by = auth.uid() or uploaded_by is null));
create policy attachments_modify on public.attachments
  for update to authenticated
  using (company_id = private.current_company_id() and (private.is_manager() or uploaded_by = auth.uid()))
  with check (company_id = private.current_company_id() and (private.is_manager() or uploaded_by = auth.uid()));
create policy attachments_delete on public.attachments
  for delete to authenticated
  using (company_id = private.current_company_id() and (private.is_manager() or uploaded_by = auth.uid()));

drop policy if exists company_neighborhood_customizations_scope on public.company_neighborhood_customizations;
create policy company_nb_custom_read on public.company_neighborhood_customizations
  for select to authenticated
  using (company_id = private.current_company_id());
create policy company_nb_custom_write on public.company_neighborhood_customizations
  for all to authenticated
  using (company_id = private.current_company_id() and (private.is_manager() or private.has_permission('plan.manage')))
  with check (company_id = private.current_company_id() and (private.is_manager() or private.has_permission('plan.manage')));

drop policy if exists cash_handovers_scope on public.cash_handovers;
create policy cash_handovers_read on public.cash_handovers
  for select to authenticated
  using (company_id = private.current_company_id()
         and (private.is_manager() or from_user_id = auth.uid() or to_user_id = auth.uid()
              or from_user_id in (select private.supervisor_team_ids())));
create policy cash_handovers_insert on public.cash_handovers
  for insert to authenticated
  with check (company_id = private.current_company_id()
              and (private.is_manager() or from_user_id = auth.uid()));
create policy cash_handovers_update on public.cash_handovers
  for update to authenticated
  using (company_id = private.current_company_id()
         and (private.is_manager() or from_user_id = auth.uid() or to_user_id = auth.uid()))
  with check (company_id = private.current_company_id()
              and (private.is_manager() or from_user_id = auth.uid() or to_user_id = auth.uid()));

-- Split item_costs READ (items.view_cost or manager) from WRITE (items.manage or manager)
drop policy if exists item_costs_cost_permission on public.item_costs;
create policy item_costs_read on public.item_costs
  for select to authenticated
  using (company_id = private.current_company_id() and (private.is_manager() or private.has_permission('items.view_cost')));
create policy item_costs_write on public.item_costs
  for insert to authenticated
  with check (company_id = private.current_company_id() and (private.is_manager() or private.has_permission('items.manage')));
create policy item_costs_update on public.item_costs
  for update to authenticated
  using (company_id = private.current_company_id() and (private.is_manager() or private.has_permission('items.manage')))
  with check (company_id = private.current_company_id() and (private.is_manager() or private.has_permission('items.manage')));
create policy item_costs_delete on public.item_costs
  for delete to authenticated
  using (company_id = private.current_company_id() and (private.is_manager() or private.has_permission('items.manage')));

-- [MEDIUM] request_account: require explicit p_company_id (no silent leak to oldest company)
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
  if coalesce(p_requested_role,'representative') not in ('general_manager','supervisor','representative') then
    raise exception 'invalid_role' using errcode='22023';
  end if;
  if v_company is null then
    raise exception 'company_required' using errcode='22023';
  end if;
  if not exists (select 1 from public.companies where id=v_company and status='active') then
    raise exception 'company_not_found' using errcode='22023';
  end if;

  select * into v_req from public.account_requests where user_id=v_uid and status='pending';
  if found then
    update public.account_requests
       set company_id=v_company, full_name=btrim(p_full_name), phone=p_phone,
           email=coalesce(nullif(btrim(p_email),''), (select email from auth.users where id=v_uid)),
           requested_role=coalesce(p_requested_role,'representative'),
           updated_at=now()
     where id=v_req.id returning * into v_req;
  else
    insert into public.account_requests (user_id, company_id, full_name, phone, email, requested_role)
    values (v_uid, v_company, btrim(p_full_name), p_phone,
            coalesce(nullif(btrim(p_email),''), (select email from auth.users where id=v_uid)),
            coalesce(p_requested_role,'representative'))
    returning * into v_req;
  end if;
  return jsonb_build_object('id', v_req.id, 'company_id', v_req.company_id,
    'full_name', v_req.full_name, 'phone', v_req.phone, 'email', v_req.email,
    'requested_role', v_req.requested_role, 'status', v_req.status, 'created_at', v_req.created_at);
end $$;

-- =====================================================================
-- 3) Sections: is_primary + exact auto-fit from neighborhoods
-- =====================================================================
alter table public.sections
  add column if not exists is_primary boolean not null default false;

create or replace view public.sections_geo with (security_invoker=true) as
select
  s.id,
  s.company_id,
  s.city_id,
  s.name_ar,
  s.sort_order,
  s.boundary_source,
  s.center_lat,
  s.center_lng,
  case when s.boundary is null then null
       else ST_AsGeoJSON(s.boundary::geometry)::jsonb end as boundary_geojson,
  s.is_primary
from public.sections s;

grant select on public.sections_geo to authenticated;

create or replace function public.platform_set_section_primary(
  p_section uuid,
  p_is_primary boolean
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
declare v_city uuid;
begin
  if auth.uid() is null or not private.is_platform_admin() then
    raise exception 'platform_admin_only' using errcode='42501';
  end if;
  select city_id into v_city from public.sections where id = p_section;
  if not found then
    raise exception 'section_not_found' using errcode='22023';
  end if;
  if coalesce(p_is_primary, false) then
    update public.sections set is_primary = false, updated_at = now()
     where city_id = v_city and company_id is null;
  end if;
  update public.sections set is_primary = coalesce(p_is_primary, false), updated_at = now()
   where id = p_section;
  return jsonb_build_object('ok', true, 'section_id', p_section, 'is_primary', coalesce(p_is_primary, false));
end $$;

-- Clip section boundary against primary section when saving a non-primary section
create or replace function public.platform_save_section_boundary(
  p_section uuid,
  p_geojson jsonb
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private','extensions'
as $$
declare
  v_geom geometry;
  v_primary geometry;
  v_sec record;
begin
  if auth.uid() is null or not private.is_platform_admin() then
    raise exception 'platform_admin_only' using errcode='42501';
  end if;
  select * into v_sec from public.sections where id = p_section;
  if not found then
    raise exception 'section_not_found' using errcode='22023';
  end if;

  v_geom := ST_MakeValid(ST_SetSRID(ST_GeomFromGeoJSON(p_geojson::text), 4326));
  if v_geom is null or ST_GeometryType(v_geom) not in ('ST_Polygon','ST_MultiPolygon')
     or ST_NPoints(v_geom) < 4 then
    raise exception 'invalid_boundary' using errcode='22023';
  end if;

  if not coalesce(v_sec.is_primary, false) then
    select ST_Union(boundary::geometry) into v_primary
      from public.sections
     where city_id = v_sec.city_id
       and id <> p_section
       and company_id is null
       and is_primary = true
       and boundary is not null;
    if v_primary is not null and ST_Intersects(v_geom, v_primary) then
      v_geom := ST_CollectionExtract(ST_MakeValid(ST_Difference(v_geom, v_primary)), 3);
    end if;
  end if;

  if v_geom is null or ST_IsEmpty(v_geom) then
    raise exception 'boundary_empty_after_clip' using errcode='22023';
  end if;
  if ST_GeometryType(v_geom) = 'ST_Polygon' then
    v_geom := ST_Multi(v_geom);
  end if;

  update public.sections
     set boundary = v_geom::geography,
         boundary_source = 'platform_admin',
         center_lat = ST_Y(ST_Centroid(v_geom)),
         center_lng = ST_X(ST_Centroid(v_geom)),
         updated_at = now()
   where id = p_section;

  return jsonb_build_object('ok', true, 'section_id', p_section, 'name_ar', v_sec.name_ar, 'points', ST_NPoints(v_geom));
end $$;

-- Exact section outer boundary calculated from ST_Union of all its mapped top-level neighborhoods
create or replace function public.platform_fit_section_to_neighborhoods(p_section uuid)
returns jsonb
language plpgsql security definer
set search_path to 'public','private','extensions'
as $$
declare
  v_total int;
  v_mapped int;
  v_union geometry;
  v_primary geometry;
  v_sec record;
begin
  if auth.uid() is null or not private.is_platform_admin() then
    raise exception 'platform_admin_only' using errcode='42501';
  end if;
  select * into v_sec from public.sections where id = p_section;
  if not found then
    raise exception 'section_not_found' using errcode='22023';
  end if;

  select count(*), count(boundary) into v_total, v_mapped
    from public.neighborhoods
   where section_id = p_section
     and company_id is null
     and parent_neighborhood_id is null
     and deleted_at is null;

  if v_total = 0 or v_mapped < v_total then
    raise exception 'not_all_neighborhoods_mapped' using errcode='22023',
      detail = format('mapped=%s total=%s', v_mapped, v_total);
  end if;

  select ST_CollectionExtract(ST_MakeValid(ST_UnaryUnion(ST_Collect(boundary::geometry))), 3)
    into v_union
    from public.neighborhoods
   where section_id = p_section
     and company_id is null
     and parent_neighborhood_id is null
     and deleted_at is null
     and boundary is not null;

  if not coalesce(v_sec.is_primary, false) then
    select ST_Union(boundary::geometry) into v_primary
      from public.sections
     where city_id = v_sec.city_id and id <> p_section and company_id is null
       and is_primary = true and boundary is not null;
    if v_primary is not null and ST_Intersects(v_union, v_primary) then
      v_union := ST_CollectionExtract(ST_MakeValid(ST_Difference(v_union, v_primary)), 3);
    end if;
  end if;

  if v_union is null or ST_IsEmpty(v_union) then
    raise exception 'union_failed' using errcode='22023';
  end if;
  if ST_GeometryType(v_union) = 'ST_Polygon' then v_union := ST_Multi(v_union); end if;

  update public.sections
     set boundary = v_union::geography,
         boundary_source = 'fitted_from_neighborhoods',
         center_lat = ST_Y(ST_Centroid(v_union)),
         center_lng = ST_X(ST_Centroid(v_union)),
         updated_at = now()
   where id = p_section;

  return jsonb_build_object('ok', true, 'section_id', p_section, 'points', ST_NPoints(v_union), 'mapped', v_mapped);
end $$;

-- =====================================================================
-- 4) Streets classification ('main','sub','dirt') + Smart Import RPC
-- =====================================================================
alter table public.streets
  add column if not exists street_type text not null default 'sub'
    check (street_type in ('main','sub','dirt'));

create or replace view public.streets_geo with (security_invoker=true) as
select
  s.id,
  s.company_id,
  s.neighborhood_id,
  s.name_ar,
  s.osm_id,
  s.length_m,
  case when s.geometry is null then null
       else ST_AsGeoJSON(s.geometry::geometry)::jsonb end as geometry_geojson,
  s.is_active,
  s.street_type
from public.streets s
where s.deleted_at is null;

grant select on public.streets_geo to authenticated;

create or replace function public.platform_import_streets_batch(
  p_neighborhood uuid,
  p_streets jsonb
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private','extensions'
as $$
declare
  st jsonb;
  v_geom geometry;
  v_len numeric;
  v_osm bigint;
  v_type text;
  v_inserted int := 0;
begin
  if auth.uid() is null or not private.is_platform_admin() then
    raise exception 'platform_admin_only' using errcode='42501';
  end if;
  if p_streets is null or jsonb_typeof(p_streets) <> 'array' then
    raise exception 'streets_array_required' using errcode='22023';
  end if;

  for st in select value from jsonb_array_elements(p_streets) loop
    v_osm := nullif(st->>'osm_id','')::bigint;
    if v_osm is not null and exists (
      select 1 from public.streets where neighborhood_id = p_neighborhood and osm_id = v_osm and deleted_at is null
    ) then
      continue;
    end if;
    v_geom := ST_SetSRID(ST_GeomFromGeoJSON((st->'geojson')::text), 4326);
    if v_geom is null or ST_GeometryType(v_geom) <> 'ST_LineString' then continue; end if;
    v_len := greatest(round(ST_Length(v_geom::geography)::numeric, 2), 1);
    v_type := case when st->>'street_type' in ('main','sub','dirt') then st->>'street_type' else 'sub' end;
    insert into public.streets (company_id, neighborhood_id, name_ar, street_type, geometry, osm_id, length_m)
    values (null, p_neighborhood, nullif(btrim(coalesce(st->>'name_ar','')),''), v_type, v_geom::geography, v_osm, v_len);
    v_inserted := v_inserted + 1;
  end loop;

  return jsonb_build_object('ok', true, 'inserted', v_inserted);
end $$;

create or replace function public.platform_update_street(
  p_street uuid,
  p_name_ar text,
  p_street_type text
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
begin
  if auth.uid() is null or not private.is_platform_admin() then
    raise exception 'platform_admin_only' using errcode='42501';
  end if;
  update public.streets
     set name_ar = nullif(btrim(coalesce(p_name_ar,'')),''),
         street_type = case when p_street_type in ('main','sub','dirt') then p_street_type else street_type end,
         updated_at = now()
   where id = p_street and deleted_at is null;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.platform_delete_street(p_street uuid)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
begin
  if auth.uid() is null or not private.is_platform_admin() then
    raise exception 'platform_admin_only' using errcode='42501';
  end if;
  update public.streets set deleted_at = now(), is_active = false, updated_at = now()
   where id = p_street;
  return jsonb_build_object('ok', true);
end $$;

-- =====================================================================
-- 5) Platform Admin: Full Control of ALL Companies' Users (profiles)
-- =====================================================================
create or replace function public.platform_list_company_users(p_company uuid default null)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
begin
  if auth.uid() is null or not private.is_platform_admin() then
    raise exception 'platform_admin_only' using errcode='42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', p.id,
      'company_id', p.company_id,
      'company_name', c.name,
      'full_name', p.full_name,
      'phone', p.phone,
      'email', p.email,
      'role_code', r.code,
      'role_name_ar', r.name_ar,
      'section_id', p.section_id,
      'is_active', p.is_active,
      'last_login_at', p.last_login_at,
      'created_at', p.created_at
    ) order by c.name, p.full_name)
    from public.profiles p
    join public.companies c on c.id = p.company_id
    join public.roles r on r.id = p.role_id
    where p.deleted_at is null
      and (p_company is null or p.company_id = p_company)
  ), '[]'::jsonb);
end $$;

create or replace function public.platform_update_user_profile(
  p_user_id uuid,
  p_is_active boolean default null,
  p_role_code text default null,
  p_section_id uuid default null
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
declare v_role_id uuid;
begin
  if auth.uid() is null or not private.is_platform_admin() then
    raise exception 'platform_admin_only' using errcode='42501';
  end if;
  if p_role_code is not null then
    select id into v_role_id from public.roles where code = p_role_code and is_active;
    if v_role_id is null then raise exception 'invalid_role' using errcode='22023'; end if;
  end if;
  update public.profiles
     set is_active = coalesce(p_is_active, is_active),
         role_id = coalesce(v_role_id, role_id),
         section_id = coalesce(p_section_id, section_id),
         updated_at = now()
   where id = p_user_id and deleted_at is null;
  if not found then raise exception 'user_not_found' using errcode='22023'; end if;
  return jsonb_build_object('ok', true, 'id', p_user_id);
end $$;

-- Grants
revoke execute on function public.platform_set_section_primary(uuid,boolean) from public, anon;
grant execute on function public.platform_set_section_primary(uuid,boolean) to authenticated;

revoke execute on function public.platform_save_section_boundary(uuid,jsonb) from public, anon;
grant execute on function public.platform_save_section_boundary(uuid,jsonb) to authenticated;

revoke execute on function public.platform_fit_section_to_neighborhoods(uuid) from public, anon;
grant execute on function public.platform_fit_section_to_neighborhoods(uuid) to authenticated;

revoke execute on function public.platform_import_streets_batch(uuid,jsonb) from public, anon;
grant execute on function public.platform_import_streets_batch(uuid,jsonb) to authenticated;

revoke execute on function public.platform_update_street(uuid,text,text) from public, anon;
grant execute on function public.platform_update_street(uuid,text,text) to authenticated;

revoke execute on function public.platform_delete_street(uuid) from public, anon;
grant execute on function public.platform_delete_street(uuid) to authenticated;

revoke execute on function public.platform_list_company_users(uuid) from public, anon;
grant execute on function public.platform_list_company_users(uuid) to authenticated;

revoke execute on function public.platform_update_user_profile(uuid,boolean,text,uuid) from public, anon;
grant execute on function public.platform_update_user_profile(uuid,boolean,text,uuid) to authenticated;

commit;
