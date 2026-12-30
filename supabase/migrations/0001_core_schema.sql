-- Captain كابتن — 0001 core schema
-- Generated from study file 02 (53 tables) minus delivery_assignments (driver deferred/hidden, owner decision 2026-12-29)
-- and minus subscription_plans.max_drivers. All other tables/columns as specified.
begin;
create extension if not exists postgis;
create extension if not exists pg_trgm;
create extension if not exists pgcrypto;
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

-- UUIDv7 generator (Postgres 17 has no native uuidv7)
create or replace function private.uuid_v7() returns uuid
language plpgsql volatile as $$
declare
  ts_ms bigint := (extract(epoch from clock_timestamp())*1000)::bigint;
  b bytea := gen_random_bytes(16);
begin
  b := set_byte(b,0,((ts_ms>>40) & 255)::int);
  b := set_byte(b,1,((ts_ms>>32) & 255)::int);
  b := set_byte(b,2,((ts_ms>>24) & 255)::int);
  b := set_byte(b,3,((ts_ms>>16) & 255)::int);
  b := set_byte(b,4,((ts_ms>>8) & 255)::int);
  b := set_byte(b,5,(ts_ms & 255)::int);
  b := set_byte(b,6,(get_byte(b,6) & 15) | 112); -- version 7
  b := set_byte(b,8,(get_byte(b,8) & 63) | 128); -- variant
  return encode(b,'hex')::uuid;
end $$;

create or replace function private.touch_updated_at() returns trigger
language plpgsql as $$ begin new.updated_at := now(); return new; end $$;
create or replace function private.bump_version() returns trigger
language plpgsql as $$ begin new.version := old.version + 1; return new; end $$;


create table public.platform_admins (
  user_id uuid not null,
  full_name text not null,
  email text not null,
  platform_role text default 'support' not null check (platform_role in ('owner','billing','support')),
  is_active boolean default true not null,
  last_login_at timestamptz,
  created_at timestamptz default now() not null,
  updated_at timestamptz default now() not null,
  created_by uuid,
  primary key (user_id)
);

create table public.subscription_plans (
  id uuid default private.uuid_v7() not null,
  code text not null,
  name_ar text not null,
  description_ar text,
  billing_period text default 'monthly' not null check (billing_period in ('monthly','quarterly','semiannual','annual')),
  price numeric(14,2) not null check (price >= 0),
  currency_code text default 'SYP' not null,
  trial_days smallint default 14 not null check (trial_days between 0 and 90),
  max_representatives integer,
  max_supervisors integer,
  max_customers integer,
  max_items integer,
  max_storage_mb integer,
  tracking_retention_days smallint default 60 not null check (tracking_retention_days between 7 and 365),
  features jsonb default '{}'::jsonb not null,
  sort_order smallint default 0 not null,
  is_active boolean default true not null,
  is_public boolean default true not null,
  created_at timestamptz default now() not null,
  updated_at timestamptz default now() not null,
  version integer default 1 not null,
  primary key (id)
);

create table public.company_subscriptions (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  plan_id uuid not null,
  status text default 'trialing' not null check (status in ('trialing','active','past_due','suspended','cancelled','expired')),
  starts_at timestamptz default now() not null,
  ends_at timestamptz not null,
  grace_ends_at timestamptz,
  price_snapshot numeric(14,2) not null check (price_snapshot >= 0),
  billing_period_snapshot text not null,
  limits_snapshot jsonb not null,
  auto_renew boolean default false not null,
  cancelled_at timestamptz,
  cancel_reason text,
  suspended_reason text,
  notes text,
  created_at timestamptz default now() not null,
  updated_at timestamptz default now() not null,
  created_by uuid,
  version integer default 1 not null,
  primary key (id)
);

create table public.subscription_payments (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  subscription_id uuid not null,
  amount numeric(14,2) not null check (amount > 0),
  currency_code text default 'SYP' not null,
  method text not null check (method in ('cash','transfer','check','gateway')),
  reference text,
  covers_from date not null,
  covers_to date not null,
  paid_at timestamptz default now() not null,
  recorded_by uuid,
  receipt_attachment_id uuid,
  note text,
  created_at timestamptz default now() not null,
  primary key (id)
);

create table public.app_releases (
  id uuid default private.uuid_v7() not null,
  platform text default 'android' not null check (platform in ('android','ios','web')),
  version_name text not null,
  version_code integer not null check (version_code > 0),
  min_supported_code integer not null,
  force_update boolean default false not null,
  store_url text,
  release_notes_ar text,
  released_at timestamptz default now() not null,
  created_by uuid,
  primary key (id)
);

create table public.app_settings (
  key text not null,
  value jsonb not null,
  description_ar text,
  is_public boolean default false not null,
  updated_at timestamptz default now() not null,
  updated_by uuid,
  primary key (key)
);

create table public.companies (
  id uuid default private.uuid_v7() not null,
  name text not null,
  slug text not null,
  logo_attachment_id uuid,
  phone text,
  email text,
  address text,
  default_city_id uuid,
  currency_code text default 'SYP' not null,
  timezone text default 'Asia/Damascus' not null,
  status text default 'active' not null check (status in ('active','suspended','closed')),
  suspended_reason text,
  created_at timestamptz default now() not null,
  updated_at timestamptz default now() not null,
  created_by_platform_admin_id uuid,
  version integer default 1 not null,
  primary key (id)
);

create table public.company_settings (
  company_id uuid not null,
  duplicate_guard_radius_m smallint default 5 not null check (duplicate_guard_radius_m between 1 and 50),
  visit_week_start smallint default 6 not null check (visit_week_start between 0 and 6),
  unvisited_alert_days smallint default 14 not null check (unvisited_alert_days between 1 and 180),
  tracking_interval_seconds smallint default 20 not null check (tracking_interval_seconds between 5 and 300),
  tracking_min_distance_m smallint default 25 not null check (tracking_min_distance_m between 0 and 500),
  allow_rep_credit_edit_default boolean default false not null,
  invoice_number_prefix text,
  invoice_footer_text text,
  warn_below_purchase_price boolean default true not null,
  block_below_min_sale_price boolean default false not null,
  require_visit_photo_on_closed boolean default false not null,
  require_customer_photo boolean default false not null,
  default_credit_ceiling numeric(14,2) check (default_credit_ceiling >= 0),
  updated_at timestamptz default now() not null,
  updated_by uuid,
  version integer default 1 not null,
  primary key (company_id)
);

create table public.roles (
  id uuid default private.uuid_v7() not null,
  code text not null check (code in ('general_manager','supervisor','representative')),
  name_ar text not null,
  description_ar text,
  sort_order smallint default 0 not null,
  is_active boolean default true not null,
  primary key (id)
);

create table public.permissions (
  id uuid default private.uuid_v7() not null,
  code text not null,
  name_ar text not null,
  description_ar text,
  category_ar text not null,
  sort_order smallint default 0 not null,
  is_active boolean default true not null,
  primary key (id)
);

create table public.role_permissions (
  company_id uuid not null,
  role_id uuid not null,
  permission_id uuid not null,
  is_granted boolean default false not null,
  updated_at timestamptz default now() not null,
  updated_by uuid,
  primary key (company_id, role_id, permission_id)
);

create table public.user_permission_overrides (
  company_id uuid not null,
  user_id uuid not null,
  permission_id uuid not null,
  is_granted boolean not null,
  reason text,
  expires_at timestamptz,
  granted_by uuid not null,
  created_at timestamptz default now() not null,
  updated_at timestamptz default now() not null,
  primary key (company_id, user_id, permission_id)
);

