"""Recupera el código archivado y sus dependencias para medir el servicio de matching."""

import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import uuid


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "Investigacion/evaluacion_matching_77e5fd0/ejecucion_geometrica"
OUTPUT = ROOT / "Investigacion/rendimiento_matching_2026-12-11"


def main():
    reference = json.loads((SOURCE / "resultados_matching.json").read_text(encoding="utf-8"))
    OUTPUT.mkdir(exist_ok=True)
    metadata = OUTPUT / "preparacion_runtime.json"
    if metadata.exists():
        previous = json.loads(metadata.read_text(encoding="utf-8"))
        target = Path(previous["codigo"])
        if (target / "node_modules/tsx/dist/cli.mjs").exists() and all(
            (target / row["archivo"]).exists()
            and hashlib.sha256((target / row["archivo"]).read_bytes()).hexdigest() == row["sha256"]
            for row in reference["sourceFiles"]
        ):
            print(json.dumps({"codigo": str(target), "estado": "Reutilizado; fuentes verificadas"}))
            return
    target = Path(tempfile.gettempdir()) / ("memoria-rendimiento-77e5fd0-" + uuid.uuid4().hex)
    target.mkdir()
    for row in reference["sourceFiles"]:
        content = (SOURCE / "fuentes_runtime" / row["archivo"]).read_bytes()
        if hashlib.sha256(content).hexdigest() != row["sha256"]:
            raise ValueError("Fuente archivada modificada: " + row["archivo"])
        path = target / row["archivo"]
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content)
    npm = shutil.which("npm.cmd")
    if not npm:
        raise RuntimeError("No se encontró npm.cmd en el entorno Windows.")
    npm_cli = Path(npm).parent / "node_modules/npm/bin/npm-cli.js"
    if not npm_cli.exists():
        raise RuntimeError("No se encontró el punto de entrada de npm junto a su comando.")
    with (OUTPUT / "instalacion.log").open("wb") as log:
        result = subprocess.run(["node.exe", str(npm_cli), "ci", "--ignore-scripts", "--no-audit", "--no-fund"],
                                cwd=target, stdout=log, stderr=subprocess.STDOUT,
                                creationflags=subprocess.CREATE_NO_WINDOW, timeout=300)
    if result.returncode:
        raise RuntimeError("La instalación no terminó correctamente; consultar instalacion.log.")
    metadata.write_text(json.dumps({"commit": reference["commit"], "codigo": str(target),
        "origen": "Copias de ejecución preservadas del experimento geométrico",
        "fuentes": reference["sourceFiles"], "comando_instalacion": "npm ci --ignore-scripts --no-audit --no-fund"},
        ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"codigo": str(target), "estado": "Restaurado y dependencias instaladas"}))


if __name__ == "__main__":
    main()
