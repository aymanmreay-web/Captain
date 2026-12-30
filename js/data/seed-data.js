/* Captain كابتن — بذرة بيانات الشريحة الأولى (محلية أولًا).
   البنية تحاكي جداول قاعدة البيانات المخططة (ملف 02 في الدراسة):
   companies / users / customers / plans / products / invoices / receipts.
   عند الربط بـ Supabase تُستبدل هذه البذرة باستعلامات الخادم عبر
   js/data/supabase-adapter.js دون تغيير الواجهات.
   أسماء العملاء والأحياء والخطط مأخوذة من التخيلية المعتمدة،
   وعملاء خطة عكرمة بذرة تجريبية داخل حد الحي لاختبار الخريطة. */
window.CAPTAIN_SEED = {
  version: 1,
  company: { id: 'co-1', name: 'شركة الشام للتوزيع', city: 'حمص', currencyUnit: 'ل.س جديدة' },

  /* الأدوار الثلاثة: مدير شركة واحدة / مشرف فريقه / مندوب نفسه.
     كلمة المرور التجريبية لكل الحسابات: 1234 (تُستبدل بـ Supabase Auth). */
  users: [
    { id: 'u-manager',    name: 'أيمن',        role: 'manager',    roleName: 'المدير العام', phone: '0933000001', password: '1234', supervisorId: null,        sectionIds: ['east', 'west', 'rwest', 'rnorth', 'rsouth', 'reast'] },
    { id: 'u-supervisor', name: 'عمار',        role: 'supervisor', roleName: 'المشرف',       phone: '0933000002', password: '1234', supervisorId: null,        sectionIds: ['east'] },
    { id: 'u-ahmad',      name: 'أحمد الحلبي', role: 'rep',        roleName: 'المندوب',      phone: '0933000003', password: '1234', supervisorId: 'u-supervisor', sectionIds: ['east'] },
    { id: 'u-khaled',     name: 'خالد المصري', role: 'rep',        roleName: 'المندوب',      phone: '0933000005', password: '1234', supervisorId: 'u-supervisor', sectionIds: ['east'] },
    { id: 'u-sara',       name: 'سارة النجار', role: 'rep',        roleName: 'المندوب',      phone: '0933000004', password: '1234', supervisorId: null,        sectionIds: ['west'] }
  ],

  /* تصنيفات المحلات — اللون حر لكل شركة (قرار المالك 2026-12-29) */
  categories: [
    { id: 'mini',      name: 'ميني ماركت',   color: '#2b7ba3' },
    { id: 'super',     name: 'سوبر ماركت',   color: '#155a7d' },
    { id: 'grocery',   name: 'بقالية',       color: '#f2a81d' },
    { id: 'half',      name: 'نصف جملة',     color: '#155a7d' },
    { id: 'wholesale', name: 'جملة',         color: '#0e3d52' },
    { id: 'kiosk',     name: 'كشك',          color: '#d93a2b' },
    { id: 'pharmacy',  name: 'صيدلية',       color: '#1d9e6b' },
    { id: 'mall',      name: 'مول',          color: '#155a7d' },
    { id: 'center',    name: 'سنتر',         color: '#0e3d52' },
    { id: 'cafe',      name: 'كافيه ومطعم',  color: '#9a6503' }
  ],

  /* حالة الزيارة مشتقة لليوم: not_visited أحمر / visited أخضر / closed برتقالي */
  customers: [
    /* — خطة عكرمة: عملاء أحمد الحلبي — */
    { id: 'c-ak-01', name: 'بقالية عكرمة',        owner: 'أبو كريم',     neighborhood: 'عكرمة', categoryId: 'grocery', repId: 'u-ahmad', phone: '0933111001', street: 'شارع عكرمة الرئيسي',        balance: 4200,  lat: 34.703422, lon: 36.722737, visitState: 'visited' },
    { id: 'c-ak-02', name: 'سوبر ماركت الياسمين', owner: 'سامر حداد',    neighborhood: 'عكرمة', categoryId: 'super',   repId: 'u-ahmad', phone: '0933111002', street: 'جانب مدرسة عكرمة',          balance: 18750, lat: 34.705018, lon: 36.724885, visitState: 'visited' },
    { id: 'c-ak-03', name: 'ميني ماركت الفرح',    owner: 'أم ليلى',      neighborhood: 'عكرمة', categoryId: 'mini',    repId: 'u-ahmad', phone: '0933111003', street: 'حارة الجامع',               balance: 2600,  lat: 34.702849, lon: 36.718078, visitState: 'not_visited' },
    { id: 'c-ak-04', name: 'بقالية النصر',        owner: 'حسن العلي',    neighborhood: 'عكرمة', categoryId: 'grocery', repId: 'u-ahmad', phone: '0933111004', street: 'مقابل الحديقة',             balance: 0,     lat: 34.701361, lon: 36.719401, visitState: 'not_visited' },
    { id: 'c-ak-05', name: 'كشك أبو علي',         owner: 'علي الشامي',   neighborhood: 'عكرمة', categoryId: 'kiosk',   repId: 'u-ahmad', phone: '0933111005', street: 'زاوية الشارع الرئيسي',      balance: 850,   lat: 34.698955, lon: 36.727544, visitState: 'closed' },
    { id: 'c-ak-06', name: 'سوبر ماركت البركة',   owner: 'أبو فادي',     neighborhood: 'عكرمة', categoryId: 'super',   repId: 'u-ahmad', phone: '0933111006', street: 'طريق وادي الذهب',           balance: 22400, lat: 34.705504, lon: 36.717613, visitState: 'visited' },
    { id: 'c-ak-07', name: 'بقالية الأمل',        owner: 'محمود السيد',  neighborhood: 'عكرمة', categoryId: 'grocery', repId: 'u-ahmad', phone: '0933111007', street: 'حارة المدرسة',              balance: 5100,  lat: 34.701128, lon: 36.724380, visitState: 'not_visited' },
    { id: 'c-ak-08', name: 'ميني ماركت الشام',    owner: 'رنا خليل',     neighborhood: 'عكرمة', categoryId: 'mini',    repId: 'u-ahmad', phone: '0933111008', street: 'جانب الصيدلية',             balance: 7300,  lat: 34.702698, lon: 36.725884, visitState: 'not_visited' },
    { id: 'c-ak-09', name: 'صيدلية عكرمة',        owner: 'د. هبة نصور',  neighborhood: 'عكرمة', categoryId: 'pharmacy',repId: 'u-ahmad', phone: '0933111009', street: 'الشارع الرئيسي',            balance: 12900, lat: 34.700514, lon: 36.722697, visitState: 'visited' },
    { id: 'c-ak-10', name: 'بقالية أبو سامر',     owner: 'سامر الحمصي',  neighborhood: 'عكرمة', categoryId: 'grocery', repId: 'u-ahmad', phone: '0933111010', street: 'خلف الجامع',                balance: 1900,  lat: 34.703168, lon: 36.724404, visitState: 'not_visited' },
    { id: 'c-ak-11', name: 'سنتر عكرمة',          owner: 'إدارة السنتر', neighborhood: 'عكرمة', categoryId: 'center',  repId: 'u-ahmad', phone: '0933111011', street: 'مدخل الحي الشمالي',         balance: 45000, lat: 34.705577, lon: 36.719068, visitState: 'not_visited' },
    { id: 'c-ak-12', name: 'كافيه الليالي',       owner: 'وسيم عبود',    neighborhood: 'عكرمة', categoryId: 'cafe',    repId: 'u-ahmad', phone: '0933111012', street: 'ساحة عكرمة',                balance: 3400,  lat: 34.705793, lon: 36.721574, visitState: 'closed' },
    { id: 'c-ak-13', name: 'ميني ماركت النور',    owner: 'فادي الحلبي',  neighborhood: 'عكرمة', categoryId: 'mini',    repId: 'u-ahmad', phone: '0933111013', street: 'حارة الفرن',                balance: 980,   lat: 34.704832, lon: 36.723558, visitState: 'visited' },
    { id: 'c-ak-14', name: 'بقالية الكرم',        owner: 'أبو وائل',     neighborhood: 'عكرمة', categoryId: 'grocery', repId: 'u-ahmad', phone: '0933111014', street: 'طريق كرم الزيتون',          balance: 6100,  lat: 34.703774, lon: 36.717280, visitState: 'not_visited' },

    /* — عملاء آخرون من التخيلية المعتمدة (أحياء وأقسام مختلفة) — */
    { id: 'c-01', name: 'سوبر ماركت النور',     owner: 'أبو سامر الحمصي', neighborhood: 'الخالدية', categoryId: 'super',     repId: 'u-ahmad',  phone: '0933214508', street: 'شارع الخالدية الرئيسي، مقابل جامع خالد بن الوليد', balance: 12500, lat: 34.7392, lon: 36.7158, visitState: 'visited' },
    { id: 'c-02', name: 'بقالية الأخوة',        owner: 'محمود العبد',     neighborhood: 'البياضة',  categoryId: 'grocery',   repId: 'u-ahmad',  phone: '0944871220', street: 'شارع البياضة، جانب المدرسة',                     balance: 3400,  lat: 34.7436, lon: 36.7282, visitState: 'visited' },
    { id: 'c-03', name: 'صيدلية الشفاء',        owner: 'د. لينا حداد',    neighborhood: 'الزهراء',  categoryId: 'pharmacy',  repId: 'u-khaled', phone: '0933908441', street: 'شارع الزهراء الرئيسي',                           balance: 7200,  lat: 34.7229, lon: 36.7354, visitState: 'not_visited' },
    { id: 'c-04', name: 'كافيه الساعة',         owner: 'رامي الشامي',     neighborhood: 'الحميدية', categoryId: 'cafe',      repId: 'u-khaled', phone: '0955402118', street: 'حمص القديمة، قرب سوق الحشيش',                    balance: 0,     lat: 34.7339, lon: 36.7114, visitState: 'visited' },
    { id: 'c-05', name: 'مستودع الشام للجملة',  owner: 'الحاج وليد قصاب', neighborhood: 'الصناعة',  categoryId: 'wholesale', repId: 'u-sara',   phone: '0932556914', street: 'المنطقة الصناعية، الشارع الثاني',                 balance: 86000, lat: 34.7266, lon: 36.7434, visitState: 'not_visited' },
    { id: 'c-06', name: 'سوبر ماركت الوعر',     owner: 'أبو رامي',        neighborhood: 'الوعر',    categoryId: 'super',     repId: 'u-sara',   phone: '0933222006', street: 'شارع الوعر الرئيسي',                             balance: 15800, lat: 34.7450, lon: 36.6860, visitState: 'visited' },
    { id: 'c-07', name: 'بقالية الغوطة',        owner: 'أم عمر',          neighborhood: 'الغوطة',   categoryId: 'grocery',   repId: 'u-sara',   phone: '0933222007', street: 'جانب حديقة الغوطة',                              balance: 2100,  lat: 34.7285, lon: 36.7005, visitState: 'closed' },
    { id: 'c-08', name: 'ميني ماركت النزهة',    owner: 'خالد النجار',     neighborhood: 'النزهة',   categoryId: 'mini',      repId: 'u-khaled', phone: '0933222008', street: 'شارع النزهة',                                    balance: 4700,  lat: 34.7110, lon: 36.7175, visitState: 'not_visited' }
  ],

  plans: [
    { id: 'pl-akrama', name: 'خطة اليوم — عكرمة', day: 'اليوم', repId: 'u-ahmad', neighborhoods: ['عكرمة'],
      customerIds: ['c-ak-01','c-ak-02','c-ak-03','c-ak-04','c-ak-05','c-ak-06','c-ak-07','c-ak-08','c-ak-09','c-ak-10','c-ak-11','c-ak-12','c-ak-13','c-ak-14'], status: 'جارية الآن' },
    { id: 'pl-mon', name: 'خطة الاثنين — أحياء حمص الشرقية', day: 'الاثنين', repId: 'u-ahmad',  neighborhoods: ['الخالدية', 'البياضة', 'الزهراء'], customerIds: ['c-01', 'c-02'], status: 'مجدولة' },
    { id: 'pl-wed', name: 'خطة الأربعاء — أحياء حمص الغربية', day: 'الأربعاء', repId: 'u-sara',  neighborhoods: ['الوعر', 'الغوطة', 'الحمرا'],     customerIds: ['c-06', 'c-07'], status: 'مجدولة' },
    { id: 'pl-sun', name: 'خطة الأحد — أحياء حمص الشرقية',    day: 'الأحد',    repId: 'u-khaled', neighborhoods: ['وادي الذهب', 'عكرمة', 'كرم الزيتون'], customerIds: ['c-03', 'c-08'], status: 'مجدولة' }
  ],

  products: [
    { id: 'p-01', name: 'عصير برتقال 1 لتر',   unit: 'كرتونة', price: 145 },
    { id: 'p-02', name: 'مياه معدنية 0.5 لتر', unit: 'رزمة',   price: 60 },
    { id: 'p-03', name: 'بسكويت شوكولا',       unit: 'كرتونة', price: 210 },
    { id: 'p-04', name: 'مشروب غازي 330 مل',   unit: 'كرتونة', price: 175 },
    { id: 'p-05', name: 'حليب طويل الأجل 1 لتر', unit: 'كرتونة', price: 320 },
    { id: 'p-06', name: 'قهوة عربية 250 غ',    unit: 'علبة',   price: 95 }
  ],

  /* مخزون سيارة كل مندوب (السيارة وحدة المندوب — قرار المالك 6) */
  vehicleStock: [
    { repId: 'u-ahmad',  productId: 'p-01', qty: 24 }, { repId: 'u-ahmad',  productId: 'p-02', qty: 40 },
    { repId: 'u-ahmad',  productId: 'p-03', qty: 18 }, { repId: 'u-ahmad',  productId: 'p-04', qty: 30 },
    { repId: 'u-ahmad',  productId: 'p-05', qty: 12 }, { repId: 'u-ahmad',  productId: 'p-06', qty: 9 },
    { repId: 'u-sara',   productId: 'p-01', qty: 15 }, { repId: 'u-sara',   productId: 'p-04', qty: 22 },
    { repId: 'u-khaled', productId: 'p-02', qty: 25 }, { repId: 'u-khaled', productId: 'p-03', qty: 10 }
  ],

  invoices: [
    { id: 'inv-1048', number: 1048, customerId: 'c-ak-02', repId: 'u-ahmad', total: 3250, status: 'صادرة', date: 'اليوم' },
    { id: 'inv-1047', number: 1047, customerId: 'c-01',    repId: 'u-ahmad', total: 5800, status: 'صادرة', date: 'اليوم' },
    { id: 'inv-1046', number: 1046, customerId: 'c-06',    repId: 'u-sara',  total: 4100, status: 'صادرة', date: 'أمس' }
  ],
  receipts: [
    { id: 'rc-221', number: 221, customerId: 'c-ak-01', repId: 'u-ahmad', amount: 2000, date: 'اليوم' },
    { id: 'rc-220', number: 220, customerId: 'c-02',    repId: 'u-ahmad', amount: 3400, date: 'اليوم' }
  ]
};
