"""Relaciones principales del matching en PDF vectorial, SVG y PNG.

Requiere PyMuPDF. Ejecutar desde la raíz de la Memoria:
    python scripts/generar_entidades_matching.py

Basado en las migraciones SQL originales del commit 77e5fd0 archivadas en
Investigacion/integracion_sql_77e5fd0/fuentes_codigo/supabase/migrations/.
Cada flecha representa una clave foránea y apunta al registro referenciado.
Se muestran entidades y atributos seleccionados, no el esquema completo.
En particular, matching_plans no tiene una clave foránea hacia demands.
Título, número y fuente se mantienen en LaTeX.
"""

from pathlib import Path
import math

import pymupdf


ROOT = Path(__file__).resolve().parents[1]
DESTINATION = ROOT / "Figuras" / "entidades_matching"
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


def entity(page, bounds, heading, table, detail, confirmed=False):
    x0, y0, x1, y1 = bounds
    color, fill = (GREEN, PALE_GREEN) if confirmed else (BLUE, PALE_BLUE)
    page.draw_rect(pymupdf.Rect(bounds), color=color, fill=fill, width=1)
    text(page, (x0 + 5, y0 + 10, x1 - 5, y0 + 34),
         heading, size=15.5, bold=True, color=color)
    text(page, (x0 + 5, y0 + 35, x1 - 5, y0 + 55),
         table, size=12.5, color=GREY)
    text(page, (x0 + 5, y0 + 60, x1 - 5, y1 - 5), detail)


def reference(page, points):
    shape = page.new_shape()
    shape.draw_polyline(points)
    shape.finish(color=GREY, width=1.4, closePath=False)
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
    shape.finish(color=GREY, fill=GREY, closePath=True)
    shape.commit()


def main():
    document = pymupdf.open()
    page = document.new_page(width=600, height=787)

    # Claves foráneas: la punta indica el registro al que se hace referencia.
    reference(page, [(102, 140), (102, 100)])  # offers -> producer_sites
    reference(page, [(498, 140), (498, 100)])  # demands -> concessionaire_sites
    reference(page, [(388, 194), (410, 194)])  # matching_runs -> demands
    reference(page, [(300, 248), (300, 296)])  # confirmed_plan_id, opcional
    reference(page, [(498, 296), (498, 248)])  # demand_items -> demands
    reference(page, [(300, 454), (300, 404)])  # assignments -> plans
    reference(page, [(212, 508), (102, 508), (102, 248)])  # -> offers
    reference(page, [(388, 508), (498, 508), (498, 404)])  # -> demand_items
    reference(page, [(300, 562), (300, 614)])  # -> storage_allocation_id único
    reference(page, [(388, 668), (410, 668)])  # allocations -> food_hubs

    entity(page, (14, 12, 190, 100), "Predio de origen",
           "producer_sites", "Ubicación")
    entity(page, (410, 12, 586, 100), "Bodega de destino",
           "concessionaire_sites", "Ubicación")
    entity(page, (14, 140, 190, 248), "Oferta", "offers",
           "Producto, cantidad\ny precio; disponibilidad")
    entity(page, (212, 140, 388, 248), "Propuesta", "matching_runs",
           "Versión y entradas;\nresultado del cálculo")
    entity(page, (410, 140, 586, 248), "Demanda", "demands",
           "Fecha de entrega")
    entity(page, (212, 296, 388, 404), "Plan confirmado", "matching_plans",
           "Ventana prevista\nde almacenamiento", confirmed=True)
    entity(page, (410, 296, 586, 404), "Ítem de demanda", "demand_items",
           "Producto y cantidad")
    entity(page, (212, 454, 388, 562), "Asignación", "matching_assignments",
           "Cantidad asignada\ny precio unitario", confirmed=True)
    entity(page, (212, 614, 388, 722), "Reserva", "hub_storage_allocations",
           "Cantidad, intervalo\ny estado", confirmed=True)
    entity(page, (410, 614, 586, 722), "Food Hub", "food_hubs",
           "Ubicación\ny capacidad")

    text(page, (306, 252, 408, 292), "Si se\nconfirma", size=13, color=GREY)
    text(page, (306, 567, 408, 609), "Una reserva\npor asignación", size=13, color=GREY)
    text(page, (14, 731, 586, 754),
         "Cada flecha apunta al registro referenciado.", color=GREY)
    text(page, (14, 758, 586, 783),
         "Las reservas manuales pueden existir sin asignación.", color=GREY)

    document.set_metadata({
        "title": "Relaciones principales entre propuestas y asignaciones",
        "author": "Elaboración propia",
        "subject": "Entidades seleccionadas y referencias del esquema SQL de matching",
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
