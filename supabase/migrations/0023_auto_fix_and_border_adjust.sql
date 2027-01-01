-- Captain كابتن — 0023: زر الإصلاح التلقائي ومطابقة الحدود + تعديل حدود الزبون القريب من الحد (<= 20م)
begin;

-- 1) Auto-fix & harmonize all sibling boundaries inside a section (or inside a branching parent)
--    Always backs up every touched neighborhood into neighborhood_boundary_history first!
create or replace function public.platform_auto_fix_boundaries(
  p_section_id uuid,
  p_parent_id uuid default null,
  p_gap_snap_m numeric default 15
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private','extensions'
as $$
declare
  v_uid uuid := auth.uid();
  v_outer geometry;
  v_accum geometry := null;
  v_geom geometry;
  v_rec record;
  v_fixed int := 0;
  v_snap_deg double precision := least(greatest(coalesce(p_gap_snap_m, 15), 0), 30) / 111000.0;
begin
  if v_uid is null or not private.is_platform_admin() then
    raise exception 'platform_admin_only' using errcode='42501';
  end if;

  if p_parent_id is not null then
    select boundary::geometry into v_outer
      from public.neighborhoods
     where id = p_parent_id and deleted_at is null;
  else
    select boundary::geometry into v_outer
      from public.sections
     where id = p_section_id;
  end if;

  -- Process neighborhoods ordered by area descending (larger anchors keep their edges cleanly)
  for v_rec in
    select id, name_ar, boundary, boundary_source, center_lat, center_lng,
           ST_Area(boundary::geometry) as area_val
      from public.neighborhoods
     where company_id is null
       and deleted_at is null
       and section_id = p_section_id
       and parent_neighborhood_id is not distinct from p_parent_id
       and boundary is not null
     order by ST_Area(boundary::geometry) desc, updated_at asc
  loop
    -- Backup first (reversible!)
    insert into public.neighborhood_boundary_history
      (neighborhood_id, boundary, boundary_source, center_lat, center_lng, saved_by)
    values
      (v_rec.id, v_rec.boundary, v_rec.boundary_source, v_rec.center_lat, v_rec.center_lng, v_uid);

    -- Step A: make valid + remove degenerate jitter
    v_geom := ST_MakeValid(ST_CollectionExtract(v_rec.boundary::geometry, 3));
    if v_geom is null or ST_IsEmpty(v_geom) then continue; end if;

    -- Step B: close tiny narrow gaps against already-placed siblings if snap > 0
    if v_snap_deg > 0 then
      v_geom := ST_MakeValid(ST_Buffer(v_geom, v_snap_deg * 0.5, 'join=mitre'));
      v_geom := ST_MakeValid(ST_Buffer(v_geom, -v_snap_deg * 0.5, 'join=mitre'));
    end if;

    -- Step C: clip strictly inside outer boundary (section or parent neighborhood)
    if v_outer is not null then
      v_geom := ST_MakeValid(ST_Intersection(v_geom, v_outer));
    end if;

    -- Step D: remove ALL overlap against previously harmonized siblings
    if v_accum is not null and ST_Intersects(v_geom, v_accum) then
      v_geom := ST_MakeValid(ST_Difference(v_geom, v_accum));
    end if;

    v_geom := ST_CollectionExtract(v_geom, 3);
    if v_geom is null or ST_IsEmpty(v_geom) then continue; end if;
    if ST_GeometryType(v_geom) = 'ST_Polygon' then v_geom := ST_Multi(v_geom); end if;

    -- Accumulate occupied territory
    if v_accum is null then
      v_accum := v_geom;
    else
      v_accum := ST_MakeValid(ST_Union(v_accum, v_geom));
    end if;

    update public.neighborhoods
       set boundary = v_geom::geography,
           center_lat = ST_Y(ST_Centroid(v_geom)),
           center_lng = ST_X(ST_Centroid(v_geom)),
           updated_at = now()
     where id = v_rec.id;

    v_fixed := v_fixed + 1;
  end loop;

  return jsonb_build_object(
    'ok', true,
    'fixed_count', v_fixed,
    'gap_snap_m', coalesce(p_gap_snap_m, 15)
  );
end $$;

-- 2) Adjust border slightly (<= 20m, default 10m buffer around customer GPS) when a customer
--    sits right on the boundary between two neighborhoods and the rep confirms the target neighborhood.
create or replace function public.adjust_border_for_customer(
  p_target_nb uuid,
  p_lat double precision,
  p_lng double precision,
  p_max_shift_m numeric default 20,
  p_pad_m numeric default 10
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private','extensions'
as $$
declare
  v_uid uuid := auth.uid();
  v_company uuid := private.current_company_id();
  v_pt geography;
  v_nb record;
  v_dist double precision;
  v_patch geometry;
  v_new_geom geometry;
  v_neighbor record;
  v_n_geom geometry;
begin
  if v_uid is null or v_company is null then
    raise exception 'not_authenticated' using errcode='42501';
  end if;

  select * into v_nb from public.neighborhoods
   where id = p_target_nb and deleted_at is null and boundary is not null;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'no_boundary');
  end if;

  v_pt := ST_SetSRID(ST_MakePoint(p_lng, p_lat), 4326)::geography;
  v_dist := ST_Distance(v_nb.boundary, v_pt);

  -- Already inside target neighborhood
  if v_dist = 0 then
    return jsonb_build_object('ok', true, 'adjusted', false, 'distance_m', 0);
  end if;

  -- Safety cap: only adjust if within p_max_shift_m (default 20m)
  if v_dist > least(greatest(coalesce(p_max_shift_m, 20), 5), 30) then
    return jsonb_build_object('ok', false, 'reason', 'too_far', 'distance_m', round(v_dist::numeric, 1));
  end if;

  -- Only platform_admin or manager may modify shared reference boundaries directly;
  -- regular reps log a pending geography_request so the manager/admin reviews it.
  if not (private.is_platform_admin() or private.is_manager()) then
    insert into public.geography_requests
      (company_id, requested_by, request_type, neighborhood_id, proposed_name_ar, status)
    values
      (v_company, v_uid, 'boundary_fix', v_nb.id, v_nb.name_ar || ' (تعديل حد لزبون: ' || round(v_dist::numeric,1) || 'م)', 'pending');
    return jsonb_build_object('ok', true, 'adjusted', false, 'queued_request', true, 'distance_m', round(v_dist::numeric, 1));
  end if;

  -- Backup target neighborhood first
  insert into public.neighborhood_boundary_history
    (neighborhood_id, boundary, boundary_source, center_lat, center_lng, saved_by)
  values
    (v_nb.id, v_nb.boundary, v_nb.boundary_source, v_nb.center_lat, v_nb.center_lng, v_uid);

  -- Create a small patch covering the customer point with ~10m margin (never exceeding 20m)
  v_patch := ST_Buffer(v_pt, least(greatest(coalesce(p_pad_m, 10), 5), 15))::geometry;
  v_new_geom := ST_MakeValid(ST_Union(v_nb.boundary::geometry, v_patch));
  v_new_geom := ST_CollectionExtract(v_new_geom, 3);
  if ST_GeometryType(v_new_geom) = 'ST_Polygon' then v_new_geom := ST_Multi(v_new_geom); end if;

  update public.neighborhoods
     set boundary = v_new_geom::geography,
         center_lat = ST_Y(ST_Centroid(v_new_geom)),
         center_lng = ST_X(ST_Centroid(v_new_geom)),
         updated_at = now()
   where id = v_nb.id;

  -- Clip any adjacent sibling overlapped by the small patch
  for v_neighbor in
    select id, boundary, boundary_source, center_lat, center_lng
      from public.neighborhoods
     where id <> v_nb.id
       and deleted_at is null
       and section_id = v_nb.section_id
       and parent_neighborhood_id is not distinct from v_nb.parent_neighborhood_id
       and boundary is not null
       and ST_Intersects(boundary::geometry, v_patch)
  loop
    insert into public.neighborhood_boundary_history
      (neighborhood_id, boundary, boundary_source, center_lat, center_lng, saved_by)
    values
      (v_neighbor.id, v_neighbor.boundary, v_neighbor.boundary_source, v_neighbor.center_lat, v_neighbor.center_lng, v_uid);

    v_n_geom := ST_CollectionExtract(ST_MakeValid(ST_Difference(v_neighbor.boundary::geometry, v_patch)), 3);
    if v_n_geom is not null and not ST_IsEmpty(v_n_geom) then
      if ST_GeometryType(v_n_geom) = 'ST_Polygon' then v_n_geom := ST_Multi(v_n_geom); end if;
      update public.neighborhoods
         set boundary = v_n_geom::geography,
             center_lat = ST_Y(ST_Centroid(v_n_geom)),
             center_lng = ST_X(ST_Centroid(v_n_geom)),
             updated_at = now()
       where id = v_neighbor.id;
    end if;
  end loop;

  return jsonb_build_object(
    'ok', true,
    'adjusted', true,
    'distance_m', round(v_dist::numeric, 1),
    'pad_m', least(greatest(coalesce(p_pad_m, 10), 5), 15)
  );
end $$;

revoke execute on function public.platform_auto_fix_boundaries(uuid,uuid,numeric) from public, anon;
grant execute on function public.platform_auto_fix_boundaries(uuid,uuid,numeric) to authenticated;

revoke execute on function public.adjust_border_for_customer(uuid,double precision,double precision,numeric,numeric) from public, anon;
grant execute on function public.adjust_border_for_customer(uuid,double precision,double precision,numeric,numeric) to authenticated;

commit;
