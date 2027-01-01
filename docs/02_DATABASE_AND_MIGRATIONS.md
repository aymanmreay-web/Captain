<div dir="rtl" class="text-right">

# 02 — قاعدة البيانات وملفات الهجرة (<bdi>Database & Migrations</bdi>)

> يوثّق هذا الملف بنية قاعدة البيانات **<bdi>Supabase PostgreSQL + PostGIS</bdi>** للمشروع `mglozesmrgaojflxbpvi` وجميع ملفات الهجرة الـ 29 الموجودة فعلياً في `supabase/migrations/`.

---

## 1. نموذج العزل والأمان (<bdi>Multi-Tenant RLS</bdi>)

- كل صف بيانات تشغيلي يرتبط بـ `company_id`.
- مالك المنصة يُعرَّف عبر جدول `public.platform_admins` (`is_platform_admin = true`).
- **الأدوار داخل الشركة:**
  - `general_manager` (مدير عام الشركة)
  - `supervisor` (مشرف)
  - `representative` (مندوب ميداني)
- **الحماية المحورية التي أُصلحت في الهجرات الأخيرة (`0014` و`0027`):**
  - `customer_visit_codes`: قراءة فقط (<bdi>SELECT</bdi>) للمستخدم العادي؛ كل تفعيل أو تسليم يمر حصراً عبر دوال <bdi>`SECURITY DEFINER`</bdi> لمنع التزوير.
  - `item_costs`: عزل سعر الشراء عن المندوبين وفصل صلاحية القراءة عن الكتابة.
  - `attachments`, `item_price_history`, `cash_handovers`: تقييد الحذف والكتابة ومنع انتحال تسليم نقدي باسم موظف آخر.
  - `request_account`: منع إلحاق المستخدم بأقدم شركة عند عدم تمرير شركة (واستُكملت لاحقاً في `0029` بكود انضمام صريح `join_code`).

---

## 2. السجل الكامل لملفات الهجرة (`0001` – `0029`)

| الرقم | الملف | المحتوى الرئيسي |
|---|---|---|
| `0001` | `0001_core_schema.sql` | الجداول الأساسية (الشركات، المستخدمون، المنتجات، العملاء، الفواتير، الدفعات، المستودعات، المركبات، الجغرافيا) |
| `0002` | `0002_missing_tables.sql` | جداول إضافية مكملة للعمليات الميدانية |
| `0003` | `0003_rls_functions_views.sql` | سياسات <bdi>RLS</bdi> ودوال المساعدة الأساسية والـ <bdi>Views</bdi> |
| `0004` | `0004_seed_geography_reference.sql` | البيانات الجغرافية المرجعية الأولية |
| `0005` | `0005_seed_demo_company.sql` | شركة تجريبية تاريخية (تُحذف/تُنظّف لاحقاً في `0010`) |
| `0006` | `0006_verify.sql` | استعلامات تحقق من سلامة المخطط |
| `0007` | `0007_study14_reports_features.sql` | ميزات وتقارير تشغيلية إضافية |
| `0008` | `0008_print_templates_reports_output.sql` | قوالب الطباعة ومخرجات التقارير |
| `0009` | `0009_map_geo_views.sql` | <bdi>Views</bdi> جغرافية للخرائط (`neighborhoods_geo` وغيرها) |
| `0010` | `0010_clean_real_app.sql` | تنظيف للتطبيق الحقيقي وكود إثبات الزيارة |
| `0011` | `0011_import_osm_streets.sql` | استيراد شوارع <bdi>OpenStreetMap</bdi> |
| `0012` | `0012_item_unit_prices.sql` | تسعير الوحدات المتعددة للمنتجات |
| `0013` | `0013_boundary_editor.sql` | محرر حدود الأحياء الأولي |
| `0014` | `0014_fix_core_logic_and_rls.sql` | إصلاح منطق الفواتير والمخزون وسقف الدين والدفعات والمرتجعات والشيكات وأوامر التحميل والتسجيل الذاتي `trialing` |
| `0015` | `0015_operating_cities.sql` | إضافة `operating_cities` لاختيار محافظات العمل عند تأسيس الشركة |
| `0016` | `0016_platform_geo_editor.sql` | دوال <bdi>RPC</bdi> لمحرر الجغرافيا في لوحة مالك المنصة |
| `0017` | `0017_nested_neighborhoods.sql` | الأحياء المتفرعة (<bdi>Branching / Sub-neighborhoods</bdi>) مثل حمص القديمة |
| `0018` | `0018_east_homs_clean_boundaries.sql` | حدود أولية لحمص الشرقية |
| `0019` | `0019_east_homs_strict_from_images.sql` | تحديث حدود حمص الشرقية وفق الصور المرفقة |
| `0020` | `0020_clear_approx_east_homs_rects.sql` | إزالة المستطيلات التقريبية من حمص الشرقية |
| `0021` | `0021_section_boundaries_and_reparent.sql` | حدود الأقسام العامة ونقل الحي داخل حي متفرع |
| `0022` | `0022_boundary_history_and_safety.sql` | سجل نسخ الحدود والتراجع (<bdi>Undo</bdi>) ونقل الحدود بين حيين |
| `0023` | `0023_auto_fix_and_border_adjust.sql` | الإصلاح التلقائي للحدود وتعديل الحدود ≤ `20 م` عند إضافة زبون على الحد |
| `0024` | `0024_neighborhood_crud.sql` | إضافة وتعديل وحذف الأحياء من لوحة الإدارة |
| `0025` | `0025_approx_boundaries_other_cities.sql` | حدود تقريبية لمدن أخرى دون المساس بحمص الشرقية |
| `0026` | `0026_all_syria_governorates_seed.sql` | بذر جميع المحافظات السورية الـ 14 وأقسامها وأحيائها المرجعية |
| `0027` | `0027_security_audit_and_platform_enterprise.sql` | إصلاحات أمنية شاملة + `sections.is_primary` + `platform_fit_section_to_neighborhoods` + `streets.street_type` + إدارة مستخدمي الشركات |
| `0028` | `0028_streets_smart_codes_and_bulk.sql` | الأرقام الذكية للشوارع (`smart_code`) + إزالة التكرارات + إعادة الترقيم + المسح الجماعي + التصنيف المكاني التلقائي (`ST_Covers`) |
| `0029` | `0029_company_join_code.sql` | كود انضمام الموظفين (`companies.join_code`) + `lookup_company_by_code` + `request_account_by_code` + `set_company_join_code` |

