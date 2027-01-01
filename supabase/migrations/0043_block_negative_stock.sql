begin;
alter table public.company_settings add column if not exists block_negative_stock boolean not null default false;

create or replace function public.set_block_negative_stock(p_on boolean)
returns boolean language plpgsql security definer set search_path to 'public','private' as $$
begin
  if not private.is_manager() then raise exception 'manager_only' using errcode='42501'; end if;
  update public.company_settings set block_negative_stock=p_on where company_id=private.current_company_id();
  return p_on;
end $$;
revoke execute on function public.set_block_negative_stock(boolean) from public, anon;
grant execute on function public.set_block_negative_stock(boolean) to authenticated;

-- العمود يغيّره مدير الشركة فقط حتى مع صلاحية تعديل الإعدادات
create or replace function private.guard_stock_setting() returns trigger
language plpgsql security definer set search_path to 'public','private' as $$
begin
  if new.block_negative_stock is distinct from old.block_negative_stock
     and auth.uid() is not null and not private.is_manager() then
    raise exception 'manager_only' using errcode='42501'; end if;
  return new;
end $$;
drop trigger if exists trg_guard_stock_setting on public.company_settings;
create trigger trg_guard_stock_setting before update on public.company_settings
  for each row execute function private.guard_stock_setting();

create or replace function private.check_stock() returns trigger
language plpgsql security definer set search_path to 'public','private' as $$
declare v_have numeric;
begin
  if new.quantity >= 0 or not exists (select 1 from public.company_settings
       where company_id=new.company_id and block_negative_stock) then return new; end if;
  perform pg_advisory_xact_lock(hashtextextended(
    concat(new.company_id,new.item_id,new.location_type,new.warehouse_id,new.vehicle_id),0));
  select coalesce(sum(quantity),0) into v_have from public.inventory_movements
   where company_id=new.company_id and item_id=new.item_id and location_type=new.location_type
     and warehouse_id is not distinct from new.warehouse_id
     and vehicle_id is not distinct from new.vehicle_id;
  if v_have + new.quantity < 0 then
    raise exception 'insufficient_stock' using errcode='22023'; end if;
  return new;
end $$;
drop trigger if exists trg_check_stock on public.inventory_movements;
create trigger trg_check_stock before insert on public.inventory_movements
  for each row execute function private.check_stock();
commit;
