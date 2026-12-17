# Prueba visual de documentos ficticios

Capturas de VIGÍA ejecutado en un runner Windows aislado, tras importar cinco XML sintéticos. Las capturas se muestran completas, con una banda explicativa añadida encima. No contienen datos de una instalación de usuario.

- [Listado de las 121 fichas importadas](documentos-121-fichas.png).
- [Ficha de ejemplo y punto en el mapa](documentos-ficha-mapa.png).

**El marcador es aproximado por municipio. No señala una vivienda ni demuestra que la dirección se haya geocodificado.** En la prueba automatizada de integración fueron 121 fichas, 119 puntos municipales y 2 fichas sin municipio ni punto. Los casos sin municipio tampoco conservaron el texto de dirección en esa prueba.

La [ejecución Windows que tomó estas capturas](https://github.com/StudioLexair/lexair-geo/actions/runs/50133006437) utilizó el instalador de una compilación de pruebas anterior, importó los XML en una instalación desechable y verificó los recuentos antes de abrir la interfaz. La [prueba de integración detallada](https://github.com/StudioLexair/lexair-geo/actions/runs/50079170518) verificó el carácter municipal de los puntos con PostGIS. No se probó la instalación real del usuario.
