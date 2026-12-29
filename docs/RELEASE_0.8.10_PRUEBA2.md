# VIGÍA 0.8.10 · prueba 2

**Versión preliminar, no apta para producción.** Utilícela exclusivamente con
**datos ficticios en una máquina virtual o equipo limpio y aislado**, sin
instalación anterior ni conexión a redes compartidas o Internet. No la instale
sobre datos reales ni sobre una instalación existente: la migración y la
restauración completas no están validadas.

## Cambio en el instalador

Esta candidata intenta reconocer un registro `postmaster.pid` residual cuando
su identificador no corresponde a un proceso y no se detectan procesos de
PostgreSQL, Node o VIGÍA activos. Si se elige conservar, mantiene la base. Si
se elige borrar y se confirma, vuelve a comprobar antes de eliminarla. Es
intencionalmente conservadora: un PostgreSQL o Node ajeno puede bloquear la
operación; no los detiene por ese motivo.

**Limitaciones importantes:** la doble comprobación no impide por completo que
un servidor se vuelva a abrir antes del borrado. Si el borrado falla, puede ser
parcial. No se ha validado el comportamiento con distintos usuarios de Windows,
todas las instalaciones anteriores o todos los tipos de enlace de carpeta.
No se garantiza la preservación o recuperación de datos. No borre archivos de
la base manualmente para probar el instalador.

## Qué se probó

- [Windows y compilación](https://github.com/StudioLexair/lexair-geo/actions/runs/52535472988): instaladores y arranque; ensayo de cierre de servidor activo con conservación en el instalador Servidor.
- [Interfaz y proceso ajeno ficticio](https://github.com/StudioLexair/lexair-geo/actions/runs/52534352810): conservar y borrar con PID residual, PID reutilizado y proceso ajeno simulado.
- [TodoEnUno con PostgreSQL ficticio](https://github.com/StudioLexair/lexair-geo/actions/runs/52547521814): conservar y leer una fila de prueba, borrar con PID residual y borrar con PostgreSQL activo. La máquina era un runner efímero, no el equipo del usuario.
- [CI de código](https://github.com/StudioLexair/lexair-geo/actions/runs/52326271238) y [PostGIS](https://github.com/StudioLexair/lexair-geo/actions/runs/52326273662): pasaron en el código de aplicación anterior a los cambios del instalador.

La base integrada todavía usa autenticación `trust`. Siguen pendientes TLS,
revisión completa de permisos, restauración en otro equipo, migración segura y
protección ante reaperturas concurrentes. La sincronización Oracle de escritura
y la fusión de duplicados permanecen desactivadas. La importación PDF es
experimental. Los ensayos no constituyen una auditoría de seguridad.

El instalador es `Vigia-0.8.10-prueba.2-TodoEnUno-x64.exe`; la versión interna
de la aplicación sigue mostrando 0.8.10. El archivo SHA-256 sirve para verificar
la integridad de la descarga, no certifica su seguridad.
