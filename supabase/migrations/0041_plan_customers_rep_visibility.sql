-- السماح للمندوب (والمشرف على فريقه) برؤية عملاء خطط التوزيع المسندة إليه
-- حتى لو لم يكن له حساب فرعي مسبق معهم أو لم يكن في وضع التجول الحر.
create or replace function private.can_see_customer(p_customer uuid)
returns boolean
language sql stable security definer
set search_path to 'public','private'
as $$
  select private.is_manager()
      or exists(select 1 from public.customer_rep_accounts a
                 where a.customer_id=p_customer
                   and (a.representative_id=auth.uid()
                        or a.representative_id in
                             (select private.supervisor_team_ids())))
      or exists(select 1 from public.plan_customers pc
                 join public.distribution_plans dp on dp.id=pc.plan_id and dp.deleted_at is null
                 where pc.customer_id=p_customer
                   and (dp.representative_id=auth.uid()
                        or dp.representative_id in (select private.supervisor_team_ids())))
      or exists(select 1 from public.customers c
                 join public.plan_neighborhoods pn on pn.neighborhood_id=c.neighborhood_id
                 join public.distribution_plans dp on dp.id=pn.plan_id and dp.deleted_at is null
                 where c.id=p_customer
                   and (dp.representative_id=auth.uid()
                        or dp.representative_id in (select private.supervisor_team_ids())))
      or exists(select 1 from public.customers c
                 join public.neighborhoods n on n.id=c.neighborhood_id
                 join public.profiles pr on pr.id=auth.uid()
                 where c.id=p_customer and pr.section_id is not null
                   and n.section_id=pr.section_id
                   and pr.tour_mode='free_in_section'
                   and private.current_role_code()='representative')
$$;
