-- Captain كابتن — 0004 seed: reference data + Homs geography (plan file 07 approved lists)
-- Sections per task/owner: eastern (default), western, countryside (rural towns of west/north/south/east combined).
-- Boundaries: 68 from mockup DISTRICT_GEO (9 osm real, 59 approximate imported); remaining neighborhoods pending OSM/manual.
begin;
insert into public.roles(code,name_ar,sort_order) values
 ('general_manager','مدير عام',1),('supervisor','مشرف',2),('representative','مندوب',3)
on conflict (code) do nothing;
insert into public.visit_outcomes(code,name_ar,sort_order) values
 ('sold','تم البيع',1),('no_order','لم يطلب',2),('postponed','تأجيل',3),('closed','محل مغلق',4)
on conflict (code) do nothing;
insert into public.contact_roles(name_ar,sort_order)
select v.name_ar, v.ord from (values ('مالك المحل',1),('مدير المحل',2),('محاسب',3),('أمين مستودع',4),('موظف مبيعات',5)) as v(name_ar,ord)
where not exists (select 1 from public.contact_roles c where c.name_ar=v.name_ar);
insert into public.permissions(code,name_ar,category_ar,sort_order) values
 ('items.view_cost','عرض سعر الشراء','مواد',1),('audit.view','عرض سجل التدقيق','إدارة',2),
 ('customer.create','إضافة عميل','عملاء',3),('customer.edit','تعديل عميل','عملاء',4),
 ('credit_ceiling.edit','تعديل سقف الدين','حسابات',5),('credit.override','تجاوز سقف الدين','حسابات',6),
 ('invoice.create','إنشاء فاتورة','محاسبة',7),('invoice.cancel','إلغاء فاتورة','محاسبة',8),
 ('payment.record','تسجيل قبض','محاسبة',9),('plan.manage','إدارة الخطط','توزيع',10),
 ('visit_code.rotate','تدوير كود الزيارة','توزيع',11),('visit_code.export','تصدير أكواد الزيارة','توزيع',12),
 ('expense.approve','اعتماد مصروف','محاسبة',13),('inventory.count_approve','اعتماد جرد','مستودع',14),
 ('loading.approve','اعتماد تحميل','مستودع',15),('geography.manage','إدارة الجغرافيا','إدارة',16),
 ('reports.export','تصدير تقارير','تقارير',17),('staff.manage','إدارة الموظفين','إدارة',18),
 ('customer_categories.manage','إدارة تصنيفات العملاء','عملاء',19),('item_categories.manage','إدارة تصنيفات المواد','مواد',20),
 ('units_of_measure.manage','إدارة الوحدات','مواد',21),('no_order_reasons.manage','إدارة أسباب لم يطلب','توزيع',22),
 ('items.manage','إدارة المواد','مواد',23),('item_units.manage','إدارة وحدات المادة','مواد',24),
 ('expense_categories.manage','إدارة تصنيفات المصاريف','محاسبة',25),('warehouses.manage','إدارة المستودعات','مستودع',26),
 ('vehicles.manage','إدارة السيارات','مستودع',27),('company_settings.manage','إدارة إعدادات الشركة','إدارة',28),
 ('role_permissions.manage','إدارة صلاحيات الأدوار','إدارة',29)
on conflict (code) do nothing;
-- subscription plans: prices/limits NOT decided by owner yet -> inactive, non-public placeholders
insert into public.subscription_plans(code,name_ar,price,max_representatives,is_active,is_public,sort_order) values
 ('basic','الأساسية',0,5,false,false,1),('pro','الاحترافية',0,20,false,false,2),('enterprise','المؤسسات',0,null,false,false,3)
on conflict (code) do nothing;
insert into public.app_settings(key,value,description_ar,is_public) values
 ('maintenance_mode','{"enabled":false,"message_ar":""}'::jsonb,'وضع الصيانة',true),
 ('self_registration_enabled','false'::jsonb,'التسجيل الذاتي للشركات',false)
on conflict (key) do nothing;

insert into public.cities(name_ar,sort_order,center_lat,center_lng,default_zoom)
select 'حمص',1,34.7324000,36.7137000,12
where not exists (select 1 from public.cities where name_ar='حمص' and company_id is null);
insert into public.sections(city_id,name_ar,sort_order)
select (select id from public.cities where name_ar='حمص' and company_id is null), v.name_ar, v.ord
from (values ('أحياء حمص الشرقية',1),('أحياء حمص الغربية',2),('ريف حمص',3)) as v(name_ar,ord)
where not exists (select 1 from public.sections s where s.name_ar=v.name_ar and s.company_id is null);

insert into public.neighborhoods(section_id,name_ar,sort_order) values
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), 'الخالدية', 0),
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), 'البياضة', 1),
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), 'دير بعلبة', 2),
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), 'الزهراء', 3),
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), 'جب الجندلي', 4),
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), 'السبيل', 5),
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), 'العباسية - المهاجرين', 6),
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), 'الأرمن', 7),
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), 'وادي الذهب', 8),
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), 'النزهة', 9),
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), 'عكرمة', 10),
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), 'كرم الزيتون', 11),
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), 'كرم اللوز', 12),
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), 'كرم شمشم', 13),
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), 'ضاحية الوليد', 14),
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), 'العدوية', 15),
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), 'عشيرة', 16),
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), 'حي الخضر', 17),
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), 'باب السباع', 18),
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), 'النازحين', 19),
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), 'بني سباعي', 20),
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), 'جمال الدين', 21),
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), 'المريجة', 22)
on conflict do nothing;
insert into public.neighborhoods(section_id,name_ar,sort_order)
select (select id from public.sections where name_ar='أحياء حمص الشرقية'),'حمص القديمة',100
where not exists (select 1 from public.neighborhoods where name_ar='حمص القديمة' and company_id is null);
insert into public.neighborhoods(section_id,parent_neighborhood_id,name_ar,sort_order) values

  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), (select id from public.neighborhoods where name_ar='حمص القديمة' and company_id is null), 'باب الدريب', 0), 
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), (select id from public.neighborhoods where name_ar='حمص القديمة' and company_id is null), 'باب التركمان', 1), 
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), (select id from public.neighborhoods where name_ar='حمص القديمة' and company_id is null), 'الحميدية', 2), 
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), (select id from public.neighborhoods where name_ar='حمص القديمة' and company_id is null), 'باب هود', 3), 
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), (select id from public.neighborhoods where name_ar='حمص القديمة' and company_id is null), 'باب تدمر', 4), 
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), (select id from public.neighborhoods where name_ar='حمص القديمة' and company_id is null), 'بستان الديوان', 5), 
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), (select id from public.neighborhoods where name_ar='حمص القديمة' and company_id is null), 'الورشة', 6), 
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), (select id from public.neighborhoods where name_ar='حمص القديمة' and company_id is null), 'وادي السايح', 7), 
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), (select id from public.neighborhoods where name_ar='حمص القديمة' and company_id is null), 'الصفصافة', 8), 
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), (select id from public.neighborhoods where name_ar='حمص القديمة' and company_id is null), 'ضهر المغارة', 9), 
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), (select id from public.neighborhoods where name_ar='حمص القديمة' and company_id is null), 'الفاخورة', 10), 
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), (select id from public.neighborhoods where name_ar='حمص القديمة' and company_id is null), 'العصياتي', 11), 
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), (select id from public.neighborhoods where name_ar='حمص القديمة' and company_id is null), 'سوق الحشيش', 12), 
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), (select id from public.neighborhoods where name_ar='حمص القديمة' and company_id is null), 'الصليبة', 13), 
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), (select id from public.neighborhoods where name_ar='حمص القديمة' and company_id is null), 'باب المسدود', 14), 
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), (select id from public.neighborhoods where name_ar='حمص القديمة' and company_id is null), 'سوق الناعورة', 15), 
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), (select id from public.neighborhoods where name_ar='حمص القديمة' and company_id is null), 'تحت المئذنتين', 16), 
  ((select id from public.sections where name_ar='أحياء حمص الشرقية'), (select id from public.neighborhoods where name_ar='حمص القديمة' and company_id is null), 'الكثيب', 17)
