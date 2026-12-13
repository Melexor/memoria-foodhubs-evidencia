"""Flujo automático y revisión administrativa en PDF vectorial, SVG y PNG.

Requiere PyMuPDF. Desde la raíz de la Memoria:
    python scripts/generar_flujo_matching_automatico.py

Basado en matching_automation.sql, commit 77e5fd0, y en el servicio compartido.
Resume la creación de trabajos, los resultados persistidos y su revisión;
omite detalles de concesiones temporales, reintentos y errores transitorios.
Título, número y fuente se mantienen en LaTeX.
"""

from pathlib import Path
import math

import pymupdf


ROOT = Path(__file__).resolve().parents[1]
DESTINATION = ROOT / "Figuras" / "flujo_matching_automatico"
INK = (0.13, 0.16, 0.19)
GREY = (0.43, 0.47, 0.51)
BLUE = (0.18, 0.39, 0.64)
GREEN = (0.15, 0.49, 0.35)
PALE_BLUE = (0.94, 0.96, 0.99)
PALE_GREEN = (0.94, 0.97, 0.95)
PALE_GREY = (0.97, 0.97, 0.98)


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
    h = size * (1.42 + (n - 1) * 1.12)
    top = y0 + ((y1 - y0) - h) / 2
    text(page, (x0 + 7, top, x1 - 7, y1 - 3), value, size=size)


def arrow(page, points, color=GREY):
    shape = page.new_shape()
    shape.draw_polyline(points)
    shape.finish(color=color, width=1.4, closePath=False)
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
    page = document.new_page(width=600, height=736)

    for points in [
        [(202, 68), (202, 88)],
        [(202, 142), (202, 164)],
        [(202, 244), (202, 266)],
        [(202, 320), (202, 342)],
        [(202, 396), (202, 434)],
        [(202, 490), (202, 540)],
        [(202, 614), (202, 658)],
        [(360, 293), (386, 293), (386, 359), (406, 359)],
        [(360, 462), (496, 462), (496, 494)],
        [(360, 577), (392, 577), (392, 421), (406, 421)],
        [(588, 421), (594, 421), (594, 115), (360, 115)],
    ]:
        arrow(page, points)

    # Cruce sin conexión: el retorno por obsolescencia pasa sobre el rechazo.
    page.draw_line((385, 462), (399, 462), color=(1, 1, 1), width=4.5)
    page.draw_line((392, 455), (392, 469), color=GREY, width=1.4)

    box(page, (44, 10, 360, 68),
        "Cambio de datos o solicitud\nde recálculo del administrador")
    box(page, (44, 88, 360, 142),
        "Registrar trabajo pendiente\npor demanda abierta")
    box(page, (44, 164, 360, 244),
        "Ejecutor automático:\nobtener datos y ventana;\ncalcular con el servicio compartido")
    box(page, (44, 266, 360, 320), "Guardar la propuesta\ny su estado")
    box(page, (44, 342, 360, 396),
        "Pendiente de revisión\nCobertura total o parcial")
    box(page, (44, 434, 360, 490),
        "Administrador:\nrevisar la propuesta",
        color=GREEN, fill=PALE_GREEN)
    box(page, (44, 540, 360, 614),
        "Comprobar vigencia,\nsaldos de productos\ny cupos de los hubs",
        color=GREEN, fill=PALE_GREEN)
    box(page, (44, 658, 360, 720),
        "Propuesta confirmada\nAsignaciones y reservas registradas",
        color=GREEN, fill=PALE_GREEN)

    text(page, (402, 230, 592, 259),
         "Otros resultados", size=15.5, bold=True, color=GREY)
    page.draw_rect(pymupdf.Rect(406, 266, 588, 452),
                   color=GREY, fill=PALE_GREY, width=1)
    for i, (heading, detail) in enumerate([
        ("Sin cobertura", "Sin asignaciones"),
        ("Error", "Revisar diagnóstico"),
        ("Obsoleta", "Requiere recálculo"),
    ]):
        y0 = 266 + i * 62
        if i:
            page.draw_line((406, y0), (588, y0), color=GREY, width=0.6)
        text(page, (412, y0 + 7, 582, y0 + 31),
             heading, size=15, bold=True, color=GREY)
        text(page, (412, y0 + 34, 582, y0 + 60), detail, size=14)

    box(page, (406, 494, 588, 550),
        "Rechazada\nDecisión registrada",
        color=GREY, fill=PALE_GREY, size=14.5)

    for bounds, label in [
        ((214, 503, 302, 529), "Aprobar"),
        ((368, 466, 492, 491), "Rechazar"),
        ((214, 627, 302, 653), "Correcto"),
        ((366, 581, 458, 608), "Recalcular"),
        ((406, 88, 570, 112), "Recalcular"),
    ]:
        text(page, bounds, label, size=13.5, color=GREY)

    document.set_metadata({
        "title": "Flujo de generación automática y revisión de propuestas de matching",
        "author": "Elaboración propia",
        "subject": "Trabajos por demanda, cálculo compartido y aprobación administrativa",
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

