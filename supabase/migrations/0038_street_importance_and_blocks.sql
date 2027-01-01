-- 0038_street_importance_and_blocks.sql
-- 1) Manual street importance: 'important' | 'medium' | 'neglected'
-- 2) Neighborhood blocks (مربعات التوزيع): table, status, street assignment, and auto-partitioning by main streets.
-- Note: Never modifies neighborhoods.boundary; appends new columns at the END of streets_geo (42P16 safe).

begin;

-- 1) Neighborhood blocks table
create table if not exists public.neighborhood_blocks (
  id uuid default private.uuid_v7() primary key,
  neighborhood_id uuid not null references public.neighborhoods(id) on delete cascade,
  block_code text not null,
  name_ar text,
  boundary geography(Polygon, 4326),
  distribution_status text not null default 'pending'
    check (distribution_status in ('pending','in_progress','completed')),
  completed_at timestamptz,
  completed_by uuid,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create unique index if not exists uq_nb_blocks_code
  on public.neighborhood_blocks (neighborhood_id, block_code)
  where deleted_at is null;

alter table public.neighborhood_blocks enable row level security;

drop policy if exists nb_blocks_select_auth on public.neighborhood_blocks;
create policy nb_blocks_select_auth on public.neighborhood_blocks
  for select to authenticated
  using (deleted_at is null);

drop policy if exists nb_blocks_admin_all on public.neighborhood_blocks;
create policy nb_blocks_admin_all on public.neighborhood_blocks
  for all to authenticated
  using (private.is_platform_admin())
  with check (private.is_platform_admin());

-- View for GeoJSON consumption
create or replace view public.neighborhood_blocks_geo with (security_invoker=true) as
select
  b.id,
  b.neighborhood_id,
  b.block_code,
  b.name_ar,
  case when b.boundary is null then null
       else ST_AsGeoJSON(b.boundary::geometry)::jsonb end as boundary_geojson,
  b.distribution_status,
  b.completed_at,
  b.notes,
  b.created_at
from public.neighborhood_blocks b
where b.deleted_at is null;

grant select on public.neighborhood_blocks_geo to authenticated;

-- 2) Add importance + block_id to public.streets
alter table public.streets
  add column if not exists importance text not null default 'medium'
  check (importance in ('important','medium','neglected'));

alter table public.streets
  add column if not exists block_id uuid references public.neighborhood_blocks(id) on delete set null;

create index if not exists idx_streets_block_id on public.streets(block_id) where deleted_at is null;

-- 3) Recreate streets_geo appending importance and block_id at the END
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
  s.smart_code,
  s.direction,
  s.importance,
  s.block_id
from public.streets s
where s.deleted_at is null;

grant select on public.streets_geo to authenticated;