on conflict do nothing;
insert into public.neighborhoods(section_id,name_ar,sort_order) values
  ((select id from public.sections where name_ar='أحياء حمص الغربية'), 'الوعر', 0),
  ((select id from public.sections where name_ar='أحياء حمص الغربية'), 'الغوطة', 1),
  ((select id from public.sections where name_ar='أحياء حمص الغربية'), 'البغطاسية', 2),
  ((select id from public.sections where name_ar='أحياء حمص الغربية'), 'الدبلان', 3),
  ((select id from public.sections where name_ar='أحياء حمص الغربية'), 'الحمرا', 4),
  ((select id from public.sections where name_ar='أحياء حمص الغربية'), 'الملعب', 5),
  ((select id from public.sections where name_ar='أحياء حمص الغربية'), 'المحطة', 6),
  ((select id from public.sections where name_ar='أحياء حمص الغربية'), 'الإنشاءات', 7),
  ((select id from public.sections where name_ar='أحياء حمص الغربية'), 'كرم الشامي', 8),
  ((select id from public.sections where name_ar='أحياء حمص الغربية'), 'القصور', 9),
  ((select id from public.sections where name_ar='أحياء حمص الغربية'), 'القرابيص', 10),
  ((select id from public.sections where name_ar='أحياء حمص الغربية'), 'جورة الشياح', 11),
  ((select id from public.sections where name_ar='أحياء حمص الغربية'), 'بابا عمرو', 12),
  ((select id from public.sections where name_ar='أحياء حمص الغربية'), 'السلطانية', 13),
  ((select id from public.sections where name_ar='أحياء حمص الغربية'), 'جوبر', 14),
  ((select id from public.sections where name_ar='أحياء حمص الغربية'), 'الفردوس', 15),
  ((select id from public.sections where name_ar='أحياء حمص الغربية'), 'الميماس', 16),
  ((select id from public.sections where name_ar='أحياء حمص الغربية'), 'البساتين', 17),
  ((select id from public.sections where name_ar='أحياء حمص الغربية'), 'الشماس', 18),
  ((select id from public.sections where name_ar='أحياء حمص الغربية'), 'الأدخار', 19),
  ((select id from public.sections where name_ar='أحياء حمص الغربية'), 'الصناعة', 20),
  ((select id from public.sections where name_ar='أحياء حمص الغربية'), 'الحصوية', 21),
  ((select id from public.sections where name_ar='أحياء حمص الغربية'), 'المخيم', 22)
