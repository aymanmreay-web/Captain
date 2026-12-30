-- Captain كابتن — 0002 tables declared missing in study file 11 + visit-code file 09
-- warehouses/vehicles/inventory/loading/counts, expenses/cash/cheques/allocations,
-- company geography customization + requests, dated plan executions + exceptions,
-- visit-proof codes, role-scoped notifications extension, settings extension.
begin;

-- ---------- settings extension (owner decisions 12/15/16/17/18, file 11) ----------
alter table public.company_settings
  add column currency_unit text not null default 'new_syp' check (currency_unit in ('new_syp','old_syp')),
  add column decimal_places smallint not null default 0 check (decimal_places between 0 and 2),
  add column rounding_mode text not null default 'nearest' check (rounding_mode in ('nearest','up','down','none')),
  add column rounding_step numeric(12,2) not null default 1 check (rounding_step > 0),
  add column visit_match_radius_m smallint not null default 50 check (visit_match_radius_m between 10 and 500),
  add column visit_near_radius_m smallint not null default 150 check (visit_near_radius_m between 20 and 1000),
  add column allow_negative_stock boolean not null default false,
  add column expense_approval_limit numeric(14,2) check (expense_approval_limit is null or expense_approval_limit >= 0),
  add column critical_notification_types jsonb not null default '["credit_exceeded","section_exit","sync_failed"]'::jsonb,
  add column street_coverage_window_days smallint not null default 7 check (street_coverage_window_days between 1 and 90),
  add column receipt_number_prefix text check (receipt_number_prefix is null or length(receipt_number_prefix) <= 6);

alter table public.plan_customers add column is_general_account boolean not null default false;
alter table public.street_coverage
  add column coverage_source text not null default 'auto' check (coverage_source in ('auto','manual_add','manual_remove')),
  add column created_by uuid references public.profiles(id) on delete set null;

-- ---------- notifications: audience / delivery / dedupe (file 11) ----------
alter table public.notifications
  add column audience_role text check (audience_role is null or audience_role in ('general_manager','supervisor','representative')),
  add column is_critical boolean not null default false,
  add column dedupe_key text,
  add column push_status text not null default 'not_sent' check (push_status in ('not_sent','queued','sent','failed','skipped_not_critical')),
  add column delivered_at timestamptz;
create unique index uq_notifications_dedupe on public.notifications(company_id,user_id,dedupe_key) where dedupe_key is not null;

-- ---------- payments: receipt number + allocations + cheques ----------
create table public.payment_number_counters (
  company_id uuid primary key references public.companies(id) on delete restrict,
  last_number bigint not null default 0 check (last_number >= 0),
  starting_number bigint not null default 1 check (starting_number > 0),
  updated_at timestamptz not null default now()
);
alter table public.payments add column receipt_number bigint;
create unique index uq_payments_company_receipt on public.payments(company_id,receipt_number) where receipt_number is not null;

create table public.payment_allocations (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  payment_id uuid not null references public.payments(id) on delete restrict,
  invoice_id uuid not null references public.invoices(id) on delete restrict,
  amount numeric(14,2) not null check (amount > 0),
  created_at timestamptz not null default now(),
  created_by uuid references public.profiles(id) on delete set null,
  unique (payment_id, invoice_id)
);
create index ix_payment_allocations_company on public.payment_allocations(company_id);
create index ix_payment_allocations_invoice on public.payment_allocations(invoice_id);

