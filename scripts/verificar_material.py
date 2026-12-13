"""Comprueba los archivos de la entrega contra MANIFIESTO.json, sin modificarlos."""

import hashlib
import json
from pathlib import Path
import sys


ROOT = Path(__file__).resolve().parents[1]


def main():
    manifest = json.loads((ROOT / "MANIFIESTO.json").read_text(encoding="utf-8"))
    failures = []
    for row in manifest["archivos"]:
        path = (ROOT / row["ruta"]).resolve()
        if not path.is_relative_to(ROOT):
            failures.append({"ruta": row["ruta"], "motivo": "Ruta fuera del repositorio"})
            continue
        if not path.is_file():
            failures.append({"ruta": row["ruta"], "motivo": "Archivo ausente"})
            continue
        content = path.read_bytes()
        if len(content) != row["bytes"] or hashlib.sha256(content).hexdigest() != row["sha256"]:
            failures.append({"ruta": row["ruta"], "motivo": "Contenido distinto"})
    print(json.dumps({"archivos_comprobados": len(manifest["archivos"]),
                      "resultado": "PASS" if not failures else "FAIL",
                      "diferencias": failures}, ensure_ascii=False, indent=2))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