create table public.profiles (
  id uuid not null,
  company_id uuid not null,
  role_id uuid not null,
  full_name text not null,
  phone text not null check (phone ~ '^09[0-9]{8}$'),
  email text,
  photo_attachment_id uuid,
  section_id uuid,
  tour_mode text default 'fixed_plans' check (tour_mode in ('fixed_plans','free_in_section')),
  is_active boolean default true not null,
  last_login_at timestamptz,
  created_by uuid,
  created_at timestamptz default now() not null,
  updated_at timestamptz default now() not null,
  deleted_at timestamptz,
  deleted_by uuid,
  version integer default 1 not null,
  primary key (id)
);

create table public.supervisor_representatives (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  supervisor_id uuid not null,
  representative_id uuid not null,
  is_primary boolean default false not null,
  assigned_at timestamptz default now() not null,
  ended_at timestamptz,
  assigned_by uuid not null,
  note text,
  primary key (id)
);

create table public.user_devices (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  user_id uuid not null,
  device_uid text not null,
  platform text default 'android' not null check (platform in ('android','ios','web')),
  device_model text,
  os_version text,
  app_version_code integer check (app_version_code > 0),
  push_token text,
  biometric_enabled boolean default false not null,
  last_seen_at timestamptz default now() not null,
  last_sync_at timestamptz,
  revoked_at timestamptz,
  revoked_by uuid,
  created_at timestamptz default now() not null,
  updated_at timestamptz default now() not null,
  primary key (id)
);

create table public.cities (
  id uuid default private.uuid_v7() not null,
  company_id uuid,
  name_ar text not null,
  sort_order smallint default 0 not null,
  center_lat numeric(10,7) check (center_lat between -90 and 90),
  center_lng numeric(10,7) check (center_lng between -180 and 180),
  default_zoom smallint default 12 not null check (default_zoom between 3 and 19),
  is_active boolean default true not null,
  created_at timestamptz default now() not null,
  updated_at timestamptz default now() not null,
  created_by uuid,
  deleted_at timestamptz,
  primary key (id)
);

create table public.sections (
  id uuid default private.uuid_v7() not null,
  company_id uuid,
  city_id uuid not null,
  name_ar text not null,
  sort_order smallint default 0 not null,
  is_active boolean default true not null,
  created_at timestamptz default now() not null,
  updated_at timestamptz default now() not null,
  created_by uuid,
  deleted_at timestamptz,
  primary key (id)
);

create table public.neighborhoods (
  id uuid default private.uuid_v7() not null,
  company_id uuid,
  section_id uuid not null,
  parent_neighborhood_id uuid,
  name_ar text not null,
  center_lat numeric(10,7) check (center_lat between -90 and 90),
  center_lng numeric(10,7) check (center_lng between -180 and 180),
  boundary geography(MultiPolygon,4326),
  boundary_source text check (boundary_source in ('osm','manual','imported')),
  sort_order smallint default 0 not null,
  is_active boolean default true not null,
  created_at timestamptz default now() not null,
  updated_at timestamptz default now() not null,
  created_by uuid,
  deleted_at timestamptz,
  primary key (id)
);

create table public.streets (
  id uuid default private.uuid_v7() not null,
  company_id uuid,
  neighborhood_id uuid not null,
  name_ar text,
  geometry geography(LineString,4326) not null,
  osm_id bigint,
  length_m numeric(12,2) not null check (length_m > 0),
  is_active boolean default true not null,
  created_at timestamptz default now() not null,
  updated_at timestamptz default now() not null,
  deleted_at timestamptz,
  primary key (id)
);

create table public.street_coverage (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  street_id uuid not null,
  neighborhood_id uuid not null,
  tour_id uuid not null,
  representative_id uuid not null,
  covered_at timestamptz not null,
  coverage_percent numeric(5,2) not null check (coverage_percent between 0 and 100),
  covered_length_m numeric(12,2) not null check (covered_length_m >= 0),
  match_method text default 'auto' not null check (match_method in ('auto','manual_confirmed')),
  created_at timestamptz default now() not null,
  primary key (id)
);

create table public.customer_categories (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  name_ar text not null,
  color text,
  icon text,
  default_price_level text default 'half_wholesale' not null check (default_price_level in ('wholesale','half_wholesale','consumer')),
  sort_order smallint default 0 not null,
  is_active boolean default true not null,
  created_at timestamptz default now() not null,
  updated_at timestamptz default now() not null,
  created_by uuid,
  deleted_at timestamptz,
  primary key (id)
);

create table public.contact_roles (
  id uuid default private.uuid_v7() not null,
  company_id uuid,
  code text,
  name_ar text not null,
  sort_order smallint default 0 not null,
  is_active boolean default true not null,
  created_at timestamptz default now() not null,
  updated_at timestamptz default now() not null,
  primary key (id)
);

create table public.customers (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  name text not null,
  owner_name text,
  category_id uuid not null,
  main_phone text,
  neighborhood_id uuid,
  street_address text,
  nearest_landmark text,
  lat numeric(10,7) check (lat between -90 and 90),
  lng numeric(10,7) check (lng between -180 and 180),
  geo_point geography(Point,4326) generated always as (case when lat is null or lng is null then null else st_setsrid(st_makepoint(lng::double precision, lat::double precision),4326)::geography end) stored,
  location_accuracy_m numeric(8,2) check (location_accuracy_m >= 0),
  location_source text check (location_source in ('gps','manual','map_pin')),
  photo_attachment_id uuid,
  owner_photo_attachment_id uuid,
  preferred_visit_weekday smallint check (preferred_visit_weekday between 0 and 6),
  preferred_delivery_type text default 'any_time' not null check (preferred_delivery_type in ('any_time','between','morning','noon','evening','night')),
  delivery_from time,
  delivery_to time,
  notes text,
  is_general_account boolean default false not null,
  is_active boolean default true not null,
  client_uuid uuid,
  created_by uuid not null,
  created_at timestamptz default now() not null,
  updated_at timestamptz default now() not null,
  updated_by uuid,
  deleted_at timestamptz,
  deleted_by uuid,
  version integer default 1 not null,
  primary key (id)
);

create table public.customer_contacts (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  customer_id uuid not null,
  contact_role_id uuid not null,
  sort_order smallint default 1 not null check (sort_order > 0),
  full_name text not null,
  personal_phone text,
  same_as_main_phone boolean default false not null,
  is_primary boolean default false not null,
  notes text,
  is_active boolean default true not null,
  created_at timestamptz default now() not null,
  updated_at timestamptz default now() not null,
  created_by uuid,
  deleted_at timestamptz,
  primary key (id)
);

create table public.customer_payment_methods (
  company_id uuid not null,
  customer_id uuid not null,
  method text not null check (method in ('cash','transfer','check','credit')),
  is_allowed boolean default true not null,
  set_by uuid not null,
  updated_at timestamptz default now() not null,
  primary key (company_id, customer_id, method)
);

create table public.customer_rep_accounts (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  customer_id uuid not null,
  representative_id uuid not null,
  credit_ceiling numeric(14,2) default 0 not null check (credit_ceiling >= 0),
  is_active boolean default true not null,
  opened_at timestamptz default now() not null,
  closed_at timestamptz,
  created_by uuid not null,
  created_at timestamptz default now() not null,
  updated_at timestamptz default now() not null,
  updated_by uuid,
  version integer default 1 not null,
  primary key (id)
);

create table public.account_transactions (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  customer_rep_account_id uuid not null,
  customer_id uuid not null,
  representative_id uuid not null,
  type text not null check (type in ('opening_balance','credit_invoice','payment','return_credit','adjustment','invoice_cancellation')),
  amount numeric(14,2) not null,
  invoice_id uuid,
  payment_id uuid,
  payment_method text check (payment_method in ('cash','transfer','check')),
  note text,
  client_uuid uuid,
  created_by uuid not null,
  created_at timestamptz default now() not null,
  occurred_at timestamptz default now() not null,
  primary key (id)
);

