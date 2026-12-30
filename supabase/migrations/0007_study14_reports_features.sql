-- Captain كابتن — 0007 study 14: missing reports + features schema support
-- Owner order 2026-12-29: implement all study-14 items. Reports are views/functions
-- (security_invoker: reader RLS scope applies); only facts that cannot be derived
-- get tables: day_closures (supervisor signature), customer_followups (pending
-- follow-up returning to plan), document_shares (WhatsApp share log),
-- company_data_exports (leaving-company export), company_subscription_events
-- (trial conversion / churn history), report_catalog + audit_action_labels
-- (metric definitions + human audit labels). No live project touched here.
begin;

-- ---------- settings / preferences extensions ----------
alter table public.company_settings
  add column cheque_alert_days smallint not null default 7 check (cheque_alert_days between 1 and 60),
  add column dormant_customer_days smallint not null default 30 check (dormant_customer_days between 7 and 365),
  add column morning_exceptions_hour smallint not null default 7 check (morning_exceptions_hour between 0 and 23);

-- appearance section (study 02 table 79) + glove/sun mode (study 14)
alter table public.user_preferences
  add column font_family text not null default 'tajawal'
    check (font_family in ('tajawal','cairo','ibm_plex_sans_arabic','rubik','almarai','noto_kufi_arabic','readex_pro','vazirmatn')),
  add column font_size_scale text not null default 'normal'
    check (font_size_scale in ('small','normal','large','extra_large')),
  add column density text not null default 'comfortable'
    check (density in ('compact','comfortable','large')),
  add column glove_mode boolean not null default false,
  add column sun_mode boolean not null default false;

-- visible sync queue: device reports its local outbox depth (local sync_outbox
-- stays source of truth on device; this is the supervisor-visible snapshot)
alter table public.user_devices
  add column pending_sync_count integer not null default 0 check (pending_sync_count >= 0),
  add column failed_sync_count integer not null default 0 check (failed_sync_count >= 0),
  add column oldest_pending_at timestamptz,
  add column queue_reported_at timestamptz;

-- follow-up returns to plan: mark plan-execution rows by origin
alter table public.plan_execution_customers
  add column source_type text not null default 'plan'
    check (source_type in ('plan','followup','manual','general_account')),
  add column suggested_sort_order integer check (suggested_sort_order is null or suggested_sort_order > 0),
  add column suggested_leg_distance_m numeric(12,2) check (suggested_leg_distance_m is null or suggested_leg_distance_m >= 0);
alter table public.plan_executions
  add column route_suggested_at timestamptz,
  add column route_suggested_by uuid references public.profiles(id) on delete set null,
  add column route_suggestion_method text check (route_suggestion_method is null or route_suggestion_method in ('nearest_neighbor','manual'));

-- barcode scan: barcode must identify one item/unit per company
create unique index uq_items_company_barcode on public.items(company_id, barcode)
  where barcode is not null and btrim(barcode) <> '' and deleted_at is null;
create unique index uq_item_units_company_barcode on public.item_units(company_id, barcode)
  where barcode is not null and btrim(barcode) <> '' and is_active;

-- notification + attachment vocabularies for new features
alter table public.notifications drop constraint if exists notifications_type_check;
alter table public.notifications add constraint notifications_type_check check (type in
  ('new_order','followup_due','credit_exceeded','section_exit','repeated_closed','invoice_due',
   'subscription','sync_failed','system','cheque_due','cheque_bounced','day_closure_pending',
   'debt_aging_worse','company_export_ready'));
alter table public.attachments drop constraint if exists attachments_owner_type_check;
alter table public.attachments add constraint attachments_owner_type_check check (owner_type in
  ('customer','customer_owner','profile','item','visit','payment','delivery','company_logo',
   'subscription_receipt','expense','cheque','stock_return','report_export','visit_code_sheet',
   'day_closure','document_share','company_export'));

-- ---------- 83. day_closures: rep day-close wizard + supervisor signature ----------
create table public.day_closures (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  representative_id uuid not null references public.profiles(id) on delete restrict,
  closure_date date not null,
  tour_id uuid references public.tours(id) on delete set null,
  vehicle_id uuid references public.vehicles(id) on delete set null,
  status text not null default 'draft' check (status in ('draft','submitted','confirmed','disputed')),
  cash_counted_amount numeric(14,2) check (cash_counted_amount is null or cash_counted_amount >= 0),
  cash_expected_amount numeric(14,2),
  cash_difference_amount numeric(14,2) generated always as
    (case when cash_counted_amount is null or cash_expected_amount is null then null
          else cash_counted_amount - cash_expected_amount end) stored,
  cash_handover_id uuid references public.cash_handovers(id) on delete set null,
  vehicle_count_id uuid references public.inventory_counts(id) on delete set null,
  sync_pending_count integer not null default 0 check (sync_pending_count >= 0),
  summary_snapshot jsonb not null default '{}'::jsonb,
  note text,
  submitted_at timestamptz,
  confirmed_by uuid references public.profiles(id) on delete set null,
  confirmed_at timestamptz,
  dispute_reason text,
  client_uuid uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (status <> 'submitted' or submitted_at is not null),
  check (status <> 'confirmed' or (confirmed_by is not null and confirmed_at is not null)),
  check (status <> 'disputed' or (dispute_reason is not null and btrim(dispute_reason) <> ''))
);
create unique index uq_day_closures_company_rep_date
  on public.day_closures(company_id, representative_id, closure_date);
create unique index uq_day_closures_client_uuid on public.day_closures(client_uuid) where client_uuid is not null;
create index ix_day_closures_company_date_status on public.day_closures(company_id, closure_date desc, status);
create trigger trg_day_closures_touch before update on public.day_closures
  for each row execute function private.touch_updated_at();

-- ---------- 84. customer_followups: no-order follow-up returns to the plan ----------
create table public.customer_followups (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  customer_id uuid not null references public.customers(id) on delete restrict,
  representative_id uuid not null references public.profiles(id) on delete restrict,
  source_visit_id uuid references public.visits(id) on delete set null,
  no_order_reason_id uuid references public.no_order_reasons(id) on delete set null,
  due_date date not null,
  reason_type text not null default 'no_order'
    check (reason_type in ('no_order','postponed','closed','collection','other')),
  note text,
  status text not null default 'pending' check (status in ('pending','done','cancelled')),
  completed_visit_id uuid references public.visits(id) on delete set null,
  completed_at timestamptz,
  cancelled_reason text,
  created_by uuid not null references public.profiles(id) on delete restrict,
  client_uuid uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (status <> 'done' or completed_at is not null),
  check (status <> 'cancelled' or (cancelled_reason is not null and btrim(cancelled_reason) <> ''))
);
create unique index uq_customer_followups_pending
  on public.customer_followups(company_id, customer_id, representative_id, due_date) where status = 'pending';
create unique index uq_customer_followups_client_uuid on public.customer_followups(client_uuid) where client_uuid is not null;
create index ix_customer_followups_due on public.customer_followups(company_id, due_date, status);
create trigger trg_customer_followups_touch before update on public.customer_followups
  for each row execute function private.touch_updated_at();
alter table public.plan_execution_customers
  add column followup_id uuid references public.customer_followups(id) on delete set null;
create unique index uq_plan_execution_customers_followup
  on public.plan_execution_customers(plan_execution_id, followup_id) where followup_id is not null;

-- ---------- 85. document_shares: invoice/receipt shared to customer (WhatsApp) ----------
create table public.document_shares (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  document_type text not null check (document_type in ('invoice','payment')),
  document_id uuid not null,
  customer_id uuid references public.customers(id) on delete set null,
  channel text not null default 'whatsapp' check (channel in ('whatsapp','other')),
  recipient_phone text check (recipient_phone is null or recipient_phone ~ '^\+?[0-9]{7,15}$'),
  format text not null default 'pdf' check (format in ('pdf','image','text')),
  attachment_id uuid references public.attachments(id) on delete set null,
  report_export_id uuid references public.report_exports(id) on delete set null,
  shared_by uuid not null references public.profiles(id) on delete restrict,
  shared_at timestamptz not null default now(),
  client_uuid uuid,
  created_at timestamptz not null default now()
);
create unique index uq_document_shares_client_uuid on public.document_shares(client_uuid) where client_uuid is not null;
create index ix_document_shares_company_doc on public.document_shares(company_id, document_type, document_id, shared_at desc);

