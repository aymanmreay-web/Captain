-- 0034_fix_final_audit.sql
-- Final audit fixes from live test on ef4e05f:
-- 1) [CRITICAL] Block sender from confirming their own cash_handover even via direct UPDATE (in trigger).
-- 2) [CRITICAL] Make public.tracking_points append-only for reps/users (no UPDATE/DELETE on parent table).
-- 3) [CRITICAL] Re-clip sub-centimeter street slivers using actual column public.streets.geometry (fixes 0033's 'geom' typo).
--    Note: neighborhoods.boundary is NEVER modified.
-- 4) [MEDIUM] Enforce uniqueness of (neighborhood_id, smart_code) where smart_code is not null.

-- =====================================================================
-- 1) [CRITICAL] cash_handovers freeze trigger — block self-confirmation
-- =====================================================================
create or replace function private.trg_cash_handovers_freeze()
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

  if new.company_id is distinct from old.company_id
     or new.from_user_id is distinct from old.from_user_id
     or new.to_user_id is distinct from old.to_user_id
     or new.amount is distinct from old.amount
     or new.handover_date is distinct from old.handover_date
     or new.created_at is distinct from old.created_at then
    raise exception 'cash_handover_immutable_fields' using errcode='42501';
  end if;

  -- Prevent sender from confirming their own handover even via direct UPDATE
  if new.status = 'confirmed'
     and old.status is distinct from 'confirmed'
     and auth.uid() is not null
     and old.from_user_id = auth.uid() then
    raise exception 'cannot_confirm_own_handover' using errcode='42501';
  end if;

  return new;
end $$;

drop trigger if exists trg_cash_handovers_freeze on public.cash_handovers;
create trigger trg_cash_handovers_freeze
  before update on public.cash_handovers
  for each row execute function private.trg_cash_handovers_freeze();

-- =====================================================================
-- 2) [CRITICAL] tracking_points parent table: append-only for users
-- =====================================================================
revoke update, delete on table public.tracking_points from public, anon, authenticated;

do $$
declare
  v_pol record;
begin
  for v_pol in
    select policyname
    from pg_policies
    where schemaname = 'public'
      and tablename = 'tracking_points'
      and cmd in ('UPDATE', 'DELETE')
  loop
    execute format('drop policy if exists %I on public.tracking_points', v_pol.policyname);
  end loop;
end $$;

-- =====================================================================
-- 3) [CRITICAL] Re-clip sub-centimeter street slivers using `geometry`
--    Note: neighborhoods.boundary is NEVER modified.
-- =====================================================================
do $$
begin
  if exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='streets' and column_name='geometry'
  ) and exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='neighborhoods' and column_name='boundary'
  ) then
    update public.streets s
    set geometry = (
      select d.geom::geography
      from ST_Dump(
        ST_LineMerge(
          ST_Snap(
            ST_CollectionExtract(ST_Intersection(s.geometry::geometry, nb.boundary::geometry), 2),
            nb.boundary::geometry,
            1e-7
          )
        )
      ) as d(path, geom)
      where GeometryType(d.geom) = 'LINESTRING'
      order by ST_Length(d.geom) desc
      limit 1
    )
    from public.neighborhoods nb
    where s.neighborhood_id = nb.id
      and nb.boundary is not null
      and s.geometry is not null
      and not ST_Covers(nb.boundary::geometry, s.geometry::geometry)
      and not ST_IsEmpty(ST_CollectionExtract(ST_Intersection(s.geometry::geometry, nb.boundary::geometry), 2));
  end if;
end $$;

-- =====================================================================
-- 4) [MEDIUM] Unique smart_code per neighborhood
-- =====================================================================
create unique index if not exists streets_nb_smart_code_uidx
  on public.streets (neighborhood_id, smart_code)
  where smart_code is not null;
