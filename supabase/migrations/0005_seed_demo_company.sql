-- Captain كابتن — 0005 seed: ONE demo company (manager + supervisor + representative,
-- Akrama plan + its 8 customers). Demo login password for all three: CaptainDemo!2026
-- (phones 0900000001 manager / 0900000002 supervisor / 0900000003 representative).
-- DEMO ONLY: change passwords / delete company before any real use.
-- Customer coordinates are approximate demo points around Akrama, not surveyed locations.
begin;
do $$
declare
  v_company uuid := 'c0000000-0000-7000-8000-000000000001';
  v_manager uuid := 'c0000000-0000-7000-8000-000000000011';
  v_supervisor uuid := 'c0000000-0000-7000-8000-000000000012';
  v_rep uuid := 'c0000000-0000-7000-8000-000000000013';
  v_east uuid; v_akrama uuid; v_plan uuid; v_cat uuid; v_unit uuid; v_wh uuid; v_vehicle uuid;
  r record; i int := 0;
begin
  select id into v_east from public.sections where name_ar='أحياء حمص الشرقية' and company_id is null;
  select id into v_akrama from public.neighborhoods where name_ar='عكرمة' and company_id is null;

  insert into public.companies(id,name,slug,phone,default_city_id)
  values (v_company,'شركة تجريبية','demo-company','0900000000',
          (select id from public.cities where name_ar='حمص' and company_id is null))
  on conflict (id) do nothing;
  insert into public.company_settings(company_id) values (v_company) on conflict do nothing;
  insert into public.invoice_number_counters(company_id) values (v_company) on conflict do nothing;
  insert into public.payment_number_counters(company_id) values (v_company) on conflict do nothing;
  insert into public.company_subscriptions(company_id,plan_id,status,ends_at,price_snapshot,billing_period_snapshot,limits_snapshot)
  select v_company, id, 'trialing', now()+interval '14 days', 0, 'monthly',
         '{"max_representatives":5}'::jsonb
  from public.subscription_plans where code='basic'
    and not exists (select 1 from public.company_subscriptions where company_id=v_company);

  -- auth users (phone-as-username mapped to synthetic email; see owner decision 4)
  insert into auth.users(instance_id,id,aud,role,email,encrypted_password,email_confirmed_at,
                         raw_app_meta_data,raw_user_meta_data,created_at,updated_at,
                         confirmation_token,recovery_token,email_change_token_new,email_change)
  select '00000000-0000-0000-0000-000000000000', u.id, 'authenticated','authenticated', u.email,
         crypt('CaptainDemo!2026', gen_salt('bf')), now(),
         '{"provider":"email","providers":["email"]}'::jsonb, jsonb_build_object('full_name',u.full_name),
         now(), now(), '','','',''
  from (values (v_manager,'0900000001@captain.local','مدير تجريبي'),
               (v_supervisor,'0900000002@captain.local','مشرف تجريبي'),
               (v_rep,'0900000003@captain.local','مندوب تجريبي')) as u(id,email,full_name)
  on conflict (id) do nothing;
  insert into auth.identities(id,user_id,provider,provider_id,identity_data,created_at,updated_at,last_sign_in_at)
  select gen_random_uuid(), u.id, 'email', u.id::text,
         jsonb_build_object('sub',u.id::text,'email',u.email), now(), now(), now()
  from (values (v_manager,'0900000001@captain.local'),(v_supervisor,'0900000002@captain.local'),
               (v_rep,'0900000003@captain.local')) as u(id,email)
  where not exists (select 1 from auth.identities ai where ai.user_id=u.id and ai.provider='email');

  insert into public.profiles(id,company_id,role_id,full_name,phone,section_id) values
    (v_manager,v_company,(select id from public.roles where code='general_manager'),'مدير تجريبي','0900000001',null),
    (v_supervisor,v_company,(select id from public.roles where code='supervisor'),'مشرف تجريبي','0900000002',v_east),
    (v_rep,v_company,(select id from public.roles where code='representative'),'مندوب تجريبي','0900000003',v_east)
  on conflict (id) do nothing;
  insert into public.supervisor_representatives(company_id,supervisor_id,representative_id,is_primary,assigned_by)
  select v_company,v_supervisor,v_rep,true,v_manager
  where not exists (select 1 from public.supervisor_representatives
                    where company_id=v_company and representative_id=v_rep and ended_at is null);

  -- approved customer categories (owner list) with free company colors
  insert into public.customer_categories(company_id,name_ar,color,default_price_level,sort_order,created_by)
  select v_company, v.name_ar, v.color, v.level, v.ord, v_manager
  from (values ('ميني ماركت','#2e7d32','half_wholesale',1),('سوبر ماركت','#1565c0','half_wholesale',2),
               ('بقالية','#6a1b9a','consumer',3),('نصف جملة','#ef6c00','half_wholesale',4),
               ('جملة','#c62828','wholesale',5),('كشك','#00838f','consumer',6),
               ('صيدلية','#ad1457','consumer',7),('مول','#283593','wholesale',8),
               ('سنتر','#4e342e','wholesale',9)) as v(name_ar,color,level,ord)
  where not exists (select 1 from public.customer_categories c
                    where c.company_id=v_company and c.name_ar=v.name_ar);

  insert into public.no_order_reasons(company_id,name_ar,sort_order,created_by)
  select v_company, v.name_ar, v.ord, v_manager
  from (values ('عنده مخزون كافٍ',1),('السعر مرتفع',2),('ينتظر عرضًا',3),('المسؤول غائب',4),('مشكلة مالية',5)) as v(name_ar,ord)
  where not exists (select 1 from public.no_order_reasons n where n.company_id=v_company and n.name_ar=v.name_ar);

  insert into public.units_of_measure(company_id,name_ar,code,sort_order)
  select v_company, v.name_ar, v.code, v.ord
  from (values ('قطعة','piece',1),('كرتونة','carton',2),('كيلوغرام','kg',3),('ليتر','liter',4)) as v(name_ar,code,ord)
  where not exists (select 1 from public.units_of_measure u where u.company_id=v_company and u.name_ar=v.name_ar);
  select id into v_unit from public.units_of_measure where company_id=v_company and name_ar='قطعة';

  insert into public.item_categories(company_id,name_ar,sort_order,created_by)
  select v_company,'مواد غذائية',1,v_manager
  where not exists (select 1 from public.item_categories where company_id=v_company and name_ar='مواد غذائية');
  insert into public.items(company_id,name_ar,item_category_id,base_unit_id,wholesale_price,half_wholesale_price,consumer_price,created_by)
  select v_company, v.name_ar,
         (select id from public.item_categories where company_id=v_company and name_ar='مواد غذائية'),
         v_unit, v.w, v.h, v.c, v_manager
  from (values ('مادة تجريبية 1',90,95,100),('مادة تجريبية 2',180,190,200),('مادة تجريبية 3',45,48,50)) as v(name_ar,w,h,c)
  where not exists (select 1 from public.items it where it.company_id=v_company and it.name_ar=v.name_ar);
  insert into public.item_costs(item_id,company_id,purchase_price,min_sale_price,updated_by)
  select it.id, v_company, it.wholesale_price*0.8, it.wholesale_price*0.9, v_manager
  from public.items it where it.company_id=v_company
  on conflict (item_id) do nothing;

  insert into public.warehouses(company_id,name_ar,is_main)
  select v_company,'المستودع الرئيسي',true
  where not exists (select 1 from public.warehouses where company_id=v_company and name_ar='المستودع الرئيسي');
  select id into v_wh from public.warehouses where company_id=v_company and name_ar='المستودع الرئيسي';
  insert into public.vehicles(company_id,name_ar,representative_id,warehouse_id)
  select v_company,'سيارة المندوب التجريبي',v_rep,v_wh
  where not exists (select 1 from public.vehicles where company_id=v_company and name_ar='سيارة المندوب التجريبي');
  select id into v_vehicle from public.vehicles where company_id=v_company and name_ar='سيارة المندوب التجريبي';

  insert into public.expense_categories(company_id,name_ar,sort_order)
  select v_company, v.name_ar, v.ord
  from (values ('وقود',1),('صيانة سيارة',2),('اتصالات',3),('ضيافة',4),('أخرى',5)) as v(name_ar,ord)
  where not exists (select 1 from public.expense_categories e where e.company_id=v_company and e.name_ar=v.name_ar);

  -- Akrama plan (weekly template, Saturday=6) + 8 customers
  insert into public.distribution_plans(company_id,name,representative_id,section_id,weekday,status,created_by)
  select v_company,'خطة عكرمة',v_rep,v_east,6,'approved',v_supervisor
  where not exists (select 1 from public.distribution_plans where company_id=v_company and name='خطة عكرمة');
  select id into v_plan from public.distribution_plans where company_id=v_company and name='خطة عكرمة';
  insert into public.plan_neighborhoods(company_id,plan_id,neighborhood_id,sort_order)
  values (v_company,v_plan,v_akrama,1) on conflict do nothing;

  for r in select * from (values
      ('سوبر ماركت النور','سوبر ماركت','0911000001',34.7160000,36.7280000),
      ('ميني ماركت الأمل','ميني ماركت','0911000002',34.7168000,36.7286000),
      ('بقالية السلام','بقالية','0911000003',34.7152000,36.7274000),
      ('كشك المحطة','كشك','0911000004',34.7175000,36.7292000),
      ('صيدلية الشفاء','صيدلية','0911000005',34.7146000,36.7268000),
      ('سنتر عكرمة','سنتر','0911000006',34.7182000,36.7300000),
      ('ميني ماركت البركة','ميني ماركت','0911000007',34.7159000,36.7298000),
      ('بقالية الياسمين','بقالية','0911000008',34.7170000,36.7262000)
    ) as t(name,cat,phone,lat,lng)
  loop
    i := i + 1;
    select id into v_cat from public.customer_categories where company_id=v_company and name_ar=r.cat;
    insert into public.customers(company_id,name,category_id,main_phone,neighborhood_id,lat,lng,location_source,created_by)
    select v_company,r.name,v_cat,r.phone,v_akrama,r.lat,r.lng,'manual',v_rep
    where not exists (select 1 from public.customers c where c.company_id=v_company and c.name=r.name);
    insert into public.customer_rep_accounts(company_id,customer_id,representative_id,credit_ceiling,created_by)
    select v_company,c.id,v_rep,5000,v_supervisor from public.customers c
    where c.company_id=v_company and c.name=r.name
    on conflict do nothing;
    insert into public.customer_payment_methods(company_id,customer_id,method,is_allowed,set_by)
    select v_company,c.id,m,true,v_supervisor from public.customers c
    cross join (values ('cash'),('transfer'),('check'),('credit')) as mm(m)
    where c.company_id=v_company and c.name=r.name
    on conflict do nothing;
    insert into public.plan_customers(company_id,plan_id,customer_id,sort_order)
    select v_company,v_plan,c.id,i*10 from public.customers c
    where c.company_id=v_company and c.name=r.name
    on conflict do nothing;
    insert into public.customer_visit_codes(company_id,customer_id,code_hash,code_salt,short_reference,status,generated_by)
    select v_company,c.id, encode(sha256(('demo-salt-'||c.id::text)::bytea),'hex'),
           'demo-salt','DEMO-'||lpad(i::text,4,'0'),'generated',v_manager
    from public.customers c
    where c.company_id=v_company and c.name=r.name
      and not exists (select 1 from public.customer_visit_codes vc where vc.customer_id=c.id);
  end loop;
end $$;
commit;
