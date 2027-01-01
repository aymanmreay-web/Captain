-- Captain كابتن — 0026: إضافة أقسام وأحياء جميع محافظات سوريا الـ 14 إلى القاعدة المرجعية
-- تنبيه صارم: لا يلمس هذا الملف «أحياء حمص الشرقية» إطلاقاً، ولا يستبدل أي حي أو حدود موجودة مسبقاً.
begin;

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

create or replace function pg_temp.ensure_nb(
  p_sec uuid, p_name text, p_lat double precision, p_lng double precision, p_ord int default 0
) returns void
language plpgsql as $$
begin
  if exists (
    select 1 from public.neighborhoods
     where section_id = p_sec and name_ar = p_name and company_id is null and parent_neighborhood_id is null and deleted_at is null
  ) then
    return;
  end if;
  insert into public.neighborhoods (company_id, section_id, name_ar, center_lat, center_lng, sort_order)
  values (null, p_sec, p_name, p_lat, p_lng, p_ord);
end $$;

-- 1) دمشق
do $$
declare c uuid := pg_temp.ensure_city('دمشق'); s uuid := pg_temp.ensure_section(c,'أحياء دمشق الرئيسية',1);
begin
  perform pg_temp.ensure_nb(s,'المزة',33.5015,36.2565,1);
  perform pg_temp.ensure_nb(s,'كفرسوسة',33.4955,36.2760,2);
  perform pg_temp.ensure_nb(s,'أبو رمانة',33.5205,36.2830,3);
  perform pg_temp.ensure_nb(s,'المالكي',33.5165,36.2720,4);
  perform pg_temp.ensure_nb(s,'المهاجرين',33.5280,36.2760,5);
  perform pg_temp.ensure_nb(s,'الشعلان',33.5180,36.2905,6);
  perform pg_temp.ensure_nb(s,'القصاع',33.5175,36.3185,7);
  perform pg_temp.ensure_nb(s,'باب توما',33.5125,36.3145,8);
  perform pg_temp.ensure_nb(s,'دمشق القديمة',33.5110,36.3065,9);
  perform pg_temp.ensure_nb(s,'الميدان',33.4925,36.3010,10);
  perform pg_temp.ensure_nb(s,'ركن الدين',33.5385,36.3045,11);
  perform pg_temp.ensure_nb(s,'برزة',33.5505,36.3185,12);
  perform pg_temp.ensure_nb(s,'القابون',33.5415,36.3375,13);
  perform pg_temp.ensure_nb(s,'دمر',33.5320,36.2245,14);
  perform pg_temp.ensure_nb(s,'الزاهرة',33.4895,36.3095,15);
  perform pg_temp.ensure_nb(s,'القدم',33.4740,36.2865,16);
  perform pg_temp.ensure_nb(s,'جوبر',33.5260,36.3325,17);
end $$;

-- 2) ريف دمشق
do $$
declare c uuid := pg_temp.ensure_city('ريف دمشق'); s uuid := pg_temp.ensure_section(c,'مناطق ريف دمشق',1);
begin
  perform pg_temp.ensure_nb(s,'جرمانا',33.4867,36.3489,1);
  perform pg_temp.ensure_nb(s,'صحنايا',33.4275,36.2385,2);
  perform pg_temp.ensure_nb(s,'قدسيا',33.5475,36.2315,3);
  perform pg_temp.ensure_nb(s,'ضاحية قدسيا',33.5565,36.2240,4);
  perform pg_temp.ensure_nb(s,'دوما',33.5718,36.4027,5);
  perform pg_temp.ensure_nb(s,'حرستا',33.5585,36.3650,6);
  perform pg_temp.ensure_nb(s,'التل',33.6115,36.3110,7);
  perform pg_temp.ensure_nb(s,'النبك',34.0225,36.7275,8);
  perform pg_temp.ensure_nb(s,'يبرود',33.9685,36.6575,9);
  perform pg_temp.ensure_nb(s,'القطيفة',33.7385,36.6010,10);
  perform pg_temp.ensure_nb(s,'الزبداني',33.7245,36.1010,11);
  perform pg_temp.ensure_nb(s,'قطنا',33.4375,36.0790,12);
  perform pg_temp.ensure_nb(s,'الكسوة',33.3610,36.2455,13);
  perform pg_temp.ensure_nb(s,'سقبا',33.5160,36.3755,14);
  perform pg_temp.ensure_nb(s,'داريا',33.4585,36.2375,15);
