-- 0013: أداة تصحيح حدود الحي يدويًا للمدير
-- حدود OpenStreetMap الحقيقية موجودة لعشرة أحياء فقط في حمص؛ الباقي تقريبي
-- مصرّح، والمدير يصححه بنقاط على الخريطة فيحفظ هنا ويُسجل طلب تصحيح معتمد.
begin;

create or replace function public.save_neighborhood_boundary(
  p_neighborhood uuid, p_geojson jsonb)
returns jsonb
language plpgsql security definer
set search_path to 'public','private','extensions'
as $$
declare
  v_uid uuid := auth.uid(); v_company uuid; v_geom geometry; v_name text;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode='42501'; end if;
  v_company := private.current_company_id();
  if v_company is null or not private.is_manager() then
    raise exception 'manager_only' using errcode='42501';
  end if;
  select name_ar into v_name from public.neighborhoods
   where id=p_neighborhood and deleted_at is null;
  if not found then raise exception 'neighborhood_not_found' using errcode='22023'; end if;
  v_geom := ST_SetSRID(ST_GeomFromGeoJSON(p_geojson::text),4326);
  if v_geom is null or ST_GeometryType(v_geom) not in ('ST_Polygon','ST_MultiPolygon')
     or ST_NPoints(v_geom) < 4 then
    raise exception 'invalid_boundary' using errcode='22023';
  end if;
  if ST_GeometryType(v_geom)='ST_Polygon' then v_geom := ST_Multi(v_geom); end if;
  insert into public.geography_requests
    (company_id, requested_by, request_type, neighborhood_id,
     proposed_name_ar, proposed_boundary, status, reviewed_at, review_note)
  values (v_company, v_uid, 'boundary_correction', p_neighborhood,
          v_name, v_geom::geography, 'approved', now(), 'صححها المدير من أداة حدود التطبيق');
  update public.neighborhoods
     set boundary=v_geom::geography, boundary_source='manager_corrected',
         center_lat=ST_Y(ST_Centroid(v_geom)), center_lng=ST_X(ST_Centroid(v_geom)),
         updated_at=now()
   where id=p_neighborhood;
  return jsonb_build_object('neighborhood_id',p_neighborhood,'name_ar',v_name,
    'boundary_source','manager_corrected','points',ST_NPoints(v_geom));
end $$;

revoke execute on function public.save_neighborhood_boundary(uuid,jsonb) from public, anon;
grant execute on function public.save_neighborhood_boundary(uuid,jsonb) to authenticated;

commit;
