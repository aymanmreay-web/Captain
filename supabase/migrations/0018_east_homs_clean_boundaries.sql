-- Captain كابتن — 0018: إعادة رسم حدود أحياء حمص الشرقية بشكل نظيف ومنظم بلا تداخل
-- مبنية على الإحداثيات الحقيقية من OpenStreetMap ولقطات Google Maps المرفقة (M5، Ring Rd، D48، الجلاء، الميدان، N3، المسعودي، القاهرة)
-- يضمن هذا الملف رياضياً:
--   1) صفر تداخل بين جميع الأحياء الأساسية (ST_Difference تلقائي).
--   2) احتواء كامل لأحياء «حمص القديمة» الفرعية داخل حدودها (ST_Intersection تلقائي).
--   3) تفعيل «حمص القديمة» كحي متفرع (is_branching = true).
begin;

create or replace function pg_temp.set_nb_poly(
  p_name text,
  p_ring jsonb,
  p_parent_name text default null,
  p_source text default 'manual'
) returns void
language plpgsql as $$
declare
  v_id uuid;
  v_parent_id uuid;
  v_geom geometry;
  v_parent_geom geometry;
  v_existing geometry;
  v_sec uuid;
begin
  select id into v_sec from public.sections where name_ar = 'أحياء حمص الشرقية' and company_id is null limit 1;
  if v_sec is null then return; end if;

  if p_parent_name is not null then
    select id, boundary::geometry into v_parent_id, v_parent_geom
      from public.neighborhoods
     where name_ar = p_parent_name and company_id is null and deleted_at is null
     limit 1;
  end if;

  select id into v_id
    from public.neighborhoods
   where section_id = v_sec
     and name_ar = p_name
     and company_id is null
     and deleted_at is null
   limit 1;
  if v_id is null then return; end if;

  v_geom := ST_MakeValid(ST_SetSRID(ST_GeomFromGeoJSON(
    jsonb_build_object('type','Polygon','coordinates',jsonb_build_array(p_ring))::text
  ), 4326));

  -- Clip sub-neighborhood strictly inside parent
  if v_parent_geom is not null then
    v_geom := ST_MakeValid(ST_Intersection(v_geom, v_parent_geom));
  end if;

  -- Clip overlap against already-placed sibling neighborhoods at the same level
  select ST_Union(n.boundary::geometry) into v_existing
    from public.neighborhoods n
   where n.section_id = v_sec
     and n.id <> v_id
     and n.company_id is null
     and n.deleted_at is null
     and n.boundary is not null
     and n.parent_neighborhood_id is not distinct from v_parent_id
     and ST_Intersects(n.boundary::geometry, v_geom);

  if v_existing is not null then
    v_geom := ST_MakeValid(ST_Difference(v_geom, v_existing));
  end if;

  if ST_IsEmpty(v_geom) then return; end if;
  if ST_GeometryType(v_geom) = 'ST_Polygon' then v_geom := ST_Multi(v_geom); end if;
  if ST_GeometryType(v_geom) not in ('ST_Polygon','ST_MultiPolygon') then return; end if;

  update public.neighborhoods
     set boundary = v_geom::geography,
         boundary_source = p_source,
         center_lat = ST_Y(ST_Centroid(v_geom)),
         center_lng = ST_X(ST_Centroid(v_geom)),
         updated_at = now()
   where id = v_id;
end $$;

-- 1) تصفير الحدود القديمة المتداخلة في حمص الشرقية فقط قبل إعادة الرسم النظيف
update public.neighborhoods
   set boundary = null, updated_at = now()
 where company_id is null
   and section_id = (select id from public.sections where name_ar = 'أحياء حمص الشرقية' and company_id is null limit 1);

-- تفعيل حمص القديمة كحي متفرع
update public.neighborhoods
   set is_branching = true, updated_at = now()
 where company_id is null and name_ar = 'حمص القديمة';

-- 2) الأحياء الأساسية في حمص الشرقية (مرتبة بحيث تغطي الشريط الكامل من الشمال للجنوب بلا تداخل)

-- حمص القديمة (القلب التاريخي بين القلعة وباب هود والحميدية وكعب الأحبار)
select pg_temp.set_nb_poly('حمص القديمة', '[
  [36.7115,34.7235],[36.7108,34.7278],[36.7135,34.7318],[36.7185,34.7332],
  [36.7248,34.7322],[36.7278,34.7295],[36.7270,34.7245],[36.7222,34.7222],
  [36.7165,34.7228],[36.7115,34.7235]
]');

