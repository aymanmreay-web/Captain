-- Captain كابتن — 0003 helper functions, views, RLS on every table
-- Isolation: company_id + role scope. Platform owner has NO access to company operational data
-- (owner decision: platform panel is separate; visit codes file 09 §10.2).
begin;

create or replace function private.current_company_id() returns uuid
language sql stable security definer set search_path=public,private as
$$ select company_id from public.profiles where id = auth.uid() and is_active and deleted_at is null $$;

create or replace function private.current_role_code() returns text
language sql stable security definer set search_path=public,private as
$$ select r.code from public.profiles p join public.roles r on r.id=p.role_id
   where p.id = auth.uid() and p.is_active and p.deleted_at is null $$;

create or replace function private.is_platform_admin() returns boolean
language sql stable security definer set search_path=public,private as
$$ select exists(select 1 from public.platform_admins where user_id=auth.uid() and is_active) $$;

create or replace function private.is_manager() returns boolean
language sql stable as $$ select private.current_role_code()='general_manager' $$;

create or replace function private.supervisor_team_ids() returns setof uuid
language sql stable security definer set search_path=public,private as
$$ select representative_id from public.supervisor_representatives
   where supervisor_id=auth.uid() and ended_at is null $$;

create or replace function private.has_permission(p_code text) returns boolean
language sql stable security definer set search_path=public,private as $$
  select coalesce(
    (select is_granted from public.user_permission_overrides o
       join public.permissions pm on pm.id=o.permission_id
      where o.user_id=auth.uid() and pm.code=p_code
        and (o.expires_at is null or o.expires_at>now())),
    (select rp.is_granted from public.role_permissions rp
       join public.permissions pm on pm.id=rp.permission_id
       join public.profiles pr on pr.company_id=rp.company_id and pr.role_id=rp.role_id
      where pr.id=auth.uid() and pm.code=p_code),
    private.is_manager())
$$;

-- rep sees a customer only via own sub-account or own section plan scope; manager all; supervisor team accounts
create or replace function private.can_see_customer(p_customer uuid) returns boolean
language sql stable security definer set search_path=public,private as $$
  select private.is_manager()
      or exists(select 1 from public.customer_rep_accounts a
                 where a.customer_id=p_customer
                   and (a.representative_id=auth.uid()
                        or a.representative_id in (select private.supervisor_team_ids())))
      or exists(select 1 from public.customers c
                 join public.neighborhoods n on n.id=c.neighborhood_id
                 join public.profiles pr on pr.id=auth.uid()
                 where c.id=p_customer and pr.section_id is not null and n.section_id=pr.section_id
                   and private.current_role_code()='representative')
$$;

-- ---------- computed views (security_invoker: RLS of reader applies) ----------
create or replace view public.account_balances with (security_invoker=true) as
select a.company_id, a.id as customer_rep_account_id, a.customer_id, a.representative_id,
       a.credit_ceiling, coalesce(sum(t.amount),0) as balance,
       coalesce(sum(t.amount) filter (where t.amount>0),0) as total_debit,
       coalesce(-sum(t.amount) filter (where t.amount<0),0) as total_credit,
       max(t.created_at) as last_transaction_at,
       case when a.credit_ceiling>0 then round(coalesce(sum(t.amount),0)/a.credit_ceiling*100,2) end as ceiling_used_percent
from public.customer_rep_accounts a
left join public.account_transactions t on t.customer_rep_account_id=a.id
group by a.company_id,a.id,a.customer_id,a.representative_id,a.credit_ceiling;

create or replace view public.invoice_balances with (security_invoker=true) as
select i.company_id, i.id as invoice_id, i.invoice_number, i.customer_id, i.total, i.status, i.due_date,
       coalesce(sum(pa.amount),0) as paid_amount,
       i.total - coalesce(sum(pa.amount),0) as remaining_amount,
       case when i.status='cancelled' then 'cancelled'
            when coalesce(sum(pa.amount),0) >= i.total then 'paid'
            when coalesce(sum(pa.amount),0) > 0 then 'partial'
            when i.due_date is not null and i.due_date < current_date then 'overdue'
            else 'unpaid' end as payment_status
from public.invoices i
left join public.payment_allocations pa on pa.invoice_id=i.id
left join public.payments p on p.id=pa.payment_id and p.cancelled_at is null
group by i.company_id,i.id,i.invoice_number,i.customer_id,i.total,i.status,i.due_date;

