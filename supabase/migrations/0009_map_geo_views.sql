-- Captain كابتن — 0009 map GeoJSON views (2026-12-30)
-- The client (Leaflet) cannot consume PostGIS geography columns through
-- PostgREST directly, so every geometry the map needs is exposed as
-- GeoJSON (jsonb) through security_invoker views: the reader's RLS scope
-- on the underlying tables applies unchanged (company isolation, rep
-- customer visibility, plan visibility). Read-only for authenticated;
-- nothing for anon. No data is created, changed or deleted here.
begin;

-- ---------- 1. neighborhoods_geo: boundaries + centers for the map ----------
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
  n.is_active
from public.neighborhoods n
where n.deleted_at is null;

-- ---------- 2. streets_geo: street lines (geometry column exists; rows may be 0) ----------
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
  s.is_active
from public.streets s
where s.deleted_at is null;

-- ---------- 3. customers_geo: customer points for the map ----------
create or replace view public.customers_geo with (security_invoker=true) as
select
  c.id,
  c.company_id,
  c.name,
  c.neighborhood_id,
  c.lat,
  c.lng,
  case when c.geo_point is not null
         then ST_AsGeoJSON(c.geo_point::geometry)::jsonb
       when c.lat is not null and c.lng is not null
         then ST_AsGeoJSON(ST_SetSRID(ST_MakePoint(c.lng::float8, c.lat::float8), 4326))::jsonb
       else null end as point_geojson,
  c.is_general_account,
  c.is_active
from public.customers c
where c.deleted_at is null;

-- ---------- 4. plan_neighborhoods_geo: today's plan area(s) with boundary ----------
create or replace view public.plan_neighborhoods_geo with (security_invoker=true) as
select
  dp.company_id,
  dp.id as plan_id,
  dp.name as plan_name,
  dp.weekday,
  dp.status as plan_status,
  dp.representative_id,
  dp.section_id,
  pn.sort_order as plan_sort_order,
  n.id as neighborhood_id,
  n.parent_neighborhood_id,
  n.name_ar as neighborhood_name_ar,
  n.center_lat,
  n.center_lng,
  case when n.boundary is null then null
       else ST_AsGeoJSON(n.boundary::geometry)::jsonb end as boundary_geojson
from public.plan_neighborhoods pn
join public.distribution_plans dp on dp.id = pn.plan_id and dp.deleted_at is null
join public.neighborhoods n on n.id = pn.neighborhood_id and n.deleted_at is null;

-- ---------- 5. plan_customers_geo: today's plan stops in visit order ----------
create or replace view public.plan_customers_geo with (security_invoker=true) as
select
  pc.company_id,
  pc.plan_id,
  dp.name as plan_name,
  dp.weekday,
  dp.status as plan_status,
  dp.representative_id,
  pc.id as plan_customer_id,
  pc.customer_id,
  c.name as customer_name,
  c.neighborhood_id,
  pc.sort_order,
  pc.planned_time,
  pc.is_general_account,
  c.lat,
  c.lng,
  case when c.geo_point is not null
         then ST_AsGeoJSON(c.geo_point::geometry)::jsonb
       when c.lat is not null and c.lng is not null
         then ST_AsGeoJSON(ST_SetSRID(ST_MakePoint(c.lng::float8, c.lat::float8), 4326))::jsonb
       else null end as point_geojson
from public.plan_customers pc
join public.distribution_plans dp on dp.id = pc.plan_id and dp.deleted_at is null
join public.customers c on c.id = pc.customer_id and c.deleted_at is null;

-- ---------- grants: authenticated reads through RLS; anon gets nothing ----------
revoke all on public.neighborhoods_geo, public.streets_geo, public.customers_geo,
  public.plan_neighborhoods_geo, public.plan_customers_geo from public, anon;
-- Supabase default privileges grant ALL to authenticated on new public
-- relations; these views are read-only, so keep SELECT and nothing else.
revoke insert, update, delete, truncate, references, trigger
  on public.neighborhoods_geo, public.streets_geo, public.customers_geo,
     public.plan_neighborhoods_geo, public.plan_customers_geo from authenticated;
grant select on public.neighborhoods_geo, public.streets_geo, public.customers_geo,
  public.plan_neighborhoods_geo, public.plan_customers_geo to authenticated;

commit;
