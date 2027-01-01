<div dir="rtl" class="text-right">

# 01 — البنية التقنية وآلية الربط البرمجي (<bdi>Architecture & Wiring</bdi>)

> يوثّق هذا الملف البنية الفعلية لمشروع **<bdi>Captain</bdi> كابتن** وكيف ترتبط جميع طبقاته مع بعضها في وقت التشغيل (<bdi>Runtime</bdi>) ووقت البناء (<bdi>Build Time</bdi>).

---

## 1. مخطط البنية الشاملة

```mermaid
flowchart LR
  subgraph Client["الأجهزة والواجهات"]
    APK["تطبيق أندرويد (Capacitor 6)<br/>www/index.html + tools/live.js"]
    ADMIN["لوحة مالك المنصة<br/>admin/index.html"]
  end

  subgraph Edge["الاستضافة والنشر"]
    CF["Cloudflare Workers<br/>Static Assets"]
    GHA["GitHub Actions<br/>android.yml"]
    GHR["GitHub Releases<br/>Captain-vX.Y.Z.apk"]
  end

  subgraph Backend["Supabase Cloud"]
    AUTH["Supabase Auth<br/>Email + Google OAuth"]
    DB["PostgreSQL + PostGIS<br/>RLS Multi-Tenant"]
    RPC["RPC Functions<br/>SECURITY DEFINER"]
  end

  subgraph External["خدمات خارجية"]
    OSM["OpenStreetMap / Overpass API"]
    TILES["OSM & ArcGIS Tiles"]
  end

  APK --> AUTH
  APK --> DB
  APK --> RPC
  APK --> TILES
  ADMIN --> AUTH
  ADMIN --> DB
  ADMIN --> RPC
  ADMIN --> OSM
  ADMIN --> TILES
  GHA --> GHR
  CF --> ADMIN
```

---

## 2. طبقة تطبيق الميدان (<bdi>Mobile App</bdi>)

