-- Captain كابتن — verification (read-only except isolation test inside rolled-back transaction)
select 'tables_public' as check_name, count(*)::text as result
from information_schema.tables where table_schema='public' and table_type='BASE TABLE' and table_name not like 'tracking_points_%' and table_name not like 'audit_log_%'
union all
select 'tables_without_rls', count(*)::text from pg_class c
join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public' and c.relkind='r' and not c.relispartition and not c.relrowsecurity
union all
select 'policies', count(*)::text from pg_policies where schemaname='public'
union all
select 'cities', count(*)::text from public.cities where company_id is null
union all
select 'sections', count(*)::text from public.sections where company_id is null
union all
select 'neighborhoods_total', count(*)::text from public.neighborhoods where company_id is null
union all
select 'old_homs_sub_neighborhoods', count(*)::text from public.neighborhoods n
  join public.neighborhoods p on p.id=n.parent_neighborhood_id where p.name_ar='حمص القديمة'
union all
select 'neighborhoods_with_boundary', count(*)::text from public.neighborhoods where boundary is not null
union all
select 'roles', string_agg(code,',' order by sort_order) from public.roles
union all
select 'demo_profiles', count(*)::text from public.profiles
  where company_id='c0000000-0000-7000-8000-000000000001'
union all
select 'akrama_plan_customers', count(*)::text from public.plan_customers pc
  join public.distribution_plans dp on dp.id=pc.plan_id where dp.name='خطة عكرمة'
union all
select 'demo_customers', count(*)::text from public.customers
  where company_id='c0000000-0000-7000-8000-000000000001'
union all
select 'demo_visit_codes', count(*)::text from public.customer_visit_codes
  where company_id='c0000000-0000-7000-8000-000000000001'
union all
-- study 14 (0007): catalog, labels, report views, new tables with RLS
select 'report_catalog', count(*)::text from public.report_catalog
union all
select 'audit_action_labels', count(*)::text from public.audit_action_labels
union all
select 'study14_views', count(*)::text from information_schema.views
  where table_schema='public' and table_name in
   ('report_no_order_reason_trend','report_daily_exceptions','report_inventory_differences',
    'report_vehicle_stock_reconciliation','report_cheques_due','report_neighborhood_coverage_trend',
    'report_rep_performance_fair','report_debt_aging','report_dormant_customers',
    'report_rep_day_summary','followups_due','sync_queue_status','audit_log_human',
    'platform_subscription_overview','platform_revenue_monthly',
    'platform_subscription_funnel_monthly','platform_geography_requests_pending')
union all
select 'study14_tables_without_rls', count(*)::text from pg_class c
  join pg_namespace n on n.oid=c.relnamespace
  where n.nspname='public' and c.relkind='r' and not c.relrowsecurity
    and c.relname in ('day_closures','customer_followups','document_shares',
      'company_data_exports','company_subscription_events','report_catalog','audit_action_labels')
union all
-- print review (0008): templates seeded, tables with RLS, permissions
select 'print_templates_platform', count(*)::text from public.print_templates where company_id is null
union all
select 'print_tables_without_rls', count(*)::text from pg_class c
  join pg_namespace n on n.oid=c.relnamespace
  where n.nspname='public' and c.relkind='r' and not c.relrowsecurity
    and c.relname in ('print_templates','printer_profiles','print_jobs')
union all
select 'print_permissions', count(*)::text from public.permissions
  where code in ('reports.print','settings.print_manage');

-- isolation test: second company, read as demo representative, assert, roll back via exception message
do $$
declare v_customers int; v_other int; v_costs int; v_profiles int;
begin
  insert into public.companies(id,name,slug) values
    ('c0000000-0000-7000-8000-000000000002','شركة عزل اختبارية','isolation-test');
  insert into public.customer_categories(id,company_id,name_ar)
    values ('c0000000-0000-7000-8000-000000000021','c0000000-0000-7000-8000-000000000002','بقالية');
  insert into public.customers(company_id,name,category_id,created_by)
    values ('c0000000-0000-7000-8000-000000000002','عميل شركة أخرى',
            'c0000000-0000-7000-8000-000000000021','c0000000-0000-7000-8000-000000000013');
  perform set_config('request.jwt.claims','{"sub":"c0000000-0000-7000-8000-000000000013","role":"authenticated"}',true);
  execute 'set local role authenticated';
  select count(*) into v_customers from public.customers;
  select count(*) into v_other from public.customers where company_id='c0000000-0000-7000-8000-000000000002';
  select count(*) into v_costs from public.item_costs;
  select count(*) into v_profiles from public.profiles;
  raise exception 'ISOLATION_RESULT rep_customers=% other_company=% item_costs=% profiles=%',
    v_customers, v_other, v_costs, v_profiles;
end $$;