> **قاعدة مهمة جداً:** في ملفات `CREATE OR REPLACE VIEW` مثل `sections_geo` و`streets_geo`، يجب دائماً إضافة الأعمدة الجديدة **في نهاية جملة <bdi>`SELECT`</bdi>** (كما حدث عند إصلاح خطأ <bdi class="mono">`42P16`</bdi> في `0027` والالتزام به في `0028`).

---

## 3. أهم الـ <bdi>Views</bdi> والدوال المرجعية (<bdi>RPCs</bdi>)

- **`sections_geo`:** `id, city_id, name_ar, sort_order, boundary_geojson, boundary_source, center_lat, center_lng, is_primary`
- **`neighborhoods_geo`:** `id, section_id, parent_neighborhood_id, name_ar, center_lat, center_lng, boundary_geojson, boundary_source, sort_order, is_branching`
- **`streets_geo`:** `id, company_id, neighborhood_id, name_ar, osm_id, length_m, geometry_geojson, is_active, street_type, smart_code`
- **أهم دوال الشوارع (`0028`):**
  - `platform_import_streets_batch(p_neighborhood, p_streets)` — إذا كان `p_neighborhood` قيمة `null` يُوزَّع كل شارع تلقائياً على الحي الذي يغطيه مكانياً.
  - `platform_delete_streets_scope(p_scope, p_id)` — مسح حسب `neighborhood` / `section` / `city`.
  - `platform_dedupe_streets(p_neighborhood, p_section)` — حذف الشوارع المكررة.
  - `platform_renumber_streets(p_neighborhood, p_section)` — توليد `M-01`, `S-01`, `D-01`.
- **أهم دوال الانضمام (`0029`):**
  - `lookup_company_by_code(p_code)`
  - `request_account_by_code(...)`
  - `set_company_join_code(p_new_code, p_company_id)`

---

## 4. المشاكل المكتشفة في قاعدة البيانات وحلولها

| المشكلة المكتشفة | الأثر الفعلي | الحل المقترح |
|---|---|---|
| **تراكم 29 ملف هجرة مع تشغيل يدوي متتابع** | أي بيئة اختبار جديدة تحتاج تشغيل الكل بدقة وبنفس الترتيب، وخاصة مع حساسيات `CREATE OR REPLACE VIEW`. | إنشاء ملف <bdi>Baseline Schema</bdi> موثق دوريّاً أو استخدام `supabase db reset` داخل <bdi>CI</bdi> للتحقق من سلامة السلسلة الكاملة. |
| **وجود بعض الجداول بدون فهارس مركّبة (<bdi>Composite Indexes</bdi>) على `(company_id, created_at)`** | مع نمو حجم الفواتير ونقاط التتبع قد تتباطأ الاستعلامات. | إضافة فهارس مركبة على `invoices`, `payments`, `customer_visits`, `tracking_points`, `streets(neighborhood_id, street_type)`. |
| **الحد الأقصى للاستعلام في `admin/index.html` (`limit=5000` للشوارع)** | عند استيراد شوارع عدة محافظات معاً قد لا تظهر كل الشوارع في الذاكرة المحلية دفعة واحدة. | تحويل قائمة الشوارع للتحميل المفلتر خادمياً (<bdi>Server-side Pagination & Filtering</bdi>) حسب الحي أو القسم المحدد فقط. |
| **حقل `join_code` بدون نظام انتهاء صلاحية أو تدوير تلقائي** | إذا تسرّب كود الشركة قد يحاول غرباء إرسال طلبات انضمام (رغم أنها تبقى بانتظار موافقة المدير). | إضافة زر «توليد كود جديد تلقائياً» في إعدادات الشركة وإمكانية إيقاف قبول الطلبات مؤقتاً. |

---

## 5. مقترحات التطوير نحو منصة عالمية

1. **تقسيم جدول `tracking_points` زمنياً (<bdi>Partitioning by Month</bdi>):** لمنع تضخم الجدول مع مئات المناديب.
2. **سجل تدقيق شامل (<bdi>Audit Log</bdi>):** تسجيل كل عملية حساسة (تعديل سعر، حذف فاتورة، تعديل حدود حي، موافقة موظف) مع من قام بها ومتى.
3. **نظام فواتير إلكترونية جاهز للضرائب (<bdi>e-Invoicing Ready</bdi>):** إضافة حقول <bdi>UUID</bdi> و<bdi>QR Code</bdi> وتجميد الفواتير المعتمدة.
4. **نسخ احتياطي مجدول واختبار استعادة دوري:** لتأمين بيانات الشركات المشتركة ضد أي خطأ بشري.

</div>
