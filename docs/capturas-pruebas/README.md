# Prueba visual de documentos ficticios

Capturas de VIGÍA ejecutado en un runner Windows aislado, tras importar cinco XML sintéticos. Las capturas se muestran completas, con una banda explicativa añadida encima. No contienen datos de una instalación de usuario.

- [Listado de las 121 fichas importadas](documentos-121-fichas.png).
- [Ficha de ejemplo y punto en el mapa](documentos-ficha-mapa.png).

**El marcador es aproximado por municipio. No señala una vivienda ni demuestra que la dirección se haya geocodificado.** En la prueba automatizada de integración fueron 121 fichas, 119 puntos municipales y 2 fichas sin municipio ni punto. Los casos sin municipio tampoco conservaron el texto de dirección en esa prueba.

La [ejecución Windows que tomó estas capturas](https://github.com/StudioLexair/lexair-geo/actions/runs/50133006437) utilizó el instalador de una compilación de pruebas anterior, importó los XML en una instalación desechable y verificó los recuentos antes de abrir la interfaz. La [prueba de integración detallada](https://github.com/StudioLexair/lexair-geo/actions/runs/50079170518) verificó el carácter municipal de los puntos con PostGIS. No se probó la instalación real del usuario.

## Prueba posterior: calles y entrecalles

[Ver ficha y tramo en el mapa](tramo-osm-ficha-mapa.png) · [Ver búsqueda](tramo-osm-busqueda.png) · [Resultados agregados](resultados-tramos-osm.json).

Las imágenes muestran una instalación Windows efímera, personas ficticias y
tramos públicos OSM. A las capturas completas se les añadió una banda de
contexto por encima. El punto es aproximado entre cruces: **no señala una casa
ni prueba que nadie resida allí**. En la captura de la ficha aparecen otros
marcadores de otras fichas ficticias importadas en el mismo ensayo.

- De 1.200 combinaciones diferentes de tramos públicos OSM, 1.190 obtuvieron
  punto, 3 no se encontraron y 7 se consideraron ambiguas. Ninguno de los
  puntos devueltos se apartó más de 5 m del oráculo geométrico de Shapely en
  esta batería. Son pruebas automatizadas con la misma cartografía, no
  comprobación física ni validación independiente de la realidad de OSM.
- Los cinco XML **originales** contenían combinaciones ficticias: 0 encontraron
  un tramo, 116 no se encontraron, 3 eran incompletas/ambiguas y 2 carecían de
  municipio. No se inventaron cruces para que pasaran la prueba.
- Se generaron copias con los mismos registros ficticios y tramos públicos OSM
  del municipio correspondiente (se completó Santa Clara en dos filas sin
  municipio y se vaciaron consejo/CDR ficticios). Importación aislada: 121
  fichas, 119 puntos entre calles y 2 puntos municipales por ambigüedad. La API
  devolvió los 121 al mapa y los 119 de tramo coincidieron con el oráculo.
- [Prueba PostGIS de 1.200 tramos](https://github.com/StudioLexair/lexair-geo/actions/runs/50138387218),
  [XML, importación y mapa](https://github.com/StudioLexair/lexair-geo/actions/runs/50142253816),
  [Windows y captura](https://github.com/StudioLexair/lexair-geo/actions/runs/50145427021).

La cobertura depende de calles nombradas y nodos compartidos en OSM. Se excluyen
vías etiquetadas como puentes o túneles y solo se consideran vías completamente
contenidas en un municipio. Faltan selección manual de candidatos ambiguos,
resolución fiable de alias y números de vivienda, y pruebas en el equipo del
usuario. La importación con búsqueda de calles admite hasta 200 filas por libro
para no bloquear el sistema; requiere `locations.write` y confirma después de la
validación. La importación puede modificar fichas por código: solo ensayar en
una base aislada. No se ha publicado una nueva release.
