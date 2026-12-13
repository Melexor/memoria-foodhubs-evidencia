// Explicit local data preparation. No stock reservations or automatic confirmations.
import { readFile } from 'node:fs/promises';
import { execFileSync } from 'node:child_process';
import { demoDemandId } from './lib/demo-demand-id.mjs';

const cases = JSON.parse(await readFile(new URL('../datasets/demo/matching-demands.json', import.meta.url), 'utf8'));
const q = (value) => `'${String(value).replaceAll("'", "''")}'`;
if (new Set(cases.map((row) => row.key)).size !== cases.length) throw new Error('Hay escenarios duplicados.');
const statements = ['begin;'];
for (const scenario of cases) {
  if (!scenario.items.length || scenario.items.some((item) => !item.product || !Number.isFinite(item.quantity) || item.quantity <= 0)) throw new Error('Escenario de demanda inválido.');
  const id = demoDemandId(scenario.key);
  statements.push(`do $$ declare site public.concessionaire_sites; actor uuid; product uuid; begin
    select * into site from public.concessionaire_sites where source='PAE_RM_ANEXO13' and source_id=${q(scenario.warehouse)};
    if not found or site.organization_id is null then raise exception 'Bodega PAE no vinculada: %',${q(scenario.warehouse)}; end if;
    select p.id into actor from public.profiles p join auth.users u on u.id=p.id
      where p.organization_id=site.organization_id and p.platform_role='USER'
      and u.raw_app_meta_data->>'pae_demo'='true' order by p.id limit 1;
    if actor is null then raise exception 'Prepara las cuentas con npm run seed:pae-accounts'; end if;
    if exists(select 1 from public.demands where id=${q(id)}) then
      if not exists(select 1 from public.demands where id=${q(id)} and organization_id=site.organization_id
        and concessionaire_site_id=site.id and is_synthetic) then raise exception 'ID de escenario ocupado por otra demanda'; end if;
    else
      insert into public.demands(id,organization_id,created_by,concessionaire_site_id,is_synthetic,delivery_date,delivery_location,status)
        values(${q(id)},site.organization_id,actor,site.id,true,
          (clock_timestamp() at time zone 'America/Santiago')::date+4,site.name || ' · ' || site.commune,'OPEN');
      ${scenario.items.map((item) => `select id into product from public.products where name=${q(item.product)} and unit='kg';
        if product is null then raise exception 'Producto ausente: %',${q(item.product)}; end if;
        insert into public.demand_items(id,demand_id,product_id,quantity)
          values(${q(demoDemandId(`${scenario.key}:item:${item.product}`))},${q(id)},product,${item.quantity});`).join('\n')}
    end if;
    end $$;`);
}
statements.push('commit;');
const sql = (input) => execFileSync('docker', ['exec', '-i', 'supabase_db_food-hubs-local', 'psql', '-X', '-qAt', '-U', 'postgres', '-d', 'postgres', '-v', 'ON_ERROR_STOP=1'], { input, encoding: 'utf8' }).trim();
sql(statements.join('\n'));
const rows = JSON.parse(sql(`select jsonb_agg(jsonb_build_object('id',d.id,'date',d.delivery_date,'company',o.name,'warehouse',s.source_id))
  from public.demands d join public.organizations o on o.id=d.organization_id
    join public.concessionaire_sites s on s.id=d.concessionaire_site_id where d.id in (${cases.map((row) => q(demoDemandId(row.key))).join(',')});`));
for (const scenario of cases) {
  const row = rows.find((row) => row.id === demoDemandId(scenario.key));
  console.log(`${scenario.name} | ${row.company} | ${row.warehouse} | entrega ${row.date} | ${row.id.slice(0, 8)}`);
}
console.log('5 demandas demo preparadas. Repetir no duplica ni modifica demandas existentes. No se reservó stock ni espacio.');