create or replace view public.customer_visit_status with (security_invoker=true) as
select c.company_id, c.id as customer_id, c.neighborhood_id,
       max(v.visited_at) as last_visit_at,
       (current_date - max(v.visited_at)::date) as days_since_last_visit,
       count(v.id) filter (where v.visited_at >= now() - interval '7 days') as visits_last_7_days
from public.customers c
left join public.visits v on v.customer_id=c.id and v.deleted_at is null
where c.deleted_at is null
group by c.company_id,c.id,c.neighborhood_id;

create or replace view public.neighborhood_coverage_stats with (security_invoker=true) as
select n.id as neighborhood_id, n.section_id, n.parent_neighborhood_id, n.name_ar,
       coalesce(sum(s.length_m) filter (where s.is_active and s.deleted_at is null),0) as total_street_length_m,
       (select count(*) from public.customers c where c.neighborhood_id=n.id and c.deleted_at is null) as customers_count
from public.neighborhoods n
left join public.streets s on s.neighborhood_id=n.id
where n.deleted_at is null
group by n.id,n.section_id,n.parent_neighborhood_id,n.name_ar;

-- atomic server numbering (invoice + receipt), file 11 pattern
create or replace function public.next_invoice_number(p_company uuid) returns bigint
language plpgsql security definer set search_path=public,private as $$
declare n bigint;
begin
  if p_company <> private.current_company_id() then raise exception 'company mismatch'; end if;
  insert into public.invoice_number_counters(company_id) values(p_company) on conflict (company_id) do nothing;
  update public.invoice_number_counters
     set last_number = greatest(last_number, starting_number-1) + 1
   where company_id=p_company returning last_number into n;
  return n;
end $$;

create or replace function public.next_receipt_number(p_company uuid) returns bigint
language plpgsql security definer set search_path=public,private as $$
declare n bigint;
begin
  if p_company <> private.current_company_id() then raise exception 'company mismatch'; end if;
  insert into public.payment_number_counters(company_id) values(p_company) on conflict (company_id) do nothing;
  update public.payment_number_counters
     set last_number = greatest(last_number, starting_number-1) + 1
   where company_id=p_company returning last_number into n;
  return n;
end $$;

-- duplicate guard (study 02 §12.4): warning candidates, never a hard block
create or replace function public.check_customer_duplicate(p_lat numeric, p_lng numeric, p_name text)
returns table(customer_id uuid, customer_name text, distance_m double precision)
language sql stable security definer set search_path=public,private as $$
  select c.id, c.name,
         st_distance(c.geo_point, st_setsrid(st_makepoint(p_lng::double precision,p_lat::double precision),4326)::geography)
  from public.customers c
  join public.company_settings s on s.company_id=c.company_id
  where c.company_id = private.current_company_id() and c.deleted_at is null and c.is_active
    and c.geo_point is not null
    and st_dwithin(c.geo_point, st_setsrid(st_makepoint(p_lng::double precision,p_lat::double precision),4326)::geography,
                   s.duplicate_guard_radius_m)
    and (similarity(c.name, p_name) > 0.2 or c.name ilike '%'||split_part(p_name,' ',1)||'%')
$$;