create table public.item_categories (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  name_ar text not null,
  sort_order smallint default 0 not null,
  is_active boolean default true not null,
  created_at timestamptz default now() not null,
  updated_at timestamptz default now() not null,
  created_by uuid,
  deleted_at timestamptz,
  primary key (id)
);

create table public.units_of_measure (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  name_ar text not null,
  code text,
  is_weight_or_volume boolean default false not null,
  sort_order smallint default 0 not null,
  is_active boolean default true not null,
  created_at timestamptz default now() not null,
  updated_at timestamptz default now() not null,
  deleted_at timestamptz,
  primary key (id)
);

create table public.items (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  name_ar text not null,
  item_category_id uuid,
  barcode text,
  base_unit_id uuid not null,
  photo_attachment_id uuid,
  wholesale_price numeric(12,2) default 0 not null check (wholesale_price >= 0),
  half_wholesale_price numeric(12,2) default 0 not null check (half_wholesale_price >= 0),
  consumer_price numeric(12,2) default 0 not null check (consumer_price >= 0),
  is_active boolean default true not null,
  created_by uuid not null,
  created_at timestamptz default now() not null,
  updated_at timestamptz default now() not null,
  updated_by uuid,
  deleted_at timestamptz,
  version integer default 1 not null,
  primary key (id)
);

create table public.item_costs (
  item_id uuid not null,
  company_id uuid not null,
  purchase_price numeric(12,2) default 0 not null check (purchase_price >= 0),
  min_sale_price numeric(12,2) check (min_sale_price >= 0),
  updated_at timestamptz default now() not null,
  updated_by uuid,
  primary key (item_id)
);

create table public.item_units (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  item_id uuid not null,
  unit_id uuid not null,
  conversion_factor numeric(12,4) default 1 not null check (conversion_factor > 0),
  barcode text,
  is_default_sale_unit boolean default false not null,
  is_active boolean default true not null,
  created_at timestamptz default now() not null,
  updated_at timestamptz default now() not null,
  primary key (id)
);

create table public.item_price_history (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  item_id uuid not null,
  price_level text not null check (price_level in ('purchase','wholesale','half_wholesale','consumer','min_sale')),
  old_price numeric(12,2) check (old_price >= 0),
  new_price numeric(12,2) not null check (new_price >= 0),
  changed_by uuid,
  changed_at timestamptz default now() not null,
  primary key (id)
);

create table public.distribution_plans (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  name text not null,
  representative_id uuid not null,
  section_id uuid not null,
  weekday smallint not null check (weekday between 0 and 6),
  status text default 'draft' not null check (status in ('draft','approved','paused','archived')),
  notes text,
  created_by uuid not null,
  created_at timestamptz default now() not null,
  updated_at timestamptz default now() not null,
  updated_by uuid,
  deleted_at timestamptz,
  version integer default 1 not null,
  primary key (id)
);

create table public.plan_neighborhoods (
  company_id uuid not null,
  plan_id uuid not null,
  neighborhood_id uuid not null,
  sort_order smallint default 0 not null,
  primary key (company_id, plan_id, neighborhood_id)
);

create table public.plan_customers (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  plan_id uuid not null,
  customer_id uuid not null,
  sort_order integer not null check (sort_order > 0),
  planned_time time,
  notes text,
  created_at timestamptz default now() not null,
  added_by uuid,
  primary key (id)
);

create table public.tours (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  representative_id uuid not null,
  plan_id uuid,
  section_id uuid not null,
  status text default 'running' not null check (status in ('running','paused','finished','cancelled')),
  started_at timestamptz not null,
  ended_at timestamptz,
  start_lat numeric(10,7) check (start_lat between -90 and 90),
  start_lng numeric(10,7) check (start_lng between -180 and 180),
  end_lat numeric(10,7) check (end_lat between -90 and 90),
  end_lng numeric(10,7) check (end_lng between -180 and 180),
  distance_m numeric(12,2) check (distance_m >= 0),
  track_simplified geography(LineString,4326),
  client_uuid uuid not null,
  created_at timestamptz default now() not null,
  updated_at timestamptz default now() not null,
  primary key (id)
);

create table public.tour_pauses (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  tour_id uuid not null,
  paused_at timestamptz not null,
  resumed_at timestamptz,
  reason text check (reason in ('rest','fuel','vehicle','personal','other')),
  pause_lat numeric(10,7),
  pause_lng numeric(10,7),
  client_uuid uuid not null,
  created_at timestamptz default now() not null,
  primary key (id)
);

create table public.tracking_points (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  tour_id uuid not null,
  representative_id uuid not null,
  lat numeric(10,7) not null check (lat between -90 and 90),
  lng numeric(10,7) not null check (lng between -180 and 180),
  geo_point geography(Point,4326) generated always as (case when lat is null or lng is null then null else st_setsrid(st_makepoint(lng::double precision, lat::double precision),4326)::geography end) stored not null,
  accuracy_m numeric(8,2) check (accuracy_m >= 0),
  speed_mps numeric(6,2) check (speed_mps >= 0),
  heading_deg numeric(5,2) check (heading_deg between 0 and 360),
  recorded_at timestamptz not null,
  client_uuid uuid not null,
  received_at timestamptz default now() not null,
  primary key (id, recorded_at)
) partition by range (recorded_at);

create table public.tour_customers (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  tour_id uuid not null,
  customer_id uuid not null,
  plan_customer_id uuid,
  sort_order integer not null,
  status text default 'pending' not null check (status in ('pending','visited','skipped','added')),
  arrived_at timestamptz,
  visit_id uuid,
  skip_reason text,
  created_at timestamptz default now() not null,
  updated_at timestamptz default now() not null,
  primary key (id)
);

create table public.visit_outcomes (
  id uuid default private.uuid_v7() not null,
  code text not null check (code in ('sold','no_order','postponed','closed')),
  name_ar text not null,
  sort_order smallint default 0 not null,
  is_active boolean default true not null,
  primary key (id)
);

create table public.no_order_reasons (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  name_ar text not null,
  sort_order smallint default 0 not null,
  is_active boolean default true not null,
  created_at timestamptz default now() not null,
  updated_at timestamptz default now() not null,
  created_by uuid,
  deleted_at timestamptz,
  primary key (id)
);

create table public.visits (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  customer_id uuid not null,
  customer_rep_account_id uuid,
  representative_id uuid not null,
  tour_id uuid,
  outcome_code text not null check (outcome_code in ('sold','no_order','postponed','closed')),
  no_order_reason_id uuid,
  postponed_to date,
  closed_reason text,
  note text,
  photo_attachment_id uuid,
  lat numeric(10,7) check (lat between -90 and 90),
  lng numeric(10,7) check (lng between -180 and 180),
  accuracy_m numeric(8,2) check (accuracy_m >= 0),
  visited_at timestamptz not null,
  next_followup_at timestamptz,
  client_uuid uuid not null,
  created_by uuid not null,
  created_at timestamptz default now() not null,
  deleted_at timestamptz,
  primary key (id)
);

create table public.invoice_number_counters (
  company_id uuid not null,
  last_number bigint default 0 not null check (last_number >= 0),
  starting_number bigint default 1 not null check (starting_number > 0),
  updated_at timestamptz default now() not null,
  primary key (company_id)
);

