-- seed_homs_customers_63.sql
-- إضافة 63 عميلاً فريداً في حمص (بيانات Google Maps المرفقة) لتجربة الجولات والخطط وتحديد الموقع الحي.
-- ملاحظة: هذا السكربت لا يعدّل أي حدود أحياء إطلاقاً (neighborhoods.boundary).
-- قابل للتكرار بأمان (يتخطّى أي عميل موجود مسبقاً بنفس الاسم والإحداثيات داخل نفس الشركة).

do $$
declare
  v_company_id uuid;
  v_created_by uuid;
  v_category_id uuid;
  v_row record;
  v_nb_id uuid;
  v_inserted int := 0;
begin
  -- 1) اختيار أول شركة نشطة (عدّل الشرط هنا إذا أردت شركة محددة)
  select id into v_company_id
  from public.companies
  where status = 'active'
  order by created_at asc
  limit 1;

  if v_company_id is null then
    raise exception 'لا توجد شركة نشطة في public.companies';
  end if;

  -- 2) اختيار أول مستخدم داخل الشركة ليكون created_by
  select id into v_created_by
  from public.profiles
  where company_id = v_company_id
  order by created_at asc
  limit 1;

  if v_created_by is null then
    select id into v_created_by from auth.users order by created_at asc limit 1;
  end if;

  if v_created_by is null then
    raise exception 'لا يوجد مستخدم لتعيينه في created_by';
  end if;

  -- 3) اختيار أو إنشاء تصنيف عملاء افتراضي للشركة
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

  -- 4) إدخال العملاء الـ 63
  for v_row in
    select * from (values
      (1,  'خط جب جندلي',        'دبوس PPGH+9R5',              34.7258958, 36.7296167, 'جب الجندلي',       'https://maps.app.goo.gl/TK8WMZe5YyMpqu5i6', 'مصدر الحد: platform_admin'),
      (2,  'خط السبيل',          'حمص حي السبيل PPJG+WHQ',    34.7323489, 36.7264910, 'السبيل',           'https://maps.app.goo.gl/JAmEZYCrKhWGfWsx5', 'مصدر الحد: platform_admin'),
      (3,  'خط السبيل',          'موقع PPQF+7RH',             34.7381995, 36.7245990, 'كرم شمشم',         'https://maps.app.goo.gl/JAmEZYCrKhWGfWsx5', 'مصدر الحد: platform_admin'),
      (4,  'خط الزهرا',          'Sara collection PPJQ+CPG',  34.7310537, 36.7393369, 'الزهراء',          'https://maps.app.goo.gl/tGmGrCzSnEYxRxo47', 'مصدر الحد: platform_admin'),
      (5,  'خط الزهرا',          'دبوس PPHM+JXP',             34.7290878, 36.7349476, 'الزهراء',          'https://maps.app.goo.gl/tGmGrCzSnEYxRxo47', 'مصدر الحد: platform_admin'),
      (6,  'خط الخضري',          'معجنات طيبة',               34.7034207, 36.7278139, 'وادي الذهب',       'https://maps.app.goo.gl/L3VcUz19rrE9tBCG7', 'مصدر الحد: platform_admin'),
      (7,  'خط دير بعلبة',       'أبو خالد',                  34.7512335, 36.7414962, 'دير بعلبة',        'https://maps.app.goo.gl/YEJUNV3wEZCKY3Yu9', 'مصدر الحد: platform_admin'),
      (8,  'خط دير بعلبة',       'هادي',                      34.7531730, 36.7448091, 'دير بعلبة',        'https://maps.app.goo.gl/YEJUNV3wEZCKY3Yu9', 'مصدر الحد: platform_admin'),
      (9,  'خط دير بعلبة',       'ميني ماركت الصالح',         34.7506891, 36.7413262, null,               'https://maps.app.goo.gl/YEJUNV3wEZCKY3Yu9', 'خارج أي حد مرسوم؛ أقرب حد العباسية - المهاجرين على بعد 10.5 م'),
      (10, 'خط دير بعلبة',       'دير بعلبة الشمالي',         34.7533565, 36.7450144, 'دير بعلبة',        'https://maps.app.goo.gl/YEJUNV3wEZCKY3Yu9', 'مصدر الحد: platform_admin'),
      (11, 'خط الخالدية',        'الوفائي',                   34.7426815, 36.7222048, 'الخالدية',         'https://maps.app.goo.gl/33rHQ5tUnSZXJYPG8', 'مصدر الحد: platform_admin'),
      (12, 'خط الخالدية',        'الحرية',                    34.7389464, 36.7188051, 'الخالدية',         'https://maps.app.goo.gl/33rHQ5tUnSZXJYPG8', 'مصدر الحد: platform_admin'),
      (13, 'خط الخالدية',        'VVV',                       34.7389924, 36.7191702, 'الخالدية',         'https://maps.app.goo.gl/33rHQ5tUnSZXJYPG8', 'مصدر الحد: platform_admin'),
      (14, 'خط الخالدية',        'مول البركة سنتر',           34.7432942, 36.7178116, 'الخالدية',         'https://maps.app.goo.gl/33rHQ5tUnSZXJYPG8', 'مصدر الحد: platform_admin'),
      (15, 'خط الخالدية',        'الرضا',                     34.7430768, 36.7179893, 'الخالدية',         'https://maps.app.goo.gl/33rHQ5tUnSZXJYPG8', 'مصدر الحد: platform_admin'),
      (16, 'خط الخالدية',        'الخالدية',                  34.7426534, 36.7183879, 'الخالدية',         'https://maps.app.goo.gl/33rHQ5tUnSZXJYPG8', 'مصدر الحد: platform_admin'),
      (17, 'خط الخضر باب السباع','بقالية أبو غزوان',          34.7185510, 36.7148890, 'حي الخضر',         'https://maps.app.goo.gl/TRWQUNh9WCmSQvGo9', 'مصدر الحد: platform_admin'),
      (18, 'خط الخضر باب السباع','بقالية الزهور',             34.7180469, 36.7151419, 'حي الخضر',         'https://maps.app.goo.gl/TRWQUNh9WCmSQvGo9', 'مصدر الحد: platform_admin'),
      (19, 'خط الخضر باب السباع','الخضر',                     34.7206209, 36.7147179, 'حي الخضر',         'https://maps.app.goo.gl/TRWQUNh9WCmSQvGo9', 'مصدر الحد: platform_admin'),
      (20, 'خط البياضة',         'بقالية التوفير',            34.7485883, 36.7334878, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (21, 'خط البياضة',         'التوفير 2',                 34.7476130, 36.7328630, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (22, 'خط البياضة',         'جزارين',                    34.7475550, 36.7327770, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (23, 'خط البياضة',         'دبوس',                      34.7474300, 36.7319760, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (24, 'خط البياضة',         'بقالية أبو سعدو',           34.7472690, 36.7316240, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (25, 'خط البياضة',         'أبو هيثم',                  34.7470890, 36.7312620, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (26, 'خط البياضة',         'أبو قمر',                   34.7470130, 36.7310870, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (27, 'خط البياضة',         'حمادي',                     34.7468830, 36.7308250, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (28, 'خط البياضة',         'أبو عمر',                   34.7467660, 36.7306060, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (29, 'خط البياضة',         'أبو خليل',                  34.7466370, 36.7303630, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (30, 'خط البياضة',         'النجم',                     34.7464970, 36.7301010, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (31, 'خط البياضة',         'شامكو',                     34.7463730, 36.7298560, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (32, 'خط البياضة',         'الحسن',                     34.7462540, 36.7296190, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (33, 'خط البياضة',         'الحلاق',                    34.7461460, 36.7294110, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (34, 'خط البياضة',         'العشعوش',                   34.7459750, 36.7290810, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (35, 'خط البياضة',         'أبو ناصر',                  34.7458610, 36.7288400, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (36, 'خط البياضة',         'جحجاح',                     34.7457410, 36.7285970, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (37, 'خط البياضة',         'أبو أسعد',                  34.7456280, 36.7283650, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (38, 'خط البياضة',         'أبو إبراهيم',               34.7455260, 36.7281740, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (39, 'خط البياضة',         'حاج حسن',                   34.7454360, 36.7279960, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (40, 'خط البياضة',         'سنتر طيبة',                 34.7450289, 36.7267916, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (41, 'خط البياضة',         'ضيافة الماهر',              34.7459417, 36.7255109, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (42, 'خط البياضة',         'أبو خالد',                  34.7460130, 36.7256500, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (43, 'خط البياضة',         'زيدان',                     34.7461190, 36.7249860, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (44, 'خط البياضة',         'النور',                     34.7462300, 36.7247790, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (45, 'خط البياضة',         'أبو جعفر',                  34.7463420, 36.7245660, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (46, 'خط البياضة',         'أبو أحمد',                  34.7464540, 36.7243510, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (47, 'خط البياضة',         'أبو زيد',                   34.7465640, 36.7241290, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (48, 'خط البياضة',         'أبو حمزة',                  34.7466740, 36.7239070, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (49, 'خط البياضة',         'أبو يوسف',                  34.7467980, 36.7236640, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (50, 'خط البياضة',         'أبو سامر',                  34.7469060, 36.7234380, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (51, 'خط البياضة',         'أبو فادي',                  34.7470340, 36.7231930, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (52, 'خط البياضة',         'أبو سعيد',                  34.7471380, 36.7229870, null,               'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'خارج أي حد مرسوم؛ أقرب حد البياضة على بعد 1.9 م'),
      (53, 'خط البياضة',         'أبو عمر',                   34.7472380, 36.7227850, 'الخالدية',         'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (54, 'خط البياضة',         'أبو حمزة 2',                34.7475560, 36.7221390, 'الخالدية',         'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (55, 'خط البياضة',         'أبو كريم',                  34.7474380, 36.7224010, 'الخالدية',         'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (56, 'خط البياضة',         'أبو وليد',                  34.7475410, 36.7222070, 'الخالدية',         'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (57, 'خط البياضة',         'أبو محمود',                 34.7476420, 36.7220120, 'الخالدية',         'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (58, 'خط البياضة',         'دبوس PPRF+3H5',             34.7401396, 36.7239740, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (59, 'خط البياضة',         'أبو ناصر 2',                34.7416130, 36.7239130, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (60, 'خط البياضة',         'مسجد حمص',                  34.7438416, 36.7275286, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (61, 'خط البياضة',         'موقع PPVH+C3W',             34.7435757, 36.7276270, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (62, 'خط البياضة',         'أبو محمد',                  34.7433610, 36.7276670, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin'),
      (63, 'خط البياضة',         'كافيه',                     34.7435000, 36.7278890, 'البياضة',          'https://maps.app.goo.gl/e2AgrCFdJRnc398J7', 'مصدر الحد: platform_admin')
    ) as t(num, route_name, cust_name, lat, lng, nb_name, list_url, cmp_note)
  loop
    v_nb_id := null;
    if v_row.nb_name is not null then
      select id into v_nb_id
      from public.neighborhoods
      where name_ar = v_row.nb_name
      order by created_at asc
      limit 1;
    end if;

    if not exists (
      select 1 from public.customers c
      where c.company_id = v_company_id
        and c.name = v_row.cust_name
        and abs(c.lat - v_row.lat) < 0.00001
        and abs(c.lng - v_row.lng) < 0.00001
        and c.deleted_at is null
    ) then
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
        coalesce(nullif(trim(v_row.cust_name), ''), 'زبون - ' || v_row.num),
        v_category_id,
        v_nb_id,
        v_row.lat,
        v_row.lng,
        'map_pin',
        v_row.route_name || ' | ' || v_row.cmp_note || ' | ' || v_row.list_url,
        true,
        v_created_by
      );
      v_inserted := v_inserted + 1;
    end if;
  end loop;

  raise notice 'تم إدخال % عميل جديد في الشركة %', v_inserted, v_company_id;
end $$;
