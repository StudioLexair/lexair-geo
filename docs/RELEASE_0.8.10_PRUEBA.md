# VIGÍA 0.8.10 · versión preliminar para pruebas

**Esta versión NO está terminada ni es apta para producción.** Úsela solo para
probar con datos ficticios en una máquina virtual o equipo de pruebas aislado,
sin instalación anterior ni información real. No la instale sobre una
instalación existente y no la exponga a redes compartidas ni a Internet.

La base PostgreSQL integrada aún utiliza `trust`; la seguridad de red y TLS,
la revisión completa de permisos, la restauración en otro equipo y el borrado
integral siguen pendientes. Las pruebas automáticas no son una auditoría ni
una garantía de conservación de datos. El instalador puede detectar y modificar
instalaciones y datos anteriores: cambie a una máquina virtual limpia antes de
probar. No importe documentos con datos reales.

## Qué incluye

- Fichas de personas y grupos, denominaciones configurables, acciones de estado
  por lote y consulta del historial de eventos registrados.
- Importación con revisión de CSV, XML, Excel y tablas DOCX; PDF textual es
  **experimental**, no hace OCR y puede extraer contenido incorrecto. Compruebe
  siempre las filas frente al original; no se garantiza fidelidad universal.
- Mapa local y catálogo de vías con datos de © OpenStreetMap contributors,
  licencia ODbL. Los puntos estimados de calles no comprueban una vivienda.
- Controles de acceso y correcciones de permisos en desarrollo. La fusión de
  duplicados está desactivada. La sincronización Oracle con escritura también
  está desactivada mientras se revisa; la simulación solo registra metadatos.

## Descarga y prueba

El archivo `Vigia-0.8.10-TodoEnUno-x64.exe` es el instalador para Windows x64.
La etiqueta de esta publicación incorpora `prueba.1`; la aplicación muestra
la versión interna 0.8.10. El archivo `SHA256SUMS-0.8.10-prueba.1.txt` permite
comprobar la integridad de la descarga. No es una certificación de seguridad.

## Ensayos automatizados y límites

- [CI de código y widgets](https://github.com/StudioLexair/lexair-geo/actions/runs/52321390127).
- [Integración PostGIS con datos ficticios](https://github.com/StudioLexair/lexair-geo/actions/runs/52321393352).
- [Compilación, instalador de servidor y arranque Windows](https://github.com/StudioLexair/lexair-geo/actions/runs/52321396396).

Estas pruebas se ejecutan en entornos efímeros. No prueban todos los equipos,
perfiles, archivos, permisos, fallos ni la recuperación de datos reales. El
archivo del instalador Todo en Uno solo se publicará después de comprobarlo en
un runner aislado. El desarrollo de seguridad y restauración continúa.