create table public.invoices (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  invoice_number bigint not null check (invoice_number > 0),
  kind text default 'sale' not null check (kind in ('sale','return')),
  original_invoice_id uuid,
  customer_id uuid,
  customer_rep_account_id uuid,
  representative_id uuid not null,
  visit_id uuid,
  settlement_type text default 'immediate' not null check (settlement_type in ('immediate','credit')),
  payment_method text check (payment_method in ('cash','transfer','check')),
  subtotal numeric(14,2) default 0 not null check (subtotal >= 0),
  discount_amount numeric(14,2) default 0 not null,
  total numeric(14,2) default 0 not null,
  status text default 'issued' not null check (status in ('issued','cancelled')),
  issued_at timestamptz default now() not null,
  issued_at_local timestamptz,
  due_date date,
  credit_override_by uuid,
  credit_override_reason text,
  cancelled_at timestamptz,
  cancelled_by uuid,
  cancel_reason text,
  note text,
  client_uuid uuid not null,
  created_by uuid not null,
  created_at timestamptz default now() not null,
  primary key (id)
);

create table public.invoice_items (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  invoice_id uuid not null,
  item_id uuid not null,
  item_unit_id uuid not null,
  quantity numeric(12,3) not null check (quantity > 0),
  base_quantity numeric(14,3) not null check (base_quantity > 0),
  unit_price numeric(12,2) not null check (unit_price >= 0),
  price_level text not null check (price_level in ('wholesale','half_wholesale','consumer','manual')),
  discount_amount numeric(14,2) default 0 not null,
  line_total numeric(14,2) not null,
  sort_order smallint default 0 not null,
  created_at timestamptz default now() not null,
  primary key (id)
);

create table public.payments (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  customer_rep_account_id uuid not null,
  customer_id uuid not null,
  invoice_id uuid,
  amount numeric(14,2) not null check (amount > 0),
  method text not null check (method in ('cash','transfer','check')),
  reference text,
  check_due_date date,
  paid_at timestamptz not null,
  received_by uuid not null,
  note text,
  receipt_attachment_id uuid,
  client_uuid uuid not null,
  created_at timestamptz default now() not null,
  cancelled_at timestamptz,
  cancelled_by uuid,
  cancel_reason text,
  primary key (id)
);

create table public.attachments (
  id uuid default private.uuid_v7() not null,
  company_id uuid,
  owner_type text not null check (owner_type in ('customer','customer_owner','profile','item','visit','payment','delivery','company_logo','subscription_receipt')),
  owner_id uuid,
  storage_bucket text default 'attachments' not null,
  storage_path text not null,
  mime_type text not null,
  size_bytes bigint not null,
  width_px integer check (width_px > 0),
  height_px integer check (height_px > 0),
  uploaded_by uuid,
  client_uuid uuid,
  created_at timestamptz default now() not null,
  deleted_at timestamptz,
  primary key (id)
);

create table public.notifications (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  user_id uuid not null,
  type text not null check (type in ('new_order','followup_due','credit_exceeded','section_exit','repeated_closed','invoice_due','subscription','sync_failed','system')),
  title_ar text not null,
  body_ar text,
  target_type text,
  target_id uuid,
  is_read boolean default false not null,
  read_at timestamptz,
  push_sent_at timestamptz,
  created_at timestamptz default now() not null,
  expires_at timestamptz,
  primary key (id)
);

create table public.audit_log (
  id uuid default private.uuid_v7() not null,
  company_id uuid,
  actor_type text default 'user' not null check (actor_type in ('user','platform_admin','system')),
  actor_id uuid,
  action text not null,
  entity_type text not null,
  entity_id uuid,
  before jsonb,
  after jsonb,
  reason text,
  device_uid text,
  ip_address inet,
  created_at timestamptz default now() not null,
  primary key (id, created_at)
) partition by range (created_at);

create table public.sync_operations (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  user_id uuid not null,
  device_uid text,
  operation_type text not null,
  client_uuid uuid not null,
  entity_type text,
  entity_id uuid,
  status text default 'received' not null check (status in ('received','applied','duplicate','rejected','failed')),
  error_code text,
  error_message_ar text,
  payload_hash text,
  received_at timestamptz default now() not null,
  applied_at timestamptz,
  attempts smallint default 1 not null check (attempts > 0),
  primary key (id)
);

create table public.rep_targets (
  id uuid default private.uuid_v7() not null,
  company_id uuid not null,
  representative_id uuid not null,
  period_start date not null,
  period_end date not null,
  target_visits integer check (target_visits >= 0),
  target_sales_amount numeric(14,2) check (target_sales_amount >= 0),
  target_collections_amount numeric(14,2) check (target_collections_amount >= 0),
  target_new_customers integer check (target_new_customers >= 0),
  target_coverage_percent numeric(5,2) check (target_coverage_percent between 0 and 100),
  set_by uuid not null,
  created_at timestamptz default now() not null,
  updated_at timestamptz default now() not null,
  primary key (id)
);


-- partitions: default catch-all + current/next periods (maintenance job adds future ones)
create table public.tracking_points_default partition of public.tracking_points default;
create table public.audit_log_default partition of public.audit_log default;
do $$
declare d date := date_trunc('month', now())::date; i int;
begin
  for i in 0..3 loop
    execute format('create table if not exists public.tracking_points_%s partition of public.tracking_points for values from (%L) to (%L)',
      to_char(d + (i||' month')::interval,'YYYY_MM'), d + (i||' month')::interval, d + ((i+1)||' month')::interval);
  end loop;
  for i in 0..1 loop
    execute format('create table if not exists public.audit_log_%s partition of public.audit_log for values from (%L) to (%L)',
      extract(year from now())::int + i, make_date(extract(year from now())::int+i,1,1), make_date(extract(year from now())::int+i+1,1,1));
  end loop;
end $$;


