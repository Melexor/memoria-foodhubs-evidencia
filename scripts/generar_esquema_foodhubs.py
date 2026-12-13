"""Genera el esquema conceptual en PDF vectorial, SVG y PNG.

Requiere PyMuPDF (pymupdf). Ejecutar desde la raiz de la Memoria:
    python scripts/generar_esquema_foodhubs.py

Los identificadores y conexiones son ilustrativos; no representan datos de
demostracion, instalaciones verificadas ni resultados del matching.
"""

from pathlib import Path
import math

import pymupdf


ROOT = Path(__file__).resolve().parents[1]
DESTINATION = ROOT / "Figuras" / "esquema_foodhubs_barrio"
BLUE = (0.18, 0.39, 0.64)
GREEN = (0.15, 0.49, 0.35)
INK = (0.13, 0.16, 0.19)
GREY = (0.40, 0.44, 0.48)
LIGHT_GREEN = (0.94, 0.97, 0.95)
LIGHT_BLUE = (0.94, 0.96, 0.99)
LIGHT_GREY = (0.97, 0.97, 0.98)


def text(page, bounds, value, size=13, bold=False, color=INK):
    remaining = page.insert_textbox(
        pymupdf.Rect(bounds), value, fontsize=size,
        fontname="hebo" if bold else "helv", color=color,
        align=pymupdf.TEXT_ALIGN_CENTER, lineheight=1.12,
    )
    if remaining < 0:
        raise ValueError(f"El texto no cabe en su caja: {value!r}")


def arrowhead(page, start, end, color, length=8):
    angle = math.atan2(end[1] - start[1], end[0] - start[0])
    spread = 0.43
    a = (end[0] - length * math.cos(angle - spread),
         end[1] - length * math.sin(angle - spread))
    b = (end[0] - length * math.cos(angle + spread),
         end[1] - length * math.sin(angle + spread))
    shape = page.new_shape()
    shape.draw_polyline([a, end, b])
    shape.finish(color=color, fill=color, closePath=True, width=0.7)
    shape.commit()


def arrow(page, start, end, color=GREEN):
    page.draw_line(start, end, color=color, width=1.9)
    arrowhead(page, start, end, color)


def box(page, bounds, label, fill, border, subtitle=None):
    page.draw_rect(pymupdf.Rect(bounds), color=border, fill=fill, width=0.9)
    x0, y0, x1, y1 = bounds
    if subtitle:
        text(page, (x0 + 3, y0 + 5, x1 - 3, y0 + 26), label, 14, True)
        text(page, (x0 + 3, y0 + 26, x1 - 3, y1 - 2), subtitle, 12)
    else:
        text(page, (x0 + 3, y0 + 8, x1 - 3, y1 - 2), label, 14, True)


def main():
    document = pymupdf.open()
    page = document.new_page(width=600, height=380)

    for centre, heading, subheading in [
        (79, "Productores agr\u00edcolas", "Predios de origen"),
        (300, "Food Hubs", "Almacenes de barrio"),
        (521, "Concesionarias", "Bodegas de destino"),
    ]:
        text(page, (centre - 78, 65, centre + 78, 88), heading, 14.5, True)
        text(page, (centre - 78, 86, centre + 78, 108), subheading, 12.5, color=GREY)

    text(page, (148, 108, 231, 142), "Env\u00edo del\nproductor", 11.5, color=GREEN)
    text(page, (371, 108, 450, 142), "Retiro por la\nconcesionaria", 11.5, color=BLUE)

    for label, y in [("Predio A", 119), ("Predio B", 166),
                     ("Predio C", 226), ("Predio D", 273)]:
        box(page, (12, y, 146, y + 34), label, LIGHT_GREY, GREY)

    for label, y in [("Food Hub A", 136), ("Food Hub B", 246)]:
        box(page, (233, y, 367, y + 61), label, LIGHT_GREEN, GREEN,
            "Almacenamiento\ny consolidaci\u00f3n")

    for label, y in [("Bodega A", 146), ("Bodega B", 256)]:
        box(page, (454, y, 588, y + 34), label, LIGHT_BLUE, BLUE)

    for origin, destination in [
        ((146, 136), (233, 151)),
        ((146, 183), (233, 182)),
        ((146, 243), (233, 261)),
        ((146, 290), (233, 292)),
        ((367, 166), (454, 166)),
        ((367, 276), (454, 276)),
    ]:
        arrow(page, origin, destination, BLUE if origin[0] == 367 else GREEN)

    arrow(page, (63, 339), (100, 339), GREEN)
    text(page, (106, 330, 296, 355), "Env\u00edo de productores", 12)
    arrow(page, (332, 339), (369, 339), BLUE)
    text(page, (376, 330, 570, 355), "Retiro de concesionarias", 12)
    text(page, (80, 359, 520, 378), "Nodos y conexiones ilustrativos.", 10.5, color=GREY)

    # Ajusta el encuadre al esquema de tres columnas, sin encabezado comercial.
    page.set_cropbox(pymupdf.Rect(0, 54, 600, 380))

    document.set_metadata({
        "title": "Esquema conceptual de articulacion mediante Food Hubs",
        "author": "Elaboracion propia",
        "subject": "Propuesta conceptual; no representa instalaciones o recorridos observados",
    })
    DESTINATION.parent.mkdir(parents=True, exist_ok=True)
    document.save(DESTINATION.with_suffix(".pdf"), deflate=True)
    DESTINATION.with_suffix(".svg").write_text(page.get_svg_image(text_as_path=False), encoding="utf-8")
    page.get_pixmap(matrix=pymupdf.Matrix(3, 3), alpha=False).save(DESTINATION.with_suffix(".png"))
    document.close()
    print(f"Generados: {DESTINATION.name}.pdf, .svg y .png")


if __name__ == "__main__":
    main()
