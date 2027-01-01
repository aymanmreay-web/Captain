<div dir="rtl" class="text-right">

# <bdi>AGENTS.md</bdi> — المرجع السريع لأي وكيل ذكاء اصطناعي يعمل على مشروع <bdi>Captain</bdi> كابتن

> **تنبيه إلزامي:** هذا الملف يعكس **الواقع الفعلي** للمستودع `aymanmreay-web/Captain` دون تجميل أو مبالغة. اقرأه بالكامل قبل أي تعديل أو بناء أو اقتراح هجرة قاعدة بيانات.

---

## 1. ما هو المشروع؟

**<bdi>Captain</bdi> كابتن** هو تطبيق <bdi>SaaS</bdi> متعدد الشركات (<bdi>Multi-Tenant</bdi>) لإدارة **المبيعات والتوزيع عبر السيارات (<bdi>Van Sales</bdi>)** وتغطية **أحياء وشوارع المدن** جغرافياً.
- **الجمهور المستهدف:** شركات توزيع مستقلة تماماً عن بعضها (لكل شركة `company_id` معزول عبر <bdi>RLS</bdi>).
- **المكونات الأساسية في المستودع:**
  1. **تطبيق الميدان للأندرويد (<bdi>Capacitor 6</bdi>):** واجهة ويب كاملة مُجمّعة في [www/index.html](file:///d:/Captain/Captain/www/index.html) ومقسّمة إلى 42 جزءاً في `www/parts/index.html.part00..41` مع طبقة الربط الحية في [tools/live.js](file:///d:/Captain/Captain/tools/live.js).
  2. **لوحة إدارة المنصة (مالك المنصة):** تطبيق <bdi>HTML/CSS/JS</bdi> أحادي الملف في [admin/index.html](file:///d:/Captain/Captain/admin/index.html) يُنشر تلقائياً على <bdi>Cloudflare Workers (Static Assets)</bdi>.
  3. **القاعدة الخلفية (<bdi>Supabase + PostgreSQL + PostGIS</bdi>):** 29 ملف هجرة مرقّم من `0001` حتى `0029` في `supabase/migrations/`.
  4. **مسار البناء والإصدار (<bdi>CI/CD</bdi>):** [.github/workflows/android.yml](file:///d:/Captain/Captain/.github/workflows/android.yml) يبني <bdi>Release APK</bdi> موقّعاً بمفتاح دائم ويُصدره تلقائياً على <bdi>GitHub Releases</bdi>.

---

## 2. فهرس ملفات التوثيق في المستودع

| الملف | الغرض |
|---|---|
| [AGENTS.md](file:///d:/Captain/Captain/AGENTS.md) | المرجع الجذري والقواعد الصارمة لأي وكيل ذكاء اصطناعي |
| [docs/01_ARCHITECTURE_AND_WIRING.md](file:///d:/Captain/Captain/docs/01_ARCHITECTURE_AND_WIRING.md) | البنية التقنية، آلية الربط البرمجي، المصادقة، الخرائط، والمزامنة |
| [docs/02_DATABASE_AND_MIGRATIONS.md](file:///d:/Captain/Captain/docs/02_DATABASE_AND_MIGRATIONS.md) | توثيق قاعدة البيانات والجداول والسياسات وملفات الهجرة <bdi class="mono">`0001`–`0029`</bdi> |
| [docs/03_UI_AND_FEATURES_ANALYSIS.md](file:///d:/Captain/Captain/docs/03_UI_AND_FEATURES_ANALYSIS.md) | تحليل كل واجهة وكل وظيفة في التطبيق ولوحة الإدارة |
| [docs/04_LINKS_SETUP_AND_DEPLOY.md](file:///d:/Captain/Captain/docs/04_LINKS_SETUP_AND_DEPLOY.md) | الروابط الحية، الإعداد، التحميل، البناء، والنشر بأسرع طريقة |
| [docs/USER_GUIDE_AR.md](file:///d:/Captain/Captain/docs/USER_GUIDE_AR.md) | **دليل المستخدم العادي** بلغة مبسطة لمديري الشركات والمشرفين والمناديب |

---

## 3. القواعد الصارمة قبل تنفيذ أي تعديل

1. **لا تعدّل حدود «حمص الشرقية»:** يرسمها مالك المشروع يدوياً من لوحة الإدارة. أي سكريبت أو هجرة <bdi>SQL</bdi> يجب أن يتجنب المساس بها.
2. **لا تحذف أجزاء <bdi>`www/parts/`</bdi> أو تغيّر اسمها:** <bdi>GitHub Actions</bdi> يعيد تجميع <bdi>`www/index.html`</bdi> عبر الأمر `cat www/parts/index.html.part* > www/index.html`.
   - بعد أي تعديل على [tools/live.js](file:///d:/Captain/Captain/tools/live.js) يجب حقنه داخل <bdi>`www/index.html`</bdi> بعد العلامة `/* ===== Captain كابتن — طبقة الربط الحية =====` ثم إعادة تقسيمه إلى شرائح بطول `40000` حرف باسم `index.html.part00..41`.
3. **قاعدة <bdi>PostgreSQL `CREATE OR REPLACE VIEW`</bdi>:** عند إضافة عمود جديد لأي <bdi>View</bdi> (مثل `sections_geo` أو `streets_geo` أو `neighborhoods_geo`) يجب وضعه **في نهاية جملة <bdi>`SELECT`</bdi>** حصراً، وإلا يفشل التنفيذ بخطأ <bdi class="mono">`42P16`</bdi>.
4. **ملف <bdi>`package-lock.json`</bdi>:** منصة <bdi>Cloudflare Workers Builds</bdi> تنفّذ `npm clean-install`؛ أي تغيير في [package.json](file:///d:/Captain/Captain/package.json) يتطلب تحديث `package-lock.json`.
5. **الأسرار ومفاتيح التوقيع:** يُمنع رفع أي ملفات `*.jks` أو `*.p12` أو `*.keystore` أو كلمات مرور إلى <bdi>Git</bdi>.
6. **اللغة والاتجاه (<bdi>RTL</bdi>):** جميع واجهات التطبيق ولوحة الإدارة عربية `<html lang="ar" dir="rtl">`، وتُعزل الكلمات الإنجليزية والأرقام والأكواد داخل `<bdi>`.
7. **حدود الحي مقدسة (قصّ الشوارع إلزامي):** الشوارع **لا تخرج إطلاقاً خارج حدود الحي** حتى لو كان لها امتداد حقيقي خارجه. أي جلب أو استيراد أو تعديل شوارع يجب أن يقصّ هندسة الشارع (`ST_Intersection`) حصراً على مضلّع `neighborhoods.boundary`، وألا يخزّن أي جزء خارج حدود الحي.

---

## 4. التحقق السريع بعد التعديل

```powershell
# 1) فحص نحو ملف الربط الحي
node --check tools/live.js

# 2) فحص نحو سكربت لوحة الإدارة
node -e "const fs=require('fs');const h=fs.readFileSync('admin/index.html','utf8');new Function(h.match(/<script>([\s\S]*)<\/script>/)[1]);console.log('OK');"
```

---

## 5. المشاكل المعروفة حالياً وحلولها المقترحة (بكل صراحة)

| الخطورة | المشكلة الفعلية | الحل المقترح |
|---|---|---|
| 🔴 عالية | **انفصال بناء `tools/live.js` عن <bdi>CI</bdi>:** يتم دمج `tools/live.js` في `www/index.html` و`www/parts/*` يدوياً من جهاز المطوّر، ولا يقوم <bdi>GitHub Actions</bdi> بتشغيل سكريبت دمج تلقائي. | إضافة خطوة Node في `android.yml` تتحقق من تطابق `tools/live.js` مع `www/index.html` أو تدمجه تلقائياً قبل البناء. |
| 🟡 متوسطة | **هجرات <bdi>Supabase</bdi> تُشغَّل يدوياً:** بسبب اختلاف الحساب المربوط بإضافة <bdi>MCP</bdi> عن حساب المشروع الفعلي، يتم تشغيل ملفات `0028` و`0029` يدوياً في <bdi>SQL Editor</bdi>. | ربط مشروع `Supabase CLI` مع `supabase db push` في مسار نشر مضبوط أو توحيد حساب <bdi>MCP</bdi>. |
| 🟡 متوسطة | **كبر حجم الملفات الأحادية:** `admin/index.html` و`tools/live.js` أصبحا كبيرين، مما يزيد احتمال الأخطاء عند التعديل المتكرر. | تفكيكهما تدريجياً إلى وحدات <bdi>ES Modules</bdi> مع أداة بناء سريعة مثل <bdi>Vite</bdi> مع الحفاظ على النشر الثابت. |
| 🟡 متوسطة | **مفتاح <bdi>Overpass API</bdi> العام:** جلب الشوارع يعتمد على خادم `overpass-api.de` العام الذي قد يبطؤ أو يرفض الطلبات الكثيفة (`429/504`). | دعم قائمة مرايا <bdi>Overpass</bdi> احتياطية مع تقسيم تلقائي للمساحات الكبيرة (<bdi>Bounding Box Tiling</bdi>). |
| 🟢 طفيفة | **مجلد `android/` موجود داخل <bdi>Git</bdi>** رغم أن <bdi>CI</bdi> يحذفه ويعيد توليده (`rm -rf android && npx cap add android`). | إبقاء التخصيصات البرمجية حصراً داخل `tools/inject-permissions.js` و`tools/configure-android-build.js` وعدم الاعتماد على تعديل يدوي داخل `android/`. |

---

## 6. مقترحات التطوير نحو منصة احترافية وعالمية

1. **الاختبارات الآلية (<bdi>Automated Tests</bdi>):** إضافة اختبارات <bdi>pgTAP</bdi> لسياسات <bdi>RLS</bdi> ودوال الفواتير وكود إثبات الزيارة، واختبارات <bdi>Playwright</bdi> لواجهة التسجيل ولوحة الإدارة.
2. **تحويل الواجهة إلى معمارية معيارية:** اعتماد <bdi>Vite + TypeScript</bdi> مع تقسيم الشاشات (<bdi>Auth, Map, Streets, Sales, Admin</bdi>) وفحص أنواع صارم.
3. **نظام تدويل كامل (<bdi>i18n</bdi>):** فصل النصوص في قاموس لغات لدعم العربية والإنكليزية والتركية تمهيداً للتوسع الإقليمي.
4. **مراقبة الأخطاء والأداء:** ربط <bdi>Sentry</bdi> (أو بديل مفتوح المصدر) بتطبيق الميدان ولوحة الإدارة لرصد الأعطال ومعدلات فشل المزامنة لحظياً.
5. **تحويل التطبيق ليدعم <bdi>PWA + Web Admin</bdi> للمديرين:** تمكين مدير الشركة من فتح لوحة شركته على الكمبيوتر برابط مستقل دون الحاجة لاستخدام نسخة الموبايل.

</div>