-- ---------- 86. company_data_exports: full company export on leaving ----------
create table public.company_data_exports (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  requested_by uuid not null references public.profiles(id) on delete restrict,
  reason text not null default 'leaving' check (reason in ('leaving','backup','audit')),
  format text not null default 'zip_csv_json' check (format in ('zip_csv_json','zip_xlsx')),
  status text not null default 'queued' check (status in ('queued','running','ready','failed','expired')),
  storage_bucket text,
  storage_path text,
  size_bytes bigint check (size_bytes is null or size_bytes >= 0),
  checksum_sha256 text check (checksum_sha256 is null or checksum_sha256 ~ '^[0-9a-f]{64}$'),
  table_row_counts jsonb not null default '{}'::jsonb,
  failure_reason text,
  requested_at timestamptz not null default now(),
  completed_at timestamptz,
  expires_at timestamptz,
  download_count integer not null default 0 check (download_count >= 0),
  last_downloaded_at timestamptz,
  check (status <> 'ready' or (storage_path is not null and completed_at is not null and expires_at is not null)),
  check (status <> 'failed' or (failure_reason is not null and btrim(failure_reason) <> '')),
  check (expires_at is null or expires_at > requested_at)
);
create index ix_company_data_exports_company on public.company_data_exports(company_id, requested_at desc);
create index ix_company_data_exports_queue on public.company_data_exports(status, requested_at)
  where status in ('queued','running');

-- ---------- 87. company_subscription_events: conversion / churn history ----------
create table public.company_subscription_events (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  subscription_id uuid references public.company_subscriptions(id) on delete set null,
  event_type text not null check (event_type in
    ('trial_started','activated','renewed','plan_changed','past_due','grace_started',
     'read_only','suspended','cancelled','expired','export_requested')),
  from_status text,
  to_status text,
  actor_platform_admin_id uuid references public.platform_admins(user_id) on delete set null,
  note text,
  occurred_at timestamptz not null default now()
);
create index ix_subscription_events_company_time on public.company_subscription_events(company_id, occurred_at desc);
create index ix_subscription_events_type_time on public.company_subscription_events(event_type, occurred_at desc);

create or replace function private.log_subscription_event() returns trigger
language plpgsql security definer set search_path=public,private as $$
begin
  if tg_op = 'INSERT' then
    insert into public.company_subscription_events(company_id, subscription_id, event_type, to_status)
    values (new.company_id, new.id,
            case when new.status='trialing' then 'trial_started' else 'activated' end, new.status);
  elsif new.status is distinct from old.status then
    insert into public.company_subscription_events(company_id, subscription_id, event_type, from_status, to_status)
    values (new.company_id, new.id,
            case new.status when 'active' then 'activated' when 'past_due' then 'past_due'
                 when 'suspended' then 'suspended' when 'cancelled' then 'cancelled'
                 when 'expired' then 'expired' else 'renewed' end,
            old.status, new.status);
  elsif new.plan_id is distinct from old.plan_id then
    insert into public.company_subscription_events(company_id, subscription_id, event_type, from_status, to_status)
    values (new.company_id, new.id, 'plan_changed', old.status, new.status);
  end if;
  return new;
end $$;
create trigger trg_company_subscriptions_event
  after insert or update of status, plan_id on public.company_subscriptions
  for each row execute function private.log_subscription_event();

-- ---------- 88. report_catalog: one metric definition per report ----------
create table public.report_catalog (
  code text primary key,
  name_ar text not null,
  category_ar text not null,
  source_object text not null,
  metric_definition_ar text not null,
  scope_rule_ar text not null,
  permission_code text,
  is_platform_only boolean not null default false,
  sort_order smallint not null default 0,
  is_active boolean not null default true
);

-- ---------- 89. audit_action_labels: human language for audit_log ----------
create table public.audit_action_labels (
  action text primary key,
  label_ar text not null,
  category_ar text not null,
  severity text not null default 'normal' check (severity in ('normal','important','critical'))
);

-- ---------- report indexes on existing fact tables ----------
create index ix_visits_company_outcome_time on public.visits(company_id, outcome_code, visited_at desc);
create index ix_visits_company_rep_time on public.visits(company_id, representative_id, visited_at desc);
create index ix_invoices_company_rep_issued on public.invoices(company_id, representative_id, issued_at desc);
create index ix_payments_company_receiver_paid on public.payments(company_id, received_by, paid_at desc);
create index ix_cheques_company_status_due on public.cheques(company_id, status, due_date);
create index ix_inventory_movements_vehicle_time on public.inventory_movements(company_id, vehicle_id, created_at desc)
  where vehicle_id is not null;
create index ix_street_coverage_company_hood_time on public.street_coverage(company_id, neighborhood_id, covered_at desc);
create index ix_audit_log_company_action_time on public.audit_log(company_id, action, created_at desc);
create index ix_sync_operations_company_status_time on public.sync_operations(company_id, status, received_at desc);
create index ix_customers_company_neighborhood on public.customers(company_id, neighborhood_id) where deleted_at is null;

-- ---------- view: no-order reason trend (study 14 report 4) ----------
create or replace view public.report_no_order_reason_trend with (security_invoker=true) as
with scoped as (
  select v.company_id, (v.visited_at at time zone c.timezone)::date as visit_date,
         cu.neighborhood_id, v.representative_id, outcome_code, v.no_order_reason_id
  from public.visits v
  join public.companies c on c.id = v.company_id
  left join public.customers cu on cu.id = v.customer_id
  where v.deleted_at is null
), totals as (
  select company_id, visit_date, neighborhood_id, representative_id,
         count(*) as total_visits,
         count(*) filter (where outcome_code='no_order') as no_order_visits,
         count(*) filter (where outcome_code='sold') as sold_visits
  from scoped group by 1,2,3,4
)
select s.company_id, s.visit_date, s.neighborhood_id, s.representative_id,
       s.no_order_reason_id, r.name_ar as reason_name_ar,
       count(*) as reason_visits, t.total_visits, t.no_order_visits, t.sold_visits,
       round(count(*)::numeric / nullif(t.no_order_visits,0) * 100, 2) as share_of_no_order_percent,
       round(count(*)::numeric / nullif(t.total_visits,0) * 100, 2) as share_of_all_visits_percent
from scoped s
join totals t on t.company_id=s.company_id and t.visit_date=s.visit_date
  and t.neighborhood_id is not distinct from s.neighborhood_id
  and t.representative_id=s.representative_id
left join public.no_order_reasons r on r.id = s.no_order_reason_id
where s.outcome_code='no_order'
group by s.company_id, s.visit_date, s.neighborhood_id, s.representative_id,
         s.no_order_reason_id, r.name_ar, t.total_visits, t.no_order_visits, t.sold_visits;

-- ---------- view: morning daily exceptions (study 14 report 5) ----------
create or replace view public.report_daily_exceptions with (security_invoker=true) as
select i.company_id, 'credit_override'::text as exception_type,
       'تجاوز سقف دين'::text as title_ar, 'high'::text as severity,
       i.issued_at as occurred_at, i.representative_id, i.customer_id,
       'invoice'::text as entity_type, i.id as entity_id,
       i.total as amount, null::numeric as reference_amount,
       coalesce(i.credit_override_reason,'') as detail_ar
from public.invoices i where i.credit_override_by is not null
union all
select i.company_id, 'invoice_cancelled_after_payment', 'إلغاء فاتورة بعد قبض', 'high',
       i.cancelled_at, i.representative_id, i.customer_id, 'invoice', i.id,
       i.total, null, coalesce(i.cancel_reason,'')
from public.invoices i
where i.cancelled_at is not null
  and exists (select 1 from public.payment_allocations pa where pa.invoice_id=i.id)
union all
select i.company_id, 'off_catalog_price', 'سعر مختلف عن سعر المادة الحالي', 'medium',
       i.issued_at, i.representative_id, i.customer_id, 'invoice_item', ii.id,
       ii.unit_price,
       case ii.price_level when 'wholesale' then it.wholesale_price
            when 'half_wholesale' then it.half_wholesale_price
            when 'consumer' then it.consumer_price end,
       it.name_ar
from public.invoice_items ii
join public.invoices i on i.id=ii.invoice_id and i.status='issued'
join public.items it on it.id=ii.item_id
where ii.price_level='manual'
   or ii.unit_price <> case ii.price_level when 'wholesale' then it.wholesale_price
            when 'half_wholesale' then it.half_wholesale_price
            when 'consumer' then it.consumer_price else ii.unit_price end
