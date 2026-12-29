# VIGÍA 0.8.11 · versión preliminar

**Solo para pruebas con datos ficticios en una máquina virtual o equipo limpio
y aislado.** No es apta para producción ni para instalar sobre datos reales o
instalaciones existentes. No la exponga a redes compartidas ni a Internet.

Esta versión actualiza el número de versión de VIGÍA a **0.8.11**. Conserva la
corrección del instalador probada en 0.8.10 prueba 2 para un `postmaster.pid`
residual; no incluye una solución nueva de seguridad o migración.

El instalador intenta identificar un PID residual y pregunta si se conservan o
se borran los datos. Su comprobación no impide por completo que un servidor se
vuelva a abrir durante la eliminación. Si el borrado falla, los datos podrían
quedar parcialmente eliminados. Procesos PostgreSQL o Node ajenos pueden
bloquear la operación. No se han validado todos los perfiles de Windows ni los
enlaces de carpetas; no borre el PID manualmente.

Siguen pendientes TLS, la revisión completa de permisos, la migración y la
restauración completas; PostgreSQL integrado todavía usa `trust`. Las pruebas
automáticas con datos ficticios no garantizan seguridad ni recuperación en un
equipo real. La fusión de duplicados y la sincronización Oracle de escritura
permanecen desactivadas; la importación PDF es experimental.

## Pruebas automatizadas

- [CI general](https://github.com/StudioLexair/lexair-geo/actions/runs/52552511446).
- [Integración PostGIS](https://github.com/StudioLexair/lexair-geo/actions/runs/52552514821).
- [Compilación Windows y versión nativa instalada](https://github.com/StudioLexair/lexair-geo/actions/runs/52552508199).
- [TodoEnUno con PID residual y base PostgreSQL ficticia activa](https://github.com/StudioLexair/lexair-geo/actions/runs/52555564537).

## Descarga y comprobación

`Vigia-0.8.11-TodoEnUno-x64.exe` es el instalador de prueba para Windows x64.
La etiqueta de la release es `v0.8.11` y GitHub la marca como prerelease; la
aplicación y los metadatos del ejecutable indican 0.8.11. El archivo
`SHA256SUMS-0.8.11.txt` permite verificar la integridad de la descarga, no su
seguridad.
