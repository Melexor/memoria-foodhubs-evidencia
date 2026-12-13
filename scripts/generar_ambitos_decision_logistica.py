"""Sintesis conceptual de ambitos logisticos en PDF vectorial, SVG y PNG.

Requiere pymupdf. Ejecutar desde la raiz de la Memoria:
    python scripts/generar_ambitos_decision_logistica.py

Las conexiones indican relacion entre decisiones, sin imponer una secuencia
ni asignar cada articulo a una categoria exclusiva. Fuentes en el pie LaTeX.
"""

from pathlib import Path

import pymupdf


ROOT = Path(__file__).resolve().parents[1]
DESTINATION = ROOT / "Figuras" / "ambitos_decision_logistica"
INK = (0.13, 0.16, 0.19)
GREY = (0.43, 0.47, 0.51)
BLUE = (0.18, 0.39, 0.64)
GREEN = (0.15, 0.49, 0.35)


def text(page, bounds, value, size=13, bold=False, color=INK):
    remaining = page.insert_textbox(
        pymupdf.Rect(bounds), value, fontsize=size,
        fontname="hebo" if bold else "helv", color=color,
        align=pymupdf.TEXT_ALIGN_CENTER, lineheight=1.2,
    )
    if remaining < 0:
        raise ValueError(f"Texto fuera de su caja: {value!r}")


def card(page, bounds, heading, questions, border, fill):
    x0, y0, x1, y1 = bounds
    page.draw_rect(pymupdf.Rect(bounds), color=border, fill=fill, width=1)
    text(page, (x0 + 8, y0 + 13, x1 - 8, y0 + 41), heading, 14.5, True, border)
    text(page, (x0 + 8, y0 + 57, x1 - 8, y1 - 7), questions, 13)


def main():
    document = pymupdf.open()
    page = document.new_page(width=600, height=360)

    # Vinculos sin flechas: no representan un flujo de productos o un algoritmo.
    for start, end in [
        ((214, 128), (254, 156)),
        ((386, 128), (346, 156)),
        ((254, 202), (214, 232)),
        ((346, 202), (386, 232)),
    ]:
        page.draw_line(start, end, color=GREY, width=1.5)

    card(page, (12, 12, 276, 128),
         "Localizaci\u00f3n y dimensionamiento",
         "\u00bfD\u00f3nde ubicar los hubs?\n\u00bfQu\u00e9 capacidad instalar?",
         BLUE, (0.94, 0.96, 0.99))
    card(page, (324, 12, 588, 128),
         "Asignaci\u00f3n de productos",
         "\u00bfQu\u00e9 ofertas atienden cada demanda?\n\u00bfQu\u00e9 cantidades y hubs asignar?",
         GREEN, (0.94, 0.97, 0.95))
    card(page, (12, 232, 276, 348),
         "Distribuci\u00f3n",
         "\u00bfC\u00f3mo transportar los productos?\n\u00bfQu\u00e9 recorridos y veh\u00edculos utilizar?",
         BLUE, (0.94, 0.96, 0.99))
    card(page, (324, 232, 588, 348),
         "Programaci\u00f3n de recepciones",
         "\u00bfCu\u00e1ndo recibir las entregas?\n\u00bfC\u00f3mo organizar su atenci\u00f3n?",
         GREEN, (0.94, 0.97, 0.95))

    page.draw_rect(pymupdf.Rect(206, 156, 394, 202),
                   color=GREY, fill=(0.97, 0.97, 0.98), width=1)
    text(page, (212, 169, 388, 197), "Coordinaci\u00f3n log\u00edstica", 14, True)

    document.set_metadata({
        "title": "Ambitos abordados en la literatura",
        "author": "Elaboracion propia",
        "subject": "Sintesis conceptual de los antecedentes; ambitos no excluyentes",
    })
    DESTINATION.parent.mkdir(parents=True, exist_ok=True)
    document.save(DESTINATION.with_suffix(".pdf"), deflate=True)
    DESTINATION.with_suffix(".svg").write_text(page.get_svg_image(text_as_path=False), encoding="utf-8")
    page.get_pixmap(matrix=pymupdf.Matrix(3, 3), alpha=False).save(DESTINATION.with_suffix(".png"))
    document.close()
    print(f"Generados: {DESTINATION.name}.pdf, .svg y .png")


if __name__ == "__main__":
    main()