union all
select v.company_id, 'visit_without_proof', 'زيارة بلا إثبات', 'medium',
       v.visited_at, v.representative_id, v.customer_id, 'visit', v.id,
       null, v.match_distance_m, coalesce(outcome_code,'')
from public.visits v
left join public.customers cu on cu.id=v.customer_id
where v.deleted_at is null and v.proof_method is null
  and coalesce(cu.is_general_account,false)=false
union all
select v.company_id, 'visit_far_from_customer', 'زيارة بعيدة عن موقع العميل', 'high',
       v.visited_at, v.representative_id, v.customer_id, 'visit', v.id,
       null, v.match_distance_m, coalesce(v.match_status,'')
from public.visits v
where v.deleted_at is null and v.match_status='far'
union all
select t.company_id, 'section_exit', 'جولة خارج قسم المندوب', 'high',
       t.started_at, t.representative_id, null, 'tour', t.id,
       null, null, ''
from public.tours t
join public.profiles p on p.id=t.representative_id
where p.section_id is not null and t.section_id <> p.section_id
union all
select s.company_id, 'sync_failed', 'فشل مزامنة', 'medium',
       s.received_at, s.user_id, null, coalesce(s.entity_type,'sync_operation'),
       coalesce(s.entity_id, s.id), null, null,
       coalesce(s.error_message_ar, s.error_code, s.operation_type)
from public.sync_operations s where s.status in ('rejected','failed');

-- ---------- view: inventory / loading differences (study 14 report 6) ----------
create or replace view public.report_inventory_differences with (security_invoker=true) as
select lo.company_id, 'loading_received_difference'::text as difference_type,
       coalesce(lo.received_at, lo.loaded_at, lo.requested_at) as occurred_at,
       lo.representative_id, lo.vehicle_id, lo.warehouse_id, loi.item_id,
       loi.loaded_quantity as expected_quantity, loi.received_quantity as actual_quantity,
       (loi.received_quantity - loi.loaded_quantity) as difference_quantity,
       'loading_order'::text as reference_type, lo.id as reference_id,
       coalesce(loi.difference_note,'') as detail_ar
from public.loading_order_items loi
join public.loading_orders lo on lo.id=loi.loading_order_id
where loi.received_quantity is not null and loi.loaded_quantity is not null
  and loi.received_quantity <> loi.loaded_quantity
union all
select lo.company_id, 'loading_approved_difference',
       coalesce(lo.loaded_at, lo.requested_at), lo.representative_id, lo.vehicle_id,
       lo.warehouse_id, loi.item_id, loi.approved_quantity, loi.loaded_quantity,
       (loi.loaded_quantity - loi.approved_quantity), 'loading_order', lo.id,
       coalesce(loi.difference_note,'')
from public.loading_order_items loi
join public.loading_orders lo on lo.id=loi.loading_order_id
where loi.approved_quantity is not null and loi.loaded_quantity is not null
  and loi.loaded_quantity <> loi.approved_quantity
union all
select ic.company_id, 'count_difference', ic.counted_at, ic.counted_by,
       ic.vehicle_id, ic.warehouse_id, ici.item_id, ici.system_quantity,
       ici.counted_quantity,
       coalesce(ici.difference_quantity, ici.counted_quantity - ici.system_quantity),
       'inventory_count', ic.id,
       coalesce(ici.note,'')
from public.inventory_count_items ici
join public.inventory_counts ic on ic.id=ici.inventory_count_id
where coalesce(ici.difference_quantity, ici.counted_quantity - ici.system_quantity) <> 0
  and ic.status in ('submitted','approved')
union all
select d.company_id, 'damaged_or_expired_return', d.created_at, d.created_by,
       d.vehicle_id, d.warehouse_id, si.item_id, 0::numeric, si.quantity,
       si.quantity, 'stock_return_document', d.id, si.condition
from public.stock_return_items si
join public.stock_return_documents d on d.id=si.stock_return_document_id
where si.condition in ('damaged','expired') and d.status='approved';

-- vehicle daily reconciliation: loaded vs sold vs returned vs shortage
create or replace view public.report_vehicle_stock_reconciliation with (security_invoker=true) as
select m.company_id, m.vehicle_id, v.representative_id,
       (m.created_at at time zone c.timezone)::date as movement_date, m.item_id,
       coalesce(sum(m.quantity) filter (where m.movement_type='loading_in'),0) as loaded_in_quantity,
       coalesce(-sum(m.quantity) filter (where m.movement_type='sale_out'),0) as sold_out_quantity,
       coalesce(sum(m.quantity) filter (where m.movement_type='return_in'),0) as customer_return_quantity,
       coalesce(-sum(m.quantity) filter (where m.movement_type='return_to_warehouse'),0) as returned_to_warehouse_quantity,
       coalesce(-sum(m.quantity) filter (where m.movement_type='damage_out'),0) as damage_out_quantity,
       coalesce(sum(m.quantity) filter (where m.movement_type='count_adjustment'),0) as count_adjustment_quantity,
       sum(m.quantity) as net_change_quantity
from public.inventory_movements m
join public.companies c on c.id=m.company_id
left join public.vehicles v on v.id=m.vehicle_id
where m.location_type='vehicle' and m.vehicle_id is not null
group by m.company_id, m.vehicle_id, v.representative_id,
         (m.created_at at time zone c.timezone)::date, m.item_id;

-- ---------- view: cheques due soon / bounced (study 14 report 7) ----------
create or replace view public.report_cheques_due with (security_invoker=true) as
select ch.company_id, ch.id as cheque_id, ch.cheque_number, ch.bank_name,
       ch.customer_id, ch.received_by as representative_id, ch.amount,
       ch.due_date, ch.status, (ch.due_date - current_date) as days_to_due,
       case when ch.status='bounced' then 'bounced'
            when ch.status in ('received','deposited') and ch.due_date < current_date then 'overdue'
            when ch.status in ('received','deposited')
                 and ch.due_date <= current_date + coalesce(s.cheque_alert_days,7) then 'due_soon'
            when ch.status in ('received','deposited') then 'upcoming'
            else ch.status end as due_bucket,
       (ch.status in ('received','deposited')
        and ch.due_date <= current_date + coalesce(s.cheque_alert_days,7)) as needs_alert,
       ch.bounced_at, ch.bounce_reason
from public.cheques ch
left join public.company_settings s on s.company_id=ch.company_id;

-- ---------- view: neighborhood coverage over time (study 14 report 8) ----------
create or replace view public.report_neighborhood_coverage_trend with (security_invoker=true) as
with periods as (
  select 'week'::text as period_type,
         date_trunc('week', sc.covered_at)::date as period_start, sc.*
  from public.street_coverage sc
  union all
  select 'month', date_trunc('month', sc.covered_at)::date, sc.*
  from public.street_coverage sc
), best_per_street as (
  select company_id, period_type, period_start, neighborhood_id, street_id,
         max(covered_length_m) filter (where coverage_source <> 'manual_remove') as best_covered_m,
         count(*) filter (where coverage_source='manual_add') as manual_adds,
         count(*) filter (where coverage_source='manual_remove') as manual_removes
  from periods group by 1,2,3,4,5
), street_totals as (
  select neighborhood_id, sum(length_m) as total_street_length_m, count(*) as streets_count
  from public.streets where is_active and deleted_at is null group by neighborhood_id
), visit_agg as (
  select cu.company_id, 'week'::text as period_type,
         date_trunc('week', v.visited_at)::date as period_start, cu.neighborhood_id,
         count(*) as visits_count, count(distinct customer_id) as customers_visited
  from public.visits v join public.customers cu on cu.id=v.customer_id
  where v.deleted_at is null and cu.neighborhood_id is not null group by 1,2,3,4
  union all
  select cu.company_id, 'month', date_trunc('month', v.visited_at)::date, cu.neighborhood_id,
         count(*), count(distinct customer_id)
  from public.visits v join public.customers cu on cu.id=v.customer_id
  where v.deleted_at is null and cu.neighborhood_id is not null group by 1,2,3,4
)
select b.company_id, b.period_type, b.period_start, b.neighborhood_id,
       n.name_ar as neighborhood_name_ar, n.section_id,
       coalesce(sum(b.best_covered_m),0) as covered_length_m,
       st.total_street_length_m,
       case when st.total_street_length_m > 0
            then round(coalesce(sum(b.best_covered_m),0) / st.total_street_length_m * 100, 2) end
         as coverage_percent,
       sum(b.manual_adds) as manual_adds, sum(b.manual_removes) as manual_removes,
       coalesce(va.visits_count,0) as visits_count,
       coalesce(va.customers_visited,0) as customers_visited,
       (select count(*) from public.customers c2
         where c2.company_id=b.company_id and c2.neighborhood_id=b.neighborhood_id
           and c2.deleted_at is null and c2.is_active) as customers_total
