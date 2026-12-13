-- Read-only catalog for the territorial explorer; no routing or stock operations.
create function public.network_actor_directory() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
  if not private.is_matching_admin() then raise exception 'Acceso exclusivo para administración' using errcode='42501'; end if;
  return jsonb_build_object(
    'producers',coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'name',s.name,'commune',s.commune,
      'latitude',s.latitude,'longitude',s.longitude,'organizationName',o.name,
      'products',coalesce(s.source_record->'especies','[]'::jsonb),'synthetic',s.is_synthetic_assignment)
      order by s.commune,s.name,s.id) from public.producer_sites s left join public.organizations o on o.id=s.organization_id),'[]'::jsonb),
    'warehouses',coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'name',s.name,'commune',s.commune,
      'latitude',s.latitude,'longitude',s.longitude,'organizationName',o.name,'organizationId',s.organization_id,
      'address',s.source_record->>'direccion','sourceObjectId',s.source_record->>'objectid','synthetic',s.is_synthetic_assignment)
      order by o.name,s.commune,s.id) from public.concessionaire_sites s left join public.organizations o on o.id=s.organization_id),'[]'::jsonb)
  );
end $$;
revoke all on function public.network_actor_directory() from public,anon,service_role;
grant execute on function public.network_actor_directory() to authenticated;
