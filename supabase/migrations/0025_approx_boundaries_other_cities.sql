-- Captain كابتن — 0025: حدود تقريبية لأحياء حمص الغربية وريف حمص + دمشق وحلب وطرطوس
-- تنبيه صارم: لا يلمس هذا الملف «أحياء حمص الشرقية» إطلاقاً، ولا يستبدل أي حدود محفوظة بـ 'platform_admin' أو 'osm'.
begin;

-- Helper: creates city if missing
create or replace function pg_temp.ensure_city(p_name text) returns uuid
language plpgsql as $$
declare v_id uuid;
begin
  select id into v_id from public.cities where name_ar = p_name and company_id is null limit 1;
  if v_id is null then
    insert into public.cities (company_id, name_ar) values (null, p_name) returning id into v_id;
  end if;
  return v_id;
end $$;

-- Helper: creates section if missing
create or replace function pg_temp.ensure_section(p_city_id uuid, p_name text, p_ord int) returns uuid
language plpgsql as $$
declare v_id uuid;
begin
  select id into v_id from public.sections where city_id = p_city_id and name_ar = p_name and company_id is null limit 1;
  if v_id is null then
    insert into public.sections (company_id, city_id, name_ar, sort_order) values (null, p_city_id, p_name, p_ord) returning id into v_id;
  end if;
  return v_id;
end $$;

-- Helper: creates neighborhood if missing and assigns approx polygon ONLY if boundary is NULL
create or replace function pg_temp.seed_approx_nb(
  p_sec uuid, p_name text, p_lat double precision, p_lng double precision, p_radius_m double precision, p_ord int default 0
) returns void
language plpgsql as $$
declare
  v_id uuid;
  v_geom geometry;
begin
  select id into v_id from public.neighborhoods
   where section_id = p_sec and name_ar = p_name and company_id is null and parent_neighborhood_id is null and deleted_at is null
   limit 1;
  if v_id is null then
    insert into public.neighborhoods (company_id, section_id, name_ar, center_lat, center_lng, sort_order)
    values (null, p_sec, p_name, p_lat, p_lng, p_ord)
    returning id into v_id;
  end if;

  -- Never overwrite existing OSM, manager, or platform_admin boundaries!
  if exists (select 1 from public.neighborhoods where id = v_id and boundary is not null) then
    return;
  end if;

  v_geom := ST_Multi(ST_Buffer(ST_SetSRID(ST_MakePoint(p_lng, p_lat), 4326)::geography, p_radius_m, 'quad_segs=6')::geometry);
  update public.neighborhoods
     set boundary = v_geom::geography,
         boundary_source = 'imported',
         center_lat = coalesce(center_lat, p_lat),
         center_lng = coalesce(center_lng, p_lng),
         updated_at = now()
   where id = v_id and boundary is null;
end $$;

-- 1) ريف حمص: سدّ فقط البلدات التي لا تزال بدون حدود (لا يمس أي حد مرسوم مسبقاً)
do $$
declare v_rec record;
begin
  for v_rec in
    select id, center_lat, center_lng
      from public.neighborhoods
     where company_id is null
       and deleted_at is null
       and boundary is null
       and center_lat is not null
       and center_lng is not null
       and section_id = (select id from public.sections where name_ar = 'ريف حمص' and company_id is null limit 1)
  loop
    update public.neighborhoods
       set boundary = ST_Multi(ST_Buffer(ST_SetSRID(ST_MakePoint(v_rec.center_lng::double precision, v_rec.center_lat::double precision), 4326)::geography, 650, 'quad_segs=6')::geometry)::geography,
           boundary_source = 'imported',
           updated_at = now()
     where id = v_rec.id and boundary is null;
  end loop;
end $$;

-- 2) أحياء حمص الغربية: سدّ فقط الأحياء التي لا تزال بدون حدود (يحافظ 100% على حدود OSM مثل الوعر والغوطة والبغطاسية والقصور والحصوية والميماس وجورة الشياح)
do $$
declare v_rec record;
begin
  for v_rec in
    select id, center_lat, center_lng
      from public.neighborhoods
     where company_id is null
       and deleted_at is null
       and boundary is null
       and center_lat is not null
       and center_lng is not null
       and section_id = (select id from public.sections where name_ar = 'أحياء حمص الغربية' and company_id is null limit 1)
  loop
    update public.neighborhoods
       set boundary = ST_Multi(ST_Buffer(ST_SetSRID(ST_MakePoint(v_rec.center_lng::double precision, v_rec.center_lat::double precision), 4326)::geography, 420, 'quad_segs=6')::geometry)::geography,
           boundary_source = 'imported',
           updated_at = now()
     where id = v_rec.id and boundary is null;
  end loop;
end $$;

-- 3) دمشق (أحياء رئيسية بحدود تقريبية أولية)
do $$
declare
  v_city uuid := pg_temp.ensure_city('دمشق');
  v_sec uuid := pg_temp.ensure_section(v_city, 'أحياء دمشق الرئيسية', 1);