from best_per_street b
join public.neighborhoods n on n.id=b.neighborhood_id
left join street_totals st on st.neighborhood_id=b.neighborhood_id
left join visit_agg va on va.company_id=b.company_id and va.period_type=b.period_type
  and va.period_start=b.period_start and va.neighborhood_id=b.neighborhood_id
group by b.company_id, b.period_type, b.period_start, b.neighborhood_id,
         n.name_ar, n.section_id, st.total_street_length_m, va.visits_count, va.customers_visited;

-- ---------- view: fair comparative rep performance, monthly (study 14 report 9) ----------
-- Denominators: planned customers in dated executions + actual working days
-- (distinct tour/visit days) + assigned active sub-accounts. Absolute amounts
-- are shown beside per-planned-customer and per-working-day ratios.
create or replace view public.report_rep_performance_fair with (security_invoker=true) as
with months as (
  select company_id, representative_id, date_trunc('month', execution_date)::date as period_start
  from public.plan_executions
  union
  select company_id, representative_id, date_trunc('month', visited_at)::date
  from public.visits where deleted_at is null
  union
  select company_id, representative_id, date_trunc('month', issued_at)::date
  from public.invoices where status='issued'
), planned as (
  select pe.company_id, pe.representative_id,
         date_trunc('month', pe.execution_date)::date as period_start,
         count(pec.id) as planned_customers,
         count(distinct pe.execution_date) as planned_days
  from public.plan_executions pe
  left join public.plan_execution_customers pec on pec.plan_execution_id=pe.id
  group by 1,2,3
), worked as (
  select company_id, representative_id, date_trunc('month', d)::date as period_start,
         count(distinct d::date) as working_days
  from (select company_id, representative_id, started_at as d from public.tours
        union all
        select company_id, representative_id, visited_at from public.visits where deleted_at is null) x
  group by 1,2,3
), visit_agg as (
  select company_id, representative_id, date_trunc('month', visited_at)::date as period_start,
         count(*) as visits_count,
         count(*) filter (where outcome_code='sold') as sold_visits,
         count(*) filter (where outcome_code='no_order') as no_order_visits,
         count(distinct customer_id) as customers_visited
  from public.visits where deleted_at is null group by 1,2,3
), sales as (
  select company_id, representative_id, date_trunc('month', issued_at)::date as period_start,
         coalesce(sum(total) filter (where kind='sale'),0) as sales_amount,
         coalesce(sum(total) filter (where kind='return'),0) as returns_amount,
         count(*) filter (where kind='sale') as invoices_count
  from public.invoices where status='issued' group by 1,2,3
), collections as (
  select company_id, received_by as representative_id,
         date_trunc('month', paid_at)::date as period_start,
         coalesce(sum(amount),0) as collections_amount
  from public.payments where cancelled_at is null group by 1,2,3
), assigned as (
  select company_id, representative_id, count(*) as assigned_customers
  from public.customer_rep_accounts where is_active group by 1,2
), coverage as (
  select company_id, representative_id, date_trunc('month', covered_at)::date as period_start,
         coalesce(sum(sc.covered_length_m) filter (where sc.coverage_source <> 'manual_remove'),0) as covered_length_m
  from public.street_coverage sc join public.companies c on c.id=sc.company_id group by 1,2,3
)
select m.company_id, m.representative_id, m.period_start,
       coalesce(pl.planned_customers,0) as planned_customers,
       coalesce(pl.planned_days,0) as planned_days,
       coalesce(w.working_days,0) as working_days,
       coalesce(a.assigned_customers,0) as assigned_customers,
       coalesce(va.visits_count,0) as visits_count,
       coalesce(va.sold_visits,0) as sold_visits,
       coalesce(va.no_order_visits,0) as no_order_visits,
       coalesce(va.customers_visited,0) as customers_visited,
       coalesce(s.sales_amount,0) as sales_amount,
       coalesce(s.returns_amount,0) as returns_amount,
       coalesce(s.invoices_count,0) as invoices_count,
       coalesce(co.collections_amount,0) as collections_amount,
       coalesce(cv.covered_length_m,0) as covered_length_m,
       round(coalesce(va.visits_count,0)::numeric / nullif(pl.planned_customers,0) * 100, 2)
         as visit_completion_percent,
       round(coalesce(va.sold_visits,0)::numeric / nullif(va.visits_count,0) * 100, 2)
         as conversion_percent,
       round(coalesce(s.sales_amount,0) / nullif(pl.planned_customers,0), 2)
         as sales_per_planned_customer,
       round(coalesce(s.sales_amount,0) / nullif(w.working_days,0), 2)
         as sales_per_working_day,
       round(coalesce(co.collections_amount,0) / nullif(w.working_days,0), 2)
         as collections_per_working_day,
       round(coalesce(va.customers_visited,0)::numeric / nullif(a.assigned_customers,0) * 100, 2)
         as assigned_customers_visited_percent
from months m
left join planned pl on pl.company_id=m.company_id and pl.representative_id=m.representative_id and pl.period_start=m.period_start
left join worked w on w.company_id=m.company_id and w.representative_id=m.representative_id and w.period_start=m.period_start
left join visit_agg va on va.company_id=m.company_id and va.representative_id=m.representative_id and va.period_start=m.period_start
left join sales s on s.company_id=m.company_id and s.representative_id=m.representative_id and s.period_start=m.period_start
left join collections co on co.company_id=m.company_id and co.representative_id=m.representative_id and co.period_start=m.period_start
left join assigned a on a.company_id=m.company_id and a.representative_id=m.representative_id
left join coverage cv on cv.company_id=m.company_id and cv.representative_id=m.representative_id and cv.period_start=m.period_start;

-- ---------- view: debt aging (study 14 report 2, mockup-implemented) ----------
create or replace view public.report_debt_aging with (security_invoker=true) as
with inv as (
  select i.company_id, i.customer_id, i.customer_rep_account_id, i.representative_id,
         ib.remaining_amount,
         (current_date - coalesce(i.due_date, i.issued_at::date)) as overdue_days
  from public.invoices i
  join public.invoice_balances ib on ib.invoice_id=i.id
  where i.status='issued' and i.kind='sale' and ib.remaining_amount > 0
), agg as (
  select company_id, customer_id, customer_rep_account_id, representative_id,
         sum(remaining_amount) as invoice_remaining_total,
         coalesce(sum(remaining_amount) filter (where overdue_days <= 0),0) as bucket_current,
         coalesce(sum(remaining_amount) filter (where overdue_days between 1 and 30),0) as bucket_1_30,
         coalesce(sum(remaining_amount) filter (where overdue_days between 31 and 60),0) as bucket_31_60,
         coalesce(sum(remaining_amount) filter (where overdue_days between 61 and 90),0) as bucket_61_90,
         coalesce(sum(remaining_amount) filter (where overdue_days > 90),0) as bucket_over_90,
         max(overdue_days) as max_overdue_days, count(*) as open_invoices_count
  from inv group by 1,2,3,4
)
select a.company_id, a.customer_id, cu.name as customer_name, cu.neighborhood_id,
       a.customer_rep_account_id, a.representative_id,
       a.invoice_remaining_total, a.bucket_current, a.bucket_1_30, a.bucket_31_60,
       a.bucket_61_90, a.bucket_over_90, a.max_overdue_days, a.open_invoices_count,
       case when a.bucket_over_90 > 0 then 'over_90'
            when a.bucket_61_90 > 0 then '61_90'
            when a.bucket_31_60 > 0 then '31_60'
            when a.bucket_1_30 > 0 then '1_30' else 'current' end as worst_bucket,
       ab.balance as account_balance,
       (ab.balance - a.invoice_remaining_total) as unallocated_balance
from agg a
left join public.customers cu on cu.id=a.customer_id
left join public.account_balances ab on ab.customer_rep_account_id=a.customer_rep_account_id;

