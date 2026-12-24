# VIGÍA 0.8.10 · candidata de prueba, no apta para datos reales

Esta candidata incorpora correcciones posteriores a la 0.8.9: protección de
PATCH parcial, revisión orientativa de nombres similares, denominación visual
configurable para grupos, ficha organizada, acciones de estado por lote y
ampliación de la consulta de auditoría. La fusión permanece desactivada.

Las importaciones CSV/XML vuelven a comprobar visibilidad de fichas existentes
y escriben el trabajo y su auditoría en la misma transacción. El historial
muestra solamente eventos que realmente se hayan registrado: no recupera
cambios anteriores sin auditoría, valores previos ni todos los tipos de evento.

**No es una versión terminada ni segura para producción.** La base integrada
sigue utilizando PostgreSQL `trust`; la seguridad de red, TLS, permisos de
todas las rutas, copia/restauración integral y eliminación de todos los datos
no están completamente resueltos. No importar ni almacenar datos reales, no
exponer en redes compartidas o Internet y no instalar sobre una instalación
real. Utilizar exclusivamente datos ficticios en un entorno aislado.

La compilación y ensayos de GitHub Actions son automatizados en equipos
efímeros. No equivalen a una prueba en el equipo del usuario ni a una auditoría
integral. Consultar `docs/CONTINUIDAD_VIGIA.md` para las evidencias y sus límites.


## Ensayos automatizados

- [CI de código y widgets](https://github.com/StudioLexair/lexair-geo/actions/runs/51586747523).
- [Integración PostGIS](https://github.com/StudioLexair/lexair-geo/actions/runs/51586750077).
- [Compilación e instalación Windows](https://github.com/StudioLexair/lexair-geo/actions/runs/51586752672).
- [Actualización 0.8.9 → 0.8.10 con datos ficticios](https://github.com/StudioLexair/lexair-geo/actions/runs/51591466592): cuenta, una ficha, coordenadas y vías, en un runner efímero. No valida todos los datos ni el equipo del usuario.
