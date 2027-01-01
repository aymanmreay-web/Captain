-- Captain كابتن — 0017: دعم الأحياء المتفرعة (مثل حمص القديمة) واحتواء حدود الأحياء الفرعية داخل الحي الأساسي
begin;

-- 1) Flag for branching/parent neighborhoods (e.g. حمص القديمة)
alter table public.neighborhoods
  add column if not exists is_branching boolean not null default false;

-- Mark any neighborhood that already has children as branching
update public.neighborhoods p
   set is_branching = true
 where exists (
   select 1 from public.neighborhoods c
    where c.parent_neighborhood_id = p.id and c.deleted_at is null
 );

-- 2) Widen boundary_source check constraint so 'platform_admin' & 'manager_corrected' never fail
alter table public.neighborhoods drop constraint if exists neighborhoods_boundary_source_check;
alter table public.neighborhoods add constraint neighborhoods_boundary_source_check
  check (boundary_source is null or boundary_source in ('osm','manual','imported','platform_admin','manager_corrected'));

-- 3) Expose is_branching in neighborhoods_geo view
create or replace view public.neighborhoods_geo with (security_invoker=true) as
select
  n.id,
  n.company_id,
  n.section_id,
  n.parent_neighborhood_id,
  n.name_ar,
  n.center_lat,
  n.center_lng,
  case when n.boundary is null then null
       else ST_AsGeoJSON(n.boundary::geometry)::jsonb end as boundary_geojson,
  n.sort_order,
  n.boundary_source,
  n.is_active,
  n.is_branching
from public.neighborhoods n
where n.deleted_at is null;

-- 4) Toggle branching flag on any neighborhood
create or replace function public.platform_set_neighborhood_branching(
  p_neighborhood uuid,
  p_is_branching boolean
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
begin
  if auth.uid() is null or not private.is_platform_admin() then
    raise exception 'platform_admin_only' using errcode='42501';
  end if;
  update public.neighborhoods
     set is_branching = coalesce(p_is_branching, false),
         updated_at = now()
   where id = p_neighborhood and deleted_at is null;
  if not found then
    raise exception 'neighborhood_not_found' using errcode='22023';
  end if;
  return jsonb_build_object('ok', true, 'id', p_neighborhood, 'is_branching', coalesce(p_is_branching, false));
end $$;

-- 5) Create a neighborhood (top-level or sub-neighborhood inside a parent)
create or replace function public.platform_create_neighborhood(
  p_section_id uuid,
  p_name_ar text,
  p_center_lat numeric default 34.7324,
  p_center_lng numeric default 36.7137,
  p_parent_neighborhood_id uuid default null,
  p_is_branching boolean default false
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
declare
  v_id uuid;
  v_sec uuid := p_section_id;
begin
  if auth.uid() is null or not private.is_platform_admin() then
    raise exception 'platform_admin_only' using errcode='42501';
  end if;
  if coalesce(btrim(p_name_ar),'') = '' then
    raise exception 'name_required' using errcode='22023';
  end if;
  if p_parent_neighborhood_id is not null then
    select section_id into v_sec from public.neighborhoods
     where id = p_parent_neighborhood_id and deleted_at is null;
    if not found then
      raise exception 'parent_neighborhood_not_found' using errcode='22023';
    end if;
    update public.neighborhoods set is_branching = true, updated_at = now()
     where id = p_parent_neighborhood_id;
  end if;
  insert into public.neighborhoods
    (company_id, section_id, parent_neighborhood_id, name_ar, center_lat, center_lng, boundary_source, is_branching)
  values
    (null, v_sec, p_parent_neighborhood_id, btrim(p_name_ar), p_center_lat, p_center_lng, 'manual',
     case when p_parent_neighborhood_id is not null then false else coalesce(p_is_branching, false) end)
  returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id, 'name_ar', btrim(p_name_ar),
    'parent_neighborhood_id', p_parent_neighborhood_id);
end $$;