end $$;

-- 3) حلب
do $$
declare c uuid := pg_temp.ensure_city('حلب'); s uuid := pg_temp.ensure_section(c,'أحياء حلب الرئيسية',1);
begin
  perform pg_temp.ensure_nb(s,'حلب الجديدة',36.2155,37.0990,1);
  perform pg_temp.ensure_nb(s,'الحمدانية',36.1855,37.1055,2);
  perform pg_temp.ensure_nb(s,'الشهباء',36.2145,37.1310,3);
  perform pg_temp.ensure_nb(s,'العزيزية',36.2085,37.1525,4);
  perform pg_temp.ensure_nb(s,'الجميلية',36.2025,37.1455,5);
  perform pg_temp.ensure_nb(s,'السريان',36.2115,37.1435,6);
  perform pg_temp.ensure_nb(s,'الموكامبو',36.2175,37.1225,7);
  perform pg_temp.ensure_nb(s,'صلاح الدين',36.1865,37.1335,8);
  perform pg_temp.ensure_nb(s,'سيف الدولة',36.1885,37.1210,9);
  perform pg_temp.ensure_nb(s,'الفرقان',36.2080,37.1205,10);
  perform pg_temp.ensure_nb(s,'حلب القديمة',36.1995,37.1620,11);
  perform pg_temp.ensure_nb(s,'باب النيرب',36.1915,37.1755,12);
  perform pg_temp.ensure_nb(s,'الصاخور',36.2170,37.1910,13);
  perform pg_temp.ensure_nb(s,'السفيرة',36.0770,37.3725,14);
  perform pg_temp.ensure_nb(s,'الباب',36.3705,37.5155,15);
  perform pg_temp.ensure_nb(s,'منبج',36.5280,37.9545,16);
end $$;

-- 4) حماة
do $$
declare c uuid := pg_temp.ensure_city('حماة'); s uuid := pg_temp.ensure_section(c,'أحياء حماة الرئيسية',1);
begin
  perform pg_temp.ensure_nb(s,'الحاضر',35.1400,36.7560,1);
  perform pg_temp.ensure_nb(s,'السوق',35.1345,36.7530,2);
  perform pg_temp.ensure_nb(s,'القصور',35.1305,36.7435,3);
  perform pg_temp.ensure_nb(s,'غرب المشتل',35.1380,36.7330,4);
  perform pg_temp.ensure_nb(s,'جنوب الملعب',35.1180,36.7460,5);
  perform pg_temp.ensure_nb(s,'طريق حلب',35.1455,36.7450,6);
  perform pg_temp.ensure_nb(s,'البعث',35.1250,36.7590,7);
  perform pg_temp.ensure_nb(s,'الكرامة',35.1365,36.7685,8);
  perform pg_temp.ensure_nb(s,'سلمية',35.0110,37.0530,9);
  perform pg_temp.ensure_nb(s,'مصياف',35.0650,36.3405,10);
  perform pg_temp.ensure_nb(s,'محردة',35.2490,36.5780,11);
  perform pg_temp.ensure_nb(s,'السقيلبية',35.3670,36.3940,12);
end $$;

