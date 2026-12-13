"""Secuencia de cálculo manual y confirmación en PDF vectorial, SVG y PNG.

Requiere PyMuPDF. Desde la raíz de la Memoria:
    python scripts/generar_secuencia_confirmacion_matching.py

Resume las llamadas principales del commit 77e5fd0. La parte superior es una
secuencia que agrupa consultas de ventana, versión y datos y usa respuestas
discontinuas. La parte inferior muestra la decisión administrativa y la
comprobación de PostgreSQL con salidas de rechazo, confirmación y recálculo.
Se distinguen vigencia, disponibilidad de producto y espacio como controles
lógicos de la confirmación, sin representar transacciones separadas.
La creación conjunta de plan, asignaciones y reservas se indica en palabras;
los detalles de bloqueo y reversión permanecen explicados en el texto.
Título, número y fuente se mantienen en LaTeX.
"""

from pathlib import Path

import pymupdf


ROOT = Path(__file__).resolve().parents[1]
DESTINATION = ROOT / "Figuras" / "secuencia_confirmacion_matching"
INK = (0.13, 0.16, 0.19)
GREY = (0.43, 0.47, 0.51)
BLUE = (0.18, 0.39, 0.64)
GREEN = (0.15, 0.49, 0.35)
PALE_BLUE = (0.94, 0.96, 0.99)
PALE_GREEN = (0.94, 0.97, 0.95)


def text(page, bounds, value, size=14, bold=False, color=INK, background=False):
    if background:
        page.draw_rect(pymupdf.Rect(bounds), color=None, fill=(1, 1, 1))
    remaining = page.insert_textbox(
        pymupdf.Rect(bounds), value, fontsize=size,
        fontname="hebo" if bold else "helv", color=color,
        align=pymupdf.TEXT_ALIGN_CENTER, lineheight=1.12,
    )
    if remaining < 0:
        raise ValueError(f"Texto fuera de su caja: {value!r} ({remaining:.2f})")


def arrow(page, x0, x1, y, response=False):
    color = GREY if response else BLUE
    shape = page.new_shape()
    shape.draw_line((x0, y), (x1, y))
    shape.finish(color=color, width=1.3,
                 dashes="[5 3]" if response else None, closePath=False)
    shape.commit()
    direction = 1 if x1 > x0 else -1
    shape = page.new_shape()
    shape.draw_polyline([(x1 - direction * 6, y - 3.5),
                         (x1, y), (x1 - direction * 6, y + 3.5)])
    shape.finish(color=color, fill=color, closePath=True)
    shape.commit()


def message(page, x0, x1, y, value, response=False):
    text(page, (min(x0, x1) + 7, y - 24, max(x0, x1) - 7, y - 2),
         value, color=GREY if response else INK, background=True)
    arrow(page, x0, x1, y, response)


def flow_arrow(page, points):
    shape = page.new_shape()
    shape.draw_polyline(points)
    shape.finish(color=GREY, width=1.4, closePath=False)
    shape.commit()
    x0, y0 = points[-2]
    x1, y1 = points[-1]
    length = ((x1 - x0) ** 2 + (y1 - y0) ** 2) ** 0.5
    ux, uy = (x1 - x0) / length, (y1 - y0) / length
    bx, by = x1 - 6 * ux, y1 - 6 * uy
    shape = page.new_shape()
    shape.draw_polyline([(bx - 3.5 * uy, by + 3.5 * ux),
                         (x1, y1), (bx + 3.5 * uy, by - 3.5 * ux)])
    shape.finish(color=GREY, fill=GREY, closePath=True)
    shape.commit()


def flow_box(page, bounds, heading, detail=None, color=GREEN, fill=PALE_GREEN):
    x0, y0, x1, y1 = bounds
    page.draw_rect(pymupdf.Rect(bounds), color=color, fill=fill, width=1)
    text(page, (x0 + 6, y0 + 9, x1 - 6, y0 + 35),
         heading, size=15.5, bold=True, color=color)
    if detail:
        text(page, (x0 + 6, y0 + 40, x1 - 6, y1 - 5), detail, size=14)


def decision(page, cx, cy, value):
    shape = page.new_shape()
    shape.draw_polyline([(cx, cy - 44), (cx + 120, cy),
                         (cx, cy + 44), (cx - 120, cy)])
    shape.finish(color=GREEN, fill=PALE_GREEN, closePath=True, width=1)
    shape.commit()
    text(page, (cx - 85, cy - 19, cx + 85, cy + 25), value, size=14.5)