-- 6) Save boundary: enforce containment INSIDE parent neighborhood for sub-neighborhoods,
--    and clip overlaps ONLY against sibling neighborhoods at the same hierarchy level.
create or replace function public.platform_save_neighborhood_boundary(
  p_neighborhood uuid,
  p_geojson jsonb,
  p_clip_overlaps boolean default true
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private','extensions'
as $$
declare
  v_uid uuid := auth.uid();
  v_geom geometry;
  v_existing geometry;
  v_parent_geom geometry;
  v_parent_id uuid;
  v_name text;
begin
  if v_uid is null or not private.is_platform_admin() then
    raise exception 'platform_admin_only' using errcode='42501';
  end if;
  select name_ar, parent_neighborhood_id into v_name, v_parent_id
    from public.neighborhoods
   where id = p_neighborhood and deleted_at is null;
  if not found then
    raise exception 'neighborhood_not_found' using errcode='22023';
  end if;

  v_geom := ST_MakeValid(ST_SetSRID(ST_GeomFromGeoJSON(p_geojson::text), 4326));
  if v_geom is null or ST_GeometryType(v_geom) not in ('ST_Polygon','ST_MultiPolygon')
     or ST_NPoints(v_geom) < 4 then
    raise exception 'invalid_boundary' using errcode='22023';
  end if;

  -- HARD CONTAINMENT: sub-neighborhood MUST stay inside its parent neighborhood boundary
  if v_parent_id is not null then
    select boundary::geometry into v_parent_geom
      from public.neighborhoods
     where id = v_parent_id and deleted_at is null;
    if v_parent_geom is not null then
      v_geom := ST_MakeValid(ST_Intersection(v_geom, v_parent_geom));
      if ST_IsEmpty(v_geom) or ST_GeometryType(v_geom) not in ('ST_Polygon','ST_MultiPolygon') then
        raise exception 'sub_neighborhood_outside_parent' using errcode='22023';
      end if;
    end if;
  end if;

  -- Clip overlaps ONLY against siblings at the same level
  if coalesce(p_clip_overlaps, true) then
    select ST_Union(n.boundary::geometry) into v_existing
      from public.neighborhoods n
     where n.id <> p_neighborhood
       and n.deleted_at is null
       and n.company_id is null
       and n.boundary is not null
       and n.parent_neighborhood_id is not distinct from v_parent_id
       and ST_Intersects(n.boundary::geometry, v_geom);
    if v_existing is not null then
      v_geom := ST_MakeValid(ST_Difference(v_geom, v_existing));
    end if;
  end if;

  if ST_GeometryType(v_geom) = 'ST_Polygon' then
    v_geom := ST_Multi(v_geom);
  end if;

  if ST_IsEmpty(v_geom) or ST_GeometryType(v_geom) not in ('ST_Polygon','ST_MultiPolygon') then
    raise exception 'boundary_empty_after_clip' using errcode='22023';
  end if;

  update public.neighborhoods
     set boundary = v_geom::geography,
         boundary_source = 'platform_admin',
         center_lat = ST_Y(ST_Centroid(v_geom)),
         center_lng = ST_X(ST_Centroid(v_geom)),
         updated_at = now()
   where id = p_neighborhood;

  return jsonb_build_object(
    'ok', true,
    'neighborhood_id', p_neighborhood,
    'name_ar', v_name,
    'parent_neighborhood_id', v_parent_id,
    'points', ST_NPoints(v_geom),
    'boundary_source', 'platform_admin',
    'contained_in_parent', (v_parent_id is not null and v_parent_geom is not null),
    'clipped', coalesce(p_clip_overlaps, true)
  );
end $$;

revoke execute on function public.platform_set_neighborhood_branching(uuid,boolean) from public, anon;
grant execute on function public.platform_set_neighborhood_branching(uuid,boolean) to authenticated;

revoke execute on function public.platform_create_neighborhood(uuid,text,numeric,numeric,uuid,boolean) from public, anon;
grant execute on function public.platform_create_neighborhood(uuid,text,numeric,numeric,uuid,boolean) to authenticated;

revoke execute on function public.platform_save_neighborhood_boundary(uuid,jsonb,boolean) from public, anon;
grant execute on function public.platform_save_neighborhood_boundary(uuid,jsonb,boolean) to authenticated;

commit;
