-- Captain كابتن — 0015: محافظات التوزيع المختارة للشركة (قائمة متعددة لمحافظات سوريا)
begin;

alter table public.company_settings
  add column if not exists operating_cities jsonb not null default '[]'::jsonb;

create or replace function public.complete_company_setup(
  p_company_name text,
  p_city_name text,
  p_address text default null,
  p_currency_code text default 'SYP',
  p_currency_symbol text default 'ل.س',
  p_invoice_prefix text default 'INV',
  p_decimal_places smallint default 0,
  p_rounding_step numeric default 1,
  p_default_credit_ceiling numeric default null,
  p_invoice_paper text default 'thermal_80',
  p_report_paper text default 'a4',
  p_footer_text text default null,
  p_operating_cities jsonb default '[]'::jsonb
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
declare
  v_uid uuid := auth.uid();
  v_company uuid := private.current_company_id();
  v_city_id uuid;
  v_cities jsonb;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode='42501'; end if;
  if v_company is null or not private.is_manager() then
    raise exception 'manager_only' using errcode='42501';
  end if;
  if coalesce(btrim(p_company_name),'') = '' or coalesce(btrim(p_city_name),'') = '' then
    raise exception 'company_name_and_city_required' using errcode='22023';
  end if;

  v_cities := case
    when jsonb_typeof(p_operating_cities) = 'array' and jsonb_array_length(p_operating_cities) > 0
      then p_operating_cities
    else jsonb_build_array(btrim(p_city_name))
  end;

  select id into v_city_id from public.cities
   where (company_id is null or company_id = v_company)
     and name_ar = btrim(p_city_name)
   limit 1;

  update public.companies
     set name = btrim(p_company_name),
         address = nullif(btrim(coalesce(p_address,'')),''),
         default_city_id = coalesce(v_city_id, default_city_id),
         currency_code = upper(coalesce(nullif(btrim(p_currency_code),''),'SYP')),
         updated_at = now()
   where id = v_company;

  insert into public.company_settings
    (company_id, default_city_name, operating_cities, currency_symbol, invoice_number_prefix,
     decimal_places, rounding_step, default_credit_ceiling,
     setup_completed, setup_completed_at, updated_by, updated_at)
  values
    (v_company, btrim(p_city_name), v_cities, coalesce(nullif(btrim(p_currency_symbol),''),'ل.س'),
     coalesce(nullif(btrim(p_invoice_prefix),''),'INV'),
     coalesce(p_decimal_places,0), greatest(coalesce(p_rounding_step,1),0.01),
     p_default_credit_ceiling, true, now(), v_uid, now())
  on conflict (company_id) do update set
    default_city_name = excluded.default_city_name,
    operating_cities = excluded.operating_cities,
    currency_symbol = excluded.currency_symbol,
    invoice_number_prefix = excluded.invoice_number_prefix,
    decimal_places = excluded.decimal_places,
    rounding_step = excluded.rounding_step,
    default_credit_ceiling = excluded.default_credit_ceiling,
    setup_completed = true,
    setup_completed_at = coalesce(public.company_settings.setup_completed_at, now()),
    updated_by = v_uid,
    updated_at = now();

  begin
    execute $q$
      update public.company_settings
         set default_invoice_paper = $1,
             default_report_paper = $2,
             print_footer_text = $3
       where company_id = $4
    $q$ using p_invoice_paper, p_report_paper, p_footer_text, v_company;
  exception when undefined_column then null;
  end;

  return jsonb_build_object(
    'ok', true,
    'company_id', v_company,
    'city_name', btrim(p_city_name),
    'operating_cities', v_cities,
    'currency_code', upper(coalesce(nullif(btrim(p_currency_code),''),'SYP')),
    'currency_symbol', coalesce(nullif(btrim(p_currency_symbol),''),'ل.س'),
    'setup_completed', true
  );
end $$;

revoke execute on function public.complete_company_setup(text,text,text,text,text,text,smallint,numeric,numeric,text,text,text,jsonb) from public, anon;
grant execute on function public.complete_company_setup(text,text,text,text,text,text,smallint,numeric,numeric,text,text,text,jsonb) to authenticated;

commit;