begin
  perform pg_temp.seed_approx_nb(v_sec, 'المزة', 33.5015, 36.2565, 1100, 1);
  perform pg_temp.seed_approx_nb(v_sec, 'كفرسوسة', 33.4955, 36.2760, 950, 2);
  perform pg_temp.seed_approx_nb(v_sec, 'أبو رمانة', 33.5205, 36.2830, 650, 3);
  perform pg_temp.seed_approx_nb(v_sec, 'المالكي', 33.5165, 36.2720, 650, 4);
  perform pg_temp.seed_approx_nb(v_sec, 'المهاجرين', 33.5280, 36.2760, 750, 5);
  perform pg_temp.seed_approx_nb(v_sec, 'القصاع', 33.5175, 36.3185, 700, 6);
  perform pg_temp.seed_approx_nb(v_sec, 'باب توما', 33.5125, 36.3145, 500, 7);
  perform pg_temp.seed_approx_nb(v_sec, 'دمشق القديمة', 33.5110, 36.3065, 650, 8);
  perform pg_temp.seed_approx_nb(v_sec, 'الميدان', 33.4925, 36.3010, 900, 9);
  perform pg_temp.seed_approx_nb(v_sec, 'ركن الدين', 33.5385, 36.3045, 850, 10);
  perform pg_temp.seed_approx_nb(v_sec, 'برزة', 33.5505, 36.3185, 1000, 11);
  perform pg_temp.seed_approx_nb(v_sec, 'القابون', 33.5415, 36.3375, 950, 12);
  perform pg_temp.seed_approx_nb(v_sec, 'دمر', 33.5320, 36.2245, 1200, 13);
  perform pg_temp.seed_approx_nb(v_sec, 'الزاهرة', 33.4895, 36.3095, 700, 14);
  perform pg_temp.seed_approx_nb(v_sec, 'الشعلان', 33.5180, 36.2905, 450, 15);
end $$;

-- 4) حلب (أحياء رئيسية بحدود تقريبية أولية)
do $$
declare
  v_city uuid := pg_temp.ensure_city('حلب');
  v_sec uuid := pg_temp.ensure_section(v_city, 'أحياء حلب الرئيسية', 1);
begin
  perform pg_temp.seed_approx_nb(v_sec, 'حلب الجديدة', 36.2155, 37.0990, 1300, 1);
  perform pg_temp.seed_approx_nb(v_sec, 'الحمدانية', 36.1855, 37.1055, 1150, 2);
  perform pg_temp.seed_approx_nb(v_sec, 'الشهباء', 36.2145, 37.1310, 850, 3);
  perform pg_temp.seed_approx_nb(v_sec, 'العزيزية', 36.2085, 37.1525, 650, 4);
  perform pg_temp.seed_approx_nb(v_sec, 'الجميلية', 36.2025, 37.1455, 600, 5);
  perform pg_temp.seed_approx_nb(v_sec, 'السريان', 36.2115, 37.1435, 600, 6);
  perform pg_temp.seed_approx_nb(v_sec, 'الموكامبو', 36.2175, 37.1225, 650, 7);
  perform pg_temp.seed_approx_nb(v_sec, 'صلاح الدين', 36.1865, 37.1335, 850, 8);
  perform pg_temp.seed_approx_nb(v_sec, 'سيف الدولة', 36.1885, 37.1210, 800, 9);
  perform pg_temp.seed_approx_nb(v_sec, 'الفرقان', 36.2080, 37.1205, 800, 10);
  perform pg_temp.seed_approx_nb(v_sec, 'حلب القديمة', 36.1995, 37.1620, 850, 11);
  perform pg_temp.seed_approx_nb(v_sec, 'باب النيرب', 36.1915, 37.1755, 750, 12);
  perform pg_temp.seed_approx_nb(v_sec, 'الصاخور', 36.2170, 37.1910, 900, 13);
end $$;

-- 5) طرطوس (أحياء رئيسية بحدود تقريبية أولية)
do $$
declare
  v_city uuid := pg_temp.ensure_city('طرطوس');
  v_sec uuid := pg_temp.ensure_section(v_city, 'أحياء طرطوس الرئيسية', 1);
begin
  perform pg_temp.seed_approx_nb(v_sec, 'المشبكة', 34.8925, 35.8870, 600, 1);
  perform pg_temp.seed_approx_nb(v_sec, 'الحمرات', 34.8965, 35.8935, 650, 2);
  perform pg_temp.seed_approx_nb(v_sec, 'الغمقة الغربية', 34.8810, 35.8895, 700, 3);
  perform pg_temp.seed_approx_nb(v_sec, 'الغمقة الشرقية', 34.8810, 35.9015, 750, 4);
  perform pg_temp.seed_approx_nb(v_sec, 'الميناء', 34.9015, 35.8765, 650, 5);
  perform pg_temp.seed_approx_nb(v_sec, 'الرمل', 34.8725, 35.8890, 700, 6);
  perform pg_temp.seed_approx_nb(v_sec, 'الإنشاءات', 34.8885, 35.8960, 600, 7);
  perform pg_temp.seed_approx_nb(v_sec, 'القصور', 34.8940, 35.8815, 550, 8);
  perform pg_temp.seed_approx_nb(v_sec, 'الكرامة', 34.8845, 35.8825, 550, 9);
  perform pg_temp.seed_approx_nb(v_sec, 'بانياس - مركز', 35.1820, 35.9485, 1100, 10);
  perform pg_temp.seed_approx_nb(v_sec, 'صافيتا - مركز', 34.8205, 36.1180, 1100, 11);
  perform pg_temp.seed_approx_nb(v_sec, 'الدريكيش - مركز', 34.8955, 36.1325, 950, 12);
end $$;

commit;
