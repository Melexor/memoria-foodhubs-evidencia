"""Diagrama del algoritmo de asignación: PDF vectorial, SVG y PNG.

Requiere PyMuPDF. Desde la raíz de la Memoria:
    python scripts/generar_flujo_asignacion_matching.py

Basado en computeMatching de engine.ts, commit 77e5fd0. El servicio operativo
entrega una demanda; el diagrama muestra sus ítems y los saldos de trabajo.
Resume el camino de cálculo: no detalla todas las salidas de error ni reservas.
Título, número y fuente se mantienen en LaTeX.
"""

from pathlib import Path
import math

import pymupdf


ROOT = Path(__file__).resolve().parents[1]
DESTINATION = ROOT / "Figuras" / "flujo_asignacion_matching"
INK = (0.13, 0.16, 0.19)
GREY = (0.43, 0.47, 0.51)
BLUE = (0.18, 0.39, 0.64)
GREEN = (0.15, 0.49, 0.35)
PALE_BLUE = (0.94, 0.96, 0.99)
PALE_GREEN = (0.94, 0.97, 0.95)


def text(page, bounds, value, size=14.5, bold=False, color=INK):
    remaining = page.insert_textbox(
        pymupdf.Rect(bounds), value, fontsize=size,
        fontname="hebo" if bold else "helv", color=color,
        align=pymupdf.TEXT_ALIGN_CENTER, lineheight=1.12,
    )
    if remaining < 0:
        raise ValueError(f"Texto fuera de su caja: {value!r} ({remaining:.2f})")


def box(page, bounds, value, color=BLUE, fill=PALE_BLUE, size=15):
    x0, y0, x1, y1 = bounds
    page.draw_rect(pymupdf.Rect(bounds), color=color, fill=fill, width=1)
    n = value.count("\n") + 1
    # Center the text block vertically, preserving a generous descent allowance.
    h = size * (1.42 + (n - 1) * 1.12)
    top = y0 + ((y1 - y0) - h) / 2
    text(page, (x0 + 7, top, x1 - 7, y1 - 3), value, size=size)


def diamond(page, cx, cy, width, height, value, size=14.5):
    shape = page.new_shape()
    shape.draw_polyline([
        (cx, cy - height / 2), (cx + width / 2, cy),
        (cx, cy + height / 2), (cx - width / 2, cy),
    ])
    shape.finish(color=BLUE, fill=PALE_BLUE, closePath=True, width=1)
    shape.commit()
    text(page, (cx - width * 0.36, cy - 20,
                cx + width * 0.36, cy + 25), value, size=size)


def connector(page, points, color=GREY):
    shape = page.new_shape()
    shape.draw_polyline(points)
    shape.finish(color=color, width=1.35, closePath=False)
    shape.commit()
    x0, y0 = points[-2]
    x1, y1 = points[-1]
    angle = math.atan2(y1 - y0, x1 - x0)
    length, half_width = 6, 3.6
    back_x = x1 - length * math.cos(angle)
    back_y = y1 - length * math.sin(angle)
    shape = page.new_shape()
    shape.draw_polyline([
        (back_x - half_width * math.sin(angle), back_y + half_width * math.cos(angle)),
        (x1, y1),
        (back_x + half_width * math.sin(angle), back_y - half_width * math.cos(angle)),
    ])
    shape.finish(color=color, fill=color, closePath=True)
    shape.commit()


def main():
    document = pymupdf.open()
    page = document.new_page(width=640, height=866)

    # Main path and the two loops. Draw connectors first so boxes cover joins.
    for points in [
        [(260, 56), (260, 68)],
        [(260, 114), (260, 124)],
        [(260, 158), (260, 170)],
        [(260, 216), (260, 226)],
        [(260, 278), (260, 290)],
        [(260, 344), (260, 362)],
        [(260, 454), (260, 475)],
        [(415, 408), (456, 408)],
        [(534, 438), (534, 467)],
        [(534, 553), (534, 696)],
        [(614, 510), (628, 510), (628, 90), (388, 90)],
        [(114, 520), (80, 520), (80, 590)],
        [(406, 520), (438, 520), (438, 590)],
        [(143, 660), (143, 678), (260, 678), (260, 696)],
        [(369, 660), (369, 678), (260, 678)],
        [(70, 733), (20, 733), (20, 408), (105, 408)],
    ]:
        connector(page, points)

    box(page, (106, 8, 414, 56),
        "Validar ventana y preparar\nsaldos de ofertas y cupos de hubs")
    box(page, (132, 68, 388, 114), "Tomar siguiente ítem\nde la demanda")
    box(page, (104, 124, 416, 158), "Filtrar ofertas compatibles")
    box(page, (104, 170, 416, 216),
        "Formar combinaciones de\noferta, hub y bodega")
    box(page, (104, 226, 416, 278),
        "Calcular distancia total:\npredio a hub + hub a bodega")
    box(page, (104, 290, 416, 344),
        "Ordenar por distancia total, precio,\nfin de disponibilidad e identificadores")

    diamond(page, 260, 408, 310, 92,
            "¿Queda cantidad pendiente\ny hay alternativas utilizables?")
    diamond(page, 260, 520, 292, 90,
            "¿Alguna alternativa admite\nsu lote completo?")

    box(page, (456, 376, 612, 438), "Registrar cobertura\ny faltante del ítem", size=14.5)
    diamond(page, 534, 510, 160, 86, "¿Quedan ítems\npor procesar?")

    box(page, (40, 590, 246, 660),
        "Elegir la primera alternativa\ncon cupo para su\nlote completo", size=14.5)
    box(page, (274, 590, 464, 660),
        "Elegir la primera\nalternativa y usar\nsu cupo parcial", size=14.5)
    box(page, (70, 696, 436, 770),
        "Añadir asignación a la propuesta\ny descontar su cantidad del pendiente,\ndel saldo de oferta y del cupo del hub",
        color=GREEN, fill=PALE_GREEN)
    box(page, (456, 696, 612, 788),
        "Entregar propuesta\ncon asignaciones,\ncobertura y\nexplicación",
        color=GREEN, fill=PALE_GREEN, size=14.5)

    for bounds, label in [
        ((270, 454, 298, 474), "Sí"),
        ((421, 385, 452, 406), "No"),
        ((541, 561, 572, 584), "No"),
        ((600, 483, 628, 506), "Sí"),
        ((82, 552, 110, 575), "Sí"),
        ((440, 552, 470, 575), "No"),
    ]:
        text(page, bounds, label, size=13.5, color=GREY)
    text(page, (23, 669, 79, 690), "Repetir", size=13, color=GREY)

    text(page, (26, 817, 614, 863),
        "El lote completo es la menor cantidad entre el saldo de la oferta\n"
        "y lo que falta por cubrir del producto.", color=GREY)

    document.set_metadata({
        "title": "Secuencia del cálculo de propuestas de asignación",
        "author": "Elaboración propia",
        "subject": "Heurística voraz; lotes completos, reparto y saldos de trabajo",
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

