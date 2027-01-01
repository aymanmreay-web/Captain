-- Captain كابتن — 0020: مسح المستطيلات التقريبية فقط في حمص الشرقية (boundary_source = 'manual')
-- مع الحفاظ التام على أي حدود رسمها مالك المنصة بنفسه (boundary_source = 'platform_admin')
-- وعلى تفعيل «حمص القديمة» كحي متفرع (is_branching = true).
begin;

update public.neighborhoods
   set boundary = null,
       updated_at = now()
 where company_id is null
   and boundary_source = 'manual'
   and section_id = (select id from public.sections where name_ar = 'أحياء حمص الشرقية' and company_id is null limit 1);

update public.neighborhoods
   set is_branching = true,
       updated_at = now()
 where company_id is null
   and name_ar = 'حمص القديمة';

commit;
