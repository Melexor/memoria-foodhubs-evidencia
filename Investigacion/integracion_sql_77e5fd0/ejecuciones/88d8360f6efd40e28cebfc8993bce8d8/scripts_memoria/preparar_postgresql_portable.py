"""Descarga herramientas oficiales de PostgreSQL/PostGIS en una carpeta temporal nueva."""

import concurrent.futures
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import tempfile
from urllib.request import Request, urlopen
import uuid
import zipfile


ROOT = Path(__file__).resolve().parents[1]
EVIDENCE = ROOT / "Investigacion/integracion_sql_77e5fd0"
PACKAGES = {
    "postgresql": "https://get.enterprisedb.com/postgresql/postgresql-17.12-4-windows-x64-binaries.zip",
    "postgis": "https://download-cache.osgeo.org/postgis/windows/pg17/postgis-bundle-pg17-3.7.0x64.zip",
}


def download(item, target):
    name, url = item
    checksum_url = url + (".sha256" if name == "postgresql" else ".md5")
    with urlopen(Request(checksum_url, headers={"User-Agent": "MemoriaUTFSM/1.0"}), timeout=30) as response:
        checksum = response.read().decode("utf-8").strip()
    (EVIDENCE / "fuentes_instalacion" / (name + ".checksum")).write_text(checksum + "\n", encoding="utf-8")
    path = target / Path(url).name
    sha256, md5, size = hashlib.sha256(), hashlib.md5(), 0
    with urlopen(Request(url, headers={"User-Agent": "MemoriaUTFSM/1.0"}), timeout=40) as response, path.open("wb") as handle:
        length = int(response.headers.get("Content-Length", "0"))
        milestone = 0
        while block := response.read(1024 * 1024):
            handle.write(block)
            sha256.update(block)
            md5.update(block)
            size += len(block)
            if size // (50 * 1024 * 1024) > milestone:
                milestone = size // (50 * 1024 * 1024)
                print(json.dumps({"paquete": name, "bytes": size, "total": length}), flush=True)
    expected = checksum.split()[0].lower()
    observed = sha256.hexdigest() if name == "postgresql" else md5.hexdigest()
    if expected != observed or length and size != length:
        raise ValueError(f"Integridad de descarga incorrecta: {name}")
    with zipfile.ZipFile(path) as archive:
        names = archive.namelist()
    print(json.dumps({"paquete": name, "descarga": "OK", "bytes": size}), flush=True)
    return {"paquete": name, "url": url, "archivo": str(path), "bytes": size,
            "sha256": sha256.hexdigest(), "md5": md5.hexdigest(), "checksum_url": checksum_url,
            "checksum_publicado": checksum, "checksum_coincide": True,
            "primeras_entradas_zip": names[:20], "entradas_zip": len(names)}


def main():
    EVIDENCE.mkdir(parents=True, exist_ok=True)
    (EVIDENCE / "fuentes_instalacion").mkdir(exist_ok=True)
    target = Path(tempfile.gettempdir()) / ("memoria-pg17-aislado-" + uuid.uuid4().hex)
    target.mkdir()
    state = {"directorio_temporal": str(target), "estado": "Descargando herramientas; sin servidor iniciado",
             "inicio_utc": datetime.now(timezone.utc).isoformat(), "paquetes": []}
    (EVIDENCE / "entorno.json").write_text(json.dumps(state, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"directorio_temporal": str(target)}), flush=True)
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        jobs = [pool.submit(download, item, target) for item in PACKAGES.items()]
        results = [job.result() for job in jobs]
    state.update({"estado": "Descargas verificadas; sin extracción o servidor", "paquetes": results})
    (EVIDENCE / "entorno.json").write_text(json.dumps(state, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"estado": state["estado"], "directorio_temporal": str(target)}), flush=True)


if __name__ == "__main__":
    main()
