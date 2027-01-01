begin;
create or replace function private.ensure_rep_vehicle() returns trigger
language plpgsql security definer set search_path to 'public','private' as $$
declare v_wh uuid;
begin
  if new.deleted_at is not null or not exists
     (select 1 from public.roles where id=new.role_id and code='representative') then return new; end if;
  select id into v_wh from public.warehouses where company_id=new.company_id and deleted_at is null
   order by is_main desc, created_at limit 1;
  if v_wh is null then
    insert into public.warehouses(company_id,name_ar,is_main) values (new.company_id,'المستودع الرئيسي',true)
    returning id into v_wh;
  end if;
  if not exists (select 1 from public.vehicles where representative_id=new.id and deleted_at is null) then
    insert into public.vehicles(company_id,name_ar,representative_id,warehouse_id)
    values (new.company_id,'سيارة '||new.full_name,new.id,v_wh);
  end if;
  return new;
end $$;
drop trigger if exists trg_rep_vehicle on public.profiles;
create trigger trg_rep_vehicle after insert or update of role_id on public.profiles
  for each row execute function private.ensure_rep_vehicle();
-- المندوبون الحاليون
update public.profiles set role_id=role_id where deleted_at is null;
commit;