-- ---------- view: dormant customers (study 14 report 3, mockup-implemented) ----------
create or replace view public.report_dormant_customers with (security_invoker=true) as
select cu.company_id, cu.id as customer_id, cu.name as customer_name,
       cu.neighborhood_id, cu.category_id,
       lo.last_order_at, lv.last_visit_at, lv.last_outcome_code,
       lr.reason_name_ar as last_no_order_reason_ar,
       case when lo.last_order_at is null then (current_date - cu.created_at::date)
            else (current_date - lo.last_order_at::date) end as days_since_last_order,
       (lo.last_order_at is null) as never_ordered,
       coalesce(s.dormant_customer_days,30) as dormant_threshold_days,
       (case when lo.last_order_at is null then (current_date - cu.created_at::date)
             else (current_date - lo.last_order_at::date) end)
         >= coalesce(s.dormant_customer_days,30) as is_dormant
from public.customers cu
left join public.company_settings s on s.company_id=cu.company_id
left join lateral (
  select max(i.issued_at) as last_order_at from public.invoices i
  where i.customer_id=cu.id and i.status='issued' and i.kind='sale') lo on true
left join lateral (
  select v.visited_at as last_visit_at, v.outcome_code as last_outcome_code
  from public.visits v where v.customer_id=cu.id and v.deleted_at is null
  order by v.visited_at desc limit 1) lv on true
left join lateral (
  select r.name_ar as reason_name_ar
  from public.visits v left join public.no_order_reasons r on r.id=v.no_order_reason_id
  where v.customer_id=cu.id and v.deleted_at is null and v.outcome_code='no_order'
  order by v.visited_at desc limit 1) lr on true
where cu.deleted_at is null and cu.is_active and cu.is_general_account=false;

-- ---------- view: rep day summary feeding day-close (study 14 report 1) ----------
create or replace view public.report_rep_day_summary with (security_invoker=true) as
with keys as (
  select v.company_id, v.representative_id, (v.visited_at at time zone c.timezone)::date as day_date
  from public.visits v join public.companies c on c.id=v.company_id where v.deleted_at is null
  union select i.company_id, i.representative_id, (i.issued_at at time zone c.timezone)::date
  from public.invoices i join public.companies c on c.id=i.company_id
  union select p.company_id, p.received_by, (p.paid_at at time zone c.timezone)::date
  from public.payments p join public.companies c on c.id=p.company_id
  union select company_id, representative_id, execution_date from public.plan_executions
  union select company_id, representative_id, closure_date from public.day_closures
), sales as (
  select i.company_id, i.representative_id, (i.issued_at at time zone c.timezone)::date as day_date,
         coalesce(sum(i.total) filter (where i.kind='sale'),0) as sales_amount,
         coalesce(sum(i.total) filter (where i.kind='return'),0) as returns_amount,
         count(*) filter (where i.kind='sale') as invoices_count
  from public.invoices i join public.companies c on c.id=i.company_id
  where i.status='issued' group by 1,2,3
), coll as (
  select p.company_id, p.received_by as representative_id,
         (p.paid_at at time zone c.timezone)::date as day_date,
         coalesce(sum(p.amount),0) as collections_amount,
         coalesce(sum(p.amount) filter (where p.method='cash'),0) as cash_collections_amount,
         coalesce(sum(p.amount) filter (where p.method='transfer'),0) as transfer_collections_amount,
         coalesce(sum(p.amount) filter (where p.method='check'),0) as cheque_collections_amount
  from public.payments p join public.companies c on c.id=p.company_id
  where p.cancelled_at is null group by 1,2,3
), exp as (
  select e.company_id, e.paid_by as representative_id,
         (e.paid_at at time zone c.timezone)::date as day_date,
         coalesce(sum(e.amount),0) as expenses_paid_amount,
         coalesce(sum(e.amount) filter (where e.payment_method='cash'),0) as cash_expenses_paid_amount
  from public.expenses e join public.companies c on c.id=e.company_id
  where e.status='paid' and e.paid_by is not null and e.paid_at is not null
  group by 1,2,3
), hand as (
  select company_id, representative_id, day_date,
         coalesce(sum(out_amount),0) as handovers_out_amount,
         coalesce(sum(in_amount),0) as handovers_in_amount
  from (select company_id, from_user_id as representative_id, handover_date as day_date,
               amount as out_amount, 0::numeric as in_amount
        from public.cash_handovers where status='confirmed'
        union all
        select company_id, to_user_id, handover_date, 0, amount
        from public.cash_handovers where status='confirmed') h
  group by 1,2,3
), vis as (
  select v.company_id, v.representative_id, (v.visited_at at time zone c.timezone)::date as day_date,
         count(*) as visits_count,
         count(*) filter (where v.outcome_code='sold') as sold_visits,
         count(*) filter (where v.outcome_code='no_order') as no_order_visits,
         count(distinct v.customer_id) as customers_visited
  from public.visits v join public.companies c on c.id=v.company_id
  where v.deleted_at is null group by 1,2,3
), planned as (
  select pe.company_id, pe.representative_id, pe.execution_date as day_date,
         count(pec.id) as planned_customers
  from public.plan_executions pe
  left join public.plan_execution_customers pec on pec.plan_execution_id=pe.id
  group by 1,2,3
), cov as (
  select sc.company_id, sc.representative_id, (sc.covered_at at time zone c.timezone)::date as day_date,
         coalesce(sum(sc.covered_length_m) filter (where sc.coverage_source <> 'manual_remove'),0) as covered_length_m
  from public.street_coverage sc join public.companies c on c.id=sc.company_id group by 1,2,3
)
select k.company_id, k.representative_id, k.day_date,
       coalesce(s.sales_amount,0) as sales_amount,
       coalesce(s.returns_amount,0) as returns_amount,
       coalesce(s.invoices_count,0) as invoices_count,
       coalesce(co.collections_amount,0) as collections_amount,
       coalesce(co.cash_collections_amount,0) as cash_collections_amount,
       coalesce(co.transfer_collections_amount,0) as transfer_collections_amount,
       coalesce(co.cheque_collections_amount,0) as cheque_collections_amount,
       coalesce(e.expenses_paid_amount,0) as expenses_paid_amount,
       coalesce(e.cash_expenses_paid_amount,0) as cash_expenses_paid_amount,
       coalesce(h.handovers_out_amount,0) as handovers_out_amount,
       coalesce(h.handovers_in_amount,0) as handovers_in_amount,
       (coalesce(co.cash_collections_amount,0) - coalesce(e.cash_expenses_paid_amount,0)
        - coalesce(h.handovers_out_amount,0) + coalesce(h.handovers_in_amount,0))
         as cash_expected_to_hand_amount,
       coalesce(pl.planned_customers,0) as planned_customers,
       coalesce(v.visits_count,0) as visits_count,
       coalesce(v.sold_visits,0) as sold_visits,
       coalesce(v.no_order_visits,0) as no_order_visits,
       coalesce(v.customers_visited,0) as customers_visited,
       coalesce(cv.covered_length_m,0) as covered_length_m,
       dc.id as day_closure_id, dc.status as day_closure_status,
       dc.cash_counted_amount, dc.cash_difference_amount, dc.confirmed_by, dc.confirmed_at
from keys k
left join sales s on s.company_id=k.company_id and s.representative_id=k.representative_id and s.day_date=k.day_date
left join coll co on co.company_id=k.company_id and co.representative_id=k.representative_id and co.day_date=k.day_date
left join exp e on e.company_id=k.company_id and e.representative_id=k.representative_id and e.day_date=k.day_date
left join hand h on h.company_id=k.company_id and h.representative_id=k.representative_id and h.day_date=k.day_date
left join vis v on v.company_id=k.company_id and v.representative_id=k.representative_id and v.day_date=k.day_date
left join planned pl on pl.company_id=k.company_id and pl.representative_id=k.representative_id and pl.day_date=k.day_date
left join cov cv on cv.company_id=k.company_id and cv.representative_id=k.representative_id and cv.day_date=k.day_date
left join public.day_closures dc on dc.company_id=k.company_id
  and dc.representative_id=k.representative_id and dc.closure_date=k.day_date;

-- ---------- view: follow-ups due / overdue (returns to plan) ----------
create or replace view public.followups_due with (security_invoker=true) as
select f.company_id, f.id as followup_id, f.customer_id, cu.name as customer_name,
       cu.neighborhood_id, f.representative_id, f.due_date,
       (current_date - f.due_date) as days_overdue,
       f.reason_type, r.name_ar as no_order_reason_ar, f.note, f.source_visit_id,
       exists (select 1 from public.plan_execution_customers pec
               join public.plan_executions pe on pe.id=pec.plan_execution_id
               where pec.followup_id=f.id and pe.execution_date=f.due_date) as in_due_date_plan
