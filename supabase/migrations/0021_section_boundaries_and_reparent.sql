-- Captain كابتن — 0021: حدود عامة للأقسام (Sections) + نقل حي ليصبح فرعياً داخل حي متفرع
-- يحقق التسلسل الهندسي العام لأي مدينة:
--   المدينة ← القسم (بحدود خارجية عامة) ← الحي الأساسي (مقصوص داخل القسم) ← الحي الفرعي (مقصوص داخل الحي الأساسي)
begin;

-- 1) Add boundary columns to public.sections
alter table public.sections
  add column if not exists boundary geography(MultiPolygon,4326),
  add column if not exists boundary_source text,
  add column if not exists center_lat numeric(10,7),
  add column if not exists center_lng numeric(10,7);

-- 2) View exposing section boundary GeoJSON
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
       else ST_AsGeoJSON(s.boundary::geometry)::jsonb end as boundary_geojson
from public.sections s;

grant select on public.sections_geo to authenticated;

-- 3) Save outer boundary for any section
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
  v_name text;
begin
  if auth.uid() is null or not private.is_platform_admin() then
    raise exception 'platform_admin_only' using errcode='42501';
  end if;
  select name_ar into v_name from public.sections where id = p_section;
  if not found then
    raise exception 'section_not_found' using errcode='22023';
  end if;

  v_geom := ST_MakeValid(ST_SetSRID(ST_GeomFromGeoJSON(p_geojson::text), 4326));
  if v_geom is null or ST_GeometryType(v_geom) not in ('ST_Polygon','ST_MultiPolygon')
     or ST_NPoints(v_geom) < 4 then
    raise exception 'invalid_boundary' using errcode='22023';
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

  return jsonb_build_object(
    'ok', true,
    'section_id', p_section,
    'name_ar', v_name,
    'points', ST_NPoints(v_geom)
  );
end $$;

-- 4) Move any neighborhood into a branching parent (or back to top-level if p_parent_neighborhood_id is NULL)
create or replace function public.platform_move_neighborhood_parent(
  p_neighborhood uuid,
  p_parent_neighborhood_id uuid default null
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private','extensions'
as $$
declare
  v_sec uuid;
  v_parent_sec uuid;
  v_parent_geom geometry;
  v_geom geometry;
begin
  if auth.uid() is null or not private.is_platform_admin() then
    raise exception 'platform_admin_only' using errcode='42501';
  end if;
  if p_parent_neighborhood_id = p_neighborhood then
    raise exception 'cannot_parent_self' using errcode='22023';
  end if;

  select section_id, boundary::geometry into v_sec, v_geom
    from public.neighborhoods
   where id = p_neighborhood and deleted_at is null;
  if not found then
    raise exception 'neighborhood_not_found' using errcode='22023';
  end if;

  if p_parent_neighborhood_id is not null then
    select section_id, boundary::geometry into v_parent_sec, v_parent_geom
      from public.neighborhoods
     where id = p_parent_neighborhood_id and deleted_at is null;
    if not found then
      raise exception 'parent_neighborhood_not_found' using errcode='22023';
    end if;
    -- Ensure parent is marked branching
    update public.neighborhoods set is_branching = true, updated_at = now()
     where id = p_parent_neighborhood_id;
    -- Prevent making a branching parent with children into a grandchild (keep clean 2-level hierarchy)
    if exists (select 1 from public.neighborhoods where parent_neighborhood_id = p_neighborhood and deleted_at is null) then
      raise exception 'neighborhood_has_children' using errcode='22023';
    end if;
    -- If both have boundaries, clip the moved neighborhood inside its new parent
    if v_geom is not null and v_parent_geom is not null then
      v_geom := ST_MakeValid(ST_Intersection(v_geom, v_parent_geom));
      if ST_IsEmpty(v_geom) or ST_GeometryType(v_geom) not in ('ST_Polygon','ST_MultiPolygon') then
        v_geom := null; -- Clear boundary so user draws it cleanly inside parent
      elsif ST_GeometryType(v_geom) = 'ST_Polygon' then
        v_geom := ST_Multi(v_geom);
      end if;
    end if;
    update public.neighborhoods
       set parent_neighborhood_id = p_parent_neighborhood_id,
           section_id = v_parent_sec,
           is_branching = false,
           boundary = case when v_geom is not null then v_geom::geography else null end,
           updated_at = now()
     where id = p_neighborhood;
  else
    update public.neighborhoods
       set parent_neighborhood_id = null,
           updated_at = now()
     where id = p_neighborhood;
  end if;

  return jsonb_build_object(
    'ok', true,
    'neighborhood_id', p_neighborhood,
    'parent_neighborhood_id', p_parent_neighborhood_id
  );
end $$;

-- 5) Upgrade platform_save_neighborhood_boundary:
--    - Top-level neighborhood is clipped inside its SECTION boundary (if defined).
--    - Sub-neighborhood is clipped inside its PARENT neighborhood boundary (if defined).
--    - Sibling overlaps are clipped with ST_Difference.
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
  v_section_geom geometry;
  v_parent_id uuid;
  v_section_id uuid;
  v_name text;
