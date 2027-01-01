-- 0037_street_direction_dual.sql
-- Support dual-carriageway main streets: رئيسي (ذهاب) / رئيسي (عودة) / اتجاهين
-- Ensures paired go/return streets appear and are numbered right next to each other.

begin;

alter table public.streets
  add column if not exists direction text not null default 'both'
  check (direction in ('both','go','return'));

-- Recreate streets_geo appending direction at the END (PostgreSQL rule 42P16)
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
  s.direction
from public.streets s
where s.deleted_at is null;

grant select on public.streets_geo to authenticated;

-- Update street RPC with optional p_direction (backward-compatible)
create or replace function public.platform_update_street(
  p_street uuid,
  p_name_ar text,
  p_street_type text,
  p_direction text default null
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
         updated_at = now()
   where id = p_street and deleted_at is null;
  return jsonb_build_object('ok', true);
end $$;

revoke execute on function public.platform_update_street(uuid,text,text,text) from public, anon;
grant execute on function public.platform_update_street(uuid,text,text,text) to authenticated;

-- Dedupe: preserve go/return pairs with the same street name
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
             partition by neighborhood_id, lower(btrim(coalesce(name_ar,''))), coalesce(direction,'both'), round(length_m::numeric, -1)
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

-- Renumber: group same-name streets (e.g. go then return) right next to each other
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

  update public.streets st
     set smart_code = null
   where st.company_id is null
     and st.deleted_at is null
     and st.neighborhood_id in (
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
     );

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
  grouped as (
    select
      st.id,
      st.neighborhood_id,
      st.street_type,
      st.name_ar,
      st.direction,
      st.length_m,
      st.created_at,
      max(st.length_m) over (
        partition by st.neighborhood_id, st.street_type,
                     coalesce(nullif(lower(btrim(st.name_ar)),''), st.id::text)
      ) as grp_max_len
    from public.streets st
    where st.company_id is null
      and st.deleted_at is null
      and st.neighborhood_id in (select id from target_nbs)
  ),
  ranked as (
    select
      g.id,
      g.street_type,
      row_number() over (
        partition by g.neighborhood_id, g.street_type
        order by g.grp_max_len desc,
                 coalesce(nullif(lower(btrim(g.name_ar)),''), '~'),
                 case g.direction when 'go' then 0 when 'return' then 1 else 2 end,
                 g.length_m desc,
                 g.created_at,
                 g.id
      ) as rn,
      count(*) over (partition by g.neighborhood_id, g.street_type) as total_cnt
    from grouped g
  )
  update public.streets st
     set smart_code = case r.street_type
           when 'main' then 'M-' || lpad(r.rn::text, greatest(2, length(r.total_cnt::text)), '0')
           when 'dirt' then 'D-' || lpad(r.rn::text, greatest(2, length(r.total_cnt::text)), '0')
           else 'S-' || lpad(r.rn::text, greatest(2, length(r.total_cnt::text)), '0')
         end,
         updated_at = now()
    from ranked r
   where st.id = r.id;

  get diagnostics v_updated = row_count;
  return jsonb_build_object('ok', true, 'updated', v_updated);
end $$;

commit;
