# Material complementario de la Memoria

Datos, resultados y scripts de la Memoria sobre matching de oferta agrícola y demanda del PAE mediante Food Hubs, de Ingeniería Civil Telemática de la UTFSM.

Incluye cinco casos de demostración, pruebas unitarias y SQL, y 500 mediciones de tiempo.

## Contenido

- [Pruebas unitarias](Investigacion/verificacion_unitaria_2026-12-10/): reportes de las 61 pruebas.
- [Evaluación del matching](Investigacion/evaluacion_matching_77e5fd0/): entradas, propuestas, cobertura y puntos de retiro.
- [Pruebas SQL](Investigacion/integracion_sql_77e5fd0/): registros de confirmación, almacenamiento y concurrencia.
- [Tiempos de cálculo](Investigacion/rendimiento_matching_2026-12-11/): las 500 mediciones y sus resúmenes.
- [Datos de preparación](Investigacion/escenario_matching_77e5fd0/): catálogos y configuración de los casos.
- [Scripts](scripts/): preparación de datos, análisis y generación de figuras.
- [Figuras](Figuras/): gráficos utilizados en Resultados.

## Uso

Para comprobar los archivos contra `MANIFIESTO.json`:

```powershell
python scripts/verificar_material.py
```

Para generar los gráficos:

```powershell
python -m pip install -r requirements-graficos.txt
python scripts/generar_cobertura_demostracion.py
python scripts/generar_flujos_caso02.py
python scripts/generar_histogramas_tiempos.py
```

Las instrucciones para repetir las evaluaciones están en los archivos `protocolo.txt` y `protocolo_ejecucion.txt` de las carpetas correspondientes.

La versión evaluada de la aplicación es [foodhubsApp, commit 77e5fd0](https://github.com/Melexor/foodhubsApp/tree/77e5fd0cbf6ab7c7b8de24cd2cd209af83b2736e). Ese repositorio es privado; algunas pruebas requieren acceso a su código completo.