from public.customer_followups f
left join public.customers cu on cu.id=f.customer_id
left join public.no_order_reasons r on r.id=f.no_order_reason_id
where f.status='pending';

-- ---------- view: visible sync queue status ----------
create or replace view public.sync_queue_status with (security_invoker=true) as
select d.company_id, d.user_id, d.id as device_id, d.device_uid, d.platform,
       d.app_version_code, d.last_seen_at, d.last_sync_at, d.revoked_at,
       d.pending_sync_count, d.failed_sync_count, d.oldest_pending_at, d.queue_reported_at,
       coalesce(so.failed_operations,0) as server_failed_operations,
       coalesce(so.rejected_operations,0) as server_rejected_operations,
       so.last_failure_at, so.last_failure_message_ar
from public.user_devices d
left join lateral (
  select count(*) filter (where status='failed') as failed_operations,
         count(*) filter (where status='rejected') as rejected_operations,
         max(received_at) filter (where status in ('failed','rejected')) as last_failure_at,
         (array_agg(error_message_ar order by received_at desc)
            filter (where status in ('failed','rejected')))[1] as last_failure_message_ar
  from public.sync_operations so
  where so.company_id=d.company_id and so.user_id=d.user_id
    and so.received_at >= now() - interval '30 days') so on true;

-- ---------- view: audit log in human language ----------
create or replace view public.audit_log_human with (security_invoker=true) as
select a.company_id, a.id as audit_id, a.created_at, a.actor_type, a.actor_id,
       p.full_name as actor_name, a.action,
       coalesce(l.label_ar, a.action) as action_label_ar,
       coalesce(l.category_ar, 'أخرى') as category_ar,
       coalesce(l.severity, 'normal') as severity,
       a.entity_type, a.entity_id, a.reason, a.before, a.after,
       (coalesce(p.full_name, case a.actor_type when 'platform_admin' then 'مالك المنصة'
             when 'system' then 'النظام' else 'مستخدم' end)
        || ' — ' || coalesce(l.label_ar, a.action)
        || case when a.reason is not null and btrim(a.reason) <> ''
                then ' (' || a.reason || ')' else '' end) as summary_ar
from public.audit_log a
left join public.audit_action_labels l on l.action=a.action
left join public.profiles p on p.id=a.actor_id;

-- ---------- platform-owner reports (study 14 report 10, computer panel only) ----------
-- security_invoker: underlying RLS already limits these to platform admins
-- (company_subscriptions/subscription_payments platform policies; companies
-- platform read; geography_requests platform read). Company users see at most
-- their own subscription rows, never other companies.
create or replace view public.platform_subscription_overview with (security_invoker=true) as
select c.id as company_id, c.name as company_name, c.status as company_status,
       c.created_at as company_created_at,
       cs.id as subscription_id, cs.status as subscription_status,
       sp.code as plan_code, sp.name_ar as plan_name_ar,
       cs.starts_at, cs.ends_at, cs.grace_ends_at, cs.price_snapshot,
       cs.billing_period_snapshot,
       round(cs.price_snapshot / case cs.billing_period_snapshot
               when 'monthly' then 1 when 'quarterly' then 3
               when 'semiannual' then 6 when 'annual' then 12 else 1 end, 2)
         as monthly_recurring_revenue,
       (cs.ends_at::date - current_date) as days_to_end,
       (cs.status in ('active','trialing') and cs.ends_at < now()
        and (cs.grace_ends_at is null or cs.grace_ends_at >= now())) as in_grace
from public.companies c
left join lateral (
  select * from public.company_subscriptions x where x.company_id=c.id
  order by x.created_at desc limit 1) cs on true
left join public.subscription_plans sp on sp.id=cs.plan_id;

create or replace view public.platform_revenue_monthly with (security_invoker=true) as
select date_trunc('month', paid_at)::date as period_start,
       count(*) as payments_count, count(distinct company_id) as paying_companies,
       sum(amount) as collected_amount
from public.subscription_payments group by 1;

create or replace view public.platform_subscription_funnel_monthly with (security_invoker=true) as
select date_trunc('month', occurred_at)::date as period_start,
       count(*) filter (where event_type='trial_started') as trials_started,
       count(*) filter (where event_type='activated') as activations,
       count(*) filter (where event_type='cancelled') as cancellations,
       count(*) filter (where event_type='expired') as expirations,
       count(*) filter (where event_type='export_requested') as export_requests
from public.company_subscription_events group by 1;

create or replace view public.platform_geography_requests_pending with (security_invoker=true) as
select g.company_id, c.name as company_name, g.id as request_id, g.request_type,
       g.proposed_name_ar, g.status, g.created_at,
       (current_date - g.created_at::date) as waiting_days
from public.geography_requests g
left join public.companies c on c.id=g.company_id
where g.status='pending';

-- company activity metadata only (counts + last login), no operational content:
-- security definer with explicit platform-admin gate, because profiles RLS
-- rightly gives the platform owner no row access to company users.
create or replace function public.platform_company_activity()
returns table(company_id uuid, company_name text, company_status text,
              users_count bigint, representatives_count bigint,
              last_login_at timestamptz, days_since_last_login integer,
              is_dormant boolean)
language plpgsql stable security definer set search_path=public,private as $$
begin
  if not private.is_platform_admin() then
    raise exception 'platform admin only';
  end if;
  return query
  select c.id, c.name, c.status,
         count(p.id), count(p.id) filter (where r.code='representative'),
         max(p.last_login_at),
         case when max(p.last_login_at) is null then null
              else (current_date - max(p.last_login_at)::date) end,
         (max(p.last_login_at) is null or max(p.last_login_at) < now() - interval '30 days')
  from public.companies c
  left join public.profiles p on p.company_id=c.id and p.deleted_at is null
  left join public.roles r on r.id=p.role_id
  group by c.id, c.name, c.status;
end $$;

-- ---------- barcode lookup for invoice entry ----------
create or replace function public.find_item_by_barcode(p_barcode text)
returns table(item_id uuid, item_name_ar text, item_unit_id uuid, unit_id uuid,
              conversion_factor numeric, wholesale_price numeric,
              half_wholesale_price numeric, consumer_price numeric,
              matched_on text)
language sql stable security invoker set search_path=public,private as $$
  select i.id, i.name_ar, iu.id, iu.unit_id, iu.conversion_factor,
         i.wholesale_price, i.half_wholesale_price, i.consumer_price, 'unit'
  from public.item_units iu join public.items i on i.id=iu.item_id
  where iu.company_id=private.current_company_id() and iu.barcode=p_barcode
    and iu.is_active and i.deleted_at is null and i.is_active
  union all
  select i.id, i.name_ar, iu.id, iu.unit_id, iu.conversion_factor,
         i.wholesale_price, i.half_wholesale_price, i.consumer_price, 'item'
  from public.items i
  left join public.item_units iu on iu.item_id=i.id and iu.is_default_sale_unit and iu.is_active
  where i.company_id=private.current_company_id() and i.barcode=p_barcode
    and i.deleted_at is null and i.is_active
  limit 1
$$;

-- ---------- suggested visit order: nearest neighbour, suggestion only ----------
-- Returns a proposed order for a dated plan execution; it never reorders the
-- plan itself. Applying it (writing sort_order) is the representative's act.
create or replace function public.suggest_visit_order(
  p_plan_execution_id uuid, p_start_lat numeric, p_start_lng numeric)
returns table(plan_execution_customer_id uuid, customer_id uuid,
              suggested_sort_order integer, leg_distance_m numeric,
              cumulative_distance_m numeric, has_coordinates boolean)
language plpgsql volatile security invoker set search_path=public,private as $$
declare
  v_lat double precision := p_start_lat::double precision;
  v_lng double precision := p_start_lng::double precision;
  v_order integer := 0;
  v_cumulative double precision := 0;
  r record;
  v_remaining integer;
