begin;
do $$
declare directory jsonb;
begin
  if has_function_privilege('anon','public.network_actor_directory()','execute') or has_function_privilege('service_role','public.network_actor_directory()','execute') then
    raise exception 'Unexpected directory permission';
  end if;
  perform set_config('request.jwt.claims','{"sub":"55555555-5555-5555-5555-555555555555","role":"authenticated"}',true);
  directory:=public.network_actor_directory();
  if jsonb_typeof(directory->'producers')<>'array' or jsonb_typeof(directory->'warehouses')<>'array' then raise exception 'Invalid directory'; end if;
  if exists(select 1 from jsonb_array_elements(directory->'producers') actor where actor->>'latitude' is null or actor->>'longitude' is null or actor->>'id' is null) then raise exception 'Missing geographic identity'; end if;
  perform set_config('request.jwt.claims','{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}',true);
  begin perform public.network_actor_directory(); raise exception 'Producer accessed global directory'; exception when insufficient_privilege then null; end;
  perform set_config('request.jwt.claims','{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}',true);
  begin perform public.network_actor_directory(); raise exception 'Buyer accessed global directory'; exception when insufficient_privilege then null; end;
end $$;
rollback;
