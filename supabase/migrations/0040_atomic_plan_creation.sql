-- إنشاء الخطة ذريًا: خطة وأحياؤها وزبائنها في معاملة خادمية واحدة،
-- فلا تفشل الخطة ثم يفشل كل عميل فيها تباعًا في طابور المزامنة.
-- مدن الشركة المحددة في company_settings.operating_cities مصدر وحيد:
-- قسم الخطة يجب أن تكون مدينته ضمنها.
create or replace function public.create_distribution_plan(
  p_name text, p_representative_id uuid, p_section_id uuid,
  p_weekday int, p_neighborhood_ids uuid[])
returns jsonb language plpgsql security definer set search_path to 'public','private' as $$
declare
  v_uid uuid := auth.uid(); v_company uuid; v_plan uuid;
  v_cities jsonb; v_city text; v_nb int; v_cust int;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode='42501'; end if;
  v_company := private.current_company_id();
  if v_company is null then raise exception 'no_company' using errcode='42501'; end if;
  if not (private.is_manager() or private.has_permission('plan.manage')
          or p_representative_id = v_uid) then
    raise exception 'plan_manage_forbidden' using errcode='42501'; end if;
  if coalesce(btrim(p_name),'')='' then raise exception 'plan_name_required' using errcode='22023'; end if;
  if p_weekday is null or p_weekday<0 or p_weekday>6 then
    raise exception 'invalid_weekday' using errcode='22023'; end if;
  if p_neighborhood_ids is null or cardinality(p_neighborhood_ids)=0 then
    raise exception 'plan_neighborhood_required' using errcode='22023'; end if;
  if not exists (select 1 from public.profiles
                  where id=p_representative_id and company_id=v_company and deleted_at is null) then
    raise exception 'plan_representative_not_in_company' using errcode='22023'; end if;
  select s.operating_cities into v_cities from public.company_settings s
   where s.company_id=v_company;
  select c.name_ar into v_city
    from public.sections sec join public.cities c on c.id=sec.city_id
   where sec.id=p_section_id and (sec.company_id is null or sec.company_id=v_company);
  if v_city is null then raise exception 'plan_section_not_found' using errcode='22023'; end if;
  if v_cities is not null and jsonb_array_length(v_cities)>0
     and not (v_cities ? v_city) then
    raise exception 'plan_city_not_operating' using errcode='22023'; end if;
  if exists (select 1 from unnest(p_neighborhood_ids) as x(id)
              where not exists (select 1 from public.neighborhoods n
                                 where n.id=x.id and n.section_id=p_section_id)) then
    raise exception 'plan_neighborhood_not_in_section' using errcode='22023'; end if;

  insert into public.distribution_plans(company_id,name,representative_id,section_id,weekday,status,created_by)
  values (v_company,btrim(p_name),p_representative_id,p_section_id,p_weekday,'approved',v_uid)
  returning id into v_plan;

  insert into public.plan_neighborhoods(company_id,plan_id,neighborhood_id,sort_order)
  select v_company,v_plan,x.id,x.ord
    from unnest(p_neighborhood_ids) with ordinality as x(id,ord)
  on conflict do nothing;
  get diagnostics v_nb = row_count;

  insert into public.plan_customers(company_id,plan_id,customer_id,sort_order,added_by)
  select v_company,v_plan,c.id,(row_number() over (order by c.name))::int*10,v_uid
    from public.customers c
   where c.company_id=v_company and c.deleted_at is null
     and c.neighborhood_id = any(p_neighborhood_ids)
  on conflict (plan_id,customer_id) do nothing;
  get diagnostics v_cust = row_count;

  return jsonb_build_object('id',v_plan,'neighborhoods',v_nb,'customers',v_cust,'city',v_city);
end $$;
revoke execute on function public.create_distribution_plan(text,uuid,uuid,int,uuid[]) from public, anon;
grant execute on function public.create_distribution_plan(text,uuid,uuid,int,uuid[]) to authenticated;