begin
  if v_uid is null or not private.is_platform_admin() then
    raise exception 'platform_admin_only' using errcode='42501';
  end if;
  select name_ar, parent_neighborhood_id, section_id
    into v_name, v_parent_id, v_section_id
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

  if v_parent_id is not null then
    -- Clip strictly inside parent neighborhood
    select boundary::geometry into v_parent_geom
      from public.neighborhoods
     where id = v_parent_id and deleted_at is null;
    if v_parent_geom is not null then
      v_geom := ST_MakeValid(ST_Intersection(v_geom, v_parent_geom));
      if ST_IsEmpty(v_geom) or ST_GeometryType(v_geom) not in ('ST_Polygon','ST_MultiPolygon') then
        raise exception 'sub_neighborhood_outside_parent' using errcode='22023';
      end if;
    end if;
  else
    -- Clip strictly inside section boundary (if section has one drawn)
    select boundary::geometry into v_section_geom
      from public.sections
     where id = v_section_id;
    if v_section_geom is not null then
      v_geom := ST_MakeValid(ST_Intersection(v_geom, v_section_geom));
      if ST_IsEmpty(v_geom) or ST_GeometryType(v_geom) not in ('ST_Polygon','ST_MultiPolygon') then
        raise exception 'neighborhood_outside_section' using errcode='22023';
      end if;
    end if;
  end if;

  -- Clip overlaps ONLY against siblings at the same level in the same section
  if coalesce(p_clip_overlaps, true) then
    select ST_Union(n.boundary::geometry) into v_existing
      from public.neighborhoods n
     where n.id <> p_neighborhood
       and n.deleted_at is null
       and n.company_id is null
       and n.section_id = v_section_id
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
    'section_id', v_section_id,
    'points', ST_NPoints(v_geom),
    'clipped_to_section', (v_parent_id is null and v_section_geom is not null),
    'clipped_to_parent', (v_parent_id is not null and v_parent_geom is not null),
    'clipped_overlaps', coalesce(p_clip_overlaps, true)
  );
end $$;

revoke execute on function public.platform_save_section_boundary(uuid,jsonb) from public, anon;
grant execute on function public.platform_save_section_boundary(uuid,jsonb) to authenticated;

revoke execute on function public.platform_move_neighborhood_parent(uuid,uuid) from public, anon;
grant execute on function public.platform_move_neighborhood_parent(uuid,uuid) to authenticated;

revoke execute on function public.platform_save_neighborhood_boundary(uuid,jsonb,boolean) from public, anon;
grant execute on function public.platform_save_neighborhood_boundary(uuid,jsonb,boolean) to authenticated;

commit;
