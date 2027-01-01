-- 0035_fix_streets_osm_unique.sql
-- Fix: "duplicate key value violates unique constraint uq_streets_osm_id"
-- Cause:
--   uq_streets_osm_id was a global UNIQUE index on (osm_id) alone, ignoring both
--   neighborhood_id (streets crossing two neighborhoods are clipped into each!)
--   and deleted_at (soft-deleted streets blocked re-importing!).
-- Fix:
--   1) Replace uq_streets_osm_id with a partial composite unique index on
--      (neighborhood_id, osm_id) WHERE osm_id IS NOT NULL AND deleted_at IS NULL.
--   2) Make platform_import_streets_batch completely idempotent and conflict-safe.

begin;

drop index if exists public.uq_streets_osm_id;

create unique index if not exists uq_streets_nb_osm_id
  on public.streets (neighborhood_id, osm_id)
  where osm_id is not null and deleted_at is null;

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
  v_boundary geometry;
  v_clipped geometry;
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

    -- Sacred neighborhood boundary rule: clip strictly inside target neighborhood polygon
    select boundary::geometry into v_boundary
      from public.neighborhoods
     where id = v_target_nb and deleted_at is null;
    if v_boundary is not null then
      v_clipped := private.clip_line_to_boundary(v_geom, v_boundary);
      if v_clipped is null then
        v_skipped := v_skipped + 1;
        continue;
      end if;
      v_geom := v_clipped;
    end if;

    v_len := greatest(round(ST_Length(v_geom::geography)::numeric, 2), 1);

    if v_osm is not null and exists (
      select 1 from public.streets
       where neighborhood_id = v_target_nb
         and osm_id = v_osm
         and deleted_at is null
    ) then
      v_skipped := v_skipped + 1;
      continue;
    end if;

    begin
      insert into public.streets (company_id, neighborhood_id, name_ar, street_type, osm_id, length_m, geometry, is_active)
      values (null, v_target_nb, v_name, v_type, v_osm, v_len, v_geom::geography, true);
      v_inserted := v_inserted + 1;
    exception when unique_violation then
      v_skipped := v_skipped + 1;
    end;
  end loop;

  if p_neighborhood is not null then
    perform public.platform_renumber_streets('neighborhood', p_neighborhood);
  else
    perform public.platform_renumber_streets('all', null);
  end if;

  return jsonb_build_object('ok', true, 'inserted', v_inserted, 'skipped', v_skipped);
end $$;

revoke execute on function public.platform_import_streets_batch(uuid,jsonb) from public, anon;
grant execute on function public.platform_import_streets_batch(uuid,jsonb) to authenticated;

commit;
