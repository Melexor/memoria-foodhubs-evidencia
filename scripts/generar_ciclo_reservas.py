"""Estados de almacenamiento en PDF vectorial, SVG y PNG.

Requiere PyMuPDF. Desde la raíz de la Memoria:
    python scripts/generar_ciclo_reservas.py

Fuentes: transition_hub_storage y matching_snapshot del commit 77e5fd0.
Las flechas indican cambios registrados; los textos resumen efectos sobre
los compromisos del matching. No incluye rechazo de propuestas ni nuevos
eventos de transporte. Título, número y fuente se mantienen en LaTeX.
"""

from pathlib import Path
import math

import pymupdf


ROOT = Path(__file__).resolve().parents[1]
DESTINATION = ROOT / "Figuras" / "ciclo_reservas"
INK = (0.13, 0.16, 0.19)
GREY = (0.43, 0.47, 0.51)
BLUE = (0.18, 0.39, 0.64)
GREEN = (0.15, 0.49, 0.35)


def text(page, bounds, value, size=14.5, bold=False, color=INK):
    remaining = page.insert_textbox(
        pymupdf.Rect(bounds), value, fontsize=size,
        fontname="hebo" if bold else "helv", color=color,
        align=pymupdf.TEXT_ALIGN_CENTER, lineheight=1.15,
    )
    if remaining < 0:
        raise ValueError(f"Texto fuera de su caja: {value!r} ({remaining:.2f})")


def state(page, bounds, heading, detail, color, fill):
    x0, y0, x1, y1 = bounds
    page.draw_rect(pymupdf.Rect(bounds), color=color, fill=fill, width=1)
    text(page, (x0 + 7, y0 + 15, x1 - 7, y0 + 42),
         heading, size=15.5, bold=True, color=color)
    text(page, (x0 + 7, y0 + 58, x1 - 7, y1 - 8), detail)


def arrow(page, points, color=GREY):
    shape = page.new_shape()
    shape.draw_polyline(points)
    shape.finish(color=color, width=1.5, closePath=False)
    shape.commit()
    x0, y0 = points[-2]
    x1, y1 = points[-1]
    angle = math.atan2(y1 - y0, x1 - x0)
    back_x, back_y = x1 - 7 * math.cos(angle), y1 - 7 * math.sin(angle)
    shape = page.new_shape()
    shape.draw_polyline([
        (back_x - 4 * math.sin(angle), back_y + 4 * math.cos(angle)),
        (x1, y1),
        (back_x + 4 * math.sin(angle), back_y - 4 * math.cos(angle)),
    ])
    shape.finish(color=color, fill=color, closePath=True)
    shape.commit()


def main():
    document = pymupdf.open()
    page = document.new_page(width=600, height=388)

    arrow(page, [(164, 94), (223, 94)], BLUE)
    arrow(page, [(377, 94), (436, 94)], GREEN)
    arrow(page, [(87, 176), (87, 210), (300, 210), (300, 246)])

    state(page, (10, 12, 164, 176), "Reserva pendiente",
          "Compromete producto\ny reserva espacio en\nla ventana prevista",
          BLUE, (0.94, 0.96, 0.99))
    state(page, (223, 12, 377, 176), "Lote recibido",
          "Ocupa espacio desde\nla recepción hasta\nregistrar el despacho",
          GREEN, (0.94, 0.97, 0.95))
    state(page, (436, 12, 590, 176), "Lote despachado",
          "Libera el espacio\nEl producto permanece\ndescontado de la oferta",
          GREEN, (0.94, 0.97, 0.95))
    state(page, (192, 246, 408, 372), "Reserva cancelada",
          "Libera el compromiso\nde producto y el cupo\nde almacenamiento",
          GREY, (0.97, 0.97, 0.98))

    text(page, (164, 43, 223, 91), "Registrar\nrecepción", size=13, color=BLUE)
    text(page, (377, 43, 436, 91), "Registrar\ndespacho", size=13, color=GREEN)
    text(page, (110, 181, 285, 207), "Registrar cancelación", color=GREY)

    document.set_metadata({
        "title": "Estados y transiciones de las reservas de almacenamiento",
        "author": "Elaboración propia",
        "subject": "Reserva, recepción, despacho y cancelación; efectos sobre recursos",
    })
    DESTINATION.parent.mkdir(parents=True, exist_ok=True)
    document.save(DESTINATION.with_suffix(".pdf"), deflate=True)
    DESTINATION.with_suffix(".svg").write_text(
        page.get_svg_image(text_as_path=False), encoding="utf-8")
    page.get_pixmap(matrix=pymupdf.Matrix(3, 3), alpha=False).save(
        DESTINATION.with_suffix(".png"))
    document.close()
    print(f"Generados: {DESTINATION.name}.pdf, .svg y .png")


if __name__ == "__main__":
    main()

