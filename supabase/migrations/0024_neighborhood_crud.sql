-- Captain كابتن — 0024: تعديل وحذف حي من لوحة مالك المنصة
begin;

create or replace function public.platform_update_neighborhood(
  p_neighborhood uuid,
  p_name_ar text
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
begin
  if auth.uid() is null or not private.is_platform_admin() then
    raise exception 'platform_admin_only' using errcode='42501';
  end if;
  if coalesce(btrim(p_name_ar),'') = '' then
    raise exception 'name_required' using errcode='22023';
  end if;
  update public.neighborhoods
     set name_ar = btrim(p_name_ar),
         updated_at = now()
   where id = p_neighborhood and deleted_at is null;
  if not found then
    raise exception 'neighborhood_not_found' using errcode='22023';
  end if;
  return jsonb_build_object('ok', true, 'id', p_neighborhood, 'name_ar', btrim(p_name_ar));
end $$;

create or replace function public.platform_delete_neighborhood(
  p_neighborhood uuid
)
returns jsonb
language plpgsql security definer
set search_path to 'public','private'
as $$
begin
  if auth.uid() is null or not private.is_platform_admin() then
    raise exception 'platform_admin_only' using errcode='42501';
  end if;
  -- Prevent deleting a neighborhood that still has active child neighborhoods
  if exists (select 1 from public.neighborhoods where parent_neighborhood_id = p_neighborhood and deleted_at is null) then
    raise exception 'has_child_neighborhoods' using errcode='22023';
  end if;
  update public.neighborhoods
     set deleted_at = now(),
         is_active = false,
         updated_at = now()
   where id = p_neighborhood and deleted_at is null;
  if not found then
    raise exception 'neighborhood_not_found' using errcode='22023';
  end if;
  return jsonb_build_object('ok', true, 'id', p_neighborhood);
end $$;

revoke execute on function public.platform_update_neighborhood(uuid,text) from public, anon;
grant execute on function public.platform_update_neighborhood(uuid,text) to authenticated;

revoke execute on function public.platform_delete_neighborhood(uuid) from public, anon;
grant execute on function public.platform_delete_neighborhood(uuid) to authenticated;

commit;