-- الخالدية (بين M5 غرباً والقاهرة/البياضة شرقاً وكرم شمشم جنوباً)
select pg_temp.set_nb_poly('الخالدية', '[
  [36.7125,34.7355],[36.7128,34.7495],[36.7205,34.7495],[36.7235,34.7410],
  [36.7230,34.7365],[36.7165,34.7350],[36.7125,34.7355]
]');

-- البياضة (شرق الخالدية، غرب Ring Rd، شمال D48/السبيل)
select pg_temp.set_nb_poly('البياضة', '[
  [36.7205,34.7495],[36.7205,34.7565],[36.7345,34.7565],[36.7345,34.7430],
  [36.7235,34.7410],[36.7205,34.7495]
]');

-- دير بعلبة (شمالي وجنوبي — شرق Ring Rd شمال العباسية والسبيل)
select pg_temp.set_nb_poly('دير بعلبة', '[
  [36.7345,34.7405],[36.7345,34.7655],[36.7580,34.7655],[36.7660,34.7510],
  [36.7600,34.7395],[36.7345,34.7405]
]');

-- السبيل (بين البياضة وD48 شمالاً، Ring Rd شرقاً، كرم شمشم غرباً، والزهراء جنوباً)
select pg_temp.set_nb_poly('السبيل', '[
  [36.7230,34.7365],[36.7235,34.7410],[36.7345,34.7430],[36.7355,34.7330],
  [36.7265,34.7320],[36.7230,34.7365]
]');

-- كرم شمشم (جنوب الخالدية، غرب السبيل، شمال حمص القديمة/المسعودي)
select pg_temp.set_nb_poly('كرم شمشم', '[
  [36.7165,34.7350],[36.7230,34.7365],[36.7265,34.7320],[36.7248,34.7322],
  [36.7185,34.7332],[36.7165,34.7350]
]');

-- العباسية - المهاجرين (شرق Ring Rd، جنوب دير بعلبة، شمال الزهراء)
select pg_temp.set_nb_poly('العباسية - المهاجرين', '[
  [36.7345,34.7310],[36.7345,34.7405],[36.7585,34.7395],[36.7585,34.7300],
  [36.7345,34.7310]
]');

-- الزهراء (شريط عريض يعبر Ring Rd شرق جب الجندلي وشمال كرم الزيتون)
select pg_temp.set_nb_poly('الزهراء', '[
  [36.7278,34.7245],[36.7278,34.7320],[36.7345,34.7310],[36.7565,34.7300],
  [36.7565,34.7185],[36.7355,34.7175],[36.7285,34.7185],[36.7278,34.7245]
]');

-- جب الجندلي (شرق حمص القديمة وجمال الدين، غرب الزهراء، شمال الجلاء/كرم الزيتون)
select pg_temp.set_nb_poly('جب الجندلي', '[
  [36.7248,34.7322],[36.7278,34.7320],[36.7285,34.7185],[36.7222,34.7222],
  [36.7270,34.7245],[36.7248,34.7322]
]');

-- باب السباع (مباشرة جنوب القلعة وحمص القديمة)
select pg_temp.set_nb_poly('باب السباع', '[
  [36.7125,34.7200],[36.7125,34.7235],[36.7222,34.7222],[36.7222,34.7190],
  [36.7125,34.7200]
]');

-- حي الخضر (جنوب باب السباع، شرق الميدان، شمال الوحدة)
select pg_temp.set_nb_poly('حي الخضر', '[
  [36.7122,34.7135],[36.7125,34.7200],[36.7195,34.7190],[36.7192,34.7135],
  [36.7122,34.7135]
]');

-- العدوية والمريجة (الحافة الجنوبية الشرقية المحاذية لحمص القديمة وباب السباع)
select pg_temp.set_nb_poly('المريجة', '[
  [36.7222,34.7190],[36.7222,34.7222],[36.7265,34.7222],[36.7265,34.7192],
  [36.7222,34.7190]
]');

select pg_temp.set_nb_poly('العدوية', '[
  [36.7195,34.7175],[36.7195,34.7205],[36.7255,34.7205],[36.7255,34.7175],
  [36.7195,34.7175]
]');

-- كرم الزيتون (جنوب الجلاء والزهراء، غرب Ring Rd/الأرمن، شرق كرم اللوز)
select pg_temp.set_nb_poly('كرم الزيتون', '[
  [36.7240,34.7075],[36.7240,34.7175],[36.7355,34.7175],[36.7355,34.7075],
  [36.7240,34.7075]
]');

-- الأرمن (شرق Ring Rd جنوب الزهراء وغرب فيروزه)
select pg_temp.set_nb_poly('الأرمن', '[
  [36.7355,34.6960],[36.7355,34.7185],[36.7520,34.7185],[36.7505,34.7030],
  [36.7425,34.6955],[36.7355,34.6960]
]');