-- 5) اللاذقية
do $$
declare c uuid := pg_temp.ensure_city('اللاذقية'); s uuid := pg_temp.ensure_section(c,'أحياء اللاذقية الرئيسية',1);
begin
  perform pg_temp.ensure_nb(s,'الزراعة',35.5330,35.8045,1);
  perform pg_temp.ensure_nb(s,'الأميركان',35.5245,35.7860,2);
  perform pg_temp.ensure_nb(s,'الصليبة',35.5180,35.7830,3);
  perform pg_temp.ensure_nb(s,'الشيخ ضاهر',35.5210,35.7920,4);
  perform pg_temp.ensure_nb(s,'الرمل الشمالي',35.5450,35.7865,5);
  perform pg_temp.ensure_nb(s,'الرمل الجنوبي',35.5075,35.7960,6);
  perform pg_temp.ensure_nb(s,'المشروع العاشر',35.5385,35.8095,7);
  perform pg_temp.ensure_nb(s,'دعتور',35.5415,35.8225,8);
  perform pg_temp.ensure_nb(s,'جبلة',35.3620,35.9270,9);
  perform pg_temp.ensure_nb(s,'القرداحة',35.4570,36.0590,10);
  perform pg_temp.ensure_nb(s,'الحفة',35.5960,36.0310,11);
end $$;

-- 6) طرطوس
do $$
declare c uuid := pg_temp.ensure_city('طرطوس'); s uuid := pg_temp.ensure_section(c,'أحياء طرطوس الرئيسية',1);
begin
  perform pg_temp.ensure_nb(s,'المشبكة',34.8925,35.8870,1);
  perform pg_temp.ensure_nb(s,'الحمرات',34.8965,35.8935,2);
  perform pg_temp.ensure_nb(s,'الغمقة الغربية',34.8810,35.8895,3);
  perform pg_temp.ensure_nb(s,'الغمقة الشرقية',34.8810,35.9015,4);
  perform pg_temp.ensure_nb(s,'الميناء',34.9015,35.8765,5);
  perform pg_temp.ensure_nb(s,'الرمل',34.8725,35.8890,6);
  perform pg_temp.ensure_nb(s,'الإنشاءات',34.8885,35.8960,7);
  perform pg_temp.ensure_nb(s,'القصور',34.8940,35.8815,8);
  perform pg_temp.ensure_nb(s,'الكرامة',34.8845,35.8825,9);
  perform pg_temp.ensure_nb(s,'بانياس - مركز',35.1820,35.9485,10);
  perform pg_temp.ensure_nb(s,'صافيتا - مركز',34.8205,36.1180,11);
  perform pg_temp.ensure_nb(s,'الدريكيش - مركز',34.8955,36.1325,12);
end $$;

-- 7) إدلب
do $$
declare c uuid := pg_temp.ensure_city('إدلب'); s uuid := pg_temp.ensure_section(c,'أحياء ومناطق إدلب',1);
begin
  perform pg_temp.ensure_nb(s,'القصور',35.9325,36.6250,1);
  perform pg_temp.ensure_nb(s,'الجلاء',35.9300,36.6380,2);
  perform pg_temp.ensure_nb(s,'الجامعة',35.9360,36.6185,3);
  perform pg_temp.ensure_nb(s,'الثورة',35.9255,36.6350,4);
  perform pg_temp.ensure_nb(s,'معرة النعمان',35.6470,36.6745,5);
  perform pg_temp.ensure_nb(s,'أريحا',35.8140,36.6095,6);
  perform pg_temp.ensure_nb(s,'جسر الشغور',35.8145,36.3205,7);
  perform pg_temp.ensure_nb(s,'سرمدا',36.1830,36.7270,8);
end $$;

-- 8) دير الزور
do $$
declare c uuid := pg_temp.ensure_city('دير الزور'); s uuid := pg_temp.ensure_section(c,'أحياء ومناطق دير الزور',1);
begin
  perform pg_temp.ensure_nb(s,'الجورة',35.3445,40.1230,1);
  perform pg_temp.ensure_nb(s,'القصور',35.3355,40.1260,2);
  perform pg_temp.ensure_nb(s,'الموظفين',35.3410,40.1330,3);
  perform pg_temp.ensure_nb(s,'الحميدية',35.3340,40.1450,4);
  perform pg_temp.ensure_nb(s,'الميادين',35.0170,40.4510,5);
  perform pg_temp.ensure_nb(s,'البوكمال',34.4510,40.9185,6);
