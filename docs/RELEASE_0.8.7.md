# VIGÍA 0.8.7 · Candidata para pruebas

**Estado:** compilación y validación en curso. Solo para datos ficticios en una red aislada; no apta para producción. No instalar sobre una base de datos real ni actualizar una instalación existente sin respaldo independiente y procedimientos probados.

## Novedades desde la última release pública de prueba 0.8.0

- Ficha lateral más completa: edición, ubicación mediante pin y fotografía; panel ajustable y correcciones de pestañas en ventanas estrechas.
- Mapa operativo: posición con teclado, confirmación ante desplazamientos grandes e indicador de frescura de agrupaciones.
- Cola para revisar ubicaciones pendientes, con acciones por lote y auditoría; vistas personales guardadas.
- Tablero de calidad y búsqueda de parejas posiblemente duplicadas; comparación, diagnóstico limitado y simulación de ficha principal **sin fusionar**. Solo superadministración accede al diagnóstico y el acceso al informe exige permisos de datos exactos.
- Endurecimiento del saneador de metadatos de auditoría. Funciones internas experimentales de captura y cifrado para estudiar conservación futura; no son una solución de respaldo ni restauración, no cuentan con custodia de claves y no están conectadas a la fusión o a rutas HTTP.

## Advertencias imprescindibles

1. PostgreSQL local integrado aún usa `trust`; faltan TLS verificable, aislamiento de red y revisión de privilegios. No exponer a Internet ni usar datos reales.
2. La actualización desde 0.7.0 intacta y la recuperación desde un respaldo no están demostradas. No son equivalentes a una reinstalación exitosa con datos sintéticos en CI.
3. La fusión de duplicados está deshabilitada; el diagnóstico es parcial, puede quedar desactualizado y no garantiza conservación ni recuperación.
4. La dirección inversa es aproximada y requiere comprobación. Los ensayos en runners Windows no sustituyen pruebas en los equipos finales, audio, servidor de 8 GB y segundo cliente.
5. El modo SQLite independiente y la IA offline no están implementados.

Los instaladores Windows y el ZIP portable que produzca el workflow incluyen el mapa que valida ese build; el paquete de servidor independiente no incluye mapas y requiere generarlos aparte. Consultar `MAP_DATA.md`. Los mapas incluyen datos © OpenStreetMap contributors (ODbL).

Esta candidata debe publicarse como **pre-release**, solo después de comprobar CI, PostGIS, compilación y los activos generados para el commit exacto. Ver `ESTADO_DESARROLLO.md` y `CATALOGO_ESTADO_087.md` para estado y pendientes.