begin
  if not exists (select 1 from public.plan_executions pe
                 where pe.id=p_plan_execution_id
                   and pe.company_id=private.current_company_id()) then
    raise exception 'plan execution not found in company scope';
  end if;
  create temp table if not exists tmp_route_candidates (
    pec_id uuid, cust_id uuid, lat double precision, lng double precision,
    base_sort integer) on commit drop;
  delete from tmp_route_candidates;
  insert into tmp_route_candidates
  select pec.id, pec.customer_id, cu.lat::double precision, cu.lng::double precision,
         pec.sort_order
  from public.plan_execution_customers pec
  left join public.customers cu on cu.id=pec.customer_id
  where pec.plan_execution_id=p_plan_execution_id and pec.status='pending';
  loop
    select count(*) into v_remaining from tmp_route_candidates;
    exit when v_remaining=0;
    select t.pec_id, t.cust_id, t.lat, t.lng,
           case when t.lat is null or t.lng is null or v_lat is null then null
                else 6371000 * 2 * asin(sqrt(
                  power(sin(radians(t.lat - v_lat)/2),2)
                  + cos(radians(v_lat)) * cos(radians(t.lat))
                    * power(sin(radians(t.lng - v_lng)/2),2))) end as dist
      into r
    from tmp_route_candidates t
    order by (t.lat is null or t.lng is null), dist nulls last, t.base_sort
    limit 1;
    v_order := v_order + 1;
    v_cumulative := v_cumulative + coalesce(r.dist,0);
    plan_execution_customer_id := r.pec_id;
    customer_id := r.cust_id;
    suggested_sort_order := v_order;
    leg_distance_m := round(coalesce(r.dist,0)::numeric,2);
    cumulative_distance_m := round(v_cumulative::numeric,2);
    has_coordinates := (r.lat is not null and r.lng is not null);
    return next;
    if r.lat is not null and r.lng is not null then
      v_lat := r.lat; v_lng := r.lng;
    end if;
    delete from tmp_route_candidates where pec_id=r.pec_id;
  end loop;
end $$;

-- ---------- RLS for new tables ----------
alter table public.day_closures enable row level security;
alter table public.day_closures force row level security;
create policy day_closures_scope on public.day_closures for all to authenticated
  using (company_id=private.current_company_id() and (private.is_manager()
         or representative_id=auth.uid()
         or representative_id in (select private.supervisor_team_ids())))
  with check (company_id=private.current_company_id() and (private.is_manager()
         or representative_id=auth.uid()
         or representative_id in (select private.supervisor_team_ids())
         or private.has_permission('day_closure.confirm')));

alter table public.customer_followups enable row level security;
alter table public.customer_followups force row level security;
create policy customer_followups_scope on public.customer_followups for all to authenticated
  using (company_id=private.current_company_id() and (private.is_manager()
         or representative_id=auth.uid()
         or representative_id in (select private.supervisor_team_ids())))
  with check (company_id=private.current_company_id() and (private.is_manager()
         or representative_id=auth.uid()
         or representative_id in (select private.supervisor_team_ids())));

alter table public.document_shares enable row level security;
alter table public.document_shares force row level security;
create policy document_shares_scope on public.document_shares for all to authenticated
  using (company_id=private.current_company_id() and (private.is_manager()
         or shared_by=auth.uid()
         or shared_by in (select private.supervisor_team_ids())))
  with check (company_id=private.current_company_id() and shared_by=auth.uid()
         and private.has_permission('document.share'));

alter table public.company_data_exports enable row level security;
alter table public.company_data_exports force row level security;
create policy company_data_exports_manager on public.company_data_exports for all to authenticated
  using (company_id=private.current_company_id()
         and (private.is_manager() or private.has_permission('company.export_data')))
  with check (company_id=private.current_company_id()
         and (private.is_manager() or private.has_permission('company.export_data')));

alter table public.company_subscription_events enable row level security;
alter table public.company_subscription_events force row level security;
create policy subscription_events_platform_all on public.company_subscription_events
  for all to authenticated
  using (private.is_platform_admin()) with check (private.is_platform_admin());
create policy subscription_events_manager_read on public.company_subscription_events
  for select to authenticated
  using (company_id=private.current_company_id() and private.is_manager());

alter table public.report_catalog enable row level security;
alter table public.report_catalog force row level security;
create policy report_catalog_read on public.report_catalog for select to authenticated
  using (is_platform_only=false or private.is_platform_admin());
create policy report_catalog_platform_write on public.report_catalog for all to authenticated
  using (private.is_platform_admin()) with check (private.is_platform_admin());

alter table public.audit_action_labels enable row level security;
alter table public.audit_action_labels force row level security;
create policy audit_action_labels_read on public.audit_action_labels for select to authenticated
  using (true);
create policy audit_action_labels_platform_write on public.audit_action_labels for all to authenticated
  using (private.is_platform_admin()) with check (private.is_platform_admin());

-- ---------- permissions + default role grants for existing companies ----------
insert into public.permissions(code,name_ar,category_ar,sort_order) values
 ('reports.view','عرض التقارير','تقارير',30),
 ('day_closure.confirm','تأكيد إغلاق يوم المندوب','توزيع',31),
 ('document.share','مشاركة فاتورة أو سند للعميل','محاسبة',32),
 ('company.export_data','تصدير بيانات الشركة كاملة','إدارة',33)
on conflict (code) do nothing;

insert into public.role_permissions(company_id, role_id, permission_id, is_granted)
select c.id, r.id, p.id, true
from public.companies c
join public.roles r on r.code in ('supervisor','representative')
join public.permissions p on p.code in ('reports.view','document.share')
on conflict (company_id, role_id, permission_id) do nothing;
insert into public.role_permissions(company_id, role_id, permission_id, is_granted)
select c.id, r.id, p.id, true
from public.companies c
join public.roles r on r.code='supervisor'
join public.permissions p on p.code='day_closure.confirm'
on conflict (company_id, role_id, permission_id) do nothing;

