-- Captain كابتن — 0028: ترقيم ذكي للشوارع + حذف جماعي (حي/قسم/مدينة) + إزالة التكرارات + جلب مصنّف
-- يحافظ على توافق streets_geo بإضافة smart_code في نهاية الأعمدة فقط.
begin;

-- 1) Smart code column on public.streets (e.g. M-01, S-01, D-01 per neighborhood)
alter table public.streets
  add column if not exists smart_code text;

-- 2) Recreate streets_geo appending smart_code at the END (PostgreSQL rule)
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
  s.street_type,
  s.smart_code
from public.streets s
where s.deleted_at is null;

grant select on public.streets_geo to authenticated;

-- 3) Reassign sequential smart codes per neighborhood (M-01.. main, S-01.. sub, D-01.. dirt)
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
      ) as rn
    from public.streets st
    where st.company_id is null
      and st.deleted_at is null
      and st.neighborhood_id in (select id from target_nbs)
  )
  update public.streets st
     set smart_code = case r.street_type
           when 'main' then 'M-' || lpad(r.rn::text, 2, '0')
           when 'dirt' then 'D-' || lpad(r.rn::text, 2, '0')
           else 'S-' || lpad(r.rn::text, 2, '0')
         end,
         updated_at = now()
    from ranked r
   where st.id = r.id;

  get diagnostics v_updated = row_count;
  return jsonb_build_object('ok', true, 'updated', v_updated);
end $$;

-- 4) Deduplicate streets (by osm_id OR same normalized name + similar location within neighborhood)
create or replace function public.platform_dedupe_streets(
  p_scope text default 'neighborhood',
  p_target_id uuid default null
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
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
  dups_name as (
    select id,
           row_number() over (
             partition by neighborhood_id, lower(btrim(coalesce(name_ar,''))), round(length_m::numeric, -1)
             order by (osm_id is not null) desc, created_at asc
           ) as rn
      from public.streets
     where company_id is null
       and deleted_at is null
       and coalesce(btrim(name_ar),'') <> ''
       and neighborhood_id in (select id from target_nbs)
  ),
  to_del as (
    select id from dups_osm where rn > 1
    union
    select id from dups_name where rn > 1
  )
  update public.streets
     set deleted_at = now(), is_active = false, updated_at = now()
   where id in (select id from to_del);

  get diagnostics v_deleted = row_count;
  perform public.platform_renumber_streets(p_scope, p_target_id);
  return jsonb_build_object('ok', true, 'removed_duplicates', v_deleted);
end $$;

-- 5) Bulk delete streets by neighborhood, section, or city
create or replace function public.platform_delete_streets_scope(
  p_scope text,
  p_target_id uuid
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
declare
  v_deleted int := 0;
begin
  if auth.uid() is null or not private.is_platform_admin() then
    raise exception 'platform_admin_only' using errcode='42501';
  end if;
  if p_scope not in ('neighborhood','section','city') or p_target_id is null then
    raise exception 'invalid_scope' using errcode='22023';
  end if;

  update public.streets st
     set deleted_at = now(),
         is_active = false,
         updated_at = now()
    from public.neighborhoods n
    join public.sections s on s.id = n.section_id
   where st.neighborhood_id = n.id
     and st.company_id is null
     and st.deleted_at is null
     and (
       (p_scope = 'neighborhood' and n.id = p_target_id) or
       (p_scope = 'section' and n.section_id = p_target_id) or
       (p_scope = 'city' and s.city_id = p_target_id)
     );

  get diagnostics v_deleted = row_count;
  return jsonb_build_object('ok', true, 'deleted', v_deleted);
end $$;

-- 6) Upgrade platform_import_streets_batch: optional auto-assign to containing neighborhood + dedupe + renumber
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
  v_mid geometry;
  v_target_nb uuid;
  v_len numeric;
  v_osm bigint;
  v_name text;
  v_type text;
  v_inserted int := 0;
  v_skipped int := 0;
begin
  if auth.uid() is null or not private.is_platform_admin() then
    raise exception 'platform_admin_only' using errcode='42501';
  end if;
  if p_streets is null or jsonb_typeof(p_streets) <> 'array' then
    raise exception 'streets_array_required' using errcode='22023';
  end if;

  for st in select value from jsonb_array_elements(p_streets) loop
    v_osm := nullif(st->>'osm_id','')::bigint;
    v_name := nullif(btrim(coalesce(st->>'name_ar','')),'');
    v_type := case when st->>'street_type' in ('main','sub','dirt') then st->>'street_type' else 'sub' end;
    v_geom := ST_SetSRID(ST_GeomFromGeoJSON((st->'geojson')::text), 4326);
    if v_geom is null or ST_GeometryType(v_geom) <> 'ST_LineString' then
      v_skipped := v_skipped + 1;
      continue;
    end if;

    v_target_nb := coalesce(nullif(st->>'neighborhood_id','')::uuid, p_neighborhood);
    if v_target_nb is null then
      v_mid := ST_LineInterpolatePoint(v_geom, 0.5);
      select id into v_target_nb
        from public.neighborhoods
       where company_id is null
         and deleted_at is null
         and boundary is not null
         and ST_Covers(boundary::geometry, v_mid)
       order by (parent_neighborhood_id is not null) desc
       limit 1;
    end if;
    if v_target_nb is null then
      v_skipped := v_skipped + 1;
      continue;
    end if;

    v_len := greatest(round(ST_Length(v_geom::geography)::numeric, 2), 1);

    -- Deduplicate by osm_id OR same name + ~same length in same neighborhood
    if v_osm is not null and exists (
      select 1 from public.streets where neighborhood_id = v_target_nb and osm_id = v_osm and deleted_at is null
    ) then
      v_skipped := v_skipped + 1;
      continue;
    end if;
    if v_name is not null and exists (
      select 1 from public.streets
       where neighborhood_id = v_target_nb
         and deleted_at is null
         and lower(btrim(coalesce(name_ar,''))) = lower(v_name)
         and abs(length_m - v_len) < 15
    ) then
      v_skipped := v_skipped + 1;
      continue;
    end if;

    insert into public.streets (company_id, neighborhood_id, name_ar, street_type, geometry, osm_id, length_m)
    values (null, v_target_nb, v_name, v_type, v_geom::geography, v_osm, v_len);
    v_inserted := v_inserted + 1;
  end loop;

  if p_neighborhood is not null then
    perform public.platform_renumber_streets('neighborhood', p_neighborhood);
  end if;

  return jsonb_build_object('ok', true, 'inserted', v_inserted, 'skipped', v_skipped);
end $$;

revoke execute on function public.platform_renumber_streets(text,uuid) from public, anon;
grant execute on function public.platform_renumber_streets(text,uuid) to authenticated;

revoke execute on function public.platform_dedupe_streets(text,uuid) from public, anon;
grant execute on function public.platform_dedupe_streets(text,uuid) to authenticated;

revoke execute on function public.platform_delete_streets_scope(text,uuid) from public, anon;
grant execute on function public.platform_delete_streets_scope(text,uuid) to authenticated;

revoke execute on function public.platform_import_streets_batch(uuid,jsonb) from public, anon;
grant execute on function public.platform_import_streets_batch(uuid,jsonb) to authenticated;

commit;
