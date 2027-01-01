-- fix_bayada_real_pins.sql
-- استبدال دبابيس «خط البياضة» الوهمية بالإحداثيات الحقيقية الدقيقة الـ 37 من خرائط Google.
-- يربط كل عميل تلقائياً بالحي الفعلي عبر ST_Covers ولا يمس أي حدود أحياء.

do $$
declare
  v_company_id uuid;
  v_created_by uuid;
  v_category_id uuid;
  v_row record;
  v_nb_id uuid;
  v_deleted int := 0;
  v_inserted int := 0;
begin
  select id into v_company_id
  from public.companies
  where status = 'active'
  order by created_at asc
  limit 1;

  if v_company_id is null then
    raise exception 'لا توجد شركة نشطة في public.companies';
  end if;

  select id into v_created_by
  from public.profiles
  where company_id = v_company_id
  order by created_at asc
  limit 1;

  if v_created_by is null then
    select id into v_created_by from auth.users order by created_at asc limit 1;
  end if;

  select id into v_category_id
  from public.customer_categories
  where company_id = v_company_id
  order by created_at asc
  limit 1;

  if v_category_id is null then
    insert into public.customer_categories (company_id, name_ar, created_by)
    values (v_company_id, 'بقالة / متجر', v_created_by)
    returning id into v_category_id;
  end if;

  -- 1) إزالة عملاء خط البياضة السابقين فقط
  delete from public.customers
  where company_id = v_company_id
    and (notes like 'خط البياضة |%' or notes like 'خط البياضة الحقيقي |%');
  get diagnostics v_deleted = row_count;

  -- 2) إدخال الـ 37 موقعاً حقيقياً المطابقة لخرائط Google
  for v_row in
    select * from (values
      (1,  'بقاليه التوفير',             34.7449820, 36.7270830),
      (2,  'سنتر الرحمة',                34.7506890, 36.7413260),
      (3,  'جملة وسام الطالب رقمو معي',  34.7505410, 36.7407300),
      (4,  'الاطرش',                     34.7491210, 36.7384850),
      (5,  'بياع اللبن',                 34.7398170, 36.7249610),
      (6,  'هايبر / سنتر طيبة',          34.7418440, 36.7231950),
      (7,  'اب عرب الشارع العريض',       34.7485320, 36.7304190),
      (8,  'جنيد العطاء VVV',            34.7436670, 36.7299440),
      (9,  'الزيتوني',                   34.7466770, 36.7313790),
      (10, 'زبوني مقابل الحافظ',         34.7451780, 36.7261990),
      (11, 'طارق',                       34.7436690, 36.7279060),
      (12, 'السلامة VVIP',               34.7460380, 36.7267680),
      (13, 'اب شاكر',                    34.7461720, 36.7267910),
      (14, 'طيبة VIP',                   34.7461410, 36.7259160),
      (15, 'ضيافة الماهر',               34.7454350, 36.7238410),
      (16, 'ابو وليد',                   34.7452970, 36.7244870),
      (17, 'النور',                      34.7446190, 36.7243540),
      (18, 'نقطة غير مسماة (1)',         34.7434280, 36.7244190),
      (19, 'نقطة غير مسماة (2)',         34.7440270, 36.7236820),
      (20, 'ابو ايمن',                   34.7442920, 36.7238650),
      (21, 'ماهر',                       34.7429700, 36.7237090),
      (22, 'نقطة غير مسماة (3)',         34.7448250, 36.7246860),
      (23, 'نقطة غير مسماة (4)',         34.7441630, 36.7247260),
      (24, 'ابو حسين مهم',               34.7436750, 36.7250600),
      (25, 'الخالدية',                   34.7433940, 36.7254400),
      (26, 'اطلب تجد',                   34.7424620, 36.7239920),
      (27, 'الهلال شب بالدوام',          34.7422860, 36.7247220),
      (28, 'مؤيد القش',                  34.7438330, 36.7243890),
      (29, 'نقطة غير مسماة (5)',         34.7439720, 36.7246390),
      (30, 'ميني ماركت الشامي',          34.7436640, 36.7247790),
      (31, 'ما بياخد',                   34.7431810, 36.7249770),
      (32, 'زبون وحش',                   34.7428460, 36.7248520),
      (33, 'اتمشلي',                     34.7417480, 36.7238150),
      (34, 'نقطة غير مسماة (6)',         34.7416130, 36.7254810),
      (35, 'نقطة غير مسماة (7)',         34.7413610, 36.7255560),
      (36, 'نقطة غير مسماة (8)',         34.7418550, 36.7255090),
      (37, 'حمص (Mosque PPVH+C3W)',      34.7435757, 36.7276270)
    ) as t(num, cust_name, lat, lng)
  loop
    select id into v_nb_id
    from public.neighborhoods
    where company_id is null
      and deleted_at is null
      and boundary is not null
      and ST_Covers(boundary::geometry, ST_SetSRID(ST_MakePoint(v_row.lng, v_row.lat), 4326))
    order by (parent_neighborhood_id is not null) desc
    limit 1;

    if v_nb_id is null then
      select id into v_nb_id
      from public.neighborhoods
      where name_ar = 'البياضة'
      limit 1;
    end if;

    insert into public.customers (
      company_id,
      name,
      category_id,
      neighborhood_id,
      lat,
      lng,
      location_source,
      notes,
      is_active,
      created_by
    ) values (
      v_company_id,
      v_row.cust_name,
      v_category_id,
      v_nb_id,
      v_row.lat,
      v_row.lng,
      'map_pin',
      'خط البياضة الحقيقي | https://maps.app.goo.gl/f3DXWdzcDqYXbGdj6',
      true,
      v_created_by
    );
    v_inserted := v_inserted + 1;
  end loop;

  raise notice 'حُذف % عميل قديم وأُضيف % عميل حقيقي في خط البياضة', v_deleted, v_inserted;
end $$;