end $$;

-- 9) الرقة
do $$
declare c uuid := pg_temp.ensure_city('الرقة'); s uuid := pg_temp.ensure_section(c,'أحياء ومناطق الرقة',1);
begin
  perform pg_temp.ensure_nb(s,'المشلب',35.9480,39.0355,1);
  perform pg_temp.ensure_nb(s,'الرميلة',35.9615,39.0185,2);
  perform pg_temp.ensure_nb(s,'الدرعية',35.9550,38.9965,3);
  perform pg_temp.ensure_nb(s,'الأمين',35.9520,39.0105,4);
  perform pg_temp.ensure_nb(s,'الطبقة',35.8330,38.5480,5);
  perform pg_temp.ensure_nb(s,'تل أبيض',36.6975,38.9565,6);
end $$;

-- 10) الحسكة
do $$
declare c uuid := pg_temp.ensure_city('الحسكة'); s uuid := pg_temp.ensure_section(c,'أحياء ومناطق الحسكة',1);
begin
  perform pg_temp.ensure_nb(s,'النشوة',36.4945,40.7310,1);
  perform pg_temp.ensure_nb(s,'غويران',36.4895,40.7520,2);
  perform pg_temp.ensure_nb(s,'الصالحية',36.5095,40.7535,3);
  perform pg_temp.ensure_nb(s,'المفتي',36.5130,40.7420,4);
  perform pg_temp.ensure_nb(s,'القامشلي',37.0525,41.2275,5);
  perform pg_temp.ensure_nb(s,'المالكية',37.1775,42.1380,6);
  perform pg_temp.ensure_nb(s,'رأس العين',36.8505,40.0705,7);
end $$;

-- 11) درعا
do $$
declare c uuid := pg_temp.ensure_city('درعا'); s uuid := pg_temp.ensure_section(c,'أحياء ومناطق درعا',1);
begin
  perform pg_temp.ensure_nb(s,'درعا المحطة',32.6255,36.1055,1);
  perform pg_temp.ensure_nb(s,'درعا البلد',32.6120,36.1015,2);
  perform pg_temp.ensure_nb(s,'المطار',32.6215,36.1180,3);
  perform pg_temp.ensure_nb(s,'الكاشف',32.6315,36.1105,4);
  perform pg_temp.ensure_nb(s,'إزرع',32.8705,36.2560,5);
  perform pg_temp.ensure_nb(s,'نوى',32.8905,36.0395,6);
  perform pg_temp.ensure_nb(s,'الصنمين',33.0715,36.1835,7);
end $$;

-- 12) السويداء
do $$
declare c uuid := pg_temp.ensure_city('السويداء'); s uuid := pg_temp.ensure_section(c,'أحياء ومناطق السويداء',1);
begin
  perform pg_temp.ensure_nb(s,'السويداء المركز',32.7089,36.5695,1);
  perform pg_temp.ensure_nb(s,'طريق قنوات',32.7250,36.5840,2);
  perform pg_temp.ensure_nb(s,'الجلاء',32.7040,36.5600,3);
  perform pg_temp.ensure_nb(s,'شهبا',32.8555,36.6290,4);
  perform pg_temp.ensure_nb(s,'صلخد',32.4920,36.7115,5);
end $$;

-- 13) القنيطرة
do $$
declare c uuid := pg_temp.ensure_city('القنيطرة'); s uuid := pg_temp.ensure_section(c,'مناطق القنيطرة',1);
begin
  perform pg_temp.ensure_nb(s,'خان أرنبة',33.1850,35.8930,1);
  perform pg_temp.ensure_nb(s,'مدينة البعث',33.1755,35.8620,2);
  perform pg_temp.ensure_nb(s,'جباثا الخشب',33.2240,35.8295,3);
  perform pg_temp.ensure_nb(s,'رفيد',32.9765,35.8950,4);
end $$;

commit;
