import { randomUUID } from 'node:crypto';
import assert from 'node:assert/strict';

export async function testMatchingConcurrency(sql) {
  const [site, destination, product, offer, demand, item, hub, a, b] = Array.from({ length: 9 }, () => randomUUID());
  try {
    await sql(`begin;
      insert into public.producer_sites(id,organization_id,source,source_id,name,commune,latitude,longitude)
        values('${site}','bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb','CONCURRENCY','${site}','Concurrency site','Santiago',-33.4,-70.6);
      insert into public.concessionaire_sites(id,organization_id,source,source_id,name,commune,latitude,longitude)
        values('${destination}','aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa','CONCURRENCY','${destination}','Concurrency destination','Santiago',-33.4,-70.6);
      insert into public.products(id,name,unit,category) values('${product}','Concurrency ${product}','kg','Test');
      insert into public.offers(id,organization_id,product_id,quantity,price,available_from,available_until,location,created_by,producer_site_id)
        values('${offer}','bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb','${product}',1000,100,current_date,current_date+30,'Test','22222222-2222-2222-2222-222222222222','${site}');
      insert into public.demands(id,organization_id,delivery_date,delivery_location,created_by,concessionaire_site_id)
        values('${demand}','aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',((now()+interval '11 days') at time zone 'America/Santiago')::date,'Test','11111111-1111-1111-1111-111111111111','${destination}');
      insert into public.demand_items(id,demand_id,product_id,quantity) values('${item}','${demand}','${product}',2000);
      insert into public.food_hubs(id,organization_id,slug,name,commune,reference,latitude,longitude,capacity_kg)
        values('${hub}','dddddddd-dddd-dddd-dddd-dddddddddddd','${hub}','Concurrency','Santiago','Test',-33.4,-70.6,2000);
      commit;`);
    const lines = JSON.stringify([{ offerId: offer, demandItemId: item, hubId: hub, quantity: 700, unitPrice: 100, pickupSiteId: site, deliverySiteId: destination }]);
    const confirm = (request) => sql(`begin; set local role authenticated;
      select set_config('request.jwt.claims','{"sub":"55555555-5555-5555-5555-555555555555","role":"authenticated"}',true);
      select public.confirm_matching_plan('${request}','${lines}'::jsonb,now()+interval '10 days',now()+interval '11 days');
      select pg_sleep(0.5); commit;`);
    const results = await Promise.allSettled([confirm(a), confirm(b)]);
    assert.equal(results.filter((result) => result.status === 'fulfilled').length, 1, 'Only one competing plan may commit the same offer stock');
    assert.match(results.find((result) => result.status === 'rejected').reason.message, /Stock insuficiente/);
    assert.equal((await sql(`select sum(quantity_kg) from public.matching_assignments where offer_id='${offer}';`)).trim(), '700.00');
    console.log('Concurrent matching plans: stock reserved once despite enough hub capacity for both');
  } finally {
    await sql(`begin;
      delete from public.matching_assignments where offer_id='${offer}';
      delete from public.matching_plans where id in ('${a}','${b}');
      delete from public.hub_storage_allocations where food_hub_id='${hub}';
      delete from public.food_hubs where id='${hub}';
      delete from public.offers where id='${offer}';
      delete from public.demand_items where id='${item}';
      delete from public.demands where id='${demand}';
      delete from public.products where id='${product}';
      delete from public.producer_sites where id='${site}';
      delete from public.concessionaire_sites where id='${destination}';
      commit;`);
  }
}
