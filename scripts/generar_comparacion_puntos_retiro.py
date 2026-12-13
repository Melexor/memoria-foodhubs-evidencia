"""Ejemplo conceptual de puntos de retiro, en PDF vectorial, SVG y PNG.

Requiere PyMuPDF. Desde la raíz de la Memoria:
    python scripts/generar_comparacion_puntos_retiro.py

Representa la definición de main.tex, sec:analisis_puntos_retiro, aprobada
para una misma demanda y ventana: se mantienen orígenes, producto y cantidades.
q1, q2 y q3 son cantidades simbólicas positivas de un mismo producto.
El ejemplo de tres predios y dos hubs es ilustrativo, no una salida experimental.
Las flechas representan flujos de productos, sin fijar rutas o viajes.
Título, numeración y fuente se mantienen en LaTeX.
"""

from pathlib import Path
import math
import re

import pymupdf


ROOT = Path(__file__).resolve().parents[1]
DESTINATION = ROOT / "Figuras" / "comparacion_puntos_retiro"
INK = (0.13, 0.16, 0.19)
GREY = (0.43, 0.47, 0.51)
BLUE = (0.18, 0.39, 0.64)
GREEN = (0.15, 0.49, 0.35)
HUB_COLOR = (0.58, 0.38, 0.13)
PALE_BLUE = (0.94, 0.96, 0.99)
PALE_GREEN = (0.94, 0.97, 0.95)
PALE_HUB = (0.99, 0.97, 0.92)


def text(page, bounds, value, size=14.5, bold=False, color=INK,
         align=pymupdf.TEXT_ALIGN_CENTER):
    remaining = page.insert_textbox(
        pymupdf.Rect(bounds), value, fontsize=size,
        fontname="hebo" if bold else "helv", color=color,
        align=align, lineheight=1.12,
    )
    if remaining < 0:
        raise ValueError(f"Texto fuera de su caja: {value!r} ({remaining:.2f})")


def formula(page, center_x, baseline, expression, size=14.5, color=INK):
    """Escribe q con índice inferior sin rasterizar las etiquetas."""
    runs = []
    for token in re.split(r"(q[123])", expression):
        if re.fullmatch(r"q[123]", token):
            runs.extend([("q", "heit", size, 0), (token[1], "helv", size * 0.7, 3)])
        elif token:
            runs.append((token, "helv", size, 0))
    widths = [pymupdf.get_text_length(value, fontname=font, fontsize=fs)
              for value, font, fs, _ in runs]
    x = center_x - sum(widths) / 2
    for (value, font, fs, offset), width in zip(runs, widths):
        page.insert_text((x, baseline + offset), value, fontname=font,
                         fontsize=fs, color=color)
        x += width


def node(page, bounds, label, color=GREEN, fill=PALE_GREEN):
    x0, y0, x1, y1 = bounds
    page.draw_rect(pymupdf.Rect(bounds), color=color, fill=fill, width=1)
    text(page, (x0 + 5, y0 + 10, x1 - 5, y1 - 4), label,
         size=15, bold=True, color=color)


def arrow(page, start, end, color=BLUE):
    page.draw_line(start, end, color=color, width=1.6)
    angle = math.atan2(end[1] - start[1], end[0] - start[0])
    back_x = end[0] - 7 * math.cos(angle)
    back_y = end[1] - 7 * math.sin(angle)
    shape = page.new_shape()
    shape.draw_polyline([
        (back_x - 3.5 * math.sin(angle), back_y + 3.5 * math.cos(angle)),
        end,
        (back_x + 3.5 * math.sin(angle), back_y - 3.5 * math.cos(angle)),
    ])
    shape.finish(color=color, fill=color, closePath=True)
    shape.commit()


