-- Captain كابتن — 0008 reports review + print destinations (owner order 2026-12-29 night)
-- Every report/document gets a clear output destination: PDF preview/export,
-- thermal roll 58mm / 80mm, and A4. Only non-derivable facts get tables:
-- print_templates (90, company-customizable layout), printer_profiles (91,
-- per user/device default printer), print_jobs (92, auditable print attempt
-- incl. offline queue). report_exports is extended, not duplicated.
-- No live project touched here.
begin;

-- ---------- 90. print_templates: one layout definition per document+paper ----------
create table public.print_templates (
  id uuid primary key default private.uuid_v7(),
  company_id uuid references public.companies(id) on delete restrict, -- null = platform default
  code text not null,
  name_ar text not null,
  document_type text not null check (document_type in
    ('report','invoice','payment_receipt','day_closure','visit_code_sheet','stock_document')),
  paper text not null check (paper in ('a4','thermal_80','thermal_58')),
  orientation text not null default 'portrait' check (orientation in ('portrait','landscape')),
  header_text text,
  footer_text text,
  show_logo boolean not null default true,
  show_company_contacts boolean not null default true,
  show_signature boolean not null default true,
  show_qr boolean not null default false,
  font_scale text not null default 'normal' check (font_scale in ('small','normal','large')),
  density text not null default 'comfortable' check (density in ('compact','comfortable')),
  margin_mm numeric(4,1) not null default 10 check (margin_mm between 0 and 30),
  copies_default smallint not null default 1 check (copies_default between 1 and 5),
  auto_cut boolean not null default true,
  open_cash_drawer boolean not null default false,
  is_default boolean not null default false,
  is_active boolean not null default true,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (paper = 'a4' or orientation = 'portrait'),
  check (paper = 'a4' or margin_mm <= 5)
);
create unique index uq_print_templates_code
  on public.print_templates(coalesce(company_id,'00000000-0000-0000-0000-000000000000'::uuid), code);
create unique index uq_print_templates_default
  on public.print_templates(coalesce(company_id,'00000000-0000-0000-0000-000000000000'::uuid), document_type, paper)
  where is_default and is_active;
create index ix_print_templates_company_doc
  on public.print_templates(company_id, document_type, paper) where is_active;
create trigger trg_print_templates_touch before update on public.print_templates
  for each row execute function private.touch_updated_at();

