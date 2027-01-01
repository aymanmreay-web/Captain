-- Captain كابتن — 0019: رسم الأحياء الظاهرة فقط في لقطات Google Maps الـ 7 وترك الباقي بدون حدود (NULL)
-- الأحياء غير الظاهرة في الصور تبقى boundary = NULL لتظهر مميزة بشارة «بلا حدود» في لوحة الإدارة.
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

-- 1) تصفير كل حدود حمص الشرقية أولاً: الأحياء غير الموجودة في الصور ستبقى NULL
update public.neighborhoods
   set boundary = null, updated_at = now()
 where company_id is null
   and section_id = (select id from public.sections where name_ar = 'أحياء حمص الشرقية' and company_id is null limit 1);

-- تفعيل حمص القديمة كحي متفرع
update public.neighborhoods
   set is_branching = true, updated_at = now()
 where company_id is null and name_ar = 'حمص القديمة';

-- ربط بني سباعي وجمال الدين داخل حمص القديمة (كما يظهران في صورتي حمص القديمة)
update public.neighborhoods
   set parent_neighborhood_id = (select id from public.neighborhoods where name_ar = 'حمص القديمة' and company_id is null limit 1),
       updated_at = now()
 where company_id is null
   and name_ar in ('بني سباعي', 'جمال الدين')
   and section_id = (select id from public.sections where name_ar = 'أحياء حمص الشرقية' and company_id is null limit 1);

-- 2) الأحياء الأساسية الظاهرة بوضوح في الصور المرفقة فقط (بدون تداخل):

-- حمص القديمة (القلب التاريخي بين القلعة، باب هود، الحميدية، كعب الأحبار، الأبرار)
select pg_temp.set_nb_poly('حمص القديمة', '[
  [36.7115,34.7232],[36.7105,34.7282],[36.7138,34.7322],[36.7195,34.7332],
  [36.7252,34.7322],[36.7278,34.7292],[36.7268,34.7242],[36.7222,34.7225],
  [36.7165,34.7228],[36.7115,34.7232]
]');

-- الخالدية
select pg_temp.set_nb_poly('الخالدية', '[
  [36.7125,34.7355],[36.7128,34.7495],[36.7205,34.7495],[36.7235,34.7410],
  [36.7230,34.7365],[36.7165,34.7350],[36.7125,34.7355]
]');

-- البياضة
select pg_temp.set_nb_poly('البياضة', '[
  [36.7205,34.7495],[36.7205,34.7565],[36.7345,34.7565],[36.7345,34.7430],
  [36.7235,34.7410],[36.7205,34.7495]
]');

-- دير بعلبة (شمالي وجنوبي)
select pg_temp.set_nb_poly('دير بعلبة', '[
  [36.7345,34.7405],[36.7345,34.7655],[36.7580,34.7655],[36.7660,34.7510],
  [36.7600,34.7395],[36.7345,34.7405]
]');

-- السبيل
select pg_temp.set_nb_poly('السبيل', '[
  [36.7230,34.7365],[36.7235,34.7410],[36.7345,34.7430],[36.7355,34.7330],
  [36.7265,34.7320],[36.7230,34.7365]
]');

-- كرم شمشم
select pg_temp.set_nb_poly('كرم شمشم', '[
  [36.7165,34.7350],[36.7230,34.7365],[36.7265,34.7320],[36.7248,34.7322],
  [36.7185,34.7332],[36.7165,34.7350]
]');

-- العباسية - المهاجرين
select pg_temp.set_nb_poly('العباسية - المهاجرين', '[
  [36.7345,34.7310],[36.7345,34.7405],[36.7585,34.7395],[36.7585,34.7300],
  [36.7345,34.7310]
]');

-- الزهراء
select pg_temp.set_nb_poly('الزهراء', '[
  [36.7278,34.7245],[36.7278,34.7320],[36.7345,34.7310],[36.7565,34.7300],
  [36.7565,34.7185],[36.7355,34.7175],[36.7285,34.7185],[36.7278,34.7245]
]');

-- جب الجندلي
select pg_temp.set_nb_poly('جب الجندلي', '[
  [36.7248,34.7322],[36.7278,34.7320],[36.7285,34.7185],[36.7222,34.7222],
  [36.7270,34.7245],[36.7248,34.7322]
]');