alter table public.platform_admins enable row level security;
alter table public.platform_admins force row level security;
create policy platform_admins_platform_all on public.platform_admins for all to authenticated using (private.is_platform_admin()) with check (private.is_platform_admin());
alter table public.subscription_plans enable row level security;
alter table public.subscription_plans force row level security;
create policy subscription_plans_platform_all on public.subscription_plans for all to authenticated using (private.is_platform_admin()) with check (private.is_platform_admin());
create policy subscription_plans_read on public.subscription_plans for select to authenticated using (true);
alter table public.company_subscriptions enable row level security;
alter table public.company_subscriptions force row level security;
create policy company_subscriptions_platform_all on public.company_subscriptions for all to authenticated using (private.is_platform_admin()) with check (private.is_platform_admin());
create policy company_subscriptions_manager_read on public.company_subscriptions for select to authenticated using (company_id=private.current_company_id() and private.is_manager());
alter table public.subscription_payments enable row level security;
alter table public.subscription_payments force row level security;
create policy subscription_payments_platform_all on public.subscription_payments for all to authenticated using (private.is_platform_admin()) with check (private.is_platform_admin());
create policy subscription_payments_manager_read on public.subscription_payments for select to authenticated using (company_id=private.current_company_id() and private.is_manager());
alter table public.app_releases enable row level security;
alter table public.app_releases force row level security;
create policy app_releases_platform_all on public.app_releases for all to authenticated using (private.is_platform_admin()) with check (private.is_platform_admin());
create policy app_releases_read on public.app_releases for select to authenticated using (true);
alter table public.app_settings enable row level security;
alter table public.app_settings force row level security;
create policy app_settings_platform_all on public.app_settings for all to authenticated using (private.is_platform_admin()) with check (private.is_platform_admin());
create policy app_settings_public_read on public.app_settings for select to anon, authenticated using (is_public);
alter table public.companies enable row level security;
alter table public.companies force row level security;
create policy companies_own_read on public.companies for select to authenticated using (id=private.current_company_id() or private.is_platform_admin());
create policy companies_manager_update on public.companies for update to authenticated using (id=private.current_company_id() and private.is_manager()) with check (id=private.current_company_id() and private.is_manager());
create policy companies_platform_write on public.companies for insert to authenticated with check (private.is_platform_admin());
alter table public.company_settings enable row level security;
alter table public.company_settings force row level security;
create policy company_settings_company_read on public.company_settings for select to authenticated using (company_id=private.current_company_id());
create policy company_settings_manager_write on public.company_settings for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or private.has_permission('company_settings.manage'))) with check (company_id=private.current_company_id() and (private.is_manager() or private.has_permission('company_settings.manage')));
alter table public.roles enable row level security;
alter table public.roles force row level security;
create policy roles_read on public.roles for select to authenticated using (true);
create policy roles_platform_write on public.roles for all to authenticated using (private.is_platform_admin()) with check (private.is_platform_admin());
alter table public.permissions enable row level security;
alter table public.permissions force row level security;
create policy permissions_read on public.permissions for select to authenticated using (true);
create policy permissions_platform_write on public.permissions for all to authenticated using (private.is_platform_admin()) with check (private.is_platform_admin());
alter table public.role_permissions enable row level security;
alter table public.role_permissions force row level security;
create policy role_permissions_company_read on public.role_permissions for select to authenticated using (company_id=private.current_company_id());
create policy role_permissions_manager_write on public.role_permissions for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or private.has_permission('role_permissions.manage'))) with check (company_id=private.current_company_id() and (private.is_manager() or private.has_permission('role_permissions.manage')));
alter table public.user_permission_overrides enable row level security;
alter table public.user_permission_overrides force row level security;
create policy user_permission_overrides_scope on public.user_permission_overrides for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or user_id=auth.uid() or user_id in (select private.supervisor_team_ids()))) with check (company_id=private.current_company_id() and (private.is_manager() or user_id=auth.uid() or user_id in (select private.supervisor_team_ids())));
alter table public.profiles enable row level security;
alter table public.profiles force row level security;
create policy profiles_scope on public.profiles for select to authenticated using (company_id=private.current_company_id() and (private.is_manager() or id=auth.uid() or id in (select private.supervisor_team_ids())));
create policy profiles_manager_write on public.profiles for all to authenticated using (company_id=private.current_company_id() and private.is_manager()) with check (company_id=private.current_company_id() and private.is_manager());
alter table public.supervisor_representatives enable row level security;
alter table public.supervisor_representatives force row level security;
create policy supervisor_representatives_scope on public.supervisor_representatives for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids()))) with check (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids())));
alter table public.user_devices enable row level security;
alter table public.user_devices force row level security;
create policy user_devices_scope on public.user_devices for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or user_id=auth.uid() or user_id in (select private.supervisor_team_ids()))) with check (company_id=private.current_company_id() and (private.is_manager() or user_id=auth.uid() or user_id in (select private.supervisor_team_ids())));
alter table public.cities enable row level security;
alter table public.cities force row level security;
create policy cities_read on public.cities for select to authenticated using (company_id is null or company_id=private.current_company_id());
create policy cities_write on public.cities for all to authenticated using ((company_id is null and private.is_platform_admin()) or (company_id=private.current_company_id() and private.is_manager())) with check ((company_id is null and private.is_platform_admin()) or (company_id=private.current_company_id() and private.is_manager()));
alter table public.sections enable row level security;
alter table public.sections force row level security;
create policy sections_read on public.sections for select to authenticated using (company_id is null or company_id=private.current_company_id());
create policy sections_write on public.sections for all to authenticated using ((company_id is null and private.is_platform_admin()) or (company_id=private.current_company_id() and private.is_manager())) with check ((company_id is null and private.is_platform_admin()) or (company_id=private.current_company_id() and private.is_manager()));
alter table public.neighborhoods enable row level security;
alter table public.neighborhoods force row level security;
create policy neighborhoods_read on public.neighborhoods for select to authenticated using (company_id is null or company_id=private.current_company_id());
create policy neighborhoods_write on public.neighborhoods for all to authenticated using ((company_id is null and private.is_platform_admin()) or (company_id=private.current_company_id() and private.is_manager())) with check ((company_id is null and private.is_platform_admin()) or (company_id=private.current_company_id() and private.is_manager()));
alter table public.streets enable row level security;
alter table public.streets force row level security;
create policy streets_read on public.streets for select to authenticated using (company_id is null or company_id=private.current_company_id());
create policy streets_write on public.streets for all to authenticated using ((company_id is null and private.is_platform_admin()) or (company_id=private.current_company_id() and private.is_manager())) with check ((company_id is null and private.is_platform_admin()) or (company_id=private.current_company_id() and private.is_manager()));
alter table public.street_coverage enable row level security;
alter table public.street_coverage force row level security;
create policy street_coverage_scope on public.street_coverage for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids()))) with check (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids())));
alter table public.customer_categories enable row level security;
alter table public.customer_categories force row level security;
create policy customer_categories_company_read on public.customer_categories for select to authenticated using (company_id=private.current_company_id());
create policy customer_categories_manager_write on public.customer_categories for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or private.has_permission('customer_categories.manage'))) with check (company_id=private.current_company_id() and (private.is_manager() or private.has_permission('customer_categories.manage')));
alter table public.contact_roles enable row level security;
alter table public.contact_roles force row level security;
create policy contact_roles_read on public.contact_roles for select to authenticated using (true);
create policy contact_roles_platform_write on public.contact_roles for all to authenticated using (private.is_platform_admin()) with check (private.is_platform_admin());
alter table public.customers enable row level security;
alter table public.customers force row level security;
create policy customers_scope on public.customers for select to authenticated using (company_id=private.current_company_id() and private.can_see_customer(id));
create policy customers_write on public.customers for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or created_by=auth.uid() or private.can_see_customer(id))) with check (company_id=private.current_company_id());
alter table public.customer_contacts enable row level security;
alter table public.customer_contacts force row level security;
create policy customer_contacts_scope on public.customer_contacts for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or private.can_see_customer(customer_id))) with check (company_id=private.current_company_id() and (private.is_manager() or private.can_see_customer(customer_id)));
alter table public.customer_payment_methods enable row level security;
alter table public.customer_payment_methods force row level security;
create policy customer_payment_methods_scope on public.customer_payment_methods for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or private.can_see_customer(customer_id))) with check (company_id=private.current_company_id() and (private.is_manager() or private.can_see_customer(customer_id)));
alter table public.customer_rep_accounts enable row level security;
alter table public.customer_rep_accounts force row level security;
create policy customer_rep_accounts_scope on public.customer_rep_accounts for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids()))) with check (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids())));
alter table public.account_transactions enable row level security;
alter table public.account_transactions force row level security;
create policy account_transactions_scope on public.account_transactions for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids()))) with check (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids())));
alter table public.item_categories enable row level security;
alter table public.item_categories force row level security;
create policy item_categories_company_read on public.item_categories for select to authenticated using (company_id=private.current_company_id());
create policy item_categories_manager_write on public.item_categories for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or private.has_permission('item_categories.manage'))) with check (company_id=private.current_company_id() and (private.is_manager() or private.has_permission('item_categories.manage')));
alter table public.units_of_measure enable row level security;
alter table public.units_of_measure force row level security;
create policy units_of_measure_company_read on public.units_of_measure for select to authenticated using (company_id=private.current_company_id());
create policy units_of_measure_manager_write on public.units_of_measure for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or private.has_permission('units_of_measure.manage'))) with check (company_id=private.current_company_id() and (private.is_manager() or private.has_permission('units_of_measure.manage')));
alter table public.items enable row level security;
alter table public.items force row level security;
create policy items_company_read on public.items for select to authenticated using (company_id=private.current_company_id());
create policy items_manager_write on public.items for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or private.has_permission('items.manage'))) with check (company_id=private.current_company_id() and (private.is_manager() or private.has_permission('items.manage')));
alter table public.item_costs enable row level security;
alter table public.item_costs force row level security;
create policy item_costs_cost_permission on public.item_costs for all to authenticated using (company_id=private.current_company_id() and private.has_permission('items.view_cost')) with check (company_id=private.current_company_id() and private.has_permission('items.view_cost'));
alter table public.item_units enable row level security;
alter table public.item_units force row level security;
create policy item_units_company_read on public.item_units for select to authenticated using (company_id=private.current_company_id());
create policy item_units_manager_write on public.item_units for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or private.has_permission('item_units.manage'))) with check (company_id=private.current_company_id() and (private.is_manager() or private.has_permission('item_units.manage')));
alter table public.item_price_history enable row level security;
alter table public.item_price_history force row level security;
create policy item_price_history_scope on public.item_price_history for all to authenticated using (company_id=private.current_company_id() and true) with check (company_id=private.current_company_id() and true);
alter table public.distribution_plans enable row level security;
alter table public.distribution_plans force row level security;
create policy distribution_plans_scope on public.distribution_plans for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids()))) with check (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids())));
alter table public.plan_neighborhoods enable row level security;
alter table public.plan_neighborhoods force row level security;
create policy plan_neighborhoods_scope on public.plan_neighborhoods for all to authenticated using (company_id=private.current_company_id() and true) with check (company_id=private.current_company_id() and true);
alter table public.plan_customers enable row level security;
alter table public.plan_customers force row level security;
create policy plan_customers_scope on public.plan_customers for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or private.can_see_customer(customer_id))) with check (company_id=private.current_company_id() and (private.is_manager() or private.can_see_customer(customer_id)));
alter table public.tours enable row level security;
alter table public.tours force row level security;
create policy tours_scope on public.tours for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids()))) with check (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids())));
alter table public.tour_pauses enable row level security;
alter table public.tour_pauses force row level security;
create policy tour_pauses_scope on public.tour_pauses for all to authenticated using (company_id=private.current_company_id() and true) with check (company_id=private.current_company_id() and true);
alter table public.tracking_points enable row level security;
alter table public.tracking_points force row level security;
create policy tracking_points_scope on public.tracking_points for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids()))) with check (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids())));
alter table public.tour_customers enable row level security;
alter table public.tour_customers force row level security;
create policy tour_customers_scope on public.tour_customers for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or private.can_see_customer(customer_id))) with check (company_id=private.current_company_id() and (private.is_manager() or private.can_see_customer(customer_id)));
alter table public.visit_outcomes enable row level security;
alter table public.visit_outcomes force row level security;
create policy visit_outcomes_read on public.visit_outcomes for select to authenticated using (true);
create policy visit_outcomes_platform_write on public.visit_outcomes for all to authenticated using (private.is_platform_admin()) with check (private.is_platform_admin());
alter table public.no_order_reasons enable row level security;
alter table public.no_order_reasons force row level security;
create policy no_order_reasons_company_read on public.no_order_reasons for select to authenticated using (company_id=private.current_company_id());
create policy no_order_reasons_manager_write on public.no_order_reasons for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or private.has_permission('no_order_reasons.manage'))) with check (company_id=private.current_company_id() and (private.is_manager() or private.has_permission('no_order_reasons.manage')));
alter table public.visits enable row level security;
alter table public.visits force row level security;
create policy visits_scope on public.visits for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids()))) with check (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids())));
alter table public.invoice_number_counters enable row level security;
alter table public.invoice_number_counters force row level security;
create policy invoice_number_counters_company_read on public.invoice_number_counters for select to authenticated using (company_id=private.current_company_id());
create policy invoice_number_counters_manager_write on public.invoice_number_counters for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or private.has_permission('invoice_number_counters.manage'))) with check (company_id=private.current_company_id() and (private.is_manager() or private.has_permission('invoice_number_counters.manage')));
alter table public.invoices enable row level security;
alter table public.invoices force row level security;
create policy invoices_scope on public.invoices for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids()))) with check (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids())));
alter table public.invoice_items enable row level security;
alter table public.invoice_items force row level security;
create policy invoice_items_scope on public.invoice_items for all to authenticated using (company_id=private.current_company_id() and exists(select 1 from public.invoices p where p.id=invoice_id and (private.is_manager() or p.representative_id=auth.uid() or p.representative_id in (select private.supervisor_team_ids())))) with check (company_id=private.current_company_id() and exists(select 1 from public.invoices p where p.id=invoice_id and (private.is_manager() or p.representative_id=auth.uid() or p.representative_id in (select private.supervisor_team_ids()))));
alter table public.payments enable row level security;
alter table public.payments force row level security;
create policy payments_scope on public.payments for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or private.can_see_customer(customer_id))) with check (company_id=private.current_company_id() and (private.is_manager() or private.can_see_customer(customer_id)));
alter table public.attachments enable row level security;
alter table public.attachments force row level security;
create policy attachments_scope on public.attachments for all to authenticated using (company_id=private.current_company_id() and true) with check (company_id=private.current_company_id() and true);
alter table public.notifications enable row level security;
alter table public.notifications force row level security;
create policy notifications_own on public.notifications for select to authenticated using (company_id=private.current_company_id() and user_id=auth.uid());
create policy notifications_mark_read on public.notifications for update to authenticated using (company_id=private.current_company_id() and user_id=auth.uid()) with check (company_id=private.current_company_id() and user_id=auth.uid());
create policy notifications_manager_insert on public.notifications for insert to authenticated with check (company_id=private.current_company_id() and private.is_manager());
alter table public.audit_log enable row level security;
alter table public.audit_log force row level security;
create policy audit_log_manager_read on public.audit_log for select to authenticated using (company_id=private.current_company_id() and private.has_permission('audit.view'));
alter table public.sync_operations enable row level security;
alter table public.sync_operations force row level security;
create policy sync_operations_scope on public.sync_operations for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or user_id=auth.uid() or user_id in (select private.supervisor_team_ids()))) with check (company_id=private.current_company_id() and (private.is_manager() or user_id=auth.uid() or user_id in (select private.supervisor_team_ids())));
alter table public.rep_targets enable row level security;
alter table public.rep_targets force row level security;
create policy rep_targets_scope on public.rep_targets for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids()))) with check (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids())));
alter table public.payment_number_counters enable row level security;
alter table public.payment_number_counters force row level security;
create policy payment_number_counters_company_read on public.payment_number_counters for select to authenticated using (company_id=private.current_company_id());
create policy payment_number_counters_manager_write on public.payment_number_counters for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or private.has_permission('payment_number_counters.manage'))) with check (company_id=private.current_company_id() and (private.is_manager() or private.has_permission('payment_number_counters.manage')));
alter table public.payment_allocations enable row level security;
alter table public.payment_allocations force row level security;
create policy payment_allocations_scope on public.payment_allocations for all to authenticated using (company_id=private.current_company_id() and exists(select 1 from public.payments p where p.id=payment_id and (private.is_manager() or p.received_by=auth.uid() or p.received_by in (select private.supervisor_team_ids())))) with check (company_id=private.current_company_id() and exists(select 1 from public.payments p where p.id=payment_id and (private.is_manager() or p.received_by=auth.uid() or p.received_by in (select private.supervisor_team_ids()))));
alter table public.cheques enable row level security;
alter table public.cheques force row level security;
create policy cheques_scope on public.cheques for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or received_by=auth.uid() or received_by in (select private.supervisor_team_ids()))) with check (company_id=private.current_company_id() and (private.is_manager() or received_by=auth.uid() or received_by in (select private.supervisor_team_ids())));
alter table public.expense_categories enable row level security;
alter table public.expense_categories force row level security;
create policy expense_categories_company_read on public.expense_categories for select to authenticated using (company_id=private.current_company_id());
create policy expense_categories_manager_write on public.expense_categories for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or private.has_permission('expense_categories.manage'))) with check (company_id=private.current_company_id() and (private.is_manager() or private.has_permission('expense_categories.manage')));
alter table public.expenses enable row level security;
alter table public.expenses force row level security;
create policy expenses_scope on public.expenses for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or created_by=auth.uid() or created_by in (select private.supervisor_team_ids()))) with check (company_id=private.current_company_id() and (private.is_manager() or created_by=auth.uid() or created_by in (select private.supervisor_team_ids())));
alter table public.cash_handovers enable row level security;
alter table public.cash_handovers force row level security;
create policy cash_handovers_scope on public.cash_handovers for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or from_user_id=auth.uid() or to_user_id=auth.uid() or from_user_id in (select private.supervisor_team_ids()))) with check (company_id=private.current_company_id());
alter table public.warehouses enable row level security;
alter table public.warehouses force row level security;
create policy warehouses_company_read on public.warehouses for select to authenticated using (company_id=private.current_company_id());
create policy warehouses_manager_write on public.warehouses for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or private.has_permission('warehouses.manage'))) with check (company_id=private.current_company_id() and (private.is_manager() or private.has_permission('warehouses.manage')));
alter table public.vehicles enable row level security;
alter table public.vehicles force row level security;
create policy vehicles_company_read on public.vehicles for select to authenticated using (company_id=private.current_company_id());
create policy vehicles_manager_write on public.vehicles for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or private.has_permission('vehicles.manage'))) with check (company_id=private.current_company_id() and (private.is_manager() or private.has_permission('vehicles.manage')));
alter table public.inventory_movements enable row level security;
alter table public.inventory_movements force row level security;
create policy inventory_movements_scope on public.inventory_movements for all to authenticated using (company_id=private.current_company_id() and true) with check (company_id=private.current_company_id() and true);
alter table public.loading_orders enable row level security;
alter table public.loading_orders force row level security;
create policy loading_orders_scope on public.loading_orders for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids()))) with check (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids())));
alter table public.loading_order_items enable row level security;
alter table public.loading_order_items force row level security;
create policy loading_order_items_scope on public.loading_order_items for all to authenticated using (company_id=private.current_company_id() and exists(select 1 from public.loading_orders p where p.id=loading_order_id and (private.is_manager() or p.representative_id=auth.uid() or p.representative_id in (select private.supervisor_team_ids())))) with check (company_id=private.current_company_id() and exists(select 1 from public.loading_orders p where p.id=loading_order_id and (private.is_manager() or p.representative_id=auth.uid() or p.representative_id in (select private.supervisor_team_ids()))));
alter table public.inventory_counts enable row level security;
alter table public.inventory_counts force row level security;
create policy inventory_counts_scope on public.inventory_counts for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or counted_by=auth.uid() or counted_by in (select private.supervisor_team_ids()))) with check (company_id=private.current_company_id() and (private.is_manager() or counted_by=auth.uid() or counted_by in (select private.supervisor_team_ids())));
alter table public.inventory_count_items enable row level security;
alter table public.inventory_count_items force row level security;
create policy inventory_count_items_scope on public.inventory_count_items for all to authenticated using (company_id=private.current_company_id() and exists(select 1 from public.inventory_counts p where p.id=inventory_count_id and (private.is_manager() or p.counted_by=auth.uid() or p.counted_by in (select private.supervisor_team_ids())))) with check (company_id=private.current_company_id() and exists(select 1 from public.inventory_counts p where p.id=inventory_count_id and (private.is_manager() or p.counted_by=auth.uid() or p.counted_by in (select private.supervisor_team_ids()))));
alter table public.stock_return_documents enable row level security;
alter table public.stock_return_documents force row level security;
create policy stock_return_documents_scope on public.stock_return_documents for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or created_by=auth.uid() or created_by in (select private.supervisor_team_ids()))) with check (company_id=private.current_company_id() and (private.is_manager() or created_by=auth.uid() or created_by in (select private.supervisor_team_ids())));
alter table public.stock_return_items enable row level security;
alter table public.stock_return_items force row level security;
create policy stock_return_items_scope on public.stock_return_items for all to authenticated using (company_id=private.current_company_id() and exists(select 1 from public.stock_return_documents p where p.id=stock_return_document_id and (private.is_manager() or p.created_by=auth.uid() or p.created_by in (select private.supervisor_team_ids())))) with check (company_id=private.current_company_id() and exists(select 1 from public.stock_return_documents p where p.id=stock_return_document_id and (private.is_manager() or p.created_by=auth.uid() or p.created_by in (select private.supervisor_team_ids()))));
alter table public.company_neighborhood_customizations enable row level security;
alter table public.company_neighborhood_customizations force row level security;
create policy company_neighborhood_customizations_scope on public.company_neighborhood_customizations for all to authenticated using (company_id=private.current_company_id() and true) with check (company_id=private.current_company_id() and true);
alter table public.geography_requests enable row level security;
alter table public.geography_requests force row level security;
create policy geography_requests_scope on public.geography_requests for select to authenticated using (private.is_platform_admin() or (company_id=private.current_company_id() and (private.is_manager() or requested_by=auth.uid())));
create policy geography_requests_insert on public.geography_requests for insert to authenticated with check (company_id=private.current_company_id() and requested_by=auth.uid());
create policy geography_requests_platform_review on public.geography_requests for update to authenticated using (private.is_platform_admin()) with check (private.is_platform_admin());
alter table public.plan_executions enable row level security;
alter table public.plan_executions force row level security;
create policy plan_executions_scope on public.plan_executions for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids()))) with check (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids())));
alter table public.plan_execution_customers enable row level security;
alter table public.plan_execution_customers force row level security;
create policy plan_execution_customers_scope on public.plan_execution_customers for all to authenticated using (company_id=private.current_company_id() and exists(select 1 from public.plan_executions p where p.id=plan_execution_id and (private.is_manager() or p.representative_id=auth.uid() or p.representative_id in (select private.supervisor_team_ids())))) with check (company_id=private.current_company_id() and exists(select 1 from public.plan_executions p where p.id=plan_execution_id and (private.is_manager() or p.representative_id=auth.uid() or p.representative_id in (select private.supervisor_team_ids()))));
alter table public.plan_exceptions enable row level security;
alter table public.plan_exceptions force row level security;
create policy plan_exceptions_scope on public.plan_exceptions for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids()))) with check (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids())));
alter table public.customer_visit_codes enable row level security;
alter table public.customer_visit_codes force row level security;
create policy customer_visit_codes_scope on public.customer_visit_codes for all to authenticated using (company_id=private.current_company_id() and true) with check (company_id=private.current_company_id() and true);
alter table public.visit_code_events enable row level security;
alter table public.visit_code_events force row level security;
create policy visit_code_events_scope on public.visit_code_events for all to authenticated using (company_id=private.current_company_id() and true) with check (company_id=private.current_company_id() and true);
alter table public.visit_code_exceptions enable row level security;
alter table public.visit_code_exceptions force row level security;
create policy visit_code_exceptions_scope on public.visit_code_exceptions for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids()))) with check (company_id=private.current_company_id() and (private.is_manager() or representative_id=auth.uid() or representative_id in (select private.supervisor_team_ids())));
alter table public.user_preferences enable row level security;
alter table public.user_preferences force row level security;
create policy user_preferences_own on public.user_preferences for all to authenticated using (user_id=auth.uid()) with check (user_id=auth.uid() and company_id=private.current_company_id());
alter table public.report_exports enable row level security;
alter table public.report_exports force row level security;
create policy report_exports_scope on public.report_exports for all to authenticated using (company_id=private.current_company_id() and (private.is_manager() or requested_by=auth.uid() or requested_by in (select private.supervisor_team_ids()))) with check (company_id=private.current_company_id() and (private.is_manager() or requested_by=auth.uid() or requested_by in (select private.supervisor_team_ids())));
alter table public.platform_support_tickets enable row level security;
alter table public.platform_support_tickets force row level security;
create policy tickets_scope on public.platform_support_tickets for all to authenticated using (private.is_platform_admin() or (company_id=private.current_company_id() and private.is_manager())) with check (private.is_platform_admin() or (company_id=private.current_company_id() and private.is_manager()));
alter table public.platform_support_messages enable row level security;
alter table public.platform_support_messages force row level security;
create policy ticket_messages_scope on public.platform_support_messages for all to authenticated using (exists(select 1 from public.platform_support_tickets tk where tk.id=ticket_id and (private.is_platform_admin() or (tk.company_id=private.current_company_id() and private.is_manager())))) with check (exists(select 1 from public.platform_support_tickets tk where tk.id=ticket_id and (private.is_platform_admin() or (tk.company_id=private.current_company_id() and private.is_manager()))));

-- grants: authenticated works through RLS; anon only public app_settings policy above
grant usage on schema public to anon, authenticated;
-- RLS policies call private helpers; schema stays unexposed to PostgREST
grant usage on schema private to authenticated;
grant execute on all functions in schema private to authenticated;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant select on public.app_settings to anon;
grant select on public.stock_balances, public.account_balances, public.invoice_balances,
  public.customer_visit_status, public.neighborhood_coverage_stats to authenticated;
revoke all on all tables in schema public from anon;
grant select on public.app_settings to anon;
commit;