-- 4) Update platform_update_street to support importance & block_id
create or replace function public.platform_update_street(
  p_street uuid,
  p_name_ar text,
  p_street_type text,
  p_direction text default null,
  p_importance text default null,
  p_block_id uuid default null,
  p_clear_block boolean default false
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
     set name_ar = case when p_name_ar is null then name_ar else nullif(btrim(p_name_ar),'') end,
         street_type = case when p_street_type in ('main','sub','dirt') then p_street_type else street_type end,
         direction = case when p_direction in ('both','go','return') then p_direction else direction end,
         importance = case when p_importance in ('important','medium','neglected') then p_importance else importance end,
         block_id = case when p_clear_block then null when p_block_id is not null then p_block_id else block_id end,
         updated_at = now()
   where id = p_street and deleted_at is null;
  return jsonb_build_object('ok', true);
end $$;

revoke execute on function public.platform_update_street(uuid,text,text,text,text,uuid,boolean) from public, anon;
grant execute on function public.platform_update_street(uuid,text,text,text,text,uuid,boolean) to authenticated;

-- 5) Manage blocks RPCs
create or replace function public.platform_upsert_block(
  p_neighborhood uuid,
  p_block_id uuid default null,
  p_block_code text default null,
  p_name_ar text default null,
  p_status text default null,
  p_notes text default null
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
declare
  v_id uuid;
  v_code text;
  v_next int;
begin
  if auth.uid() is null or not private.is_platform_admin() then
    raise exception 'platform_admin_only' using errcode='42501';
  end if;

  if p_block_id is not null then
    update public.neighborhood_blocks
       set block_code = coalesce(nullif(btrim(p_block_code),''), block_code),
           name_ar = case when p_name_ar is null then name_ar else nullif(btrim(p_name_ar),'') end,
           distribution_status = case when p_status in ('pending','in_progress','completed') then p_status else distribution_status end,
           completed_at = case when p_status = 'completed' then coalesce(completed_at, now()) when p_status in ('pending','in_progress') then null else completed_at end,
           completed_by = case when p_status = 'completed' then auth.uid() when p_status in ('pending','in_progress') then null else completed_by end,
           notes = case when p_notes is null then notes else nullif(btrim(p_notes),'') end,
           updated_at = now()
     where id = p_block_id and deleted_at is null
     returning id into v_id;
    return jsonb_build_object('ok', true, 'id', v_id);
  end if;

  if nullif(btrim(p_block_code),'') is null then
    select count(*) + 1 into v_next from public.neighborhood_blocks where neighborhood_id = p_neighborhood and deleted_at is null;
    v_code := 'B-' || lpad(v_next::text, 2, '0');
  else
    v_code := upper(btrim(p_block_code));
  end if;

  insert into public.neighborhood_blocks (neighborhood_id, block_code, name_ar, distribution_status, notes)
  values (
    p_neighborhood,
    v_code,
    nullif(btrim(p_name_ar),''),
    case when p_status in ('pending','in_progress','completed') then p_status else 'pending' end,
    nullif(btrim(p_notes),'')
  )
  returning id into v_id;

  return jsonb_build_object('ok', true, 'id', v_id, 'block_code', v_code);
end $$;

revoke execute on function public.platform_upsert_block(uuid,uuid,text,text,text,text) from public, anon;
grant execute on function public.platform_upsert_block(uuid,uuid,text,text,text,text) to authenticated;

create or replace function public.platform_delete_block(p_block_id uuid)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
begin
  if auth.uid() is null or not private.is_platform_admin() then
    raise exception 'platform_admin_only' using errcode='42501';
  end if;
  update public.streets set block_id = null, updated_at = now() where block_id = p_block_id;
  update public.neighborhood_blocks set deleted_at = now(), updated_at = now() where id = p_block_id;
  return jsonb_build_object('ok', true);
end $$;

revoke execute on function public.platform_delete_block(uuid) from public, anon;
grant execute on function public.platform_delete_block(uuid) to authenticated;

-- 6) Auto-partition neighborhood into blocks by main streets (with grid fallback)
--    and auto-assign streets to their containing block
create or replace function public.platform_auto_partition_neighborhood_blocks(
  p_neighborhood uuid
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private','extensions'
as $$
declare
  v_bnd geometry;
  v_lines geometry;
  v_noded geometry;
  v_polys geometry;
  v_rec record;
  v_idx int := 0;
  v_assigned int := 0;
  v_block_id uuid;
  v_env box2d;
  v_mid_x double precision;
  v_mid_y double precision;
begin
  if auth.uid() is null or not private.is_platform_admin() then
    raise exception 'platform_admin_only' using errcode='42501';
  end if;

  select boundary::geometry into v_bnd
    from public.neighborhoods
   where id = p_neighborhood and deleted_at is null;

  if v_bnd is null then
    raise exception 'neighborhood_boundary_required' using errcode='22023';
  end if;

  -- Soft-delete previous blocks for clean re-partition
  update public.streets set block_id = null where neighborhood_id = p_neighborhood and deleted_at is null;
  update public.neighborhood_blocks set deleted_at = now(), updated_at = now()
   where neighborhood_id = p_neighborhood and deleted_at is null;

  -- Collect main streets inside neighborhood, extended slightly at endpoints to cleanly cut the boundary
  select ST_Union(s.geometry::geometry) into v_lines
    from public.streets s
   where s.neighborhood_id = p_neighborhood
     and s.deleted_at is null
     and s.street_type = 'main'
     and s.geometry is not null;

  if v_lines is not null then
    v_noded := ST_Node(ST_Union(ST_Boundary(v_bnd), ST_Intersection(v_lines, v_bnd)));
    v_polys := ST_Polygonize(v_noded);
  end if;

  -- If polygonize yields <= 1 polygon (main streets didn't fully cross boundary), split into 4 quadrants
  if v_polys is null or ST_NumGeometries(v_polys) <= 1 then
    v_env := Box2D(v_bnd);
    v_mid_x := (ST_XMin(v_env) + ST_XMax(v_env)) / 2.0;
    v_mid_y := (ST_YMin(v_env) + ST_YMax(v_env)) / 2.0;
    v_lines := ST_Union(
      ST_SetSRID(ST_MakeLine(ST_MakePoint(v_mid_x, ST_YMin(v_env) - 0.01), ST_MakePoint(v_mid_x, ST_YMax(v_env) + 0.01)), 4326),
      ST_SetSRID(ST_MakeLine(ST_MakePoint(ST_XMin(v_env) - 0.01, v_mid_y), ST_MakePoint(ST_XMax(v_env) + 0.01, v_mid_y)), 4326)
    );
    v_noded := ST_Node(ST_Union(ST_Boundary(v_bnd), v_lines));
    v_polys := ST_Polygonize(v_noded);
  end if;

  for v_rec in
    select (d).geom as poly
      from ST_Dump(v_polys) as d
     where GeometryType((d).geom) = 'POLYGON'
       and ST_Within(ST_PointOnSurface((d).geom), v_bnd)
       and ST_Area((d).geom::geography) > 500
     order by ST_YMax((d).geom) desc, ST_XMin((d).geom) asc
  loop
    v_idx := v_idx + 1;
    insert into public.neighborhood_blocks (neighborhood_id, block_code, name_ar, boundary, distribution_status)
    values (
      p_neighborhood,
      'B-' || lpad(v_idx::text, 2, '0'),
      'مربع ' || v_idx,
      v_rec.poly::geography,
      'pending'
    )
    returning id into v_block_id;
  end loop;

  -- Auto-assign each street to the block containing its midpoint (or closest block)
  update public.streets s
     set block_id = (
       select b.id
         from public.neighborhood_blocks b
        where b.neighborhood_id = p_neighborhood
          and b.deleted_at is null
          and b.boundary is not null
        order by ST_Distance(b.boundary::geometry, ST_LineInterpolatePoint(s.geometry::geometry, 0.5)) asc
        limit 1
     ),
     updated_at = now()
   where s.neighborhood_id = p_neighborhood
     and s.deleted_at is null
     and s.geometry is not null;

  get diagnostics v_assigned = row_count;
  return jsonb_build_object('ok', true, 'blocks_created', v_idx, 'streets_assigned', v_assigned);
end $$;

revoke execute on function public.platform_auto_partition_neighborhood_blocks(uuid) from public, anon;
grant execute on function public.platform_auto_partition_neighborhood_blocks(uuid) to authenticated;

commit;