alter table public.platform_admins add constraint fk_platform_admins_user_id foreign key (user_id) references auth.users(id) on delete restrict;
alter table public.platform_admins add constraint fk_platform_admins_created_by foreign key (created_by) references public.platform_admins(user_id) on delete set null;
alter table public.company_subscriptions add constraint fk_company_subscriptions_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.company_subscriptions add constraint fk_company_subscriptions_plan_id foreign key (plan_id) references public.subscription_plans(id) on delete restrict;
alter table public.company_subscriptions add constraint fk_company_subscriptions_created_by foreign key (created_by) references public.platform_admins(user_id) on delete set null;
alter table public.subscription_payments add constraint fk_subscription_payments_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.subscription_payments add constraint fk_subscription_payments_subscription_id foreign key (subscription_id) references public.company_subscriptions(id) on delete restrict;
alter table public.subscription_payments add constraint fk_subscription_payments_recorded_by foreign key (recorded_by) references public.platform_admins(user_id) on delete set null;
alter table public.subscription_payments add constraint fk_subscription_payments_receipt_attachment_id foreign key (receipt_attachment_id) references public.attachments(id) on delete set null;
alter table public.app_releases add constraint fk_app_releases_created_by foreign key (created_by) references public.platform_admins(user_id) on delete set null;
alter table public.app_settings add constraint fk_app_settings_updated_by foreign key (updated_by) references public.platform_admins(user_id) on delete set null;
alter table public.companies add constraint fk_companies_logo_attachment_id foreign key (logo_attachment_id) references public.attachments(id) on delete set null;
alter table public.companies add constraint fk_companies_default_city_id foreign key (default_city_id) references public.cities(id) on delete set null;
alter table public.companies add constraint fk_companies_created_by_platform_admin_id foreign key (created_by_platform_admin_id) references public.platform_admins(user_id) on delete set null;
alter table public.company_settings add constraint fk_company_settings_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.company_settings add constraint fk_company_settings_updated_by foreign key (updated_by) references public.profiles(id) on delete set null;
alter table public.role_permissions add constraint fk_role_permissions_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.role_permissions add constraint fk_role_permissions_role_id foreign key (role_id) references public.roles(id) on delete restrict;
alter table public.role_permissions add constraint fk_role_permissions_permission_id foreign key (permission_id) references public.permissions(id) on delete restrict;
alter table public.role_permissions add constraint fk_role_permissions_updated_by foreign key (updated_by) references public.profiles(id) on delete set null;
alter table public.user_permission_overrides add constraint fk_user_permission_overrides_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.user_permission_overrides add constraint fk_user_permission_overrides_user_id foreign key (user_id) references public.profiles(id) on delete restrict;
alter table public.user_permission_overrides add constraint fk_user_permission_overrides_permission_id foreign key (permission_id) references public.permissions(id) on delete restrict;
alter table public.user_permission_overrides add constraint fk_user_permission_overrides_granted_by foreign key (granted_by) references public.profiles(id) on delete restrict;
alter table public.profiles add constraint fk_profiles_id foreign key (id) references auth.users(id) on delete restrict;
alter table public.profiles add constraint fk_profiles_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.profiles add constraint fk_profiles_role_id foreign key (role_id) references public.roles(id) on delete restrict;
alter table public.profiles add constraint fk_profiles_photo_attachment_id foreign key (photo_attachment_id) references public.attachments(id) on delete set null;
alter table public.profiles add constraint fk_profiles_section_id foreign key (section_id) references public.sections(id) on delete set null;
alter table public.profiles add constraint fk_profiles_created_by foreign key (created_by) references public.profiles(id) on delete set null;
alter table public.profiles add constraint fk_profiles_deleted_by foreign key (deleted_by) references public.profiles(id) on delete set null;
alter table public.supervisor_representatives add constraint fk_supervisor_representatives_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.supervisor_representatives add constraint fk_supervisor_representatives_supervisor_id foreign key (supervisor_id) references public.profiles(id) on delete restrict;
alter table public.supervisor_representatives add constraint fk_supervisor_representatives_representative_id foreign key (representative_id) references public.profiles(id) on delete restrict;
alter table public.supervisor_representatives add constraint fk_supervisor_representatives_assigned_by foreign key (assigned_by) references public.profiles(id) on delete restrict;
alter table public.user_devices add constraint fk_user_devices_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.user_devices add constraint fk_user_devices_user_id foreign key (user_id) references public.profiles(id) on delete restrict;
alter table public.user_devices add constraint fk_user_devices_revoked_by foreign key (revoked_by) references public.profiles(id) on delete set null;
alter table public.cities add constraint fk_cities_company_id foreign key (company_id) references public.companies(id) on delete set null;
alter table public.cities add constraint fk_cities_created_by foreign key (created_by) references public.profiles(id) on delete set null;
alter table public.sections add constraint fk_sections_company_id foreign key (company_id) references public.companies(id) on delete set null;
alter table public.sections add constraint fk_sections_city_id foreign key (city_id) references public.cities(id) on delete restrict;
alter table public.sections add constraint fk_sections_created_by foreign key (created_by) references public.profiles(id) on delete set null;
alter table public.neighborhoods add constraint fk_neighborhoods_company_id foreign key (company_id) references public.companies(id) on delete set null;
alter table public.neighborhoods add constraint fk_neighborhoods_section_id foreign key (section_id) references public.sections(id) on delete restrict;
alter table public.neighborhoods add constraint fk_neighborhoods_parent_neighborhood_id foreign key (parent_neighborhood_id) references public.neighborhoods(id) on delete set null;
alter table public.neighborhoods add constraint fk_neighborhoods_created_by foreign key (created_by) references public.profiles(id) on delete set null;
alter table public.streets add constraint fk_streets_company_id foreign key (company_id) references public.companies(id) on delete set null;
alter table public.streets add constraint fk_streets_neighborhood_id foreign key (neighborhood_id) references public.neighborhoods(id) on delete restrict;
alter table public.street_coverage add constraint fk_street_coverage_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.street_coverage add constraint fk_street_coverage_street_id foreign key (street_id) references public.streets(id) on delete restrict;
alter table public.street_coverage add constraint fk_street_coverage_neighborhood_id foreign key (neighborhood_id) references public.neighborhoods(id) on delete restrict;
alter table public.street_coverage add constraint fk_street_coverage_tour_id foreign key (tour_id) references public.tours(id) on delete restrict;
alter table public.street_coverage add constraint fk_street_coverage_representative_id foreign key (representative_id) references public.profiles(id) on delete restrict;
alter table public.customer_categories add constraint fk_customer_categories_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.customer_categories add constraint fk_customer_categories_created_by foreign key (created_by) references public.profiles(id) on delete set null;
alter table public.contact_roles add constraint fk_contact_roles_company_id foreign key (company_id) references public.companies(id) on delete set null;
alter table public.customers add constraint fk_customers_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.customers add constraint fk_customers_category_id foreign key (category_id) references public.customer_categories(id) on delete restrict;
alter table public.customers add constraint fk_customers_neighborhood_id foreign key (neighborhood_id) references public.neighborhoods(id) on delete set null;
alter table public.customers add constraint fk_customers_photo_attachment_id foreign key (photo_attachment_id) references public.attachments(id) on delete set null;
alter table public.customers add constraint fk_customers_owner_photo_attachment_id foreign key (owner_photo_attachment_id) references public.attachments(id) on delete set null;
alter table public.customers add constraint fk_customers_created_by foreign key (created_by) references public.profiles(id) on delete restrict;
alter table public.customers add constraint fk_customers_updated_by foreign key (updated_by) references public.profiles(id) on delete set null;
alter table public.customers add constraint fk_customers_deleted_by foreign key (deleted_by) references public.profiles(id) on delete set null;
alter table public.customer_contacts add constraint fk_customer_contacts_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.customer_contacts add constraint fk_customer_contacts_customer_id foreign key (customer_id) references public.customers(id) on delete restrict;
alter table public.customer_contacts add constraint fk_customer_contacts_contact_role_id foreign key (contact_role_id) references public.contact_roles(id) on delete restrict;
alter table public.customer_contacts add constraint fk_customer_contacts_created_by foreign key (created_by) references public.profiles(id) on delete set null;
alter table public.customer_payment_methods add constraint fk_customer_payment_methods_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.customer_payment_methods add constraint fk_customer_payment_methods_customer_id foreign key (customer_id) references public.customers(id) on delete restrict;
alter table public.customer_payment_methods add constraint fk_customer_payment_methods_set_by foreign key (set_by) references public.profiles(id) on delete restrict;
alter table public.customer_rep_accounts add constraint fk_customer_rep_accounts_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.customer_rep_accounts add constraint fk_customer_rep_accounts_customer_id foreign key (customer_id) references public.customers(id) on delete restrict;
alter table public.customer_rep_accounts add constraint fk_customer_rep_accounts_representative_id foreign key (representative_id) references public.profiles(id) on delete restrict;
alter table public.customer_rep_accounts add constraint fk_customer_rep_accounts_created_by foreign key (created_by) references public.profiles(id) on delete restrict;
alter table public.customer_rep_accounts add constraint fk_customer_rep_accounts_updated_by foreign key (updated_by) references public.profiles(id) on delete set null;
alter table public.account_transactions add constraint fk_account_transactions_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.account_transactions add constraint fk_account_transactions_customer_rep_account_id foreign key (customer_rep_account_id) references public.customer_rep_accounts(id) on delete restrict;
alter table public.account_transactions add constraint fk_account_transactions_customer_id foreign key (customer_id) references public.customers(id) on delete restrict;
alter table public.account_transactions add constraint fk_account_transactions_representative_id foreign key (representative_id) references public.profiles(id) on delete restrict;
alter table public.account_transactions add constraint fk_account_transactions_invoice_id foreign key (invoice_id) references public.invoices(id) on delete set null;
alter table public.account_transactions add constraint fk_account_transactions_payment_id foreign key (payment_id) references public.payments(id) on delete set null;
alter table public.account_transactions add constraint fk_account_transactions_created_by foreign key (created_by) references public.profiles(id) on delete restrict;
alter table public.item_categories add constraint fk_item_categories_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.item_categories add constraint fk_item_categories_created_by foreign key (created_by) references public.profiles(id) on delete set null;
alter table public.units_of_measure add constraint fk_units_of_measure_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.items add constraint fk_items_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.items add constraint fk_items_item_category_id foreign key (item_category_id) references public.item_categories(id) on delete set null;
alter table public.items add constraint fk_items_base_unit_id foreign key (base_unit_id) references public.units_of_measure(id) on delete restrict;
alter table public.items add constraint fk_items_photo_attachment_id foreign key (photo_attachment_id) references public.attachments(id) on delete set null;
alter table public.items add constraint fk_items_created_by foreign key (created_by) references public.profiles(id) on delete restrict;
alter table public.items add constraint fk_items_updated_by foreign key (updated_by) references public.profiles(id) on delete set null;
alter table public.item_costs add constraint fk_item_costs_item_id foreign key (item_id) references public.items(id) on delete restrict;
alter table public.item_costs add constraint fk_item_costs_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.item_costs add constraint fk_item_costs_updated_by foreign key (updated_by) references public.profiles(id) on delete set null;
alter table public.item_units add constraint fk_item_units_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.item_units add constraint fk_item_units_item_id foreign key (item_id) references public.items(id) on delete restrict;
alter table public.item_units add constraint fk_item_units_unit_id foreign key (unit_id) references public.units_of_measure(id) on delete restrict;
alter table public.item_price_history add constraint fk_item_price_history_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.item_price_history add constraint fk_item_price_history_item_id foreign key (item_id) references public.items(id) on delete restrict;
alter table public.item_price_history add constraint fk_item_price_history_changed_by foreign key (changed_by) references public.profiles(id) on delete set null;
alter table public.distribution_plans add constraint fk_distribution_plans_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.distribution_plans add constraint fk_distribution_plans_representative_id foreign key (representative_id) references public.profiles(id) on delete restrict;
alter table public.distribution_plans add constraint fk_distribution_plans_section_id foreign key (section_id) references public.sections(id) on delete restrict;
alter table public.distribution_plans add constraint fk_distribution_plans_created_by foreign key (created_by) references public.profiles(id) on delete restrict;
alter table public.distribution_plans add constraint fk_distribution_plans_updated_by foreign key (updated_by) references public.profiles(id) on delete set null;
alter table public.plan_neighborhoods add constraint fk_plan_neighborhoods_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.plan_neighborhoods add constraint fk_plan_neighborhoods_plan_id foreign key (plan_id) references public.distribution_plans(id) on delete cascade;
alter table public.plan_neighborhoods add constraint fk_plan_neighborhoods_neighborhood_id foreign key (neighborhood_id) references public.neighborhoods(id) on delete restrict;
alter table public.plan_customers add constraint fk_plan_customers_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.plan_customers add constraint fk_plan_customers_plan_id foreign key (plan_id) references public.distribution_plans(id) on delete cascade;
alter table public.plan_customers add constraint fk_plan_customers_customer_id foreign key (customer_id) references public.customers(id) on delete restrict;
alter table public.plan_customers add constraint fk_plan_customers_added_by foreign key (added_by) references public.profiles(id) on delete set null;
alter table public.tours add constraint fk_tours_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.tours add constraint fk_tours_representative_id foreign key (representative_id) references public.profiles(id) on delete restrict;
alter table public.tours add constraint fk_tours_plan_id foreign key (plan_id) references public.distribution_plans(id) on delete set null;
alter table public.tours add constraint fk_tours_section_id foreign key (section_id) references public.sections(id) on delete restrict;
alter table public.tour_pauses add constraint fk_tour_pauses_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.tour_pauses add constraint fk_tour_pauses_tour_id foreign key (tour_id) references public.tours(id) on delete restrict;
alter table public.tracking_points add constraint fk_tracking_points_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.tracking_points add constraint fk_tracking_points_tour_id foreign key (tour_id) references public.tours(id) on delete restrict;
alter table public.tracking_points add constraint fk_tracking_points_representative_id foreign key (representative_id) references public.profiles(id) on delete restrict;
alter table public.tour_customers add constraint fk_tour_customers_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.tour_customers add constraint fk_tour_customers_tour_id foreign key (tour_id) references public.tours(id) on delete restrict;
alter table public.tour_customers add constraint fk_tour_customers_customer_id foreign key (customer_id) references public.customers(id) on delete restrict;
alter table public.tour_customers add constraint fk_tour_customers_plan_customer_id foreign key (plan_customer_id) references public.plan_customers(id) on delete set null;
alter table public.tour_customers add constraint fk_tour_customers_visit_id foreign key (visit_id) references public.visits(id) on delete set null;
alter table public.no_order_reasons add constraint fk_no_order_reasons_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.no_order_reasons add constraint fk_no_order_reasons_created_by foreign key (created_by) references public.profiles(id) on delete set null;
alter table public.visits add constraint fk_visits_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.visits add constraint fk_visits_customer_id foreign key (customer_id) references public.customers(id) on delete restrict;
alter table public.visits add constraint fk_visits_customer_rep_account_id foreign key (customer_rep_account_id) references public.customer_rep_accounts(id) on delete set null;
alter table public.visits add constraint fk_visits_representative_id foreign key (representative_id) references public.profiles(id) on delete restrict;
alter table public.visits add constraint fk_visits_tour_id foreign key (tour_id) references public.tours(id) on delete set null;
alter table public.visits add constraint fk_visits_no_order_reason_id foreign key (no_order_reason_id) references public.no_order_reasons(id) on delete set null;
alter table public.visits add constraint fk_visits_photo_attachment_id foreign key (photo_attachment_id) references public.attachments(id) on delete set null;
alter table public.visits add constraint fk_visits_created_by foreign key (created_by) references public.profiles(id) on delete restrict;
alter table public.invoice_number_counters add constraint fk_invoice_number_counters_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.invoices add constraint fk_invoices_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.invoices add constraint fk_invoices_original_invoice_id foreign key (original_invoice_id) references public.invoices(id) on delete set null;
alter table public.invoices add constraint fk_invoices_customer_id foreign key (customer_id) references public.customers(id) on delete set null;
alter table public.invoices add constraint fk_invoices_customer_rep_account_id foreign key (customer_rep_account_id) references public.customer_rep_accounts(id) on delete set null;
alter table public.invoices add constraint fk_invoices_representative_id foreign key (representative_id) references public.profiles(id) on delete restrict;
alter table public.invoices add constraint fk_invoices_visit_id foreign key (visit_id) references public.visits(id) on delete set null;
alter table public.invoices add constraint fk_invoices_credit_override_by foreign key (credit_override_by) references public.profiles(id) on delete set null;
alter table public.invoices add constraint fk_invoices_cancelled_by foreign key (cancelled_by) references public.profiles(id) on delete set null;
alter table public.invoices add constraint fk_invoices_created_by foreign key (created_by) references public.profiles(id) on delete restrict;
alter table public.invoice_items add constraint fk_invoice_items_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.invoice_items add constraint fk_invoice_items_invoice_id foreign key (invoice_id) references public.invoices(id) on delete restrict;
alter table public.invoice_items add constraint fk_invoice_items_item_id foreign key (item_id) references public.items(id) on delete restrict;
alter table public.payments add constraint fk_payments_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.payments add constraint fk_payments_customer_rep_account_id foreign key (customer_rep_account_id) references public.customer_rep_accounts(id) on delete restrict;
alter table public.payments add constraint fk_payments_customer_id foreign key (customer_id) references public.customers(id) on delete restrict;
alter table public.payments add constraint fk_payments_invoice_id foreign key (invoice_id) references public.invoices(id) on delete set null;
alter table public.payments add constraint fk_payments_received_by foreign key (received_by) references public.profiles(id) on delete restrict;
alter table public.payments add constraint fk_payments_receipt_attachment_id foreign key (receipt_attachment_id) references public.attachments(id) on delete set null;
alter table public.payments add constraint fk_payments_cancelled_by foreign key (cancelled_by) references public.profiles(id) on delete set null;
alter table public.attachments add constraint fk_attachments_company_id foreign key (company_id) references public.companies(id) on delete set null;
alter table public.attachments add constraint fk_attachments_uploaded_by foreign key (uploaded_by) references public.profiles(id) on delete set null;
alter table public.notifications add constraint fk_notifications_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.notifications add constraint fk_notifications_user_id foreign key (user_id) references public.profiles(id) on delete restrict;
alter table public.audit_log add constraint fk_audit_log_company_id foreign key (company_id) references public.companies(id) on delete set null;
alter table public.sync_operations add constraint fk_sync_operations_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.sync_operations add constraint fk_sync_operations_user_id foreign key (user_id) references public.profiles(id) on delete restrict;
alter table public.rep_targets add constraint fk_rep_targets_company_id foreign key (company_id) references public.companies(id) on delete restrict;
alter table public.rep_targets add constraint fk_rep_targets_representative_id foreign key (representative_id) references public.profiles(id) on delete restrict;
alter table public.rep_targets add constraint fk_rep_targets_set_by foreign key (set_by) references public.profiles(id) on delete restrict;

