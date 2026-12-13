begin;
do $$
declare demand_id uuid:=gen_random_uuid(); delivery date:=((clock_timestamp()+interval '10 days') at time zone 'America/Santiago')::date; w jsonb;
begin
  perform set_config('request.jwt.claims','{"sub":"55555555-5555-5555-5555-555555555555","role":"authenticated"}',true);
  insert into public.demands(id,organization_id,delivery_date,delivery_location,created_by)
    values(demand_id,'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',delivery,'Prueba de días','11111111-1111-1111-1111-111111111111');
  w:=public.manual_matching_day_window(demand_id,delivery-2,delivery);
  if ((w->>'arrivalAt')::timestamptz at time zone 'America/Santiago')::date<>delivery-2
    or ((w->>'departureAt')::timestamptz at time zone 'America/Santiago')::date<>delivery
    or (w->>'departureAt')::timestamptz-(w->>'arrivalAt')::timestamptz>interval '72 hours' then raise exception 'Day window invalid'; end if;
  perform public.manual_matching_day_window(demand_id,delivery,delivery);
  begin perform public.manual_matching_day_window(demand_id,delivery-3,delivery); raise exception 'Early day accepted'; exception when invalid_parameter_value then null; end;
  begin perform public.manual_matching_day_window(demand_id,delivery+1,delivery); raise exception 'Late day accepted'; exception when invalid_parameter_value then null; end;
  begin perform public.manual_matching_day_window(demand_id,delivery-1,delivery+1); raise exception 'Changed delivery accepted'; exception when invalid_parameter_value then null; end;
  begin perform public.manual_matching_day_window(demand_id,null,delivery); raise exception 'Null day accepted'; exception when invalid_parameter_value then null; end;
  perform set_config('request.jwt.claims','{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}',true);
  begin perform public.manual_matching_day_window(demand_id,delivery,delivery); raise exception 'Producer could plan'; exception when insufficient_privilege then null; end;
  begin perform public.matching_demand_labels(); raise exception 'Producer read demand directory'; exception when insufficient_privilege then null; end;
end $$;
rollback;