def main():
    document = pymupdf.open()
    page = document.new_page(width=600, height=700)
    text(page, (14, 7, 586, 32),
         "Ejemplo ilustrativo: una demanda y una ventana", color=GREY)
    for bounds in [(14, 44, 586, 290), (14, 310, 586, 582)]:
        page.draw_rect(pymupdf.Rect(bounds), color=(0.83, 0.86, 0.89), width=0.8)

    text(page, (32, 55, 224, 83), "Sin hubs", size=17, bold=True,
         align=pymupdf.TEXT_ALIGN_LEFT)
    text(page, (338, 55, 568, 83), "3 puntos de retiro", size=17,
         bold=True, color=BLUE, align=pymupdf.TEXT_ALIGN_RIGHT)

    for index, y in enumerate([106, 164, 222], 1):
        node(page, (32, y, 162, y + 40), f"Predio {index}")
    node(page, (438, 152, 568, 216), "Bodega de la\nconcesionaria",
         color=BLUE, fill=PALE_BLUE)
    for start, end, q, baseline in [
        ((162, 126), (438, 166), "q1", 136),
        ((162, 184), (438, 184), "q2", 173),
        ((162, 242), (438, 202), "q3", 245),
    ]:
        arrow(page, start, end)
        formula(page, 292, baseline, q)
    text(page, (438, 224, 568, 245), "Recibe:", size=13.5, color=GREY)
    formula(page, 503, 260, "q1 + q2 + q3")

    text(page, (32, 321, 224, 349), "Con hubs", size=17, bold=True,
         align=pymupdf.TEXT_ALIGN_LEFT)
    text(page, (338, 321, 568, 349), "2 puntos de retiro", size=17,
         bold=True, color=BLUE, align=pymupdf.TEXT_ALIGN_RIGHT)
    for index, y in enumerate([374, 432, 490], 1):
        node(page, (32, y, 162, y + 40), f"Predio {index}")
    node(page, (268, 390, 364, 436), "Hub A", HUB_COLOR, PALE_HUB)
    node(page, (268, 490, 364, 536), "Hub B", HUB_COLOR, PALE_HUB)
    node(page, (438, 426, 568, 490), "Bodega de la\nconcesionaria",
         color=BLUE, fill=PALE_BLUE)
    for start, end, q, baseline in [
        ((162, 394), (268, 404), "q1", 383),
        ((162, 452), (268, 424), "q2", 460),
        ((162, 510), (268, 513), "q3", 500),
    ]:
        arrow(page, start, end, GREEN)
        formula(page, 212, baseline, q)
    arrow(page, (364, 413), (438, 442))
    formula(page, 400, 409, "q1 + q2", size=14)
    arrow(page, (364, 513), (438, 474))
    formula(page, 400, 519, "q3")
    text(page, (438, 507, 568, 528), "Recibe:", size=13.5, color=GREY)
    formula(page, 503, 543, "q1 + q2 + q3")

    formula(page, 300, 614,
            "q1, q2 y q3: cantidades aportadas por los predios.", color=GREY)
    arrow(page, (32, 650), (78, 650), GREEN)
    text(page, (90, 637, 582, 663), "Envío de productores al hub",
         color=GREEN, align=pymupdf.TEXT_ALIGN_LEFT)
    arrow(page, (32, 680), (78, 680))
    text(page, (90, 667, 582, 693), "Retiro de la concesionaria",
         color=BLUE, align=pymupdf.TEXT_ALIGN_LEFT)

    document.set_metadata({
        "title": "Escenarios hipotéticos de puntos de retiro por demanda y ventana",
        "author": "Elaboración propia",
        "subject": "Ejemplo conceptual con cantidades simbólicas conservadas",
    })
    DESTINATION.parent.mkdir(parents=True, exist_ok=True)
    document.save(DESTINATION.with_suffix(".pdf"), deflate=True)
    DESTINATION.with_suffix(".svg").write_text(
        page.get_svg_image(text_as_path=False), encoding="utf-8")
    page.get_pixmap(matrix=pymupdf.Matrix(2.5, 2.5), alpha=False).save(
        DESTINATION.with_suffix(".png"))
    print(f"Generados PDF, SVG y PNG: {DESTINATION}")


if __name__ == "__main__":
    main()
