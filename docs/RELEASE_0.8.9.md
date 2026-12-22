# VIGÍA 0.8.9 · versión preliminar para pruebas

## Novedades

- La búsqueda y la importación XML pueden localizar una calle entre dos
  entrecalles, usando los trazados públicos OpenStreetMap de Villa Clara.
  El marcador representa aproximadamente el tramo; no identifica ni verifica
  una vivienda ni su número.
- En la importación XML se revisa primero la validación y se confirma antes de
  importar. La búsqueda por calles está limitada a 200 filas por libro y requiere
  permiso de ubicación. Se informan los tramos que no se encuentran o son
  ambiguos; en esos casos se mantiene una referencia aproximada municipal.
- Incluye 6.228 segmentos de vía con nombre y cinco copias de prueba en
  `datos_ejemplo\tramos_osm`. Personas y códigos de estos documentos son
  ficticios; sus descripciones corresponden a tramos públicos, no a viviendas.
- Incluye los cambios posteriores a 0.8.8 para mostrar errores de creación de
  persona, crear/renombrar grupos y mejorar la validación CSV/XML.

## Límites importantes

- Datos cartográficos © OpenStreetMap contributors, licencia ODbL 1.0. Pueden
  faltar calles, cruces o nombres alternativos; no todos los tramos se pueden
  localizar. No hay todavía selector manual de candidatos ambiguos.
- Las ubicaciones verificadas o manuales no se sustituyen mediante la mejora;
  la importación, no obstante, puede actualizar otros datos de fichas existentes
  por código. No importe los ejemplos en una base con datos reales.
- Los XML originales de ejemplo incluyen direcciones ficticias que no resultaron
  localizadas en la prueba; use los de `tramos_osm` en un entorno aislado si
  desea reproducirla. Las dos filas sin municipio de los originales no guardan
  todavía el texto de dirección.
- Excel XLS/XLSX, Word y PDF no están implementados. Cambiar la palabra global
  «Grupo» y la fusión de duplicados tampoco están terminados.
- Se ensaya la reinstalación y conservación en runners de Windows con datos
  ficticios. No se ha probado una actualización de 0.8.8 a 0.8.9 en el equipo
  del usuario ni la restauración de respaldo. Haga copia independiente antes de
  cualquier instalación; la opción de borrar afecta a datos del usuario efectivo,
  no necesariamente a configuración, registros ni copias externas.
- El servidor integrado sigue usando PostgreSQL local con `trust`; no hay TLS
  listo para producción ni seguridad de red validada. Pruebe solo con datos
  ficticios en una red aislada, sin exposición a Internet.

Pruebas de 1.200 tramos públicos OSM: 1.190 encontrados, 3 no encontrados,
7 ambiguos, sin discrepancias >5 m respecto del oráculo geométrico basado en
la misma cartografía. Cinco libros de copia: 121 fichas, 119 puntos por tramo,
2 puntos municipales, todos consultables por API de mapa. No se comprobó
físicamente la realidad de los cruces.