create table public.cheques (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  customer_id uuid references public.customers(id) on delete restrict,
  customer_rep_account_id uuid references public.customer_rep_accounts(id) on delete restrict,
  payment_id uuid references public.payments(id) on delete restrict,
  invoice_id uuid references public.invoices(id) on delete restrict,
  received_by uuid not null references public.profiles(id) on delete restrict,
  cheque_number text not null,
  bank_name text,
  amount numeric(14,2) not null check (amount > 0),
  issue_date date,
  due_date date not null,
  status text not null default 'received' check (status in ('received','deposited','cleared','bounced','returned_to_customer','cancelled')),
  deposited_at timestamptz,
  cleared_at timestamptz,
  bounced_at timestamptz,
  bounce_reason text,
  photo_attachment_id uuid references public.attachments(id) on delete set null,
  client_uuid uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index ix_cheques_company_due on public.cheques(company_id,status,due_date);
create unique index uq_cheques_client_uuid on public.cheques(client_uuid) where client_uuid is not null;
create trigger trg_cheques_touch before update on public.cheques for each row execute function private.touch_updated_at();

-- ---------- expenses + cash handovers ----------
create table public.expense_categories (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  name_ar text not null,
  sort_order smallint not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);
create index ix_expense_categories_company on public.expense_categories(company_id);
create trigger trg_expense_categories_touch before update on public.expense_categories for each row execute function private.touch_updated_at();

create table public.expenses (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  category_id uuid not null references public.expense_categories(id) on delete restrict,
  created_by uuid not null references public.profiles(id) on delete restrict,
  vehicle_id uuid,
  amount numeric(14,2) not null check (amount > 0),
  expense_date date not null default current_date,
  description text,
  status text not null default 'pending' check (status in ('pending','approved','rejected','paid')),
  approved_by uuid references public.profiles(id) on delete set null,
  approved_at timestamptz,
  rejection_reason text,
  paid_at timestamptz,
  paid_by uuid references public.profiles(id) on delete set null,
  payment_method text check (payment_method is null or payment_method in ('cash','transfer','check')),
  attachment_id uuid references public.attachments(id) on delete set null,
  client_uuid uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);
create index ix_expenses_company_date on public.expenses(company_id,expense_date desc);
create unique index uq_expenses_client_uuid on public.expenses(client_uuid) where client_uuid is not null;
create trigger trg_expenses_touch before update on public.expenses for each row execute function private.touch_updated_at();

create table public.cash_handovers (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  from_user_id uuid not null references public.profiles(id) on delete restrict,
  to_user_id uuid not null references public.profiles(id) on delete restrict,
  amount numeric(14,2) not null check (amount > 0),
  handover_date date not null default current_date,
  status text not null default 'pending' check (status in ('pending','confirmed','disputed','cancelled')),
  confirmed_at timestamptz,
  discrepancy_amount numeric(14,2),
  note text,
  client_uuid uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (from_user_id <> to_user_id)
);
create index ix_cash_handovers_company_date on public.cash_handovers(company_id,handover_date desc);
create unique index uq_cash_handovers_client_uuid on public.cash_handovers(client_uuid) where client_uuid is not null;
create trigger trg_cash_handovers_touch before update on public.cash_handovers for each row execute function private.touch_updated_at();

-- ---------- warehouses / vehicles / inventory ----------
create table public.warehouses (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  name_ar text not null,
  address text,
  is_main boolean not null default false,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);
create index ix_warehouses_company on public.warehouses(company_id);
create trigger trg_warehouses_touch before update on public.warehouses for each row execute function private.touch_updated_at();

create table public.vehicles (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  name_ar text not null,
  plate_number text,
  representative_id uuid references public.profiles(id) on delete set null,
  warehouse_id uuid references public.warehouses(id) on delete set null,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);
create index ix_vehicles_company on public.vehicles(company_id);
create trigger trg_vehicles_touch before update on public.vehicles for each row execute function private.touch_updated_at();
alter table public.expenses add constraint fk_expenses_vehicle foreign key (vehicle_id) references public.vehicles(id) on delete set null;

create table public.inventory_movements (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  item_id uuid not null references public.items(id) on delete restrict,
  location_type text not null check (location_type in ('warehouse','vehicle')),
  warehouse_id uuid references public.warehouses(id) on delete restrict,
  vehicle_id uuid references public.vehicles(id) on delete restrict,
  movement_type text not null check (movement_type in ('opening','purchase_in','loading_out','loading_in','sale_out','return_in','return_to_warehouse','damage_out','count_adjustment','transfer_out','transfer_in')),
  quantity numeric(12,3) not null check (quantity <> 0),
  unit_id uuid references public.units_of_measure(id) on delete restrict,
  reference_type text,
  reference_id uuid,
  invoice_id uuid references public.invoices(id) on delete restrict,
  created_by uuid references public.profiles(id) on delete set null,
  client_uuid uuid,
  note text,
  created_at timestamptz not null default now(),
  check ((location_type='warehouse' and warehouse_id is not null and vehicle_id is null)
      or (location_type='vehicle' and vehicle_id is not null and warehouse_id is null))
);
create index ix_inventory_movements_company_item on public.inventory_movements(company_id,item_id,created_at desc);
create index ix_inventory_movements_vehicle on public.inventory_movements(vehicle_id,item_id);
create index ix_inventory_movements_warehouse on public.inventory_movements(warehouse_id,item_id);
create unique index uq_inventory_movements_client_uuid on public.inventory_movements(client_uuid) where client_uuid is not null;

create or replace view public.stock_balances with (security_invoker=true) as
select company_id, item_id, location_type, warehouse_id, vehicle_id,
       sum(quantity) as quantity, max(created_at) as last_movement_at
from public.inventory_movements
group by company_id, item_id, location_type, warehouse_id, vehicle_id;

create table public.loading_orders (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  representative_id uuid not null references public.profiles(id) on delete restrict,
  vehicle_id uuid not null references public.vehicles(id) on delete restrict,
  warehouse_id uuid not null references public.warehouses(id) on delete restrict,
  status text not null default 'requested' check (status in ('requested','approved','rejected','prepared','loaded','received','received_with_difference','cancelled')),
  requested_at timestamptz not null default now(),
  approved_by uuid references public.profiles(id) on delete set null,
  approved_at timestamptz,
  loaded_by uuid references public.profiles(id) on delete set null,
  loaded_at timestamptz,
  received_at timestamptz,
  note text,
  client_uuid uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index ix_loading_orders_company on public.loading_orders(company_id,status,requested_at desc);
create unique index uq_loading_orders_client_uuid on public.loading_orders(client_uuid) where client_uuid is not null;
create trigger trg_loading_orders_touch before update on public.loading_orders for each row execute function private.touch_updated_at();

create table public.loading_order_items (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  loading_order_id uuid not null references public.loading_orders(id) on delete cascade,
  item_id uuid not null references public.items(id) on delete restrict,
  unit_id uuid references public.units_of_measure(id) on delete restrict,
  requested_quantity numeric(12,3) not null check (requested_quantity > 0),
  approved_quantity numeric(12,3) check (approved_quantity is null or approved_quantity >= 0),
  loaded_quantity numeric(12,3) check (loaded_quantity is null or loaded_quantity >= 0),
  received_quantity numeric(12,3) check (received_quantity is null or received_quantity >= 0),
  difference_note text,
  unique (loading_order_id, item_id)
);
create index ix_loading_order_items_company on public.loading_order_items(company_id);

create table public.inventory_counts (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  location_type text not null check (location_type in ('warehouse','vehicle')),
  warehouse_id uuid references public.warehouses(id) on delete restrict,
  vehicle_id uuid references public.vehicles(id) on delete restrict,
  counted_by uuid not null references public.profiles(id) on delete restrict,
  status text not null default 'draft' check (status in ('draft','submitted','approved','rejected')),
  approved_by uuid references public.profiles(id) on delete set null,
  approved_at timestamptz,
  counted_at timestamptz not null default now(),
  note text,
  client_uuid uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check ((location_type='warehouse' and warehouse_id is not null and vehicle_id is null)
      or (location_type='vehicle' and vehicle_id is not null and warehouse_id is null))
);
create index ix_inventory_counts_company on public.inventory_counts(company_id,counted_at desc);
create unique index uq_inventory_counts_client_uuid on public.inventory_counts(client_uuid) where client_uuid is not null;
create trigger trg_inventory_counts_touch before update on public.inventory_counts for each row execute function private.touch_updated_at();

create table public.inventory_count_items (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  inventory_count_id uuid not null references public.inventory_counts(id) on delete cascade,
  item_id uuid not null references public.items(id) on delete restrict,
  system_quantity numeric(12,3) not null default 0,
  counted_quantity numeric(12,3) not null check (counted_quantity >= 0),
  difference_quantity numeric(12,3) generated always as (counted_quantity - system_quantity) stored,
  note text,
  unique (inventory_count_id, item_id)
);
create index ix_inventory_count_items_company on public.inventory_count_items(company_id);

create table public.stock_return_documents (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  document_type text not null check (document_type in ('vehicle_to_warehouse','customer_return','damage')),
  vehicle_id uuid references public.vehicles(id) on delete restrict,
  warehouse_id uuid references public.warehouses(id) on delete restrict,
  customer_id uuid references public.customers(id) on delete restrict,
  invoice_id uuid references public.invoices(id) on delete restrict,
  created_by uuid not null references public.profiles(id) on delete restrict,
  status text not null default 'draft' check (status in ('draft','submitted','approved','rejected')),
  approved_by uuid references public.profiles(id) on delete set null,
  approved_at timestamptz,
  note text,
  client_uuid uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index ix_stock_return_documents_company on public.stock_return_documents(company_id,created_at desc);
create unique index uq_stock_return_documents_client_uuid on public.stock_return_documents(client_uuid) where client_uuid is not null;
create trigger trg_stock_return_documents_touch before update on public.stock_return_documents for each row execute function private.touch_updated_at();

create table public.stock_return_items (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  stock_return_document_id uuid not null references public.stock_return_documents(id) on delete cascade,
  item_id uuid not null references public.items(id) on delete restrict,
  quantity numeric(12,3) not null check (quantity > 0),
  condition text not null default 'good' check (condition in ('good','damaged','expired')),
  note text,
  unique (stock_return_document_id, item_id, condition)
);
create index ix_stock_return_items_company on public.stock_return_items(company_id);

-- ---------- company geography customization + requests (owner decision 1) ----------
create table public.company_neighborhood_customizations (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  neighborhood_id uuid not null references public.neighborhoods(id) on delete restrict,
  custom_name_ar text,
  is_hidden boolean not null default false,
  custom_boundary geography(MultiPolygon,4326),
  sort_order smallint,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (company_id, neighborhood_id)
);
create trigger trg_company_geo_custom_touch before update on public.company_neighborhood_customizations for each row execute function private.touch_updated_at();

create table public.geography_requests (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  requested_by uuid not null references public.profiles(id) on delete restrict,
  request_type text not null check (request_type in ('add_city','add_section','add_neighborhood','rename','boundary_fix','other')),
  city_id uuid references public.cities(id) on delete set null,
  section_id uuid references public.sections(id) on delete set null,
  neighborhood_id uuid references public.neighborhoods(id) on delete set null,
  proposed_name_ar text,
  proposed_boundary geography(MultiPolygon,4326),
  center_lat numeric(10,7) check (center_lat is null or center_lat between -90 and 90),
  center_lng numeric(10,7) check (center_lng is null or center_lng between -180 and 180),
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  reviewed_by_platform_admin_id uuid references public.platform_admins(user_id) on delete set null,
  reviewed_at timestamptz,
  review_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index ix_geography_requests_status on public.geography_requests(status,created_at desc);
create trigger trg_geography_requests_touch before update on public.geography_requests for each row execute function private.touch_updated_at();

-- ---------- dated plan executions + exceptions (owner decision 14) ----------
create table public.plan_executions (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  plan_id uuid references public.distribution_plans(id) on delete restrict,
  representative_id uuid not null references public.profiles(id) on delete restrict,
  section_id uuid not null references public.sections(id) on delete restrict,
  execution_date date not null,
  status text not null default 'scheduled' check (status in ('scheduled','in_progress','completed','cancelled')),
  source text not null default 'weekly_template' check (source in ('weekly_template','manual','exception')),
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (company_id, representative_id, execution_date, plan_id)
);
create index ix_plan_executions_company_date on public.plan_executions(company_id,execution_date);
create trigger trg_plan_executions_touch before update on public.plan_executions for each row execute function private.touch_updated_at();

create table public.plan_execution_customers (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  plan_execution_id uuid not null references public.plan_executions(id) on delete cascade,
  customer_id uuid not null references public.customers(id) on delete restrict,
  neighborhood_id uuid references public.neighborhoods(id) on delete restrict,
  sort_order integer not null default 0,
  is_general_account boolean not null default false,
  status text not null default 'pending' check (status in ('pending','visited','skipped','added')),
  visit_id uuid references public.visits(id) on delete set null,
  unique (plan_execution_id, customer_id)
);
create index ix_plan_execution_customers_company on public.plan_execution_customers(company_id);

create table public.plan_exceptions (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  plan_id uuid references public.distribution_plans(id) on delete restrict,
  representative_id uuid not null references public.profiles(id) on delete restrict,
  exception_date date not null,
  exception_type text not null check (exception_type in ('skip_day','swap_day','add_customer','remove_customer','add_neighborhood','remove_neighborhood','reassign_rep')),
  customer_id uuid references public.customers(id) on delete restrict,
  neighborhood_id uuid references public.neighborhoods(id) on delete restrict,
  substitute_representative_id uuid references public.profiles(id) on delete restrict,
  reason text,
  created_by uuid not null references public.profiles(id) on delete restrict,
  created_at timestamptz not null default now()
);
create index ix_plan_exceptions_company_date on public.plan_exceptions(company_id,exception_date);

-- ---------- visit-proof codes (file 09) ----------
create table public.customer_visit_codes (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  customer_id uuid not null references public.customers(id) on delete restrict,
  code_hash text not null,
  code_salt text not null,
  short_reference text not null,
  status text not null default 'generated' check (status in ('generated','printed','delivered','activated','rotated','disabled')),
  generated_by uuid references public.profiles(id) on delete set null,
  generated_at timestamptz not null default now(),
  printed_at timestamptz,
  delivered_by uuid references public.profiles(id) on delete set null,
  delivered_at timestamptz,
  activated_at timestamptz,
  rotated_by uuid references public.profiles(id) on delete set null,
  rotated_at timestamptz,
  rotation_reason text,
  successor_code_id uuid references public.customer_visit_codes(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index ix_visit_codes_company_customer on public.customer_visit_codes(company_id,customer_id,status);
create unique index uq_visit_codes_active_customer on public.customer_visit_codes(customer_id) where status in ('generated','printed','delivered','activated');
create trigger trg_visit_codes_touch before update on public.customer_visit_codes for each row execute function private.touch_updated_at();

create table public.visit_code_events (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  customer_id uuid not null references public.customers(id) on delete restrict,
  visit_code_id uuid references public.customer_visit_codes(id) on delete restrict,
  visit_id uuid references public.visits(id) on delete set null,
  actor_id uuid references public.profiles(id) on delete set null,
  event_type text not null check (event_type in ('generated','printed','exported','delivered','scan_ok','scan_far','scan_rotated_code','scan_wrong_customer','manual_reference','rotated','reprint_requested')),
  lat numeric(10,7) check (lat is null or lat between -90 and 90),
  lng numeric(10,7) check (lng is null or lng between -180 and 180),
  distance_m numeric(12,2),
  device_uid text,
  client_uuid uuid,
  created_at timestamptz not null default now()
);
create index ix_visit_code_events_company_time on public.visit_code_events(company_id,created_at desc);
create unique index uq_visit_code_events_client_uuid on public.visit_code_events(client_uuid) where client_uuid is not null;

create table public.visit_code_exceptions (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  customer_id uuid not null references public.customers(id) on delete restrict,
  visit_id uuid references public.visits(id) on delete set null,
  representative_id uuid not null references public.profiles(id) on delete restrict,
  reason_type text not null check (reason_type in ('code_not_delivered','code_lost_or_damaged','no_scan','closed_shop','general_account_no_premises','other')),
  reason_text text,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  approved_by uuid references public.profiles(id) on delete set null,
  approved_at timestamptz,
  client_uuid uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index ix_visit_code_exceptions_company on public.visit_code_exceptions(company_id,status,created_at desc);
create unique index uq_visit_code_exceptions_client_uuid on public.visit_code_exceptions(client_uuid) where client_uuid is not null;
create trigger trg_visit_code_exceptions_touch before update on public.visit_code_exceptions for each row execute function private.touch_updated_at();

alter table public.visits
  add column proof_method text check (proof_method is null or proof_method in ('qr_scan','manual_reference','exception_approved','closed_shop_photo')),
  add column visit_code_id uuid references public.customer_visit_codes(id) on delete set null,
  add column match_distance_m numeric(12,2),
  add column match_status text check (match_status is null or match_status in ('matched','near','far','no_signal')),
  add column proof_exception_id uuid references public.visit_code_exceptions(id) on delete set null;

-- ---------- user preferences / report exports / platform support ----------
create table public.user_preferences (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete restrict,
  theme text not null default 'system' check (theme in ('system','light','dark')),
  map_layer text not null default 'streets' check (map_layer in ('streets','satellite')),
  sync_mode text not null default 'instant' check (sync_mode in ('instant','manual','hourly','daily')),
  notifications_enabled boolean not null default true,
  updated_at timestamptz not null default now()
);
create trigger trg_user_preferences_touch before update on public.user_preferences for each row execute function private.touch_updated_at();

create table public.report_exports (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  requested_by uuid not null references public.profiles(id) on delete restrict,
  report_code text not null,
  filters jsonb not null default '{}'::jsonb,
  format text not null default 'pdf' check (format in ('pdf','xlsx','csv')),
  status text not null default 'pending' check (status in ('pending','ready','failed')),
  attachment_id uuid references public.attachments(id) on delete set null,
  created_at timestamptz not null default now(),
  completed_at timestamptz
);
create index ix_report_exports_company on public.report_exports(company_id,created_at desc);

create table public.platform_support_tickets (
  id uuid primary key default private.uuid_v7(),
  company_id uuid references public.companies(id) on delete restrict,
  opened_by uuid references public.profiles(id) on delete set null,
  subject text not null,
  status text not null default 'open' check (status in ('open','in_progress','waiting_company','resolved','closed')),
  priority text not null default 'normal' check (priority in ('low','normal','high','critical')),
  assigned_platform_admin_id uuid references public.platform_admins(user_id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create trigger trg_platform_tickets_touch before update on public.platform_support_tickets for each row execute function private.touch_updated_at();

create table public.platform_support_messages (
  id uuid primary key default private.uuid_v7(),
  ticket_id uuid not null references public.platform_support_tickets(id) on delete cascade,
  author_type text not null check (author_type in ('company_user','platform_admin')),
  author_id uuid not null,
  body text not null,
  created_at timestamptz not null default now()
);
create index ix_platform_messages_ticket on public.platform_support_messages(ticket_id,created_at);

commit;