-- باب السباع (يشمل محيط قلعة حمص وجنوب الأبرار كما في الصورة الأخيرة)
select pg_temp.set_nb_poly('باب السباع', '[
  [36.7115,34.7195],[36.7115,34.7235],[36.7225,34.7225],[36.7225,34.7185],
  [36.7115,34.7195]
]');

-- حي الخضر
select pg_temp.set_nb_poly('حي الخضر', '[
  [36.7122,34.7135],[36.7125,34.7195],[36.7195,34.7188],[36.7192,34.7135],
  [36.7122,34.7135]
]');

-- كرم الزيتون
select pg_temp.set_nb_poly('كرم الزيتون', '[
  [36.7240,34.7075],[36.7240,34.7175],[36.7355,34.7175],[36.7355,34.7075],
  [36.7240,34.7075]
]');

-- الأرمن
select pg_temp.set_nb_poly('الأرمن', '[
  [36.7355,34.6960],[36.7355,34.7185],[36.7520,34.7185],[36.7505,34.7030],
  [36.7425,34.6955],[36.7355,34.6960]
]');

-- كرم اللوز
select pg_temp.set_nb_poly('كرم اللوز', '[
  [36.7185,34.7075],[36.7185,34.7175],[36.7240,34.7175],[36.7240,34.7075],
  [36.7185,34.7075]
]');

-- عكرمة
select pg_temp.set_nb_poly('عكرمة', '[
  [36.7120,34.7065],[36.7120,34.7135],[36.7195,34.7135],[36.7195,34.7065],
  [36.7120,34.7065]
]');

-- ضاحية الوليد
select pg_temp.set_nb_poly('ضاحية الوليد', '[
  [36.7118,34.6965],[36.7120,34.7065],[36.7215,34.7065],[36.7215,34.6958],
  [36.7118,34.6965]
]');

-- وادي الذهب
select pg_temp.set_nb_poly('وادي الذهب', '[
  [36.7215,34.6950],[36.7215,34.7075],[36.7355,34.7075],[36.7355,34.6938],
  [36.7215,34.6950]
]');

-- 3) الأحياء الفرعية الظاهرة بوضوح داخل «حمص القديمة» في الصورة الجديدة والسابقة فقط:
select pg_temp.set_nb_poly('الورشة', '[
  [36.7175,34.7282],[36.7175,34.7318],[36.7245,34.7318],[36.7245,34.7282],[36.7175,34.7282]
]', 'حمص القديمة');

select pg_temp.set_nb_poly('باب الدريب', '[
  [36.7210,34.7240],[36.7210,34.7285],[36.7272,34.7285],[36.7272,34.7240],[36.7210,34.7240]
]', 'حمص القديمة');

select pg_temp.set_nb_poly('بني سباعي', '[
  [36.7145,34.7262],[36.7145,34.7295],[36.7185,34.7295],[36.7185,34.7262],[36.7145,34.7262]
]', 'حمص القديمة');

select pg_temp.set_nb_poly('بستان الديوان', '[
  [36.7152,34.7235],[36.7152,34.7265],[36.7212,34.7265],[36.7212,34.7235],[36.7152,34.7235]
]', 'حمص القديمة');

select pg_temp.set_nb_poly('باب هود', '[
  [36.7105,34.7252],[36.7105,34.7298],[36.7152,34.7298],[36.7152,34.7252],[36.7105,34.7252]
]', 'حمص القديمة');

select pg_temp.set_nb_poly('باب تدمر', '[
  [36.7240,34.7292],[36.7240,34.7328],[36.7278,34.7328],[36.7278,34.7292],[36.7240,34.7292]
]', 'حمص القديمة');

select pg_temp.set_nb_poly('جمال الدين', '[
  [36.7212,34.7245],[36.7212,34.7275],[36.7242,34.7275],[36.7242,34.7245],[36.7212,34.7245]
]', 'حمص القديمة');

select pg_temp.set_nb_poly('الحميدية', '[
  [36.7138,34.7295],[36.7138,34.7332],[36.7185,34.7332],[36.7185,34.7295],[36.7138,34.7295]
]', 'حمص القديمة');

-- الأحياء التالية غير ظاهرة في الصور المرفقة وتبقى عمداً WITHOUT BOUNDARY (boundary = NULL):
-- النزهة، العدوية، عشيرة، النازحين، المريجة، باب التركمان، وادي السايح، الصفصافة،
-- ضهر المغارة، الفاخورة، العصياتي، سوق الحشيش، الصليبة، باب المسدود، سوق الناعورة، تحت المئذنتين، الكثيب.

commit;