### 2.1 كيف يُبنى الملف الرئيسي؟
- **المصدر الحي للمنطق والربط مع <bdi>Supabase</bdi>:** [tools/live.js](file:///d:/Captain/Captain/tools/live.js).
- **القالب المجمّع للتطبيق:** [www/index.html](file:///d:/Captain/Captain/www/index.html) (حوالي `1.66 MB`).
- **الأجزاء المرفوعة لـ <bdi>GitHub</bdi>:** `www/parts/index.html.part00` حتى `index.html.part41` (كل جزء `40,000` حرف).
- **مكتبة الخرائط المحلية:** `vendor/parts/leaflet.js.part*` تُجمّع في <bdi>CI</bdi> إلى `vendor/leaflet.js`.
- **آلية الحقن:** يوجد داخل `www/index.html` العلامة:
  ```js
  /* ===== Captain كابتن — طبقة الربط الحية =====
  ```
  يستبدل السكريبت كل ما بعد هذه العلامة حتى `</script>` بمحتوى `tools/live.js`، ثم يعيد تقسيم الناتج إلى `www/parts/index.html.part*`.

### 2.2 حزم <bdi>Capacitor</bdi> الفعلية (من [package.json](file:///d:/Captain/Captain/package.json))
- `@capacitor/core` / `@capacitor/android` / `@capacitor/cli` (`^6.2.0`)
- `@capacitor/app` (`^6.0.1`) — للاستماع لحدث `appUrlOpen` وعودة <bdi>Google OAuth</bdi> إلى التطبيق عبر `com.aymanmreay.captain://auth-callback`.
- `@capacitor/browser` (`^6.0.1`) — لفتح تسجيل دخول <bdi>Google</bdi> في متصفح النظام (<bdi>Chrome Custom Tabs</bdi>) بدلاً من <bdi>WebView</bdi> الممنوع من <bdi>Google</bdi>.
- `@capacitor/geolocation` (`^6.0.1`) — للموقع اللحظي عند إضافة زبون أو تسجيل زيارة.
- `@capacitor-community/background-geolocation` (`1.2.26`) — لتتبع المندوب في الخلفية وإرسال نقاط التتبع إلى `tracking_points`.

### 2.3 حقن الأذونات والتوقيع الذكي
- [tools/inject-permissions.js](file:///d:/Captain/Captain/tools/inject-permissions.js): يعمل تلقائياً عبر `npm prepare` وداخل <bdi>CI</bdi> لحقن أذونات الموقع والخلفية و<bdi>Intent Filter</bdi> الخاص بـ `com.aymanmreay.captain://auth-callback` في `AndroidManifest.xml`.
- [tools/configure-android-build.js](file:///d:/Captain/Captain/tools/configure-android-build.js): يضبط الترقيم الذكي:
  - `versionCode = 100 + GITHUB_RUN_NUMBER`
  - `versionName = 0.3.<GITHUB_RUN_NUMBER>`
  - اسم الملف: `Captain-vX.Y.Z.apk`
  - يحقن مفتاح التوقيع الدائم (`captain.jks` عبر <bdi>GitHub Secrets</bdi>) في `buildTypes.release` لكي يتحدّث التطبيق فوق نفسه دون حذف النسخة القديمة.

---

## 3. تدفق المصادقة والانضمام (<bdi>Auth & Onboarding Wiring</bdi>)

### 3.1 الدخول عبر <bdi>Google</bdi>
- **في الويب / لوحة الإدارة (`admin/index.html`):**
  إعادة توجيه مباشرة إلى `/auth/v1/authorize?provider=google&redirect_to=https://captain.aymanmreay.workers.dev` ثم قراءة `#access_token` من <bdi>URL Hash</bdi>.
- **في تطبيق أندرويد (`tools/live.js`):**
  فتح رابط المصادقة عبر `@capacitor/browser` مع `redirect_to=com.aymanmreay.captain://auth-callback`. عند عودة الرابط يلتقطه مستمع `appUrlOpen`، يستخلص الجلسة، ويستدعي `my_context_json`.

### 3.2 معالج التسجيل والانضمام الجديد (متدرّج الخطوات)
1. **`welcome`:** اختيار واضح بين **لدي حساب (تسجيل الدخول)** أو **حساب جديد**.
2. **`signin`:** بريد وكلمة مرور أو زر <bdi>Google</bdi>.
3. **`signup_choice`:** اختيار بين:
   - **موظف ينضم لشركة قائمة** ← يتطلب إدخال **كود الشركة (`join_code`)** (يتحقق منه عبر `rpc('lookup_company_by_code')`)، ثم إنشاء الحساب بالبريد أو <bdi>Google</bdi> ليُنشأ بحالة انتظار موافقة مدير الشركة.
   - **مالك ينشئ شركة جديدة** ← تسجيل بالبريد أو <bdi>Google</bdi> ثم معالج إعداد الشركة لمرة واحدة (واختيار محافظات العمل من محافظات سوريا الـ 14).
4. **معالجة مستخدم <bdi>Google</bdi> الجديد بدون ملف شخصي:** تفتح نافذة `openPostAuthOnboardingSheet()` لتوجيهه إما لإدخال `join_code` أو لإنشاء شركة جديدة دون تعليق.

---

## 4. طبقة الخرائط والفلترة الجغرافية

- **في التطبيق (`tools/live.js`):**
  - يتم جلب `company_settings.operating_cities` وربطها بجدول `cities` وفلترة `sections` حصرياً حسب `city_id` التابعة للمحافظات المختارة للشركة.
  - عند إضافة زبون على الحدود بين حيّين (مسافة ≤ `20–30 م`) يُسأل المستخدم، وعند اختيار الحي الآخر يمكن توسيع الحد عبر <bdi>RPC</bdi> من هجرة `0023`.
  - يظهر تنبيه عائم عند خروج المندوب عن حدود أحياء خطته اليومية.
- **في لوحة الإدارة (`admin/index.html`):**
  - استوديو خرائط بعمودين: قائمة تحكم جانبية قابلة للطي + مساحة خريطة مع وضع **ملء شاشة للخريطة فقط**.
  - تقنية <bdi>Leaflet</bdi> مع طبقة شوارع (<bdi>OSM</bdi>) أو قمر صناعي (<bdi>ArcGIS</bdi>).
  - عرض قناع مظلّل مع نمط تظليل (`#capHatch`) للمناطق غير المغطاة بأحياء داخل القسم أو داخل الحي المتفرع.
  - طبقة اختيارية لعرض الشوارع ملوّنة حسب النوع مع أرقامها الذكية (`M-01`, `S-01`, `D-01`).
  - التقاط مغناطيسي اختياري (`snapToAdjacentBorder`) لحدود الأحياء المجاورة وحدود القسم الأساسي.

---

## 5. المشاكل المكتشفة في البنية والربط وحلولها

| المشكلة المكتشفة | الأثر الفعلي | الحل المقترح |
|---|---|---|
| **خطوة بناء `www/index.html` غير مؤتمتة في <bdi>CI</bdi>** | إذا عدّل مطوّر `tools/live.js` ونسي إعادة التقسيم، فلن يظهر التعديل في <bdi>APK</bdi>. | إضافة سكربت `tools/build_live.js` وتشغيله تلقائياً داخل `android.yml` قبل `npx cap sync`. |
| **معالجة أخطاء صامتة جزئياً في `flushTrackingPoints`** | عند فشل إرسال دفعة نقاط تتبع بخطأ شبكة غير `401/429`، تُسجَّل الحالة كنص بدلاً من طابور إعادة محاولة واضح. | تخزين الدفعات الفاشلة في <bdi>IndexedDB</bdi> وإعادة إرسالها تدريجياً بآلية <bdi>Exponential Backoff</bdi>. |
| **الاعتماد على <bdi>Overpass API</bdi> العام** | عند جلب شوارع مدينة كاملة قد يحدث انتهاء مهلة (<bdi>Timeout</bdi>) أو تجاوز الحد (`429`). | استخدام مرايا متعددة (`overpass.kumi.systems` كاحتياط) مع تقسيم الصندوق الجغرافي (<bdi>BBox Tiling</bdi>) إلى مربعات أصغر. |
| **الاعتماد على <bdi>localStorage</bdi> للجلسة والعمل دون إنترنت** | سعة محدودة (~5MB) ولا يناسب الكتالوجات الضخمة أو الخرائط غير المتصلة. | الترحيل التدريجي إلى <bdi>IndexedDB</bdi> عبر مكتبة خفيفة مثل `idb`. |
| **وجود بعض الكتل `catch(e){}` الفارغة في `tools/live.js`** | يصعّب تتبّع الأخطاء الخفية في الميدان. | استبدالها بمسجّل أحداث موحّد يكتب في وحدة تشخيص داخلية في الإعدادات. |

---

## 6. مقترحات التطوير نحو منصة احترافية وعالمية

1. **مزامنة ثنائية الاتجاه حقيقية (<bdi>Offline-First Engine</bdi>):** استخدام طابور عمليات معرّف بـ <bdi>UUID</bdi> (<bdi>Idempotency Keys</bdi>) ومعالجة تعارضات التعديل.
2. **فصل <bdi>Tile Server</bdi> أو خرائط غير متصلة (<bdi>PMTiles / Vector Tiles</bdi>):** ليعمل التطبيق بسلاسة حتى في المناطق الريفية ضعيفة التغطية.
3. **بوابة ويب للمديرين (<bdi>Company Manager Web Portal</bdi>):** واجهة منفصلة عن لوحة مالك المنصة وعن تطبيق المندوب لمتابعة السيارات والتقارير من الحاسوب.
4. **إشعارات <bdi>Push</bdi> عبر <bdi>FCM</bdi>:** لتنبيه المدير عند طلب حساب جديد بكود الشركة، وتنبيه المندوب عند تحديث خطته أو موافقة أمر التحميل.
5. **أتمتة بناء <bdi>AAB</bdi> للنشر على <bdi>Google Play</bdi>:** إضافة مسار إصدار منفصل لـ <bdi>Google Play Internal Testing</bdi> إلى جانب <bdi>APK</bdi> المباشر.

</div>
