# Material complementario de la Memoria: matching mediante Food Hubs

Datos, registros de ejecución y scripts que respaldan la Memoria de Titulación de Ingeniería Civil Telemática de la Universidad Técnica Federico Santa María de Oscar Martin Alonso Carrasco Reyes:

**Desarrollo y evaluación de un sistema de matching entre oferta agrícola y demanda de concesionarias del PAE mediante Food Hubs.**

Este repositorio acompaña el documento de la Memoria. Conserva evidencia de las evaluaciones realizadas y los archivos necesarios para volver a analizar sus resultados y generar las figuras cuantitativas.

## Versión de la plataforma

Las evaluaciones se vinculan con [Melexor/foodhubsApp](https://github.com/Melexor/foodhubsApp), commit:

```text
77e5fd0cbf6ab7c7b8de24cd2cd209af83b2736e
```

El repositorio de la aplicación tiene acceso restringido. Aquí se incluyen las copias de fuentes conservadas durante la evaluación; no se distribuye la aplicación completa. Para repetir pruebas que requieren su checkout, como las unitarias originales y parte de la preparación SQL, se necesita acceso al código de esa versión.

## Dónde encontrar cada evidencia

Se mantienen las rutas citadas en el anexo. Todas las carpetas siguientes son relativas a `Investigacion/`.

| Carpeta o archivo | Contenido y punto de entrada |
| --- | --- |
| [`verificacion_unitaria_2026-12-10/`](Investigacion/verificacion_unitaria_2026-12-10/) | `registro.json`, `vitest.json` y `ejecucion.log`: nueve archivos y 61 pruebas unitarias. |
| [`evaluacion_matching_77e5fd0/`](Investigacion/evaluacion_matching_77e5fd0/) | `entradas.json` y protocolos de los cinco casos de demostración. |
| [`evaluacion_matching_77e5fd0/ejecucion_geometrica/`](Investigacion/evaluacion_matching_77e5fd0/ejecucion_geometrica/) | `resultados_matching.json`: propuestas, repeticiones y comparación del orden de entrada. También contiene fuentes archivadas y el protocolo de ejecución. |
| [`evaluacion_matching_77e5fd0/ejecucion_geometrica/analisis/`](Investigacion/evaluacion_matching_77e5fd0/ejecucion_geometrica/analisis/) | `cobertura_por_producto.csv`, `puntos_retiro.csv` y `grafos_y_verificacion.json`. |
| [`integracion_sql_77e5fd0/`](Investigacion/integracion_sql_77e5fd0/) | `resumen_verificacion.json`, `ultima_ejecucion.json` y `protocolo.txt`: fuentes SQL, preparación del entorno, ocho archivos de pruebas y dos comprobaciones concurrentes. |
| [`rendimiento_matching_2026-12-11/`](Investigacion/rendimiento_matching_2026-12-11/) | `mediciones.csv` y `mediciones.json`: 500 mediciones, cien por caso. `resumen.json` y `resumen.csv` contienen las estadísticas. |
| [`escenario_matching_77e5fd0/`](Investigacion/escenario_matching_77e5fd0/) | Catálogos y archivos de demostración necesarios para preparar o verificar las entradas. |
| [`evidencia_codigo_foodhubs_77e5fd0.csv`](Investigacion/evidencia_codigo_foodhubs_77e5fd0.csv) | Relación entre afirmaciones sobre la implementación y archivos de código. |

Los scripts están en [`scripts/`](scripts/). Las tres figuras cuantitativas de Resultados se conservan en [`Figuras/`](Figuras/), en PDF vectorial, SVG y PNG. Los registros de su generación identifican las fuentes y comprobaciones utilizadas.

Los archivos originales se copiaron byte por byte. Los protocolos conservan su redacción histórica: algunos describen la preparación previa a una evaluación posterior. Para conocer los resultados ejecutados deben consultarse los reportes correspondientes. Los registros de intentos iniciales también se conservan.

## Verificar la integridad de la entrega

Desde la raíz de este repositorio:

```powershell
python scripts/verificar_material.py
```

`MANIFIESTO.json` identifica los archivos de esta entrega mediante tamaño y SHA-256. El verificador no modifica los datos. Para regenerar archivos o ejecutar nuevos ensayos, se recomienda trabajar sobre una copia y guardar las salidas por separado.

## Volver a analizar los resultados guardados

Estos comandos utilizan la biblioteca estándar de Python y no vuelven a ejecutar el matching ni a medir tiempos:

```powershell
python scripts/analizar_puntos_retiro.py --entradas Investigacion/evaluacion_matching_77e5fd0/entradas.json --matching Investigacion/evaluacion_matching_77e5fd0/ejecucion_geometrica/resultados_matching.json --salida resultados/puntos_retiro

python scripts/resumir_rendimiento_matching.py --mediciones Investigacion/rendimiento_matching_2026-12-11/mediciones.json --salida resultados/tiempos
```

Los comandos reconstruyen los indicadores y resúmenes a partir de las entradas y salidas conservadas. `resultados/` se reserva para esas salidas y no forma parte de la evidencia original.

## Regenerar las figuras cuantitativas

Se utilizaron Python 3.14.5, Matplotlib 3.11.2 y NumPy 2.5.5. En un entorno de Python compatible:

```powershell
python -m venv .venv
.venv\Scripts\Activate.ps1
python -m pip install -r requirements-graficos.txt

python scripts/generar_cobertura_demostracion.py
python scripts/generar_flujos_caso02.py
python scripts/generar_histogramas_tiempos.py
```

Estos generadores comprueban sus datos de origen antes de escribir las figuras. Los demás scripts de diagramas utilizan PyMuPDF; se conserva su dependencia en `requirements-diagramas.txt`.

## Repetir cálculos y pruebas

Los protocolos originales describen las condiciones, los comandos y las versiones utilizadas:

- [Preparación de entradas](Investigacion/evaluacion_matching_77e5fd0/protocolo.txt).
- [Ejecución geométrica](Investigacion/evaluacion_matching_77e5fd0/ejecucion_geometrica/protocolo_ejecucion.txt).
- [Integración SQL y concurrencia](Investigacion/integracion_sql_77e5fd0/protocolo.txt).
- [Medición de tiempos](Investigacion/rendimiento_matching_2026-12-11/protocolo.txt).

La reproducción completa requiere preparar las dependencias indicadas. Los scripts de PostgreSQL portable y parte de la preparación del entorno se desarrollaron para Windows. Las rutas `C:\Users\...` y los directorios temporales de los registros identifican el entorno histórico y no deben interpretarse como archivos disponibles en otro equipo. Los servidores temporales se detuvieron al finalizar las pruebas.

## Alcance de los resultados

Se utilizan datos comerciales de demostración y nodos de prueba, sin usuarios reales. Cada demanda se calcula por separado sobre la misma disponibilidad inicial. Los resultados geométricos emplean Haversine y no consultan OSRM. El análisis de puntos de retiro cuenta ubicaciones distintas por demanda y ventana; no mide viajes ni ahorros de transporte. Las 500 mediciones corresponden al cálculo local y excluyen SQL, red, confirmación e interfaz.

Este repositorio conserva las evaluaciones ya realizadas. Publicar el material no constituye una nueva ejecución ni una validación de la operación física del sistema.