on conflict do nothing;
insert into public.neighborhoods(section_id,name_ar,sort_order) values
  ((select id from public.sections where name_ar='ريف حمص'), 'فيروزة', 0),
  ((select id from public.sections where name_ar='ريف حمص'), 'زيدل', 1),
  ((select id from public.sections where name_ar='ريف حمص'), 'تلكلخ', 2),
  ((select id from public.sections where name_ar='ريف حمص'), 'شين', 3),
  ((select id from public.sections where name_ar='ريف حمص'), 'الحواش', 4),
  ((select id from public.sections where name_ar='ريف حمص'), 'الناصرة', 5),
  ((select id from public.sections where name_ar='ريف حمص'), 'مرمريتا', 6),
  ((select id from public.sections where name_ar='ريف حمص'), 'الحصن', 7),
  ((select id from public.sections where name_ar='ريف حمص'), 'مشتى عازار', 8),
  ((select id from public.sections where name_ar='ريف حمص'), 'رباح', 9),
  ((select id from public.sections where name_ar='ريف حمص'), 'حديدة', 10),
  ((select id from public.sections where name_ar='ريف حمص'), 'خربة تين نور', 11),
  ((select id from public.sections where name_ar='ريف حمص'), 'القبو', 12),
  ((select id from public.sections where name_ar='ريف حمص'), 'الربوة', 13),
  ((select id from public.sections where name_ar='ريف حمص'), 'المزينة', 14),
  ((select id from public.sections where name_ar='ريف حمص'), 'تلدو (الحولة)', 15),
  ((select id from public.sections where name_ar='ريف حمص'), 'كفرلاها (الحولة)', 16),
  ((select id from public.sections where name_ar='ريف حمص'), 'تل ذهب (الحولة)', 17),
  ((select id from public.sections where name_ar='ريف حمص'), 'الرستن', 18),
  ((select id from public.sections where name_ar='ريف حمص'), 'تلبيسة', 19),
  ((select id from public.sections where name_ar='ريف حمص'), 'تيرمعلة', 20),
  ((select id from public.sections where name_ar='ريف حمص'), 'الدار الكبيرة', 21),
  ((select id from public.sections where name_ar='ريف حمص'), 'الغنطو', 22),
  ((select id from public.sections where name_ar='ريف حمص'), 'دير فول', 23),
  ((select id from public.sections where name_ar='ريف حمص'), 'الزعفرانية', 24),
  ((select id from public.sections where name_ar='ريف حمص'), 'أم شرشوح', 25),
  ((select id from public.sections where name_ar='ريف حمص'), 'الفرحانية', 26),
  ((select id from public.sections where name_ar='ريف حمص'), 'السعن الأسود', 27),
  ((select id from public.sections where name_ar='ريف حمص'), 'المجدل', 28),
  ((select id from public.sections where name_ar='ريف حمص'), 'عز الدين', 29),
  ((select id from public.sections where name_ar='ريف حمص'), 'غرناطة (الغجر)', 30),
  ((select id from public.sections where name_ar='ريف حمص'), 'كفرنان', 31),
  ((select id from public.sections where name_ar='ريف حمص'), 'تسنين', 32),
  ((select id from public.sections where name_ar='ريف حمص'), 'كيسين', 33),
  ((select id from public.sections where name_ar='ريف حمص'), 'القصير', 34),
  ((select id from public.sections where name_ar='ريف حمص'), 'حسياء', 35),
  ((select id from public.sections where name_ar='ريف حمص'), 'شنشار', 36),
  ((select id from public.sections where name_ar='ريف حمص'), 'قطينة', 37),
  ((select id from public.sections where name_ar='ريف حمص'), 'البويضة الشرقية', 38),
  ((select id from public.sections where name_ar='ريف حمص'), 'ربلة', 39),
  ((select id from public.sections where name_ar='ريف حمص'), 'الضبعة', 40),
  ((select id from public.sections where name_ar='ريف حمص'), 'الغسانية', 41),
  ((select id from public.sections where name_ar='ريف حمص'), 'صدد', 42),
  ((select id from public.sections where name_ar='ريف حمص'), 'مهين', 43),
  ((select id from public.sections where name_ar='ريف حمص'), 'حفر', 44),
  ((select id from public.sections where name_ar='ريف حمص'), 'القريتين', 45),
  ((select id from public.sections where name_ar='ريف حمص'), 'المخرم الفوقاني', 46),
  ((select id from public.sections where name_ar='ريف حمص'), 'جب الجراح', 47),
  ((select id from public.sections where name_ar='ريف حمص'), 'عين النسر', 48),
  ((select id from public.sections where name_ar='ريف حمص'), 'الرقاما', 49),
  ((select id from public.sections where name_ar='ريف حمص'), 'الفرقلس', 50),
  ((select id from public.sections where name_ar='ريف حمص'), 'تدمر', 51),
  ((select id from public.sections where name_ar='ريف حمص'), 'السخنة', 52),
  ((select id from public.sections where name_ar='ريف حمص'), 'المشرفة', 53),
  ((select id from public.sections where name_ar='ريف حمص'), 'السنكري', 54),
  ((select id from public.sections where name_ar='ريف حمص'), 'الريان', 55),
  ((select id from public.sections where name_ar='ريف حمص'), 'أم صهريج', 56)