-- كرم اللوز (غرب كرم الزيتون، شرق النزهة وعكرمة، شمال وادي الذهب)
select pg_temp.set_nb_poly('كرم اللوز', '[
  [36.7185,34.7075],[36.7185,34.7175],[36.7240,34.7175],[36.7240,34.7075],
  [36.7185,34.7075]
]');

-- النزهة (بين الخضر وعكرمة وكرم اللوز)
select pg_temp.set_nb_poly('النزهة', '[
  [36.7165,34.7115],[36.7165,34.7175],[36.7205,34.7175],[36.7205,34.7115],
  [36.7165,34.7115]
]');

-- عكرمة الجديدة (شرق M5 وجامعة حمص، شمال ضاحية الوليد)
select pg_temp.set_nb_poly('عكرمة', '[
  [36.7120,34.7065],[36.7120,34.7135],[36.7195,34.7135],[36.7195,34.7065],
  [36.7120,34.7065]
]');

-- ضاحية الوليد (بين M5 غرباً وN3 جنوباً وعكرمة شمالاً ووادي الذهب شرقاً)
select pg_temp.set_nb_poly('ضاحية الوليد', '[
  [36.7118,34.6965],[36.7120,34.7065],[36.7215,34.7065],[36.7215,34.6958],
  [36.7118,34.6965]
]');

-- وادي الذهب (المربع الجنوبي الكبير بين ضاحية الوليد وN3 وRing Rd)
select pg_temp.set_nb_poly('وادي الذهب', '[
  [36.7215,34.6950],[36.7215,34.7075],[36.7355,34.7075],[36.7355,34.6938],
  [36.7215,34.6950]
]');

-- عشيرة (شريط صغير غرب عكرمة/الخضر)
select pg_temp.set_nb_poly('عشيرة', '[
  [36.7095,34.7125],[36.7095,34.7165],[36.7125,34.7165],[36.7125,34.7125],
  [36.7095,34.7125]
]');

-- بني سباعي وجمال الدين (وفق لقطتي Google Maps داخل/محاذاة حمص القديمة)
select pg_temp.set_nb_poly('بني سباعي', '[
  [36.7145,34.7250],[36.7145,34.7285],[36.7195,34.7285],[36.7195,34.7250],
  [36.7145,34.7250]
]');

select pg_temp.set_nb_poly('جمال الدين', '[
  [36.7195,34.7245],[36.7195,34.7285],[36.7245,34.7285],[36.7245,34.7245],
  [36.7195,34.7245]
]');

-- النازحين (الحد الجنوبي الشرقي بمحاذاة وادي الذهب والأرمن)
select pg_temp.set_nb_poly('النازحين', '[
  [36.7355,34.6915],[36.7355,34.6960],[36.7425,34.6955],[36.7425,34.6915],
  [36.7355,34.6915]
]');

-- 3) الأحياء الفرعية الأساسية داخل حمص القديمة (تُقص تلقائياً داخل حدود حمص القديمة)
select pg_temp.set_nb_poly('الحميدية', '[
  [36.7145,34.7290],[36.7145,34.7332],[36.7225,34.7332],[36.7225,34.7290],[36.7145,34.7290]
]', 'حمص القديمة');

select pg_temp.set_nb_poly('باب تدمر', '[
  [36.7225,34.7285],[36.7225,34.7325],[36.7278,34.7325],[36.7278,34.7285],[36.7225,34.7285]
]', 'حمص القديمة');

select pg_temp.set_nb_poly('باب هود', '[
  [36.7108,34.7255],[36.7108,34.7292],[36.7155,34.7292],[36.7155,34.7255],[36.7108,34.7255]
]', 'حمص القديمة');

select pg_temp.set_nb_poly('باب الدريب', '[
  [36.7220,34.7240],[36.7220,34.7285],[36.7275,34.7285],[36.7275,34.7240],[36.7220,34.7240]
]', 'حمص القديمة');

select pg_temp.set_nb_poly('الورشة', '[
  [36.7155,34.7265],[36.7155,34.7295],[36.7225,34.7295],[36.7225,34.7265],[36.7155,34.7265]
]', 'حمص القديمة');

select pg_temp.set_nb_poly('بستان الديوان', '[
  [36.7155,34.7235],[36.7155,34.7265],[36.7220,34.7265],[36.7220,34.7235],[36.7155,34.7235]
]', 'حمص القديمة');

select pg_temp.set_nb_poly('باب التركمان', '[
  [36.7108,34.7228],[36.7108,34.7255],[36.7155,34.7255],[36.7155,34.7228],[36.7108,34.7228]
]', 'حمص القديمة');

commit;
