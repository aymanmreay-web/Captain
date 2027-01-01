-- Captain كابتن — 0022: سجل تاريخي تلقائي لحدود الأحياء + دالة استعادة آخر نسخة + نقل حدود من حي إلى آخر
begin;

create table if not exists public.neighborhood_boundary_history (
  id uuid primary key default private.uuid_v7(),
  neighborhood_id uuid not null references public.neighborhoods(id) on delete cascade,
  boundary geography(MultiPolygon,4326),
  boundary_source text,
  center_lat numeric(10,7),
  center_lng numeric(10,7),
  saved_by uuid,
  saved_at timestamptz not null default now()
);

create index if not exists ix_nb_boundary_hist_nb on public.neighborhood_boundary_history(neighborhood_id, saved_at desc);
alter table public.neighborhood_boundary_history enable row level security;
drop policy if exists nb_boundary_hist_admin on public.neighborhood_boundary_history;
create policy nb_boundary_hist_admin on public.neighborhood_boundary_history
  for all to authenticated
  using (private.is_platform_admin())
  with check (private.is_platform_admin());

-- Save previous boundary automatically before overwriting in platform_save_neighborhood_boundary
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
  v_old record;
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
  select name_ar, parent_neighborhood_id, section_id, boundary, boundary_source, center_lat, center_lng
    into v_old
    from public.neighborhoods
   where id = p_neighborhood and deleted_at is null;
  if not found then
    raise exception 'neighborhood_not_found' using errcode='22023';
  end if;
  v_name := v_old.name_ar;
  v_parent_id := v_old.parent_neighborhood_id;
  v_section_id := v_old.section_id;

  v_geom := ST_MakeValid(ST_SetSRID(ST_GeomFromGeoJSON(p_geojson::text), 4326));
  if v_geom is null or ST_GeometryType(v_geom) not in ('ST_Polygon','ST_MultiPolygon')
     or ST_NPoints(v_geom) < 4 then
    raise exception 'invalid_boundary' using errcode='22023';
  end if;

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
  else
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

  -- Backup previous boundary before overwriting!
  if v_old.boundary is not null then
    insert into public.neighborhood_boundary_history
      (neighborhood_id, boundary, boundary_source, center_lat, center_lng, saved_by)
    values
      (p_neighborhood, v_old.boundary, v_old.boundary_source, v_old.center_lat, v_old.center_lng, v_uid);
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
    'points', ST_NPoints(v_geom)
  );
end $$;

-- Restore previous saved boundary for a neighborhood
create or replace function public.platform_undo_neighborhood_boundary(p_neighborhood uuid)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
declare
  v_hist record;
begin
  if auth.uid() is null or not private.is_platform_admin() then
    raise exception 'platform_admin_only' using errcode='42501';
  end if;
  select * into v_hist
    from public.neighborhood_boundary_history
   where neighborhood_id = p_neighborhood
   order by saved_at desc
   limit 1;
  if not found then
    raise exception 'no_previous_boundary' using errcode='22023';
  end if;
  update public.neighborhoods
     set boundary = v_hist.boundary,
         boundary_source = v_hist.boundary_source,
         center_lat = v_hist.center_lat,
         center_lng = v_hist.center_lng,
         updated_at = now()
   where id = p_neighborhood;
  delete from public.neighborhood_boundary_history where id = v_hist.id;
  return jsonb_build_object('ok', true, 'neighborhood_id', p_neighborhood, 'restored_from', v_hist.saved_at);
end $$;

-- Move boundary drawn on the wrong neighborhood to the right neighborhood
create or replace function public.platform_transfer_neighborhood_boundary(
  p_from_neighborhood uuid,
  p_to_neighborhood uuid
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
declare
  v_from record;
  v_to record;
begin
  if auth.uid() is null or not private.is_platform_admin() then
    raise exception 'platform_admin_only' using errcode='42501';
  end if;
  if p_from_neighborhood = p_to_neighborhood then
    raise exception 'same_neighborhood' using errcode='22023';
  end if;
  select * into v_from from public.neighborhoods where id = p_from_neighborhood and deleted_at is null;
  select * into v_to from public.neighborhoods where id = p_to_neighborhood and deleted_at is null;
  if v_from.id is null or v_to.id is null then
    raise exception 'neighborhood_not_found' using errcode='22023';
  end if;
  if v_from.boundary is null then
    raise exception 'source_has_no_boundary' using errcode='22023';
  end if;

  if v_to.boundary is not null then
    insert into public.neighborhood_boundary_history
      (neighborhood_id, boundary, boundary_source, center_lat, center_lng, saved_by)
    values
      (v_to.id, v_to.boundary, v_to.boundary_source, v_to.center_lat, v_to.center_lng, auth.uid());
  end if;

  update public.neighborhoods
     set boundary = v_from.boundary,
         boundary_source = coalesce(v_from.boundary_source, 'platform_admin'),
         center_lat = v_from.center_lat,
         center_lng = v_from.center_lng,
         updated_at = now()
   where id = v_to.id;

  update public.neighborhoods
     set boundary = null,
         updated_at = now()
   where id = v_from.id;

  return jsonb_build_object('ok', true, 'from', v_from.name_ar, 'to', v_to.name_ar);
end $$;

revoke execute on function public.platform_save_neighborhood_boundary(uuid,jsonb,boolean) from public, anon;
grant execute on function public.platform_save_neighborhood_boundary(uuid,jsonb,boolean) to authenticated;

revoke execute on function public.platform_undo_neighborhood_boundary(uuid) from public, anon;
grant execute on function public.platform_undo_neighborhood_boundary(uuid) to authenticated;

revoke execute on function public.platform_transfer_neighborhood_boundary(uuid,uuid) from public, anon;
grant execute on function public.platform_transfer_neighborhood_boundary(uuid,uuid) to authenticated;

commit;
