"""Ejecuta migraciones y pruebas SQL originales en un clúster portable exclusivo."""

from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import socket
import subprocess
import uuid


ROOT = Path(__file__).resolve().parents[1]
EVIDENCE = ROOT / "Investigacion/integracion_sql_77e5fd0"
CODE = Path(os.environ["TEMP"]) / "memoria-foodhubsApp-2026-12-03"
COMMIT = "77e5fd0cbf6ab7c7b8de24cd2cd209af83b2736e"


def main():
    state = json.loads((EVIDENCE / "entorno.json").read_text(encoding="utf-8"))
    temporary = Path(state["directorio_temporal"]).resolve()
    if not temporary.is_relative_to(Path(os.environ["TEMP"]).resolve()) or not temporary.name.startswith("memoria-pg17-aislado-"):
        raise ValueError("El directorio no corresponde al entorno temporal creado para la Memoria.")
    pg_bin = Path(state["postgres_bin"])
    run_id = uuid.uuid4().hex
    output = EVIDENCE / "ejecuciones" / run_id
    output.mkdir(parents=True)
    data = temporary / ("data-" + run_id)
    code = EVIDENCE / "fuentes_codigo"
    environment = dict(os.environ)
    environment.update({"PATH": str(pg_bin) + os.pathsep + environment.get("PATH", ""),
                        "LC_ALL": "C", "PGCLIENTENCODING": "UTF8"})
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        port = listener.getsockname()[1]
    record = {"commit": COMMIT, "run_id": run_id, "inicio_utc": datetime.now(timezone.utc).isoformat(),
              "directorio_datos": str(data), "host": "127.0.0.1", "puerto": port,
              "base": "postgres", "alcance": "PostgreSQL/PostGIS con auxiliares auth para fixtures; sin API o servidor Auth",
              "migraciones": [], "semillas": [], "servidor_detenido": False, "estado": "Preparación"}
    running = False

    def save():
        (output / "registro.json").write_text(json.dumps(record, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    def command(args, label, stdin=None, timeout=90, check=True):
        stdout_path, stderr_path = output / (label + ".stdout.log"), output / (label + ".stderr.log")
        # pg_ctl puede dejar handles de tuberías heredados en Windows. Los archivos
        # evitan esperar EOF del servidor después de que pg_ctl ya haya terminado.
        with stdout_path.open("wb") as stdout, stderr_path.open("wb") as stderr:
            result = subprocess.run([str(a) for a in args], input=stdin, stdout=stdout, stderr=stderr,
                                    env=environment, timeout=timeout, creationflags=subprocess.CREATE_NO_WINDOW)
        result.stdout, result.stderr = stdout_path.read_bytes(), stderr_path.read_bytes()
        if check and result.returncode:
            raise RuntimeError(f"Falló {label}: " + result.stderr.decode("utf-8", errors="replace")[-1600:])
        return result

    psql_args = [pg_bin / "psql.exe", "-X", "-h", "127.0.0.1", "-p", str(port),
                 "-U", "postgres", "-d", "postgres", "-v", "ON_ERROR_STOP=1"]
    try:
        command([pg_bin / "initdb.exe", "-D", data, "-U", "postgres", "--encoding=UTF8",
                 "--no-locale", "--auth=trust"], "01_initdb")
        (data / "memoria_fixture.txt").write_text(run_id, encoding="ascii")
        command([pg_bin / "pg_ctl.exe", "-D", data, "-l", data / "servidor.log", "-w", "start",
                 "-o", f"-h 127.0.0.1 -p {port} -c timezone=UTC"], "02_inicio")
        running = True
        print(json.dumps({"run_id": run_id, "servidor": "iniciado", "puerto": port}), flush=True)

        # Esquema de soporte de fixtures, no un despliegue de Supabase Auth.
        source = (EVIDENCE / "fuentes_instalacion/supabase_schema17.sql").read_text(encoding="utf-8")
        users = re.search(r"CREATE TABLE auth\.users \(.*?\n\);", source, re.S)
        if not users:
            raise ValueError("No se encontró la definición pública de auth.users.")
        bootstrap = """create role anon nologin;
create role authenticated nologin;
create role service_role nologin bypassrls;
create schema auth;
grant usage on schema public, auth to anon, authenticated, service_role;
alter default privileges for role postgres in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges for role postgres in schema public grant all on sequences to anon, authenticated, service_role;
""" + users.group(0) + """
alter table auth.users add primary key(id);
alter table auth.users add column email_confirmed_at timestamptz;
alter table auth.users add column email_change_token_new varchar(255);
alter table auth.users add column phone_change varchar(255);
create table auth.identities (
  id uuid primary key, user_id uuid not null references auth.users(id) on delete cascade,
  identity_data jsonb, provider text, provider_id text, created_at timestamptz, updated_at timestamptz,
  unique(provider_id, provider)
);
"""
        for name in ["20220224000811_update_auth_functions.up.sql", "20220531120530_add_auth_jwt_function.up.sql"]:
            definition = (EVIDENCE / "fuentes_instalacion" / name).read_text(encoding="utf-8")
            bootstrap += definition.replace('{{ index .Options "Namespace" }}', "auth") + "\n"
        bootstrap_path = output / "bootstrap_auth_fixture.sql"
        bootstrap_path.write_text(bootstrap, encoding="utf-8")
        command(psql_args + ["-f", bootstrap_path], "03_bootstrap")
        for index, migration in enumerate(sorted((code / "supabase/migrations").glob("*.sql"))):
            command(psql_args + ["--single-transaction", "-f", migration], f"migracion_{index+1:02d}")
            record["migraciones"].append({"archivo": migration.name, "resultado": "PASS",
                                          "sha256": hashlib.sha256(migration.read_bytes()).hexdigest()})
        print(json.dumps({"migraciones_aplicadas": len(record["migraciones"])}), flush=True)
        for index, name in enumerate(["seed.sql", "seeds/platform-admin.sql", "seeds/food-hubs.sql"]):
            command(psql_args + ["-f", code / "supabase" / name], f"semilla_{index+1:02d}")
            record["semillas"].append({"archivo": name, "resultado": "PASS"})
        version = command(psql_args + ["-At", "-c", "select version(); select postgis_full_version();"], "04_versiones")
        record["versiones"] = version.stdout.decode("utf-8", errors="replace").splitlines()
        capacity_sql = """with w as (
          select now()+interval '2 days' as arrival, now()+interval '3 days' as departure
        ) select jsonb_build_object('arrivalAt',w.arrival,'departureAt',w.departure,
          'hubs',(select jsonb_agg(jsonb_build_object('id',h.id,'capacityKg',h.capacity_kg,
            'availableKg',h.capacity_kg-private.hub_storage_peak(h.id,w.arrival,w.departure)) order by h.id)
            from public.food_hubs h)) from w;"""
        capacity_result = command(psql_args + ["-At", "-c", capacity_sql], "04_contraste_cupos")
        capacities = json.loads(capacity_result.stdout)
        expected_input = json.loads((ROOT / "Investigacion/evaluacion_matching_77e5fd0/entradas.json").read_text(encoding="utf-8"))
        expected = {h["id"]: h["availableKg"] for h in expected_input["snapshot"]["hubs"]}
        observed = {h["id"]: h["availableKg"] for h in capacities["hubs"]}
        if expected != observed:
            raise ValueError("Los cupos reconstruidos no coinciden con el cálculo SQL de la condición equivalente.")
        capacities["nota"] = "Ventana SQL relativa al reloj del servidor: +2 a +3 días; reproduce reserva vencida y lote recibido sin despacho. No sustituye el reloj fijo de la evaluación geométrica."
        capacities["coincide_con_reconstruccion"] = True
        (output / "contraste_cupos.json").write_text(json.dumps(capacities, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        record["contraste_cupos"] = {"hubs": len(observed), "coinciden": True}

        # Único cambio del ejecutor original: transporte psql local en lugar de docker exec.
        runtime = output / "runtime"
        for name in ["scripts/test-hub-storage.mjs", "scripts/test-matching-concurrency.mjs"]:
            original = subprocess.run(["git", "-C", str(CODE), "show", f"{COMMIT}:{name}"],
                                      check=True, capture_output=True).stdout
            target = runtime / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(original)
            (output / (Path(name).name + ".original")).write_bytes(original)
        test_root = runtime / "supabase/tests"
        test_root.mkdir(parents=True)
        for path in (code / "supabase/tests").glob("*.sql"):
            (test_root / path.name).write_bytes(path.read_bytes())
        wrapper = runtime / "scripts/test-hub-storage.mjs"
        text = wrapper.read_text(encoding="utf-8")
        old = "const process = spawn('docker', [\n      'exec',\n      '-i',\n      'supabase_db_food-hubs-local',\n      'psql',"
        new = "const process = spawn(" + json.dumps(str(pg_bin / "psql.exe")) + ", [\n      '-h', '127.0.0.1', '-p', '" + str(port) + "',"
        if text.count(old) != 1:
            raise ValueError("El ejecutor original cambió; no se adapta silenciosamente.")
        wrapper.write_text(text.replace(old, new), encoding="utf-8")
        record["adaptacion_ejecutor"] = {"cambio": "Solo comando de transporte a la base temporal",
                                          "archivo": "scripts/test-hub-storage.mjs",
                                          "sha256_adaptado": hashlib.sha256(wrapper.read_bytes()).hexdigest()}
        tests = command(["node.exe", wrapper], "05_pruebas_originales", timeout=120)
        record["salida_pruebas"] = tests.stdout.decode("utf-8", errors="replace").splitlines()
        record["estado"] = "PASS"
        print(json.dumps({"estado": record["estado"], "salida_pruebas": record["salida_pruebas"]}), flush=True)
    except Exception as error:
        record["estado"] = "FAIL"
        record["error"] = str(error)
        print(json.dumps({"estado": "FAIL", "error": str(error)}), flush=True)
    finally:
        if running or (data / "postmaster.pid").exists():
            marker = (data / "memoria_fixture.txt").read_text(encoding="ascii")
            if marker != run_id:
                raise RuntimeError("El marcador de propiedad de la base no coincide.")
            stop = command([pg_bin / "pg_ctl.exe", "-D", data, "-w", "stop", "-m", "fast"],
                           "06_detencion", check=False)
            record["servidor_detenido"] = stop.returncode == 0
        record["fin_utc"] = datetime.now(timezone.utc).isoformat()
        save()
        (EVIDENCE / "ultima_ejecucion.json").write_text(json.dumps({"run_id": run_id, "registro": str(output / "registro.json"),
                                                                   "estado": record["estado"]}, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    if record["estado"] != "PASS" or not record["servidor_detenido"]:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
