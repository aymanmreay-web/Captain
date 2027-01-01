-- Captain كابتن — 0031: حدود الحي مقدّسة — قصّ الشوارع إلزامياً داخل مضلّع الحي
-- القاعدة الصارمة: لا يُسمح لأي شارع أن يخرج خارج حدود حيه (neighborhoods.boundary)
-- حتى لو كان له امتداد فعلي خارج الحي.
-- ملاحظة: لا تمسّ هذه الهجرة أي حدود أحياء أو أقسام (بما فيها «حمص الشرقية»).
begin;

-- 1) Helper: clip a LineString strictly to a (Multi)Polygon boundary, returning a single LineString (or NULL if outside)
create or replace function private.clip_line_to_boundary(
  p_line geometry,
  p_boundary geometry
)
returns geometry
language plpgsql
immutable
set search_path to 'public','private','extensions'
as $$
declare
  v_clipped geometry;
  v_lines geometry;
  v_best geometry;
begin
  if p_line is null or p_boundary is null then
    return null;
  end if;

  -- If already completely inside the boundary, return as-is
  if ST_Covers(p_boundary, p_line) then
    return ST_SetSRID(p_line, 4326);
  end if;

  v_clipped := ST_Intersection(ST_MakeValid(p_line), ST_MakeValid(p_boundary));
  if v_clipped is null or ST_IsEmpty(v_clipped) then
    return null;
  end if;

  -- Extract only linear components (type 2 = LINESTRING)
  v_lines := ST_CollectionExtract(v_clipped, 2);
  if v_lines is null or ST_IsEmpty(v_lines) then
    return null;
  end if;

  if ST_GeometryType(v_lines) = 'ST_LineString' then
    v_best := v_lines;
  else
    -- Merge contiguous segments and pick the longest LineString inside the boundary
    select g.geom into v_best
      from ST_Dump(ST_LineMerge(v_lines)) as g
     where ST_GeometryType(g.geom) = 'ST_LineString'
     order by ST_Length(g.geom::geography) desc
     limit 1;
  end if;

  if v_best is null or ST_NumPoints(v_best) < 2 or ST_Length(v_best::geography) < 0.5 then
    return null;
  end if;

  return ST_SetSRID(v_best, 4326);
end $$;

-- 2) BEFORE INSERT/UPDATE trigger on public.streets: enforce clipping strictly inside neighborhood boundary
create or replace function private.trg_streets_clip_to_nb_boundary()
returns trigger
language plpgsql
security definer
set search_path to 'public','private','extensions'
as $$
declare
  v_boundary geometry;
  v_clipped geometry;
begin
  if new.deleted_at is not null or new.neighborhood_id is null or new.geometry is null then
    return new;
  end if;

  select n.boundary::geometry into v_boundary
    from public.neighborhoods n
   where n.id = new.neighborhood_id
     and n.deleted_at is null;

  if v_boundary is not null then
    v_clipped := private.clip_line_to_boundary(new.geometry::geometry, v_boundary);
    if v_clipped is null then
      raise exception 'street_outside_neighborhood_boundary' using errcode='22023';
    end if;
    new.geometry := v_clipped::geography;
    new.length_m := greatest(round(ST_Length(new.geometry)::numeric, 2), 1);
  end if;

  return new;
end $$;

drop trigger if exists trg_streets_clip_to_nb_boundary on public.streets;
create trigger trg_streets_clip_to_nb_boundary
  before insert or update of geometry, neighborhood_id on public.streets
  for each row execute function private.trg_streets_clip_to_nb_boundary();

-- 3) Update platform_import_streets_batch to clip streets cleanly and skip streets fully outside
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
      select 1 from public.streets where neighborhood_id = v_target_nb and osm_id = v_osm and deleted_at is null
    ) then
      v_skipped := v_skipped + 1;
      continue;
    end if;

    insert into public.streets (company_id, neighborhood_id, name_ar, street_type, osm_id, length_m, geometry, is_active)
    values (null, v_target_nb, v_name, v_type, v_osm, v_len, v_geom::geography, true);
    v_inserted := v_inserted + 1;
  end loop;

  if p_neighborhood is not null then
    perform public.platform_renumber_streets('neighborhood', p_neighborhood);
  else
    perform public.platform_renumber_streets('all', null);
  end if;

  return jsonb_build_object('ok', true, 'inserted', v_inserted, 'skipped', v_skipped);
end $$;

-- 4) Backfill existing streets: clip strictly inside their neighborhood boundary
do $$
declare
  r record;
  v_clipped geometry;
  v_clipped_cnt int := 0;
  v_removed_cnt int := 0;
begin
  for r in
    select s.id, s.geometry::geometry as geom, n.boundary::geometry as bnd
      from public.streets s
      join public.neighborhoods n on n.id = s.neighborhood_id
     where s.deleted_at is null
       and n.deleted_at is null
       and n.boundary is not null
       and not ST_Covers(n.boundary::geometry, s.geometry::geometry)
  loop
    v_clipped := private.clip_line_to_boundary(r.geom, r.bnd);
    if v_clipped is null then
      update public.streets
         set deleted_at = now(), is_active = false, updated_at = now()
       where id = r.id;
      v_removed_cnt := v_removed_cnt + 1;
    else
      update public.streets
         set geometry = v_clipped::geography,
             length_m = greatest(round(ST_Length(v_clipped::geography)::numeric, 2), 1),
             updated_at = now()
       where id = r.id;
      v_clipped_cnt := v_clipped_cnt + 1;
    end if;
  end loop;
  raise notice '0031 clip summary: clipped=%, removed_outside=%', v_clipped_cnt, v_removed_cnt;
end $$;

commit;
