<div dir="rtl" class="text-right">

# 04 — الروابط والإعداد والبناء والنشر (<bdi>Links, Setup & Deploy</bdi>)

> دليل عملي سريع لتشغيل المشروع، تحميل أحدث نسخة، ونشر التعديلات بأقل وقت ممكن.

---

## 1. الروابط والمعرّفات الأساسية للمشروع

| المورد | الرابط / المعرّف |
|---|---|
| مستودع الكود (<bdi>GitHub</bdi>) | https://github.com/aymanmreay-web/Captain |
| أحدث نسخة أندرويد (<bdi>Signed Release APK</bdi>) | https://github.com/aymanmreay-web/Captain/releases/latest |
| لوحة إدارة المنصة (<bdi>Cloudflare</bdi>) | https://captain.aymanmreay.workers.dev |
| معرّف مشروع <bdi>Supabase</bdi> | <bdi class="mono">`mglozesmrgaojflxbpvi`</bdi> |
| رابط <bdi>Supabase API</bdi> | https://mglozesmrgaojflxbpvi.supabase.co |
| حزمة أندرويد (<bdi>App ID</bdi>) | <bdi class="mono">`com.aymanmreay.captain`</bdi> |
| بريد مالك المنصة | <bdi class="mono">`aymanmreay@gmail.com`</bdi> |

---

## 2. الإعداد السريع لقاعدة البيانات (<bdi>Supabase</bdi>)

عند إضافة هجرات جديدة تُشغَّل بالترتيب داخل <bdi>Supabase SQL Editor</bdi>:
1. الهجرات الأساسية من `0001` حتى `0027` (مُطبقة مسبقاً).
2. `supabase/migrations/0028_streets_smart_codes_and_bulk.sql`
3. `supabase/migrations/0029_company_join_code.sql`

### روابط إعادة التوجيه المطلوبة في <bdi>Supabase Auth → URL Configuration</bdi>
- `https://captain.aymanmreay.workers.dev`
- `https://captain.aymanmreay.workers.dev/`
- `https://captain.aymanmreay.workers.dev/**`
- `com.aymanmreay.captain://auth-callback`
- `com.aymanmreay.captain://**`
- `http://localhost:3000` و`http://localhost:3000/**` (للتجربة المحلية)

---

## 3. أسرار التوقيع الدائم لنسخة أندرويد (<bdi>GitHub Secrets</bdi>)

لضمان تحديث الـ <bdi>APK</bdi> **فوق نفسه دون حذف النسخة السابقة**، تُحفظ هذه الأسرار الأربعة في `Settings → Secrets and variables → Actions`:
1. `ANDROID_KEYSTORE_BASE64` — نسخة <bdi>Base64</bdi> من ملف `captain.jks`.
2. `ANDROID_KEYSTORE_PASSWORD`
3. `ANDROID_KEY_ALIAS`
4. `ANDROID_KEY_PASSWORD`

> **تحذير:** لا ترفع ملف `captain.jks` إلى المستودع أبداً. احتفظ بنسخة احتياطية آمنة منه خارج <bdi>Git</bdi>؛ لأن فقده يعني عدم إمكانية تحديث النسخة المثبتة عند المستخدمين فوق نفسها.

---

## 4. أسرع طريقة للتجربة المحلية بدون هاتف

```powershell
# تشغيل لوحة الإدارة أو التطبيق محلياً عبر متصفح الحاسوب
npx serve www -l 3000
# ثم افتح في المتصفح: http://localhost:3000
```

أو لتجربة لوحة الإدارة محلياً:
```powershell
npx serve admin -l 3001
# ثم افتح: http://localhost:3001
```

---

## 5. أسرع دورة تعديل ونشر (<bdi>Fast Deploy Loop</bdi>)

1. **لو عدّلت `admin/index.html`:** تحقّق من النحو ثم ادفع إلى `main` ← تنشر <bdi>Cloudflare</bdi> تلقائياً خلال ثوانٍ.
2. **لو عدّلت `tools/live.js`:** أعد حقنه في `www/index.html` وقسّمه إلى `www/parts/index.html.part00..41` ثم ادفع إلى `main` ← يبني <bdi>GitHub Actions</bdi> إصداراً جديداً `Captain-v0.3.X.apk` تلقائياً وينشره في <bdi>Releases → Latest</bdi>.
3. **لو عدّلت `package.json`:** شغّل `npm install` لتحديث `package-lock.json` قبل الدفع، حتى لا يفشل `npm clean-install` في <bdi>Cloudflare</bdi>.

---

## 6. المشاكل المكتشفة في النشر والتشغيل وحلولها

| المشكلة المكتشفة | السبب | الحل المقترح |
|---|---|---|
| **تعارض حسابات <bdi>MCP</bdi> مع حساب المشروع** | إضافة <bdi>Supabase/Cloudflare MCP</bdi> قد تكون مربوطة بحساب/منظمة أخرى غير `mglozesmrgaojflxbpvi`. | إعادة ربط الإضافة بالحساب الصحيح عند الحاجة لتنفيذ الهجرات آلياً. |
| **<bdi>GitHub Immutable Releases</bdi>** | المستودع يفعّل ميزة الإصدارات غير القابلة للتعديل، لذلك يفشل رفع ملف على وسم موجود مسبقاً. | تم الحل في `android.yml` بإنشاء وسم جديد فريد لكل بناء `v0.3.<run_number>` مع `--latest`. |
| **بطء/فشل تحميل حزمة `www/` كملف واحد لبعض المستخدمين** | كبر حجم `www/index.html` (~1.66 MB) مع خط ويب خارجي ومكتبات. | تقليل الحجم لاحقاً عبر تفكيك الواجهة وضغط الأصول (<bdi>Minification</bdi>). |

---

## 7. مقترحات التطوير نحو منصة عالمية

1. **نطاق مخصص احترافي (<bdi>Custom Domain</bdi>):** ربط لوحة الإدارة بنطاق مثل `admin.captain-app.com` وتطبيق الويب بـ `app.captain-app.com`.
2. **فحص تلقائي للـ <bdi>PR</bdi> قبل الدمج:** تشغيل فحص <bdi>JS Syntax</bdi> وتوافق `package-lock.json` تلقائياً عند كل دفع.
3. **صفحة هبوط وتحميل عامة (<bdi>Landing & Download Page</bdi>):** تعرض مزايا التطبيق والباقات وزر تحميل أحدث <bdi>APK</bdi> مباشرة للعملاء الجدد.
4. **مراقبة <bdi>Uptime</bdi>:** تنبيه فوري إذا توقفت لوحة الإدارة أو <bdi>Supabase</bdi> أو تعثّر بناء <bdi>GitHub Actions</bdi>.

</div>
