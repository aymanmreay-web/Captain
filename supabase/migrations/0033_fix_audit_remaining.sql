-- 0033_fix_audit_remaining.sql
-- Fixes from live audit on commit 07592d8:
-- 1) [CRITICAL] Remove non-existent deleted_at column reference in trg_companies_protect_columns (fixes 42703 on company manager updates).
-- 2) [MEDIUM] Snap/re-clip street geometries that fail strict ST_Covers by sub-centimeter slivers (does NOT modify neighborhoods.boundary).
-- 3) [MEDIUM] Deduplicate / renumber duplicate smart_code values per neighborhood (e.g. Khalidiya) using >=2-digit padding.

-- =====================================================================
-- 1) [CRITICAL] companies protection trigger without deleted_at
-- =====================================================================
create or replace function private.trg_companies_protect_columns()
returns trigger
language plpgsql
security invoker
set search_path to 'public','private'
as $$
begin
  -- Allow only trusted DB owner migrations with NO active JWT user
  if auth.uid() is null and current_user in ('postgres','supabase_admin') then
    return new;
  end if;

  -- Platform admins may update any column
  if auth.uid() is not null and private.is_platform_admin() then
    return new;
  end if;

  -- Block company managers / other users from sensitive columns
  if new.id is distinct from old.id
     or new.status is distinct from old.status
     or new.slug is distinct from old.slug
     or new.created_at is distinct from old.created_at then
    raise exception 'forbidden_company_column_update' using errcode='42501';
  end if;

  if new.join_code is distinct from old.join_code then
    new.join_code := upper(regexp_replace(coalesce(new.join_code,''), '\s+', '', 'g'));
    if length(new.join_code) < 6 or length(new.join_code) > 20 then
      raise exception 'invalid_join_code_length' using errcode='22023';
    end if;
  end if;

  return new;
end $$;

drop trigger if exists trg_companies_protect_columns on public.companies;
create trigger trg_companies_protect_columns
  before update on public.companies
  for each row execute function private.trg_companies_protect_columns();

-- =====================================================================
-- 2) [MEDIUM] Re-clip sub-centimeter street slivers inside neighborhood
--    Note: neighborhoods.boundary is NEVER modified.
-- =====================================================================
do $$
begin
  if exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='streets' and column_name='geom'
  ) and exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='neighborhoods' and column_name='boundary'
  ) then
    update public.streets s
    set geom = ST_Snap(
      ST_CollectionExtract(ST_Intersection(s.geom, nb.boundary), 2),
      nb.boundary,
      1e-7
    )
    from public.neighborhoods nb
    where s.neighborhood_id = nb.id
      and nb.boundary is not null
      and s.geom is not null
      and not ST_Covers(nb.boundary, s.geom)
      and not ST_IsEmpty(ST_CollectionExtract(ST_Intersection(s.geom, nb.boundary), 2));
  end if;
end $$;

-- =====================================================================
-- 3) [MEDIUM] Renumber any duplicate smart_code values per neighborhood
-- =====================================================================
do $$
declare
  v_nb_id uuid;
begin
  if exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='streets' and column_name='smart_code'
  ) then
    for v_nb_id in
      select distinct neighborhood_id
      from public.streets
      where smart_code is not null
      group by neighborhood_id, smart_code
      having count(*) > 1
    loop
      with ranked as (
        select
          id,
          case street_type
            when 'main' then 'M'
            when 'dirt' then 'D'
            else 'S'
          end as pfx,
          row_number() over (partition by street_type order by coalesce(length_m,0) desc, created_at asc, id asc) as rn,
          count(*) over (partition by street_type) as total_cnt
        from public.streets
        where neighborhood_id = v_nb_id
      )
      update public.streets s
      set smart_code = r.pfx || '-' || lpad(r.rn::text, greatest(2, length(r.total_cnt::text)), '0')
      from ranked r
      where s.id = r.id;
    end loop;
  end if;
end $$;