create unique index uq_platform_admins_email on public.platform_admins(lower(email));
create trigger trg_platform_admins_touch before update on public.platform_admins for each row execute function private.touch_updated_at();
create unique index uq_subscription_plans_code on public.subscription_plans(code);
create trigger trg_subscription_plans_touch before update on public.subscription_plans for each row execute function private.touch_updated_at();
create trigger trg_subscription_plans_version before update on public.subscription_plans for each row execute function private.bump_version();
create unique index uq_company_subscriptions_company_id_id on public.company_subscriptions(company_id,id);
create index ix_company_subscriptions_company on public.company_subscriptions(company_id);
create trigger trg_company_subscriptions_touch before update on public.company_subscriptions for each row execute function private.touch_updated_at();
create trigger trg_company_subscriptions_version before update on public.company_subscriptions for each row execute function private.bump_version();
create unique index uq_subscription_payments_company_id_id on public.subscription_payments(company_id,id);
create index ix_subscription_payments_company on public.subscription_payments(company_id);
create trigger trg_app_settings_touch before update on public.app_settings for each row execute function private.touch_updated_at();
create unique index uq_companies_slug on public.companies(slug);
create trigger trg_companies_touch before update on public.companies for each row execute function private.touch_updated_at();
create trigger trg_companies_version before update on public.companies for each row execute function private.bump_version();
create index ix_company_settings_company on public.company_settings(company_id);
create trigger trg_company_settings_touch before update on public.company_settings for each row execute function private.touch_updated_at();
create trigger trg_company_settings_version before update on public.company_settings for each row execute function private.bump_version();
create unique index uq_roles_code on public.roles(code);
create unique index uq_permissions_code on public.permissions(code);
create index ix_role_permissions_company on public.role_permissions(company_id);
create trigger trg_role_permissions_touch before update on public.role_permissions for each row execute function private.touch_updated_at();
create index ix_user_permission_overrides_company on public.user_permission_overrides(company_id);
create trigger trg_user_permission_overrides_touch before update on public.user_permission_overrides for each row execute function private.touch_updated_at();
create unique index uq_profiles_company_id_id on public.profiles(company_id,id);
create index ix_profiles_company on public.profiles(company_id);
create trigger trg_profiles_touch before update on public.profiles for each row execute function private.touch_updated_at();
create trigger trg_profiles_version before update on public.profiles for each row execute function private.bump_version();
create unique index uq_supervisor_representatives_company_id_id on public.supervisor_representatives(company_id,id);
create index ix_supervisor_representatives_company on public.supervisor_representatives(company_id);
create unique index uq_supervisor_representatives_is_primary on public.supervisor_representatives(is_primary);
create unique index uq_user_devices_company_id_id on public.user_devices(company_id,id);
create index ix_user_devices_company on public.user_devices(company_id);
create trigger trg_user_devices_touch before update on public.user_devices for each row execute function private.touch_updated_at();
create unique index uq_cities_company_id_id on public.cities(company_id,id);
create index ix_cities_company on public.cities(company_id);
create trigger trg_cities_touch before update on public.cities for each row execute function private.touch_updated_at();
create unique index uq_sections_company_id_id on public.sections(company_id,id);
create index ix_sections_company on public.sections(company_id);
create trigger trg_sections_touch before update on public.sections for each row execute function private.touch_updated_at();
create unique index uq_neighborhoods_company_id_id on public.neighborhoods(company_id,id);
create index ix_neighborhoods_company on public.neighborhoods(company_id);
create trigger trg_neighborhoods_touch before update on public.neighborhoods for each row execute function private.touch_updated_at();
create unique index uq_streets_company_id_id on public.streets(company_id,id);
create index ix_streets_company on public.streets(company_id);
create unique index uq_streets_osm_id on public.streets(osm_id);
create trigger trg_streets_touch before update on public.streets for each row execute function private.touch_updated_at();
create unique index uq_street_coverage_company_id_id on public.street_coverage(company_id,id);
create index ix_street_coverage_company on public.street_coverage(company_id);
create unique index uq_customer_categories_company_id_id on public.customer_categories(company_id,id);
create index ix_customer_categories_company on public.customer_categories(company_id);
create trigger trg_customer_categories_touch before update on public.customer_categories for each row execute function private.touch_updated_at();
create unique index uq_contact_roles_company_id_id on public.contact_roles(company_id,id);
create index ix_contact_roles_company on public.contact_roles(company_id);
create unique index uq_contact_roles_code on public.contact_roles(code);
create trigger trg_contact_roles_touch before update on public.contact_roles for each row execute function private.touch_updated_at();
create unique index uq_customers_company_id_id on public.customers(company_id,id);
create index ix_customers_company on public.customers(company_id);
create unique index uq_customers_client_uuid on public.customers(client_uuid) where client_uuid is not null;
create trigger trg_customers_touch before update on public.customers for each row execute function private.touch_updated_at();
create trigger trg_customers_version before update on public.customers for each row execute function private.bump_version();
create unique index uq_customer_contacts_company_id_id on public.customer_contacts(company_id,id);
create index ix_customer_contacts_company on public.customer_contacts(company_id);
create unique index uq_customer_contacts_is_primary on public.customer_contacts(is_primary);
create trigger trg_customer_contacts_touch before update on public.customer_contacts for each row execute function private.touch_updated_at();
create index ix_customer_payment_methods_company on public.customer_payment_methods(company_id);
create trigger trg_customer_payment_methods_touch before update on public.customer_payment_methods for each row execute function private.touch_updated_at();
create unique index uq_customer_rep_accounts_company_id_id on public.customer_rep_accounts(company_id,id);
create index ix_customer_rep_accounts_company on public.customer_rep_accounts(company_id);
create trigger trg_customer_rep_accounts_touch before update on public.customer_rep_accounts for each row execute function private.touch_updated_at();
create trigger trg_customer_rep_accounts_version before update on public.customer_rep_accounts for each row execute function private.bump_version();
create unique index uq_account_transactions_company_id_id on public.account_transactions(company_id,id);
create index ix_account_transactions_company on public.account_transactions(company_id);
create unique index uq_account_transactions_client_uuid on public.account_transactions(client_uuid) where client_uuid is not null;
create unique index uq_item_categories_company_id_id on public.item_categories(company_id,id);
create index ix_item_categories_company on public.item_categories(company_id);
create trigger trg_item_categories_touch before update on public.item_categories for each row execute function private.touch_updated_at();
create unique index uq_units_of_measure_company_id_id on public.units_of_measure(company_id,id);
create index ix_units_of_measure_company on public.units_of_measure(company_id);
create trigger trg_units_of_measure_touch before update on public.units_of_measure for each row execute function private.touch_updated_at();
create unique index uq_items_company_id_id on public.items(company_id,id);
create index ix_items_company on public.items(company_id);
create trigger trg_items_touch before update on public.items for each row execute function private.touch_updated_at();
create trigger trg_items_version before update on public.items for each row execute function private.bump_version();
create index ix_item_costs_company on public.item_costs(company_id);
create trigger trg_item_costs_touch before update on public.item_costs for each row execute function private.touch_updated_at();
create unique index uq_item_units_company_id_id on public.item_units(company_id,id);
create index ix_item_units_company on public.item_units(company_id);
create unique index uq_item_units_is_default_sale_unit on public.item_units(is_default_sale_unit);
create trigger trg_item_units_touch before update on public.item_units for each row execute function private.touch_updated_at();
create unique index uq_item_price_history_company_id_id on public.item_price_history(company_id,id);
create index ix_item_price_history_company on public.item_price_history(company_id);
create unique index uq_distribution_plans_company_id_id on public.distribution_plans(company_id,id);
create index ix_distribution_plans_company on public.distribution_plans(company_id);
create trigger trg_distribution_plans_touch before update on public.distribution_plans for each row execute function private.touch_updated_at();
create trigger trg_distribution_plans_version before update on public.distribution_plans for each row execute function private.bump_version();
create index ix_plan_neighborhoods_company on public.plan_neighborhoods(company_id);
create unique index uq_plan_customers_company_id_id on public.plan_customers(company_id,id);
create index ix_plan_customers_company on public.plan_customers(company_id);
create unique index uq_tours_company_id_id on public.tours(company_id,id);
create index ix_tours_company on public.tours(company_id);
create unique index uq_tours_client_uuid on public.tours(client_uuid) where client_uuid is not null;
create trigger trg_tours_touch before update on public.tours for each row execute function private.touch_updated_at();
create unique index uq_tour_pauses_company_id_id on public.tour_pauses(company_id,id);
create index ix_tour_pauses_company on public.tour_pauses(company_id);
create unique index uq_tour_pauses_client_uuid on public.tour_pauses(client_uuid) where client_uuid is not null;
create index ix_tracking_points_company on public.tracking_points(company_id);
create unique index uq_tour_customers_company_id_id on public.tour_customers(company_id,id);
create index ix_tour_customers_company on public.tour_customers(company_id);
create trigger trg_tour_customers_touch before update on public.tour_customers for each row execute function private.touch_updated_at();
create unique index uq_visit_outcomes_code on public.visit_outcomes(code);
create unique index uq_no_order_reasons_company_id_id on public.no_order_reasons(company_id,id);
create index ix_no_order_reasons_company on public.no_order_reasons(company_id);
create trigger trg_no_order_reasons_touch before update on public.no_order_reasons for each row execute function private.touch_updated_at();
create unique index uq_visits_company_id_id on public.visits(company_id,id);
create index ix_visits_company on public.visits(company_id);
create unique index uq_visits_client_uuid on public.visits(client_uuid) where client_uuid is not null;
create index ix_invoice_number_counters_company on public.invoice_number_counters(company_id);
create trigger trg_invoice_number_counters_touch before update on public.invoice_number_counters for each row execute function private.touch_updated_at();
create unique index uq_invoices_company_id_id on public.invoices(company_id,id);
create index ix_invoices_company on public.invoices(company_id);
create unique index uq_invoices_client_uuid on public.invoices(client_uuid) where client_uuid is not null;
create unique index uq_invoice_items_company_id_id on public.invoice_items(company_id,id);
create index ix_invoice_items_company on public.invoice_items(company_id);
create unique index uq_payments_company_id_id on public.payments(company_id,id);
create index ix_payments_company on public.payments(company_id);
create unique index uq_payments_client_uuid on public.payments(client_uuid) where client_uuid is not null;
create unique index uq_attachments_company_id_id on public.attachments(company_id,id);
create index ix_attachments_company on public.attachments(company_id);
create unique index uq_attachments_storage_path on public.attachments(storage_path);
create unique index uq_attachments_client_uuid on public.attachments(client_uuid) where client_uuid is not null;
create unique index uq_notifications_company_id_id on public.notifications(company_id,id);
create index ix_notifications_company on public.notifications(company_id);
create index ix_audit_log_company on public.audit_log(company_id);
create unique index uq_sync_operations_company_id_id on public.sync_operations(company_id,id);
create index ix_sync_operations_company on public.sync_operations(company_id);
create unique index uq_rep_targets_company_id_id on public.rep_targets(company_id,id);
create index ix_rep_targets_company on public.rep_targets(company_id);
create trigger trg_rep_targets_touch before update on public.rep_targets for each row execute function private.touch_updated_at();
create unique index uq_profiles_company_phone on public.profiles(company_id,phone) where deleted_at is null;
create unique index uq_customer_rep_accounts_triple on public.customer_rep_accounts(company_id,customer_id,representative_id);
create unique index uq_supervisor_primary on public.supervisor_representatives(company_id,representative_id) where is_primary and ended_at is null;
create unique index uq_company_subscriptions_current on public.company_subscriptions(company_id) where status in ('trialing','active','past_due');
create unique index uq_invoices_company_number on public.invoices(company_id,invoice_number) where invoice_number is not null;
create unique index uq_invoices_visit on public.invoices(visit_id) where visit_id is not null;
create unique index uq_plan_customers_customer on public.plan_customers(plan_id,customer_id);
create unique index uq_tour_customers_customer on public.tour_customers(tour_id,customer_id);
create unique index uq_tours_one_running on public.tours(company_id,representative_id) where status='running';
create unique index uq_street_coverage_tour_street on public.street_coverage(tour_id,street_id);
create unique index uq_sync_operations_key on public.sync_operations(company_id,operation_type,client_uuid);
create unique index uq_tracking_client on public.tracking_points(client_uuid,recorded_at);
create unique index uq_cities_official_name on public.cities(name_ar) where company_id is null and deleted_at is null;
create unique index uq_sections_official_name on public.sections(city_id,name_ar) where company_id is null and deleted_at is null;
create unique index uq_neighborhoods_official_name on public.neighborhoods(section_id,name_ar) where company_id is null and parent_neighborhood_id is null and deleted_at is null;
create unique index uq_neighborhoods_sub_name on public.neighborhoods(parent_neighborhood_id,name_ar) where company_id is null and deleted_at is null;
create index ix_neighborhoods_boundary on public.neighborhoods using gist(boundary);
create index ix_streets_geometry on public.streets using gist(geometry);
create index ix_customers_geo on public.customers using gist(geo_point);
create index ix_customers_name_trgm on public.customers using gin(name gin_trgm_ops);
create index ix_items_name_trgm on public.items using gin(name_ar gin_trgm_ops);
create index ix_notifications_unread on public.notifications(company_id,user_id,created_at desc) where is_read=false;
create index ix_tracking_tour_time on public.tracking_points(tour_id,recorded_at);
create index ix_visits_customer_time on public.visits(company_id,customer_id,visited_at desc);
create index ix_invoices_customer_time on public.invoices(company_id,customer_id,issued_at desc);
create index ix_account_tx_account_time on public.account_transactions(company_id,customer_rep_account_id,created_at desc);

commit;
