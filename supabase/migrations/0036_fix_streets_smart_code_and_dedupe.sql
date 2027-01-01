-- 0036_fix_streets_smart_code_and_dedupe.sql
-- Fix: "duplicate key value violates unique constraint streets_nb_smart_code_uidx"
-- Root Causes:
--   1) streets_nb_smart_code_uidx did NOT exclude soft-deleted rows (deleted_at is null),
--      so deleting streets left their old M-01/S-01 codes occupying the unique index.
--   2) platform_renumber_streets updated smart_code directly without clearing old codes first,
--      causing transient collisions during renumbering (and breaking dedupe + smart import!).
-- Fix:
--   1) Recreate streets_nb_smart_code_uidx with `WHERE smart_code IS NOT NULL AND deleted_at IS NULL`.
--   2) In platform_renumber_streets, clear smart_code = NULL first on active rows in scope,
--      then assign clean M-xx / S-xx / D-xx codes with zero possibility of collision.

begin;

drop index if exists public.streets_nb_smart_code_uidx;

create unique index if not exists streets_nb_smart_code_uidx
  on public.streets (neighborhood_id, smart_code)
  where smart_code is not null and deleted_at is null;

create or replace function public.platform_renumber_streets(
  p_scope text default 'neighborhood',
  p_target_id uuid default null
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
declare
  v_updated int := 0;
begin
  if auth.uid() is null or not private.is_platform_admin() then
    raise exception 'platform_admin_only' using errcode='42501';
  end if;

  -- Step 1: Clear existing smart_code in scope so transient renumbering never collides
  update public.streets st
     set smart_code = null
   where st.company_id is null
     and st.deleted_at is null
     and st.neighborhood_id in (
       select n.id
         from public.neighborhoods n
         join public.sections s on s.id = n.section_id
        where n.deleted_at is null
          and (
            (p_scope = 'neighborhood' and n.id = p_target_id) or
            (p_scope = 'section' and n.section_id = p_target_id) or
            (p_scope = 'city' and s.city_id = p_target_id) or
            (p_scope = 'all')
          )
     );

  -- Step 2: Assign fresh smart_code ordered by type and length
  with target_nbs as (
    select n.id
      from public.neighborhoods n
      join public.sections s on s.id = n.section_id
     where n.deleted_at is null
       and (
         (p_scope = 'neighborhood' and n.id = p_target_id) or
         (p_scope = 'section' and n.section_id = p_target_id) or
         (p_scope = 'city' and s.city_id = p_target_id) or
         (p_scope = 'all')
       )
  ),
  ranked as (
    select
      st.id,
      st.street_type,
      row_number() over (
        partition by st.neighborhood_id, st.street_type
        order by st.length_m desc, coalesce(st.name_ar,'~'), st.created_at, st.id
      ) as rn,
      count(*) over (partition by st.neighborhood_id, st.street_type) as total_cnt
    from public.streets st
    where st.company_id is null
      and st.deleted_at is null
      and st.neighborhood_id in (select id from target_nbs)
  )
  update public.streets st
     set smart_code = case r.street_type
           when 'main' then 'M-' || lpad(r.rn::text, greatest(2, length(r.total_cnt::text)), '0')
           when 'dirt' then 'D-' || lpad(r.rn::text, greatest(2, length(r.total_cnt::text)), '0')
           else 'S-' || lpad(r.rn::text, greatest(2, length(r.total_cnt::text)), '0')
         end,
         updated_at = now()
    from ranked r
   where st.id = r.id;

  get diagnostics v_updated = row_count;
  return jsonb_build_object('ok', true, 'updated', v_updated);
end $$;

revoke execute on function public.platform_renumber_streets(text,uuid) from public, anon;
grant execute on function public.platform_renumber_streets(text,uuid) to authenticated;

commit;
