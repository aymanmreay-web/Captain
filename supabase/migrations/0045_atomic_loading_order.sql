begin;
-- طلبية التحميل وبنودها في معاملة خادمية واحدة ذرية
create or replace function public.create_loading_order(p_order jsonb, p_items jsonb)
returns jsonb language plpgsql security definer set search_path to 'public','private' as $$
declare
  v_uid uuid := auth.uid(); v_company uuid := private.current_company_id();
  v_id uuid := coalesce((p_order->>'id')::uuid, private.uuid_v7());
  v_rep uuid := (p_order->>'representative_id')::uuid;
  v_vehicle uuid := (p_order->>'vehicle_id')::uuid;
  v_warehouse uuid := (p_order->>'warehouse_id')::uuid;
  it jsonb;
begin
  if v_uid is null or v_company is null then
    raise exception 'not_authenticated' using errcode='42501'; end if;
  if v_rep is null or v_vehicle is null or v_warehouse is null then
    raise exception 'loading_order_incomplete' using errcode='22023'; end if;
  if not (private.is_manager() or v_rep = v_uid
          or v_rep in (select private.supervisor_team_ids())) then
    raise exception 'loading_order_forbidden' using errcode='42501'; end if;
  if not exists (select 1 from public.vehicles
                  where id=v_vehicle and company_id=v_company and deleted_at is null)
     or not exists (select 1 from public.warehouses
                  where id=v_warehouse and company_id=v_company and deleted_at is null)
     or not exists (select 1 from public.profiles
                  where id=v_rep and company_id=v_company) then
    raise exception 'loading_order_incomplete' using errcode='22023'; end if;
  if exists (select 1 from public.loading_orders
              where id=v_id and company_id=v_company) then
    return jsonb_build_object('id',v_id,'idempotent_replay',true); end if;
  insert into public.loading_orders(id,company_id,representative_id,vehicle_id,warehouse_id,status,client_uuid)
  values (v_id,v_company,v_rep,v_vehicle,v_warehouse,
          coalesce(p_order->>'status','requested'),v_id);
  for it in select value from jsonb_array_elements(coalesce(p_items,'[]'::jsonb)) loop
    insert into public.loading_order_items(company_id,loading_order_id,item_id,unit_id,requested_quantity)
    values (v_company,v_id,(it->>'item_id')::uuid,(it->>'unit_id')::uuid,
            (it->>'requested_quantity')::numeric)
    on conflict (loading_order_id,item_id) do nothing;
  end loop;
  return jsonb_build_object('id',v_id,'idempotent_replay',false);
end $$;
revoke execute on function public.create_loading_order(jsonb,jsonb) from public, anon;
grant execute on function public.create_loading_order(jsonb,jsonb) to authenticated;
commit;