-- ---------- report catalog seed: metric definitions (study 14 + existing) ----------
insert into public.report_catalog(code,name_ar,category_ar,source_object,metric_definition_ar,scope_rule_ar,permission_code,is_platform_only,sort_order) values
 ('rep_day_closure','إغلاق يوم المندوب','توزيع','report_rep_day_summary + day_closures',
  'لكل مندوب ويوم بمنطقة الشركة: مبيعات ومرتجع وقبض بنوعه ومصاريف مدفوعة وزيارات مخططة ومنفذة وتغطية، والنقد المتوقع تسليمه = قبض نقدي ناقص مصاريف نقدية مدفوعة ناقص تسليمات مؤكدة صادرة زائد واردة؛ الفرق = المعدود ناقص المتوقع ويعلن لا يخفى، والتوقيع في day_closures',
  'مندوب نفسه، مشرف فريقه ويؤكد، مدير الكل','reports.view',false,1),
 ('debt_aging','أعمار الديون','محاسبة','report_debt_aging',
  'متبقي فواتير البيع الصادرة غير المسددة مقسمًا بحسب أيام التأخر عن الاستحقاق (أو الإصدار عند غيابه): حالي و1-30 و31-60 و61-90 وفوق 90؛ رصيد الحساب من الدفتر، وغير الموزع على فواتير = رصيد الحساب ناقص متبقي الفواتير',
  'مندوب حساباته الفرعية، مشرف فريقه، مدير الكل','reports.view',false,2),
 ('dormant_customers','عملاء خاملون','توزيع','report_dormant_customers',
  'أيام منذ آخر فاتورة بيع صادرة (أو منذ إنشاء العميل إن لم يطلب قط) مقابل عتبة dormant_customer_days في إعدادات الشركة، مع آخر زيارة ونتيجتها وآخر سبب لم يطلب وحي العميل',
  'مندوب عملاء نطاقه، مشرف فريقه، مدير الكل','reports.view',false,3),
 ('no_order_reason_trend','اتجاه أسباب لم يطلب','توزيع','report_no_order_reason_trend',
  'زيارات لم يطلب مجمعة بيوم وحي ومندوب وسبب، مع حصة السبب من زيارات لم يطلب ومن كل الزيارات في النطاق نفسه؛ الاتجاه يقرأ بتجميع الأيام أسبوعيًا أو شهريًا في الواجهة من هذا الحبيب اليومي',
  'مندوب زياراته، مشرف فريقه، مدير الكل','reports.view',false,4),
 ('daily_exceptions','استثناءات اليوم للمدير','إدارة','report_daily_exceptions',
  'صف لكل استثناء: تجاوز سقف دين، إلغاء فاتورة بعد قبض (وجود توزيع سند)، سعر سطر يدوي أو مختلف عن سعر المادة الحالي بمستواه، زيارة بلا إثبات (عدا الحساب العام)، زيارة بعيدة match_status=far، جولة خارج قسم المندوب الحالي، مزامنة مرفوضة أو فاشلة؛ يعرض صباحًا عن اليوم السابق بساعة morning_exceptions_hour',
  'مدير الكل، مشرف فريقه، مندوب استثناءاته','reports.view',false,5),
 ('inventory_differences','فروق الجرد والتحميل','مستودع','report_inventory_differences + report_vehicle_stock_reconciliation',
  'فروق موقعة: مستلم ناقص محمل، محمل ناقص معتمد، معدود ناقص نظامي في جرد مقدم أو معتمد، ومرتجع تالف أو منتهٍ معتمد؛ وتسوية سيارة يومية من حركات المخزون الموقعة: محمل ومباع ومرتجع عميل ومرتجع مستودع وتالف وتسوية جرد وصافي تغير',
  'مندوب سيارته، مشرف سيارات فريقه، مدير الكل','reports.view',false,6),
 ('cheques_due','شيكات مستحقة قريبًا ومرتجعة','محاسبة','report_cheques_due',
  'شيكات بحسب أيام الاستحقاق: مرتجع، متأخر، مستحق قريبًا ضمن cheque_alert_days من إعدادات الشركة، قادم؛ التنبيه قبل الاستحقاق بإشعار cheque_due وعند الارتجاع cheque_bounced',
  'مندوب شيكاته المستلمة، مشرف فريقه، مدير الكل','reports.view',false,7),
 ('neighborhood_coverage_trend','تغطية الأحياء عبر الزمن','توزيع','report_neighborhood_coverage_trend',
  'لكل حي وأسبوع أو شهر: أفضل طول مغطى لكل شارع في الفترة مجموعًا مقسومًا على مجموع أطوال شوارع الحي النشطة، مع زيارات الفترة وعملاء مزارين من مجموع عملاء الحي وعدّي التلوين اليدوي إضافة وإزالة منفصلين',
  'مندوب تغطيته، مشرف فريقه، مدير الكل','reports.view',false,8),
 ('rep_performance_fair','أداء مندوب مقارن بعدل','توزيع','report_rep_performance_fair',
  'شهريًا لكل مندوب: زيارات ومبيعات وقبض وتغطية منسوبة لمقامات عادلة هي عملاء الخطة المؤرخة وأيام العمل الفعلية (أيام جولات أو زيارات مميزة) والعملاء المسندون بحسابات فرعية نشطة؛ نسب إنجاز الزيارة والتحويل لبيع والمبيعات لكل عميل مخطط ولكل يوم عمل',
  'مندوب نفسه، مشرف فريقه، مدير الكل','reports.view',false,9),
 ('platform_overview','تقارير مالك المنصة','منصة','platform_subscription_overview + platform_revenue_monthly + platform_subscription_funnel_monthly + platform_geography_requests_pending + platform_company_activity()',
  'اشتراك كل شركة وحالته وخطته ونهايته وسماحه، وإيراد شهري متكرر = سعر الاشتراك مقسومًا على أشهر دورته، وتحصيل شهري فعلي، وقمع تجارب وتفعيل وإلغاء من سجل أحداث الاشتراك، وطلبات جغرافيا معلقة بمدة انتظارها، وشركات خاملة بآخر دخول وعدد مستخدمين ومندوبين بيانات وصفية فقط بلا محتوى تشغيلي',
  'مالك المنصة وحده في لوحة الحاسوب، لا داخل تطبيق الشركة',null,true,10),
 ('followups_due','متابعات لم يطلب المستحقة','توزيع','followups_due + customer_followups',
  'متابعات معلقة بتاريخ استحقاقها وأيام تأخرها وسببها، وعلم دخولها خطة تنفيذ تاريخ الاستحقاق بصف مصدره followup',
  'مندوب متابعاته، مشرف فريقه، مدير الكل','reports.view',false,11),
 ('sync_queue','طابور المزامنة الظاهر','مزامنة','sync_queue_status + sync_operations + طابور الجهاز المحلي',
  'لكل جهاز: عمليات معلقة وفاشلة كما يبلغها الجهاز من طابوره المحلي وأقدم معلقة وآخر مزامنة، وعمليات مرفوضة وفاشلة خادميًا آخر 30 يومًا بآخر رسالة خطأ عربية',
  'مندوب أجهزته، مشرف فريقه، مدير الكل',null,false,12),
 ('audit_human','سجل تدقيق بلغة بشرية','إدارة','audit_log_human + audit_action_labels',
  'كل حدث تدقيق بفاعله واسمه ووصف عربي بشري لفعله من قاموس التسميات وشدته وسببه، مع قبل وبعد للتفصيل عند الطلب',
  'مدير أو صاحب صلاحية audit.view داخل شركته','audit.view',false,13)
on conflict (code) do update set name_ar=excluded.name_ar, category_ar=excluded.category_ar,
  source_object=excluded.source_object, metric_definition_ar=excluded.metric_definition_ar,
  scope_rule_ar=excluded.scope_rule_ar, permission_code=excluded.permission_code,
  is_platform_only=excluded.is_platform_only, sort_order=excluded.sort_order;

insert into public.audit_action_labels(action,label_ar,category_ar,severity) values
 ('invoice.created','أصدر فاتورة','محاسبة','normal'),
 ('invoice.cancelled','ألغى فاتورة','محاسبة','critical'),
 ('invoice.credit_override','تجاوز سقف دين عميل','محاسبة','critical'),
 ('payment.recorded','سجل قبضًا','محاسبة','normal'),
 ('payment.cancelled','ألغى سند قبض','محاسبة','critical'),
 ('cheque.bounced','ارتجع شيك','محاسبة','important'),
 ('item.price_changed','غيّر سعر مادة','مواد','important'),
 ('customer.credit_ceiling_changed','غيّر سقف دين عميل','عملاء','important'),
 ('customer.created','أضاف عميلًا','عملاء','normal'),
 ('customer.duplicate_override','أنشأ عميلًا رغم تحذير تكرار','عملاء','important'),
 ('profile.created','أنشأ حساب موظف','إدارة','important'),
 ('profile.role_changed','غيّر دور موظف','إدارة','critical'),
 ('permission.granted','منح صلاحية','إدارة','critical'),
 ('permission.revoked','سحب صلاحية','إدارة','critical'),
 ('company_settings.changed','غيّر إعدادات الشركة','إدارة','important'),
 ('visit_code.rotated','دوّر كود إثبات زيارة','توزيع','important'),
 ('section_exit','حاول العمل خارج قسمه','توزيع','important'),
 ('day_closure.confirmed','أكد إغلاق يوم مندوب','توزيع','normal'),
 ('day_closure.disputed','اعترض على إغلاق يوم مندوب','توزيع','important'),
 ('inventory.count_approved','اعتمد جردًا','مستودع','important'),
 ('company_data_export.requested','طلب تصدير بيانات الشركة كاملة','إدارة','critical'),
 ('document.shared','شارك فاتورة أو سندًا للعميل','محاسبة','normal'),
 ('subscription.changed','غيّر اشتراك الشركة','منصة','important')
on conflict (action) do update set label_ar=excluded.label_ar,
  category_ar=excluded.category_ar, severity=excluded.severity;

-- ---------- grants ----------
grant select, insert, update, delete on public.day_closures, public.customer_followups,
  public.document_shares, public.company_data_exports, public.company_subscription_events,
  public.report_catalog, public.audit_action_labels to authenticated;
grant select on public.report_no_order_reason_trend, public.report_daily_exceptions,
  public.report_inventory_differences, public.report_vehicle_stock_reconciliation,
  public.report_cheques_due, public.report_neighborhood_coverage_trend,
  public.report_rep_performance_fair, public.report_debt_aging,
  public.report_dormant_customers, public.report_rep_day_summary,
  public.followups_due, public.sync_queue_status, public.audit_log_human,
  public.platform_subscription_overview, public.platform_revenue_monthly,
  public.platform_subscription_funnel_monthly, public.platform_geography_requests_pending
  to authenticated;
grant execute on function public.platform_company_activity(),
  public.find_item_by_barcode(text),
  public.suggest_visit_order(uuid, numeric, numeric) to authenticated;
revoke all on public.day_closures, public.customer_followups, public.document_shares,
  public.company_data_exports, public.company_subscription_events,
  public.report_catalog, public.audit_action_labels from anon;

commit;