-- ---------- 91. printer_profiles: remembered printer per user/device ----------
create table public.printer_profiles (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  user_id uuid references public.profiles(id) on delete cascade, -- null = company-shared
  device_id uuid references public.user_devices(id) on delete set null,
  name_ar text not null,
  connection text not null check (connection in ('bluetooth','usb','wifi','system')),
  paper text not null check (paper in ('a4','thermal_80','thermal_58')),
  address text, -- bluetooth MAC / IP:port / system queue name; never a secret
  is_default boolean not null default false,
  last_used_at timestamptz,
  last_status text check (last_status is null or last_status in ('ok','offline','paper_out','error')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index uq_printer_profiles_default
  on public.printer_profiles(company_id, coalesce(user_id,'00000000-0000-0000-0000-000000000000'::uuid), paper)
  where is_default;
create index ix_printer_profiles_company_user on public.printer_profiles(company_id, user_id, paper);
create trigger trg_printer_profiles_touch before update on public.printer_profiles
  for each row execute function private.touch_updated_at();

-- ---------- 92. print_jobs: every print attempt is a recorded fact ----------
create table public.print_jobs (
  id uuid primary key default private.uuid_v7(),
  company_id uuid not null references public.companies(id) on delete restrict,
  requested_by uuid not null references public.profiles(id) on delete restrict,
  document_type text not null check (document_type in
    ('report','invoice','payment_receipt','day_closure','visit_code_sheet','stock_document')),
  document_id uuid,
  report_code text references public.report_catalog(code) on delete set null,
  template_id uuid references public.print_templates(id) on delete set null,
  printer_profile_id uuid references public.printer_profiles(id) on delete set null,
  destination text not null check (destination in ('pdf','thermal_80','thermal_58','a4')),
  copies smallint not null default 1 check (copies between 1 and 5),
  status text not null default 'queued'
    check (status in ('queued','printing','printed','failed','cancelled')),
  failure_reason text,
  is_reprint boolean not null default false,
  client_uuid uuid,
  requested_at timestamptz not null default now(),
  printed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (status <> 'printed' or printed_at is not null),
  check (status <> 'failed' or (failure_reason is not null and btrim(failure_reason) <> '')),
  check (document_type <> 'report' or report_code is not null)
);
create unique index uq_print_jobs_client_uuid on public.print_jobs(client_uuid) where client_uuid is not null;
create index ix_print_jobs_company_time on public.print_jobs(company_id, requested_at desc);
create index ix_print_jobs_document on public.print_jobs(company_id, document_type, document_id, requested_at desc);
create trigger trg_print_jobs_touch before update on public.print_jobs
  for each row execute function private.touch_updated_at();

-- ---------- extend report_exports: destination-aware export log ----------
alter table public.report_exports
  add column destination text not null default 'pdf'
    check (destination in ('pdf','thermal_80','thermal_58','a4','share')),
  add column paper text check (paper is null or paper in ('a4','thermal_80','thermal_58')),
  add column template_id uuid references public.print_templates(id) on delete set null,
  add column period_from date,
  add column period_to date,
  add column failure_reason text,
  add column client_uuid uuid,
  add column last_sync_at timestamptz;
create unique index uq_report_exports_client_uuid
  on public.report_exports(client_uuid) where client_uuid is not null;
alter table public.report_exports drop constraint if exists report_exports_format_check;
alter table public.report_exports add constraint report_exports_format_check
  check (format in ('pdf','xlsx','csv','image'));
alter table public.report_exports drop constraint if exists report_exports_status_check;
alter table public.report_exports add constraint report_exports_status_check
  check (status in ('pending','ready','failed','printed'));

-- ---------- company print settings ----------
alter table public.company_settings
  add column default_report_paper text not null default 'a4'
    check (default_report_paper in ('a4','thermal_80','thermal_58')),
  add column default_invoice_paper text not null default 'thermal_80'
    check (default_invoice_paper in ('a4','thermal_80','thermal_58')),
  add column print_show_signature boolean not null default true,
  add column print_footer_text text;

-- ---------- RLS ----------
alter table public.print_templates enable row level security;
alter table public.print_templates force row level security;
create policy print_templates_read on public.print_templates for select to authenticated
  using (company_id is null or company_id=private.current_company_id() or private.is_platform_admin());
create policy print_templates_company_write on public.print_templates for all to authenticated
  using (company_id=private.current_company_id()
         and (private.is_manager() or private.has_permission('settings.print_manage')))
  with check (company_id=private.current_company_id()
         and (private.is_manager() or private.has_permission('settings.print_manage')));
create policy print_templates_platform_write on public.print_templates for all to authenticated
  using (private.is_platform_admin()) with check (private.is_platform_admin());

alter table public.printer_profiles enable row level security;
alter table public.printer_profiles force row level security;
create policy printer_profiles_scope on public.printer_profiles for all to authenticated
  using (company_id=private.current_company_id()
         and (user_id is null or user_id=auth.uid() or private.is_manager()
              or user_id in (select private.supervisor_team_ids())))
  with check (company_id=private.current_company_id()
         and (user_id=auth.uid() or private.is_manager()));

alter table public.print_jobs enable row level security;
alter table public.print_jobs force row level security;
create policy print_jobs_scope on public.print_jobs for all to authenticated
  using (company_id=private.current_company_id()
         and (private.is_manager() or requested_by=auth.uid()
              or requested_by in (select private.supervisor_team_ids())))
  with check (company_id=private.current_company_id() and requested_by=auth.uid()
         and private.has_permission('reports.print'));

-- ---------- permissions ----------
insert into public.permissions(code,name_ar,category_ar,sort_order) values
 ('reports.print','طباعة التقارير والمستندات','تقارير',34),
 ('settings.print_manage','إدارة قوالب وإعدادات الطباعة','إعدادات',35)
on conflict (code) do nothing;
insert into public.role_permissions(company_id, role_id, permission_id, is_granted)
select c.id, r.id, p.id, true
from public.companies c
join public.roles r on r.code in ('supervisor','representative')
join public.permissions p on p.code='reports.print'
on conflict (company_id, role_id, permission_id) do nothing;

-- ---------- platform default templates (company_id null) ----------
insert into public.print_templates(company_id,code,name_ar,document_type,paper,orientation,
  show_logo,show_company_contacts,show_signature,show_qr,font_scale,density,margin_mm,
  copies_default,auto_cut,open_cash_drawer,is_default) values
 (null,'report_a4','تقرير A4 بهوية الشركة','report','a4','portrait',true,true,true,false,'normal','comfortable',12,1,false,false,true),
 (null,'report_thermal_80','ملخص تقرير رول 80 مم','report','thermal_80','portrait',true,false,true,false,'normal','compact',2,1,true,false,true),
 (null,'report_thermal_58','ملخص تقرير رول 58 مم','report','thermal_58','portrait',false,false,true,false,'small','compact',1.5,1,true,false,true),
 (null,'invoice_a4','فاتورة A4 كاملة','invoice','a4','portrait',true,true,true,true,'normal','comfortable',12,1,false,false,true),
 (null,'invoice_thermal_80','فاتورة رول 80 مم','invoice','thermal_80','portrait',true,true,true,true,'normal','compact',2,1,true,true,true),
 (null,'invoice_thermal_58','فاتورة رول 58 مم','invoice','thermal_58','portrait',false,true,true,true,'small','compact',1.5,1,true,true,true),
 (null,'receipt_a4','سند قبض A4','payment_receipt','a4','portrait',true,true,true,false,'normal','comfortable',12,1,false,false,true),
 (null,'receipt_thermal_80','سند قبض رول 80 مم','payment_receipt','thermal_80','portrait',true,true,true,false,'normal','compact',2,1,true,true,true),
 (null,'receipt_thermal_58','سند قبض رول 58 مم','payment_receipt','thermal_58','portrait',false,true,true,false,'small','compact',1.5,1,true,true,true),
 (null,'day_closure_a4','إغلاق يوم A4 للتوقيع','day_closure','a4','portrait',true,true,true,false,'normal','comfortable',12,1,false,false,true),
 (null,'day_closure_thermal_80','إغلاق يوم رول 80 مم','day_closure','thermal_80','portrait',true,false,true,false,'normal','compact',2,1,true,false,true),
 (null,'visit_code_a4','ورقة كود إثبات الزيارة A4','visit_code_sheet','a4','portrait',true,true,true,true,'normal','comfortable',12,1,false,false,true),
 (null,'stock_a4','مستند مخزون A4','stock_document','a4','portrait',true,true,true,false,'normal','comfortable',12,1,false,false,true),
 (null,'stock_thermal_80','مستند مخزون رول 80 مم','stock_document','thermal_80','portrait',true,false,true,false,'normal','compact',2,1,true,false,true)
on conflict do nothing;

-- ---------- audit labels for print/export ----------
insert into public.audit_action_labels(action,label_ar,category_ar,severity) values
 ('report.exported','صدّر تقريرًا','تقارير','normal'),
 ('document.printed','طبع مستندًا','تقارير','normal'),
 ('document.reprinted','أعاد طباعة مستند','تقارير','important'),
 ('print_template.changed','غيّر قالب طباعة','إعدادات','important')
on conflict (action) do update set label_ar=excluded.label_ar,
  category_ar=excluded.category_ar, severity=excluded.severity;

grant select, insert, update, delete on public.print_templates,
  public.printer_profiles, public.print_jobs to authenticated;
revoke all on public.print_templates, public.printer_profiles, public.print_jobs from anon;

commit;
