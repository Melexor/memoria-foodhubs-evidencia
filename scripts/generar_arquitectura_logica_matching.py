"""Arquitectura lógica del matching en PDF vectorial, SVG y PNG.

Requiere PyMuPDF. Desde la raíz de la Memoria:
    python scripts/generar_arquitectura_logica_matching.py

Basado en el servicio y proveedor de rutas archivados, las migraciones SQL
y la evidencia de código del commit 77e5fd0. El bloque de cálculo representa
módulos reutilizados en dos contextos, no un servicio remoto independiente.
Las flechas indican dependencias y llamadas; las respuestas se omiten.
La consulta vial resume los adaptadores de rutas, sin fijar un despliegue.
Título, número y fuente se mantienen en LaTeX.
"""

from pathlib import Path
import math

import pymupdf


ROOT = Path(__file__).resolve().parents[1]
DESTINATION = ROOT / "Figuras" / "arquitectura_logica_matching"
INK = (0.13, 0.16, 0.19)
GREY = (0.43, 0.47, 0.51)
BLUE = (0.18, 0.39, 0.64)
GREEN = (0.15, 0.49, 0.35)
PALE_BLUE = (0.94, 0.96, 0.99)
PALE_GREEN = (0.94, 0.97, 0.95)
PALE_GREY = (0.97, 0.97, 0.98)


def text(page, bounds, value, size=14.5, bold=False, color=INK,
         align=pymupdf.TEXT_ALIGN_CENTER):
    remaining = page.insert_textbox(
        pymupdf.Rect(bounds), value, fontsize=size,
        fontname="hebo" if bold else "helv", color=color,
        align=align, lineheight=1.12,
    )
    if remaining < 0:
        raise ValueError(f"Texto fuera de su caja: {value!r} ({remaining:.2f})")


def card(page, bounds, heading, detail, color=BLUE, fill=PALE_BLUE,
         heading_size=16, detail_size=14.5, detail_offset=40):
    x0, y0, x1, y1 = bounds
    page.draw_rect(pymupdf.Rect(bounds), color=color, fill=fill, width=1)
    text(page, (x0 + 6, y0 + 10, x1 - 6, y0 + 36),
         heading, size=heading_size, bold=True, color=color)
    text(page, (x0 + 6, y0 + detail_offset, x1 - 6, y1 - 5),
         detail, size=detail_size)


def arrow(page, points, network=False):
    color = GREY if network else BLUE
    shape = page.new_shape()
    shape.draw_polyline(points)
    shape.finish(color=color, width=1.5,
                 dashes="[5 3]" if network else None, closePath=False)
    shape.commit()
    x0, y0 = points[-2]
    x1, y1 = points[-1]
    angle = math.atan2(y1 - y0, x1 - x0)
    back_x, back_y = x1 - 6 * math.cos(angle), y1 - 6 * math.sin(angle)
    shape = page.new_shape()
    shape.draw_polyline([
        (back_x - 3.5 * math.sin(angle), back_y + 3.5 * math.cos(angle)),
        (x1, y1),
        (back_x + 3.5 * math.sin(angle), back_y - 3.5 * math.cos(angle)),
    ])
    shape.finish(color=color, fill=color, closePath=True)
    shape.commit()


def main():
    document = pymupdf.open()
    page = document.new_page(width=624, height=654)

    # Fronteras lógicas: no representan servidores ni contenedores desplegados.
    page.draw_rect(pymupdf.Rect(18, 190, 340, 550),
                   color=GREY, fill=(1, 1, 1), width=1)
    page.draw_rect(pymupdf.Rect(380, 190, 582, 450),
                   color=GREEN, fill=(1, 1, 1), width=1)

    # API desde la aplicación hacia Supabase; el ejecutor accede a PostgreSQL.
    arrow(page, [(258, 76), (310, 76), (310, 168), (482, 168), (482, 190)], True)
    arrow(page, [(582, 68), (610, 68), (610, 382), (570, 382)], True)

    # Llamadas a código importado en cada contexto de ejecución.
    arrow(page, [(138, 118), (138, 150), (36, 150), (36, 298), (54, 298)])
    arrow(page, [(360, 118), (360, 150), (326, 150), (326, 298), (304, 298)])

    # Cruce sin unión: llamada al módulo sobre la consulta a Supabase.
    page.draw_line((319, 168), (333, 168), color=(1, 1, 1), width=4.5)
    page.draw_line((326, 161), (326, 175), color=BLUE, width=1.5)

    arrow(page, [(179, 330), (179, 350)])
    arrow(page, [(179, 410), (179, 430)])
    arrow(page, [(304, 474), (356, 474), (356, 516), (392, 516)], True)

    card(page, (18, 18, 258, 118), "Aplicación web",
         "Next.js\nInterfaz y acciones de servidor", heading_size=17)
    card(page, (342, 18, 582, 118), "Ejecutor automático",
         "Proceso separado\nTrabajos y propuestas",
         color=GREEN, fill=PALE_GREEN, heading_size=17)

    text(page, (44, 202, 318, 232),
         "Módulos de cálculo", size=17, bold=True)
    text(page, (44, 233, 318, 257),
         "Código usado en ambos modos", size=13.5, color=GREY)
    card(page, (54, 270, 304, 330), "Servicio de cálculo",
         "calculateDemand", detail_offset=32)
    card(page, (54, 350, 304, 410), "Motor de asignación",
         "computeMatching", detail_offset=32)
    card(page, (54, 430, 304, 516), "Proveedor de rutas",
         "RouteProvider\nConsulta vial o aproximación", detail_offset=36)

    text(page, (386, 201, 576, 232), "Supabase",
         size=17, bold=True, color=GREEN)
    card(page, (392, 244, 570, 306), "Autenticación",
         "Identidad y acceso", color=GREEN, fill=PALE_GREEN,
         heading_size=15.5, detail_offset=34)
    card(page, (392, 324, 570, 438), "PostgreSQL",
         "Datos y funciones SQL\nPropuestas y reservas\nTrabajos de cálculo",
         color=GREEN, fill=PALE_GREEN, detail_offset=46)
    card(page, (392, 478, 582, 556), "OSRM",
         "Distancia y geometría", color=GREY, fill=PALE_GREY,
         heading_size=17)

    text(page, (401, 139, 589, 164),
         "Autenticación y datos", size=13.5, color=GREY)

    arrow(page, [(24, 593), (75, 593)])
    text(page, (88, 581, 600, 609),
         "Llamada a un módulo de código", size=14.5, color=GREY,
         align=pymupdf.TEXT_ALIGN_LEFT)
    arrow(page, [(24, 628), (75, 628)], True)
    text(page, (88, 616, 600, 644),
         "Consulta a un servicio (API)", size=14.5, color=GREY,
         align=pymupdf.TEXT_ALIGN_LEFT)

    document.set_metadata({
        "title": "Componentes lógicos y dependencias del sistema de matching",
        "author": "Elaboración propia",
        "subject": "Aplicación, ejecutor, código de cálculo compartido, Supabase y OSRM",
    })
    DESTINATION.parent.mkdir(parents=True, exist_ok=True)
    document.save(DESTINATION.with_suffix(".pdf"), deflate=True)
    DESTINATION.with_suffix(".svg").write_text(
        page.get_svg_image(text_as_path=False), encoding="utf-8")
    page.get_pixmap(matrix=pymupdf.Matrix(2.5, 2.5), alpha=False).save(
        DESTINATION.with_suffix(".png"))
    document.close()
    print(f"Generados: {DESTINATION.name}.pdf, .svg y .png")


if __name__ == "__main__":
    main()