def main():
    document = pymupdf.open()
    page = document.new_page(width=600, height=800)

    page.draw_rect(pymupdf.Rect(8, 7, 592, 33),
                   color=None, fill=PALE_BLUE)
    text(page, (12, 10, 588, 32),
         "Cálculo solicitado por el administrador", size=15, bold=True, color=BLUE)

    participants = [
        (72, "Aplicación web\n(servidor)"),
        (224, "Servicio y motor\nde matching"),
        (376, "Proveedor\nde rutas"),
        (528, "PostgreSQL\nFunciones SQL"),
    ]
    for x, heading in participants:
        page.draw_line((x, 90), (x, 352), color=GREY, width=0.65, dashes="[3 3]")
        page.draw_rect(pymupdf.Rect(x - 64, 40, x + 64, 90),
                       color=GREEN if x == 528 else BLUE,
                       fill=PALE_GREEN if x == 528 else PALE_BLUE, width=1)
        text(page, (x - 59, 45, x + 59, 87), heading,
             size=14.5, bold=True, color=GREEN if x == 528 else BLUE)

    message(page, 72, 528, 122, "Obtener ventana, versión y datos")
    message(page, 528, 72, 152, "Entradas del cálculo", True)
    message(page, 72, 224, 182, "Calcular propuesta")
    message(page, 224, 376, 212, "Consultar rutas")
    message(page, 376, 224, 242, "Rutas y distancias", True)
    message(page, 224, 72, 272, "Propuesta", True)
    message(page, 72, 528, 302, "Guardar propuesta, entradas y versión")
    message(page, 528, 72, 332, "Identificador de la propuesta", True)

    page.draw_rect(pymupdf.Rect(8, 352, 592, 382),
                   color=None, fill=PALE_GREEN)
    text(page, (12, 356, 588, 380),
         "Revisión posterior por el administrador",
         size=15, bold=True, color=GREEN)

    # Decisiones explícitas: no prolongar las columnas técnicas en esta etapa.
    for points in [
        [(188, 428), (100, 428), (100, 440)],
        [(300, 454), (300, 480)],
        [(300, 530), (300, 548), (150, 548), (150, 564)],
        [(195, 505), (184, 505), (184, 532), (18, 532), (18, 676), (150, 676)],
        [(270, 608), (308, 608)],
        [(150, 652), (150, 702)],
        [(428, 652), (428, 676), (150, 676)],
        [(548, 608), (580, 608), (580, 702)],
    ]:
        flow_arrow(page, points)
    page.draw_circle((150, 676), 2, color=GREY, fill=GREY)

    page.draw_rect(pymupdf.Rect(188, 402, 412, 454),
                   color=GREEN, fill=PALE_GREEN, width=1)
    text(page, (194, 408, 406, 450),
         "Administrador:\nrevisar propuesta guardada", size=15)

    page.draw_rect(pymupdf.Rect(195, 480, 405, 530),
                   color=GREEN, fill=PALE_GREEN, width=1)
    text(page, (201, 484, 399, 526),
         "PostgreSQL:\ncomprobar vigencia", size=14.5)
    decision(page, 150, 608, "¿Hay producto\npara lo asignado?")
    decision(page, 428, 608, "¿Hay espacio en los hubs\npara lo asignado?")

    flow_box(page, (12, 440, 176, 506), "Rechazada",
             "Guardar la decisión", color=GREY, fill=(0.97, 0.97, 0.98))
    flow_box(page, (322, 702, 588, 790), "Confirmada",
             "Guardar plan, asignaciones y reservas\nen una sola transacción SQL")
    flow_box(page, (12, 702, 278, 790), "Recalcular",
             "Marcar obsoleta la propuesta\ny solicitar un nuevo cálculo",
             color=GREY, fill=(0.97, 0.97, 0.98))

    for bounds, label in [
        ((96, 402, 185, 425), "Rechazar"),
        ((310, 456, 398, 479), "Aprobar"),
        ((202, 530, 294, 550), "Vigente"),
        ((38, 508, 172, 530), "Datos cambiados"),
        ((274, 581, 306, 605), "Sí"),
        ((158, 653, 190, 674), "No"),
        ((436, 653, 468, 674), "No"),
        ((550, 581, 582, 605), "Sí"),
    ]:
        text(page, bounds, label, size=13.5, color=GREY)

    document.set_metadata({
        "title": "Secuencia de cálculo manual y confirmación de una propuesta",
        "author": "Elaboración propia",
        "subject": "Cálculo previo, revisión administrativa y confirmación SQL",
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

