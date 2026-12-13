"""Extrae herramientas verificadas y conserva las DLL base de PostgreSQL necesarias."""

import hashlib
import json
import os
from pathlib import Path
import zipfile


ROOT = Path(__file__).resolve().parents[1]
EVIDENCE = ROOT / "Investigacion/integracion_sql_77e5fd0"
PREFER_POSTGRES = {"bin/libcrypto-3-x64.dll", "bin/libssl-3-x64.dll", "bin/libcurl.dll"}


def main():
    state = json.loads((EVIDENCE / "entorno.json").read_text(encoding="utf-8"))
    temporary = Path(state["directorio_temporal"]).resolve()
    if not temporary.is_relative_to(Path(os.environ["TEMP"]).resolve()) or not temporary.name.startswith("memoria-pg17-aislado-"):
        raise ValueError("El directorio no corresponde al entorno temporal de la Memoria.")
    if list(temporary.glob("data-*/postmaster.pid")):
        raise ValueError("No extraer herramientas sobre un servidor de pruebas activo.")
    destination = temporary / "pgsql"
    destination.mkdir(exist_ok=True)
    count, skipped = 0, []
    for package in state["paquetes"]:
        archive_path = Path(package["archivo"])
        digest = hashlib.file_digest(archive_path.open("rb"), "sha256").hexdigest()
        if digest != package["sha256"]:
            raise ValueError("El archivo descargado cambió respecto del manifiesto.")
        with zipfile.ZipFile(archive_path) as archive:
            for member in archive.infolist():
                parts = Path(member.filename.replace("\\", "/")).parts
                if len(parts) < 2 or parts[1] not in {"bin", "lib", "share", "server_license.txt", "commandlinetools_3rd_party_licenses.txt"}:
                    continue
                relative = Path(*parts[1:])
                target = (destination / relative).resolve()
                if not target.is_relative_to(destination.resolve()):
                    raise ValueError("Ruta ZIP fuera de la carpeta temporal.")
                if package["paquete"] == "postgis" and relative.as_posix() in PREFER_POSTGRES:
                    skipped.append(relative.as_posix())
                    continue
                if member.is_dir():
                    target.mkdir(parents=True, exist_ok=True)
                else:
                    target.parent.mkdir(parents=True, exist_ok=True)
                    target.write_bytes(archive.read(member))
                    count += 1
    state.update({"postgres_bin": str(destination / "bin"), "archivos_extraidos": count,
                  "estado": "Herramientas extraídas; no inicia servidores",
                  "bibliotecas_conservadas_desde_postgresql": skipped})
    (EVIDENCE / "entorno.json").write_text(json.dumps(state, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"archivos": count, "bibliotecas_base_conservadas": skipped}))


if __name__ == "__main__":
    main()
