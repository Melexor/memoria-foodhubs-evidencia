"""Esquema de entradas y resultados del matching en PDF vectorial, SVG y PNG.

Requiere PyMuPDF. Ejecutar desde la raíz de la Memoria:
    python scripts/generar_entradas_resultados_matching.py

Síntesis de main.tex, sección Entradas y resultados del sistema, contrastada
con MatchingSnapshot, MatchingWindow, MatchingPlan y calculateDemand del
commit 77e5fd0. Las flechas representan información, no transporte físico.
El título, la numeración y la fuente se mantienen fuera del gráfico, en LaTeX.
"""

from pathlib import Path

import pymupdf


ROOT = Path(__file__).resolve().parents[1]
DESTINATION = ROOT / "Figuras" / "entradas_resultados_matching"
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
        align=pymupdf.TEXT_ALIGN_CENTER, lineheight=1.15,
    )
    if remaining < 0:
        raise ValueError(f"Texto fuera de su caja: {value!r} ({remaining:.2f})")


def arrow(page, x0, x1, y, color):
    page.draw_line((x0, y), (x1 - 6, y), color=color, width=1.7)
    shape = page.new_shape()
    shape.draw_polyline([(x1 - 7, y - 4.5), (x1, y), (x1 - 7, y + 4.5)])
    shape.finish(color=color, fill=color, closePath=True)
    shape.commit()


def group(page, x0, x1, rows, color, fill):
    top, bottom = rows[0][0], rows[-1][1]
    page.draw_rect(pymupdf.Rect(x0, top, x1, bottom),
                   color=color, fill=fill, width=1)
    for index, (y0, y1, heading, detail) in enumerate(rows):
        if index:
            page.draw_line((x0, y0), (x1, y0), color=color, width=0.65)
        multiline = "\n" in heading
        text(page, (x0 + 7, y0 + (8 if multiline else 12),
                    x1 - 7, y0 + (51 if multiline else 36)),
             heading, size=15.5, bold=True, color=color)
        text(page, (x0 + 7, y0 + (55 if multiline else 36), x1 - 7, y1 - 5), detail)


def main():
    document = pymupdf.open()
    page = document.new_page(width=600, height=464)

    text(page, (12, 10, 216, 37), "ENTRADAS", size=17, bold=True, color=BLUE)
    text(page, (232, 10, 368, 37), "CÁLCULO", size=17, bold=True)
    text(page, (384, 10, 588, 37), "PROPUESTA", size=17, bold=True, color=GREEN)

    group(page, 12, 216, [
        (50, 146, "Demanda seleccionada",
         "Productos y cantidades\nFecha de entrega\nBodega de destino"),
        (146, 242, "Ofertas disponibles",
         "Producto, saldo y precio\nFechas de disponibilidad\nPredio de origen"),
        (242, 330, "Food Hubs",
         "Ubicación y cupo libre\ndurante la ventana"),
        (330, 414, "Ventana de\nalmacenamiento",
         "Ingreso y salida previstos"),
    ], BLUE, PALE_BLUE)

    page.draw_rect(pymupdf.Rect(240, 170, 360, 294),
                   color=GREY, fill=(0.97, 0.97, 0.98), width=1)
    text(page, (245, 186, 355, 215), "Matching", size=18, bold=True)
    text(page, (245, 224, 355, 288),
         "Evalúa opciones\ny asigna\ncantidades", size=14.5)

    arrow(page, 219, 237, 232, BLUE)
    arrow(page, 363, 381, 232, GREEN)

    group(page, 384, 588, [
        (50, 170, "Asignaciones",
         "Predio, hub y bodega\nProducto y cantidad"),
        (170, 292, "Cobertura por producto",
         "Cantidad cubierta y faltante\nCompleta, parcial o nula"),
        (292, 414, "Explicación",
         "Alternativas consideradas\nMotivos de selección\ny descarte"),
    ], GREEN, PALE_GREEN)

    text(page, (12, 434, 588, 460),
         "La propuesta no reserva productos ni espacio de almacenamiento.",
         size=14.5, color=GREY)

    document.set_metadata({
        "title": "Entradas y resultados del cálculo de matching",
        "author": "Elaboración propia",
        "subject": "Flujo de información; propuesta previa a la confirmación",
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

