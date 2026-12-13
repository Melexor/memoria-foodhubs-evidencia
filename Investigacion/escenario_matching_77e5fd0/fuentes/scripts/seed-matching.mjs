// Explicit local pilot loader. No resets; only the authorized demo commune links are updated.
import { readFile } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { pilotProducer } from './lib/pilot-producer.mjs';

const parcels = JSON.parse(await readFile(new URL('../datasets/ciren/productores_ciren_rm_40.json', import.meta.url), 'utf8'));
// Real PAE locations are imported by migration with their own organization.
// Never attach them to the demo buyer or manufacture demand on their behalf.
const destinations = JSON.parse(await readFile(new URL('../datasets/concessionaires/concesionarias_rm.json', import.meta.url), 'utf8')).filter((row) => row.es_sintetico);
const fruits = {
  NARANJO: 'Naranja', 'CIRUELO EUROPEO': 'Ciruela', CEREZO: 'Cereza', NOGAL: 'Nuez',
  NECTARINO: 'Nectarín', 'VID DE MESA': 'Uva de mesa', PALTO: 'Palta', LIMONERO: 'Limón',
  'DURAZNERO CONSUMO FRESCO': 'Durazno',
};
for (const row of [...parcels, ...destinations]) {
  if (!Number.isSafeInteger(row.objectid) || row.objectid <= 0 ||
    !Number.isFinite(row.lat) || !Number.isFinite(row.lon) ||
    Math.abs(row.lat) > 90 || Math.abs(row.lon) > 180 ||
    typeof row.comuna !== 'string' || !row.comuna.trim()) {
    throw new Error('Dataset inválido: revisa ID, comuna y coordenadas WGS84.');
  }
}
if (new Set(parcels.map((row) => row.objectid)).size !== parcels.length ||
  new Set(destinations.map((row) => row.objectid)).size !== destinations.length) {
  throw new Error('Hay identificadores duplicados en un dataset.');
}
const id = (key) => {
  const hash = createHash('sha256').update(`foodhubs-pilot-v1:${key}`).digest('hex');
  return `${hash.slice(0, 8)}-${hash.slice(8, 12)}-4${hash.slice(13, 16)}-a${hash.slice(17, 20)}-${hash.slice(20, 32)}`;
};
const q = (value) => `'${String(value).replaceAll("'", "''")}'`;
const buyerOrg = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
const buyer = '11111111-1111-1111-1111-111111111111';
const statements = ['begin;'];
// Availability is synthetic even when the botanical species comes from CIREN.
for (const [species, name] of Object.entries(fruits)) {
  statements.push(`insert into public.products(id,name,unit,category) values(${q(id(`product:${species}`))},${q(name)},'kg','Frutas') on conflict do nothing;`);
}
for (const [index, parcel] of [...parcels].sort((a, b) => a.objectid - b.objectid).entries()) {
  const siteId = id(`parcel:${parcel.objectid}`);
  const producer = pilotProducer(parcel.comuna);
  const organization = producer?.organization;
  statements.push(`insert into public.producer_sites(id,organization_id,source,source_id,name,commune,latitude,longitude,source_record,is_synthetic_assignment)
    values(${q(siteId)},${organization ? q(organization) : 'null'},'CIREN_RM_2025',${q(parcel.objectid)},${q(`Predio CIREN #${parcel.objectid}`)},${q(parcel.comuna)},${parcel.lat},${parcel.lon},${q(JSON.stringify(parcel))}::jsonb,${Boolean(producer)}) on conflict do nothing;`);
  if (!producer) continue;
  const species = parcel.especies[0];
  if (!Object.hasOwn(fruits, species)) throw new Error(`Define una correspondencia explícita para la especie ${species}`);
  statements.push(`insert into public.offers(id,organization_id,product_id,quantity,price,available_from,available_until,location,created_by,producer_site_id,is_synthetic)
    select ${q(id(`offer:${parcel.objectid}`))},${q(organization)},p.id,${250 + (index % 5) * 100},${450 + (index % 7) * 90},
      (now() at time zone 'America/Santiago')::date,(now() at time zone 'America/Santiago')::date + 60,${q(parcel.comuna)},${q(producer.actor)},s.id,true
    from public.products p join public.producer_sites s on s.source = 'CIREN_RM_2025' and s.source_id = ${q(parcel.objectid)}
    where p.name = ${q(fruits[species])} on conflict(id) do nothing;`);
}
for (const [index, destination] of destinations.entries()) {
  const siteId = id(`destination:${destination.objectid}`);
  statements.push(`insert into public.concessionaire_sites(id,organization_id,source,source_id,name,commune,latitude,longitude,source_record,is_synthetic_assignment)
    values(${q(siteId)},${q(buyerOrg)},'CONCESSIONAIRES_RM_V1',${q(destination.objectid)},${q(destination.nombre)},${q(destination.comuna)},${destination.lat},${destination.lon},${q(JSON.stringify(destination))}::jsonb,true) on conflict do nothing;`);
  const demandId = id(`demand:${destination.objectid}`);
  // All three requests share one delivery date, 14-20 days ahead, on Monday.
  statements.push(`insert into public.demands(id,organization_id,delivery_date,delivery_location,created_by,concessionaire_site_id,is_synthetic)
    select ${q(demandId)},${q(buyerOrg)},
      (now() at time zone 'America/Santiago')::date + 14 + ((8 - extract(isodow from (now() at time zone 'America/Santiago')::date)::integer) % 7),
      ${q(destination.nombre)},${q(buyer)},s.id,true from public.concessionaire_sites s
      where s.source = 'CONCESSIONAIRES_RM_V1' and s.source_id = ${q(destination.objectid)} on conflict(id) do nothing;`);
  for (const [species, name] of Object.entries(fruits)) {
    statements.push(`insert into public.demand_items(id,demand_id,product_id,quantity)
      select ${q(id(`item:${destination.objectid}:${species}`))},${q(demandId)},id,${400 + index * 150}
      from public.products where name = ${q(name)} on conflict(id) do nothing;`);
  }
}
// Also resolve legacy seed offers on a fresh DB where migrations ran before this import.
statements.push(await readFile(new URL('../supabase/migrations/20261027000000_demo_commune_assignment.sql', import.meta.url), 'utf8'));
statements.push('commit;');
execFileSync('docker', ['exec', '-i', 'supabase_db_food-hubs-local', 'psql', '-X', '-q', '-U', 'postgres', '-d', 'postgres', '-v', 'ON_ERROR_STOP=1'],
  { input: statements.join('\n'), stdio: ['pipe', 'pipe', 'pipe'] });
console.log(`Piloto cargado: ${parcels.length} predios; ofertas demo para ${parcels.filter((row) => pilotProducer(row.comuna)).length} predios de Paine/Melipilla; ${destinations.length} bodegas/demandas sintéticas. Registros existentes preservados.`);