on conflict do nothing;
-- neighborhood boundaries from mockup DISTRICT_GEO: 9 osm (real), 59 approx (imported, approximate)
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.72596 34.72873,36.72609 34.72923,36.72757 34.7291,36.72784 34.72989,36.7285 34.72999,36.72662 34.73121,36.72443 34.73176,36.72239 34.73193,36.72247 34.73144,36.71992 34.73065,36.72003 34.72935,36.72159 34.729,36.72532 34.72956,36.72543 34.72876,36.72596 34.72873)))'), boundary_source='osm', center_lat=34.7300429, center_lng=36.7245829 where name_ar='باب تدمر' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.72483 34.73197,36.72378 34.73218,36.7219 34.7333,36.71715 34.73544,36.71611 34.7352,36.7159 34.73478,36.71372 34.73512,36.71379 34.73375,36.71358 34.73228,36.71399 34.73045,36.71775 34.72954,36.71834 34.72923,36.71831 34.72898,36.72003 34.72935,36.71992 34.73065,36.72247 34.73144,36.72239 34.73193,36.72443 34.73176,36.72536 34.73143,36.72483 34.73197)))'), boundary_source='osm', center_lat=34.7320411, center_lng=36.7191447 where name_ar='الحميدية' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.71039 34.74071,36.70906 34.74174,36.70736 34.74096,36.70654 34.74344,36.70617 34.74392,36.70391 34.74557,36.69985 34.74779,36.70007 34.74482,36.70356 34.73956,36.70748 34.73543,36.7081 34.7338,36.70822 34.73237,36.70902 34.73054,36.71011 34.73111,36.71361 34.73242,36.71368 34.73271,36.71395 34.73848,36.7127 34.73891,36.71039 34.74071)))'), boundary_source='osm', center_lat=34.7385711, center_lng=36.7079878 where name_ar='جورة الشياح' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.70084 34.73659,36.70228 34.73825,36.70394 34.73917,36.70679 34.73633,36.70775 34.73484,36.70407 34.7309,36.70299 34.7295,36.70253 34.72771,36.70254 34.72667,36.69756 34.72514,36.69717 34.72606,36.69738 34.72789,36.69713 34.7303,36.6976 34.73135,36.69779 34.73241,36.69716 34.73251,36.69806 34.73638,36.69842 34.73667,36.70084 34.73659)))'), boundary_source='osm', center_lat=34.7321483, center_lng=36.7006667 where name_ar='الغوطة' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.70254 34.72667,36.70929 34.72871,36.70917 34.73029,36.70822 34.73237,36.70819 34.73332,36.70775 34.73484,36.70407 34.7309,36.70299 34.7295,36.70253 34.72771,36.70254 34.72667)))'), boundary_source='osm', center_lat=34.7304789, center_lng=36.7060833 where name_ar='البغطاسية' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.70476 34.74914,36.71554 34.74947,36.71454 34.74376,36.71458 34.7429,36.71395 34.73848,36.7127 34.73891,36.70906 34.74174,36.70736 34.74096,36.70654 34.74344,36.70617 34.74392,36.70391 34.74557,36.69964 34.74788,36.69964 34.74809,36.70147 34.74861,36.70476 34.74914)))'), boundary_source='osm', center_lat=34.7444907, center_lng=36.7078471 where name_ar='القصور' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.71399 34.76626,36.71345 34.763,36.70862 34.76278,36.70379 34.76587,36.70121 34.76579,36.69812 34.75926,36.70181 34.75303,36.70577 34.75242,36.70578 34.75014,36.69756 34.7489,36.69744 34.74843,36.69771 34.74825,36.69964 34.74788,36.69964 34.74809,36.70147 34.74861,36.70506 34.74918,36.71554 34.74947,36.71813 34.76629,36.71399 34.76626)))'), boundary_source='osm', center_lat=34.7552028, center_lng=36.7047072 where name_ar='الحصوية' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.69371 34.74933,36.69744 34.74843,36.69597 34.74949,36.69515 34.74987,36.69119 34.75012,36.68861 34.74927,36.68645 34.7465,36.67673 34.74968,36.6765 34.74947,36.67152 34.74784,36.67812 34.73914,36.68765 34.74195,36.69371 34.74933)))'), boundary_source='osm', center_lat=34.7475908, center_lng=36.6865867 where name_ar='الميماس' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.67812 34.73914,36.67512 34.73826,36.67146 34.73619,36.66477 34.73147,36.6619 34.72824,36.66143 34.72859,36.65494 34.73643,36.65635 34.73851,36.65855 34.74027,36.66327 34.74359,36.66662 34.74573,36.67152 34.74784,36.67812 34.73914)))'), boundary_source='osm', center_lat=34.7378550, center_lng=36.6653375 where name_ar='الوعر' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.72376 34.73919,36.72319 34.74099,36.72211 34.74265,36.72028 34.74393,36.71789 34.74405,36.71491 34.74509,36.7135 34.74279,36.7112 34.74146,36.7124 34.73919,36.71379 34.7378,36.71364 34.7357,36.71563 34.73471,36.71789 34.73509,36.72059 34.73384,36.72058 34.73698,36.72361 34.73725,36.72376 34.73919)))'), boundary_source='imported', center_lat=34.7394194, center_lng=36.7178106 where name_ar='الخالدية' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.73448 34.743,36.73424 34.74478,36.73382 34.74695,36.73076 34.74649,36.729 34.74627,36.72742 34.74614,36.72533 34.74602,36.72311 34.745,36.72314 34.743,36.72319 34.74103,36.72414 34.73901,36.72674 34.73852,36.729 34.73815,36.73201 34.73704,36.7333 34.73947,36.73464 34.74108,36.73448 34.743)))'), boundary_source='imported', center_lat=34.7426219, center_lng=36.7290200 where name_ar='البياضة' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.75259 34.756,36.75078 34.75763,36.75038 34.7596,36.74872 34.76139,36.746 34.76306,36.74281 34.76233,36.73944 34.76139,36.73943 34.75823,36.73889 34.756,36.73943 34.75377,36.74097 34.75187,36.74436 34.75275,36.746 34.74762,36.74872 34.75061,36.75103 34.75187,36.74974 34.75473,36.75259 34.756)))'), boundary_source='imported', center_lat=34.7561781, center_lng=36.7455806 where name_ar='دير بعلبة' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.74041 34.7335,36.74001 34.73537,36.73868 34.73693,36.7362 34.73687,36.7345 34.73835,36.73242 34.73763,36.73125 34.73617,36.73005 34.73501,36.72811 34.7335,36.72883 34.73157,36.72948 34.72938,36.73237 34.72928,36.7345 34.72933,36.73689 34.72876,36.73914 34.72969,36.73996 34.73164,36.74041 34.7335)))'), boundary_source='imported', center_lat=34.7333112, center_lng=36.7345500 where name_ar='الزهراء' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.73681 34.7305,36.73383 34.73231,36.73268 34.73393,36.73151 34.73647,36.7285 34.73373,36.72666 34.73415,36.72482 34.73352,36.72514 34.73164,36.72259 34.7305,36.72304 34.72864,36.72587 34.72834,36.72573 34.72501,36.7285 34.72565,36.73076 34.72602,36.73268 34.72707,36.7321 34.72928,36.73681 34.7305)))'), boundary_source='imported', center_lat=34.7304225, center_lng=36.7288262 where name_ar='جب الجندلي' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.7401 34.73912,36.73499 34.74015,36.73683 34.74313,36.73428 34.74373,36.73195 34.74467,36.72984 34.74331,36.72821 34.74219,36.72647 34.74098,36.72407 34.73912,36.72568 34.73699,36.72777 34.73569,36.72976 34.73478,36.73195 34.7322,36.73421 34.73464,36.73626 34.73558,36.73784 34.73712,36.7401 34.73912)))'), boundary_source='imported', center_lat=34.7389625, center_lng=36.7318881 where name_ar='السبيل' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.73827 34.7175,36.73733 34.71965,36.73442 34.72031,36.7324 34.72027,36.731 34.72024,36.72963 34.72021,36.72628 34.72137,36.72549 34.71937,36.72369 34.7175,36.72377 34.71504,36.72773 34.71482,36.72875 34.71304,36.731 34.7133,36.73269 34.71414,36.73466 34.7145,36.73538 34.71601,36.73827 34.7175)))'), boundary_source='imported', center_lat=34.7173294, center_lng=36.7307806 where name_ar='العباسية - المهاجرين' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.73191 34.7105,36.73146 34.71236,36.72929 34.7132,36.72796 34.71438,36.726 34.71524,36.72371 34.71504,36.72255 34.71333,36.72041 34.7124,36.7214 34.7105,36.72218 34.7092,36.72289 34.70794,36.72387 34.70628,36.726 34.70648,36.72826 34.70602,36.72916 34.70791,36.729 34.70948,36.73191 34.7105)))'), boundary_source='imported', center_lat=34.7106413, center_lng=36.7260031 where name_ar='الأرمن' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.73341 34.7025,36.73296 34.70436,36.7298 34.70439,36.72936 34.70619,36.7275 34.70735,36.72524 34.70698,36.72476 34.70475,36.72204 34.70436,36.71947 34.7025,36.72007 34.69997,36.72332 34.69907,36.72607 34.69966,36.7275 34.69765,36.72976 34.69802,36.73095 34.69967,36.73054 34.70147,36.73341 34.7025)))'), boundary_source='imported', center_lat=34.7024306, center_lng=36.7270469 where name_ar='وادي الذهب' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.7282 34.71252,36.72764 34.71519,36.72279 34.71497,36.72119 34.71528,36.7198 34.71737,36.71754 34.717,36.717 34.71482,36.71269 34.71494,36.71236 34.71252,36.71229 34.70997,36.71562 34.70909,36.71748 34.70792,36.7198 34.70748,36.72195 34.70826,36.72505 34.70821,36.72482 34.71081,36.7282 34.71252)))'), boundary_source='imported', center_lat=34.7122719, center_lng=36.7197637 where name_ar='النزهة' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.72637 34.7115,36.72267 34.71275,36.72327 34.71501,36.7207 34.71488,36.719 34.71469,36.71734 34.71479,36.7148 34.71495,36.7124 34.71374,36.71234 34.7115,36.71226 34.70921,36.71329 34.70681,36.71712 34.70778,36.719 34.70705,36.72086 34.70781,36.72274 34.70843,36.72421 34.70973,36.72637 34.7115)))'), boundary_source='imported', center_lat=34.7112894, center_lng=36.7186481 where name_ar='عكرمة' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.73797 34.70846,36.73752 34.71032,36.73624 34.71189,36.73514 34.71457,36.73206 34.71342,36.72969 34.71315,36.7278 34.71196,36.72497 34.71087,36.72491 34.70846,36.72604 34.70641,36.72713 34.70441,36.72977 34.70392,36.73206 34.70361,36.73432 34.70398,36.73624 34.70503,36.73752 34.7066,36.73797 34.70846)))'), boundary_source='imported', center_lat=34.7085662, center_lng=36.7318363 where name_ar='كرم الزيتون' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.728 34.71423,36.72758 34.71597,36.72699 34.71793,36.72469 34.71861,36.72248 34.71908,36.72022 34.71871,36.7183 34.71766,36.71702 34.71609,36.71657 34.71423,36.71702 34.71237,36.72029 34.71243,36.71976 34.70884,36.72248 34.70888,36.72431 34.71061,36.72603 34.71131,36.72825 34.71227,36.728 34.71423)))'), boundary_source='imported', center_lat=34.7143262, center_lng=36.7224994 where name_ar='كرم اللوز' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.71923 34.70333,36.71885 34.7047,36.7184 34.70626,36.71706 34.70776,36.71483 34.70688,36.71224 34.70846,36.71198 34.70567,36.70901 34.70531,36.70892 34.70333,36.71187 34.70232,36.71183 34.70087,36.71181 34.69734,36.71483 34.69768,36.71717 34.69869,36.71935 34.69962,36.71963 34.7017,36.71923 34.70333)))'), boundary_source='imported', center_lat=34.7031200, center_lng=36.7148131 where name_ar='ضاحية الوليد' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.7267 34.71965,36.72642 34.72078,36.72613 34.72214,36.72538 34.72416,36.7231 34.72485,36.72113 34.72355,36.71856 34.72338,36.71631 34.72196,36.71719 34.71965,36.71764 34.71779,36.7172 34.7148,36.72069 34.71487,36.7231 34.71499,36.72536 34.71518,36.72743 34.71609,36.72701 34.71832,36.7267 34.71965)))'), boundary_source='imported', center_lat=34.7195100, center_lng=36.7224594 where name_ar='العدوية' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.71641 34.7145,36.71596 34.71636,36.71304 34.71659,36.713 34.71945,36.7105 34.71935,36.70824 34.71898,36.70632 34.71793,36.70276 34.71713,36.70459 34.7145,36.70504 34.71264,36.70632 34.71107,36.70824 34.71002,36.7105 34.70965,36.71233 34.71087,36.71468 34.71107,36.71596 34.71264,36.71641 34.7145)))'), boundary_source='imported', center_lat=34.7145469, center_lng=36.7102431 where name_ar='عشيرة' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.71614 34.724,36.71978 34.7263,36.71848 34.7285,36.71592 34.72979,36.713 34.72953,36.71048 34.72899,36.70785 34.72823,36.70754 34.72586,36.70709 34.724,36.70754 34.72214,36.70882 34.72057,36.71149 34.72101,36.713 34.71942,36.71473 34.72056,36.71555 34.72191,36.71892 34.72199,36.71614 34.724)))'), boundary_source='imported', center_lat=34.7245500, center_lng=36.7128956 where name_ar='حي الخضر' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.726 34.72221,36.72525 34.72438,36.72199 34.72477,36.72041 34.72525,36.71887 34.7277,36.71661 34.72669,36.71469 34.72564,36.71264 34.72433,36.7126 34.72221,36.71289 34.72018,36.71351 34.71781,36.71661 34.71773,36.71887 34.71736,36.72198 34.71604,36.72403 34.71798,36.72594 34.7198,36.726 34.72221)))'), boundary_source='imported', center_lat=34.7218800, center_lng=36.7189306 where name_ar='باب السباع' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.74197 34.706,36.74234 34.70782,36.74165 34.70982,36.73926 34.71048,36.737 34.71085,36.73474 34.71048,36.73282 34.70943,36.72909 34.70869,36.7294 34.706,36.73 34.70362,36.73282 34.70257,36.73474 34.70152,36.737 34.70115,36.73926 34.70152,36.74124 34.70252,36.74164 34.70442,36.74197 34.706)))'), boundary_source='imported', center_lat=34.7060556, center_lng=36.7365606 where name_ar='النازحين' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.72946 34.7345,36.72575 34.73578,36.72551 34.73738,36.72422 34.73891,36.722 34.73916,36.71997 34.73852,36.71699 34.73862,36.71801 34.73586,36.71641 34.7345,36.71592 34.73243,36.71822 34.73139,36.72055 34.73163,36.722 34.73193,36.72332 34.73187,36.72592 34.73128,36.727 34.7328,36.72946 34.7345)))'), boundary_source='imported', center_lat=34.7347850, center_lng=36.7219531 where name_ar='بني سباعي' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.72601 34.729,36.72528 34.73148,36.72266 34.73283,36.72047 34.73389,36.718 34.73503,36.71604 34.73289,36.71387 34.73239,36.71099 34.73138,36.71051 34.729,36.71009 34.72631,36.71252 34.7245,36.71569 34.72442,36.718 34.72351,36.72076 34.72352,36.72306 34.72484,36.7254 34.72648,36.72601 34.729)))'), boundary_source='imported', center_lat=34.7288419, center_lng=36.7180844 where name_ar='جمال الدين' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.73049 34.72224,36.73004 34.7241,36.72702 34.72425,36.72598 34.72501,36.72458 34.72505,36.72325 34.72487,36.71987 34.72611,36.72081 34.72352,36.71867 34.72224,36.71912 34.72038,36.7204 34.71881,36.72232 34.71776,36.72458 34.71835,36.72721 34.71703,36.72722 34.72008,36.73049 34.72023,36.73049 34.72224)))'), boundary_source='imported', center_lat=34.7218769, center_lng=36.7245031 where name_ar='المريجة' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.70518 34.732,36.70736 34.7345,36.70423 34.73547,36.70162 34.73522,36.7 34.73545,36.69769 34.73659,36.69716 34.73433,36.69696 34.73303,36.69682 34.732,36.69694 34.73096,36.69718 34.72969,36.69723 34.7265,36.7 34.72596,36.7024 34.72725,36.7038 34.72888,36.70579 34.73003,36.70518 34.732)))'), boundary_source='imported', center_lat=34.7317412, center_lng=36.7006475 where name_ar='الدبلان' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.70813 34.738,36.70763 34.73991,36.70623 34.74147,36.70315 34.74029,36.702 34.74206,36.69974 34.74248,36.69782 34.74143,36.69654 34.73986,36.69434 34.738,36.6973 34.7364,36.69715 34.73402,36.70041 34.73485,36.702 34.7338,36.70503 34.73199,36.70687 34.734,36.70687 34.73635,36.70813 34.738)))'), boundary_source='imported', center_lat=34.7378069, center_lng=36.7019506 where name_ar='الحمرا' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.70808 34.734,36.70814 34.73524,36.70871 34.73746,36.70608 34.73714,36.7045 34.73872,36.7023 34.73836,36.70102 34.73686,36.69901 34.73587,36.69715 34.734,36.6999 34.73244,36.69956 34.72994,36.70208 34.7292,36.7045 34.72907,36.70727 34.7285,36.70893 34.73036,36.7114 34.73165,36.70808 34.734)))'), boundary_source='imported', center_lat=34.7336756, center_lng=36.7042894 where name_ar='الملعب' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.7105 34.72508,36.70986 34.72695,36.70858 34.72856,36.7065 34.72934,36.70435 34.72917,36.70229 34.72917,36.6994 34.72914,36.6995 34.72673,36.69756 34.72508,36.69889 34.72322,36.70017 34.72165,36.70261 34.72163,36.70435 34.72023,36.70661 34.7206,36.70853 34.72165,36.71123 34.72274,36.7105 34.72508)))'), boundary_source='imported', center_lat=34.7250588, center_lng=36.7044331 where name_ar='المحطة' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.70587 34.72268,36.70542 34.72454,36.70248 34.72475,36.70239 34.72749,36.69996 34.72603,36.69737 34.72781,36.69705 34.72507,36.69487 34.72441,36.69606 34.72268,36.69669 34.72157,36.69729 34.72049,36.69812 34.71904,36.69996 34.7162,36.70242 34.71781,36.70284 34.72031,36.7027 34.72175,36.70587 34.72268)))'), boundary_source='imported', center_lat=34.7226644, center_lng=36.7000931 where name_ar='الإنشاءات' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.71645 34.71652,36.71338 34.71749,36.71424 34.71956,36.7128 34.721,36.71054 34.72137,36.70828 34.721,36.70636 34.71995,36.70301 34.71908,36.70361 34.71652,36.70714 34.71536,36.70636 34.71309,36.70828 34.71204,36.71054 34.71167,36.71237 34.71288,36.71472 34.71309,36.71555 34.71482,36.71645 34.71652)))'), boundary_source='imported', center_lat=34.7165900, center_lng=36.7102269 where name_ar='كرم الشامي' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.69957 34.73,36.70092 34.73201,36.70034 34.73438,36.69716 34.73428,36.695 34.73485,36.69274 34.73448,36.69082 34.73343,36.69098 34.73137,36.68909 34.73,36.68954 34.72814,36.69082 34.72657,36.69274 34.72552,36.695 34.72446,36.69743 34.72518,36.69981 34.72605,36.69928 34.72854,36.69957 34.73)))'), boundary_source='imported', center_lat=34.7299537, center_lng=36.6950775 where name_ar='القرابيص' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.69757 34.71095,36.69711 34.71308,36.69432 34.7138,36.69357 34.71634,36.69085 34.71679,36.68795 34.7167,36.68582 34.71508,36.68428 34.71318,36.68374 34.71095,36.68428 34.70872,36.68575 34.70676,36.68919 34.70766,36.69085 34.70766,36.69326 34.70617,36.69668 34.70617,36.69587 34.70924,36.69757 34.71095)))'), boundary_source='imported', center_lat=34.7112031, center_lng=36.6906931 where name_ar='بابا عمرو' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.68881 34.70495,36.68836 34.70681,36.68681 34.70816,36.68516 34.70943,36.6829 34.7098,36.68064 34.70943,36.67872 34.70838,36.67744 34.70681,36.67699 34.70495,36.67744 34.70309,36.67872 34.70152,36.6801 34.6994,36.6829 34.7001,36.68516 34.70047,36.6862 34.70224,36.68836 34.70309,36.68881 34.70495)))'), boundary_source='imported', center_lat=34.7049144, center_lng=36.6827944 where name_ar='السلطانية' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.69963 34.706,36.69946 34.70786,36.69818 34.70943,36.69558 34.70913,36.694 34.70915,36.69081 34.71232,36.68855 34.71047,36.68912 34.70766,36.68809 34.706,36.68854 34.70414,36.68845 34.70145,36.6919 34.70183,36.694 34.70124,36.69667 34.70071,36.69924 34.7017,36.70049 34.70379,36.69963 34.706)))'), boundary_source='imported', center_lat=34.7058050, center_lng=36.6939194 where name_ar='جوبر' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.70061 34.714,36.70227 34.71579,36.69985 34.71634,36.69894 34.71784,36.697 34.72101,36.69474 34.71848,36.69282 34.71743,36.69154 34.71586,36.69109 34.714,36.68925 34.71137,36.69282 34.71057,36.69515 34.71033,36.697 34.71038,36.69821 34.71159,36.70118 34.71057,36.70246 34.71214,36.70061 34.714)))'), boundary_source='imported', center_lat=34.7142312, center_lng=36.6965581 where name_ar='الفردوس' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.69791 34.738,36.69746 34.73986,36.69618 34.74143,36.69426 34.74248,36.692 34.74285,36.68913 34.74368,36.68742 34.74176,36.68654 34.73986,36.68609 34.738,36.68654 34.73614,36.68782 34.73457,36.68974 34.73352,36.692 34.73154,36.69527 34.73152,36.69715 34.73377,36.69728 34.7362,36.69791 34.738)))'), boundary_source='imported', center_lat=34.7378237, center_lng=36.6920494 where name_ar='البساتين' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.71697 34.70772,36.71225 34.70892,36.71232 34.71068,36.71098 34.7122,36.70872 34.71257,36.70646 34.7122,36.70454 34.71115,36.70326 34.70958,36.70281 34.70772,36.70305 34.70579,36.70391 34.70377,36.70756 34.70542,36.70872 34.70287,36.71185 34.70152,36.7126 34.70454,36.71501 34.70558,36.71697 34.70772)))'), boundary_source='imported', center_lat=34.7076394, center_lng=36.7088131 where name_ar='المخيم' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.75111 34.726,36.75166 34.72861,36.74944 34.73046,36.74621 34.73039,36.744 34.73325,36.74197 34.73002,36.73946 34.72973,36.73705 34.72836,36.73694 34.726,36.73718 34.72368,36.73813 34.72118,36.74085 34.71975,36.744 34.71785,36.74672 34.72061,36.74903 34.72187,36.75057 34.72377,36.75111 34.726)))'), boundary_source='imported', center_lat=34.7257206, center_lng=36.7440200 where name_ar='الصناعة' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.71365 34.69609,36.71437 34.69832,36.7119 34.69945,36.70921 34.69887,36.70781 34.69894,36.70633 34.69902,36.70359 34.69956,36.70329 34.69763,36.70003 34.69609,36.70235 34.69423,36.70247 34.6917,36.70554 34.6916,36.70781 34.69141,36.70963 34.69248,36.71156 34.69301,36.71166 34.69478,36.71365 34.69609)))'), boundary_source='imported', center_lat=34.6958238, center_lng=36.7075750 where name_ar='الأدخار' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.71151 34.696,36.71171 34.69828,36.70853 34.6989,36.70652 34.69901,36.705 34.69909,36.70341 34.69914,36.70082 34.69943,36.69749 34.69855,36.69991 34.696,36.69981 34.69423,36.69987 34.69179,36.70277 34.69157,36.705 34.6915,36.70724 34.69155,36.70946 34.69234,36.70977 34.69438,36.71151 34.696)))'), boundary_source='imported', center_lat=34.6957350, center_lng=36.7049262 where name_ar='الشماس' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.72532 34.72548,36.72547 34.72633,36.72573 34.72773,36.72425 34.72797,36.72299 34.72817,36.72173 34.72797,36.72067 34.72739,36.71962 34.72662,36.72025 34.72548,36.72114 34.72485,36.72058 34.7235,36.72201 34.72354,36.72299 34.72259,36.72409 34.72331,36.725 34.72383,36.72561 34.72459,36.72532 34.72548)))'), boundary_source='imported', center_lat=34.7255844, center_lng=36.7229656 where name_ar='باب الدريب' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.71766 34.737,36.71648 34.73784,36.71535 34.73811,36.7158 34.74057,36.714 34.73912,36.7131 34.73879,36.71168 34.73891,36.71097 34.73803,36.71072 34.737,36.71097 34.73597,36.71168 34.73509,36.71274 34.73451,36.714 34.73431,36.71526 34.73451,36.71651 34.73494,36.71775 34.73573,36.71766 34.737)))'), boundary_source='imported', center_lat=34.7369019, center_lng=36.7140419 where name_ar='باب التركمان' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.71901 34.72745,36.71839 34.72872,36.71703 34.72939,36.71585 34.72981,36.71466 34.73014,36.7134 34.72994,36.71231 34.72938,36.71028 34.72894,36.71138 34.72745,36.71163 34.72642,36.71234 34.72554,36.71326 34.72467,36.71466 34.72485,36.71592 34.72496,36.71698 34.72554,36.71769 34.72642,36.71901 34.72745)))'), boundary_source='imported', center_lat=34.7274763, center_lng=36.7146744 where name_ar='باب هود' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.71536 34.73,36.71562 34.73106,36.71501 34.73206,36.7138 34.73258,36.7125 34.73207,36.71162 34.73174,36.71078 34.73142,36.7096 34.73099,36.7092 34.73,36.70929 34.72891,36.7096 34.72762,36.71124 34.72751,36.7125 34.72731,36.71376 34.72751,36.71482 34.72809,36.71553 34.72897,36.71536 34.73)))'), boundary_source='imported', center_lat=34.7298650, center_lng=36.7125144 where name_ar='بستان الديوان' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.71328 34.728,36.71303 34.72903,36.71159 34.72931,36.71126 34.73049,36.71 34.73095,36.70884 34.7303,36.70841 34.7293,36.70665 34.72914,36.70682 34.728,36.7072 34.72705,36.70816 34.72649,36.709 34.72601,36.71 34.72543,36.71126 34.72551,36.71232 34.72609,36.71303 34.72697,36.71328 34.728)))'), boundary_source='imported', center_lat=34.7280044, center_lng=36.7100531 where name_ar='الورشة' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.71778 34.7265,36.71873 34.72794,36.71772 34.72915,36.71612 34.72971,36.7145 34.72919,36.71297 34.72953,36.71126 34.72916,36.71147 34.72753,36.71003 34.7265,36.71057 34.72516,36.71189 34.72436,36.71363 34.72478,36.7145 34.72487,36.71547 34.72458,36.71682 34.72459,36.71753 34.72547,36.71778 34.7265)))'), boundary_source='imported', center_lat=34.7268137, center_lng=36.7144369 where name_ar='وادي السايح' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.71371 34.7345,36.71203 34.73553,36.71132 34.73641,36.71026 34.73699,36.709 34.73719,36.70833 34.73582,36.70642 34.73662,36.70571 34.73562,36.70735 34.7345,36.70656 34.73367,36.70668 34.73259,36.70822 34.73296,36.709 34.73093,36.71059 34.73135,36.71213 34.73193,36.71203 34.73347,36.71371 34.7345)))'), boundary_source='imported', center_lat=34.7343800, center_lng=36.7093337 where name_ar='الصفصافة' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.71898 34.7275,36.71866 34.72806,36.71841 34.72866,36.71851 34.7305,36.717 34.7294,36.71583 34.72982,36.71468 34.72941,36.71397 34.72853,36.71372 34.7275,36.71397 34.72647,36.71371 34.7248,36.71551 34.72455,36.717 34.72361,36.71826 34.72501,36.71932 34.72559,36.71964 34.7266,36.71898 34.7275)))'), boundary_source='imported', center_lat=34.7272506, center_lng=36.7166981 where name_ar='ضهر المغارة' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.71378 34.736,36.71383 34.73662,36.71469 34.73821,36.71336 34.7387,36.712 34.73948,36.71074 34.73849,36.70899 34.73847,36.70876 34.7371,36.70856 34.736,36.70789 34.7346,36.70968 34.73409,36.71074 34.73351,36.712 34.73331,36.71361 34.7328,36.7138 34.73452,36.7138 34.73539,36.71378 34.736)))'), boundary_source='imported', center_lat=34.7360806, center_lng=36.7116394 where name_ar='الفاخورة' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.71869 34.732,36.71874 34.73327,36.71732 34.73391,36.71653 34.73503,36.715 34.73469,36.71371 34.73456,36.71367 34.73309,36.71348 34.73252,36.71231 34.732,36.71197 34.73097,36.71176 34.72934,36.71374 34.72951,36.715 34.72931,36.71616 34.7297,36.71835 34.72925,36.71855 34.73079,36.71869 34.732)))'), boundary_source='imported', center_lat=34.7318712, center_lng=36.7153112 where name_ar='العصياتي' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.71607 34.733,36.71631 34.73396,36.71623 34.73525,36.71476 34.73549,36.7135 34.73569,36.71224 34.73549,36.71118 34.73491,36.71047 34.73403,36.71022 34.733,36.71047 34.73197,36.71195 34.73173,36.71224 34.73051,36.7135 34.73031,36.71476 34.73051,36.71566 34.73122,36.71587 34.7322,36.71607 34.733)))'), boundary_source='imported', center_lat=34.7330794, center_lng=36.7134644 where name_ar='سوق الحشيش' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.71378 34.7315,36.71348 34.73251,36.71374 34.73416,36.71176 34.73399,36.7105 34.73419,36.70924 34.73399,36.70819 34.7334,36.70827 34.73226,36.70864 34.7315,36.70888 34.73095,36.70855 34.7299,36.70928 34.72908,36.7105 34.729,36.71164 34.72924,36.71286 34.72957,36.71353 34.73047,36.71378 34.7315)))'), boundary_source='imported', center_lat=34.7316069, center_lng=36.7108025 where name_ar='الصليبة' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.71368 34.735,36.7136 34.73623,36.71232 34.73691,36.71126 34.73749,36.71 34.73769,36.70872 34.73753,36.70852 34.73622,36.70699 34.73603,36.70759 34.735,36.70701 34.73398,36.70816 34.73349,36.70848 34.73199,36.71 34.73113,36.71164 34.73175,36.71323 34.73235,36.71374 34.73373,36.71368 34.735)))'), boundary_source='imported', center_lat=34.7347825, center_lng=36.7103088 where name_ar='باب المسدود' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.71602 34.7328,36.71636 34.73421,36.71381 34.73412,36.71364 34.73566,36.7122 34.73549,36.71094 34.73529,36.70988 34.73471,36.70801 34.73423,36.70827 34.7328,36.70867 34.7316,36.70982 34.73085,36.71094 34.73031,36.7122 34.72943,36.71346 34.73031,36.71539 34.73018,36.71574 34.7316,36.71602 34.7328)))'), boundary_source='imported', center_lat=34.7327244, center_lng=36.7122094 where name_ar='سوق الناعورة' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.71628 34.7338,36.71793 34.73507,36.71652 34.73571,36.71546 34.73629,36.7142 34.73649,36.71294 34.73629,36.71188 34.73571,36.71117 34.73483,36.71092 34.7338,36.71117 34.73277,36.71175 34.73179,36.71343 34.73228,36.7142 34.73205,36.71561 34.73101,36.71666 34.73178,36.71611 34.73315,36.71628 34.7338)))'), boundary_source='imported', center_lat=34.7339263, center_lng=36.7141394 where name_ar='تحت المئذنتين' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.71836 34.7288,36.7184 34.72969,36.71859 34.73109,36.71721 34.7316,36.7158 34.73189,36.71416 34.73206,36.71348 34.73071,36.71317 34.72969,36.71252 34.7288,36.71277 34.72777,36.71348 34.72689,36.71454 34.72631,36.7158 34.72611,36.71706 34.72631,36.71812 34.72689,36.71883 34.72777,36.71836 34.7288)))'), boundary_source='imported', center_lat=34.7288987, center_lng=36.7157681 where name_ar='الكثيب' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.73822 34.8426,36.73636 34.84452,36.73694 34.84772,36.73284 34.84684,36.7307 34.85113,36.72718 34.84957,36.72341 34.84858,36.72052 34.84606,36.71957 34.8426,36.72025 34.83905,36.72565 34.83845,36.72554 34.83238,36.7307 34.83407,36.73472 34.83463,36.73462 34.83938,36.7403 34.83933,36.73822 34.8426)))'), boundary_source='imported', center_lat=34.8423069, center_lng=36.7298450 where name_ar='تلبيسة' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.74474 34.9271,36.74547 34.93155,36.74091 34.93409,36.73764 34.93748,36.7324 34.93694,36.72797 34.93588,36.7241 34.93392,36.72229 34.93054,36.71826 34.9271,36.72441 34.92438,36.72621 34.92201,36.72769 34.91777,36.7324 34.91553,36.73821 34.91558,36.73998 34.92087,36.74589 34.92251,36.74474 34.9271)))'), boundary_source='imported', center_lat=34.9270781, center_lng=36.7330356 where name_ar='الرستن' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.58766 34.5107,36.58445 34.51327,36.5847 34.5171,36.58027 34.51738,36.5769 34.51768,36.57268 34.51906,36.56955 34.51673,36.5673 34.51397,36.57126 34.5107,36.56901 34.50802,36.56737 34.50288,36.57292 34.50282,36.5769 34.50205,36.58044 34.50369,36.58528 34.50382,36.58827 34.50683,36.58766 34.5107)))'), boundary_source='imported', center_lat=34.5104187, center_lng=36.5771850 where name_ar='القصير' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.76208 34.703,36.76401 34.70528,36.76299 34.70767,36.76032 34.70899,36.7573 34.71007,36.75287 34.71177,36.75111 34.70808,36.74921 34.70575,36.74855 34.703,36.74921 34.70025,36.75111 34.69792,36.75395 34.69636,36.7573 34.69581,36.75899 34.69964,36.7654 34.69635,36.76233 34.70129,36.76208 34.703)))'), boundary_source='imported', center_lat=34.7032019, center_lng=36.7566706 where name_ar='فيروزة' and company_id is null;
update public.neighborhoods set boundary=st_geogfromtext('MULTIPOLYGON(((36.71829 34.692,36.71834 34.69382,36.71704 34.69531,36.71503 34.69603,36.713 34.69648,36.71086 34.69624,36.70967 34.69474,36.70954 34.69318,36.70942 34.692,36.70795 34.69028,36.70913 34.68882,36.7113 34.68863,36.713 34.68751,36.71509 34.68785,36.71687 34.68882,36.71807 34.69028,36.71829 34.692)))'), boundary_source='imported', center_lat=34.6919994, center_lng=36.7132875 where name_ar='كرم شمشم' and company_id is null;
commit;
