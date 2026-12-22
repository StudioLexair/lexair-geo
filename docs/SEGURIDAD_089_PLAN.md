# Seguridad integral posterior a 0.8.9: plan y límites

Trabajo en desarrollo. No sustituye una auditoría ni habilita el uso con datos
reales, redes compartidas o Internet. La versión pública 0.8.9 no contiene los
cambios de esta rama. No publicar un instalador sin aprobación y verificación.

## Primer bloque de código

1. El valor predeterminado HOST del API pasa a `127.0.0.1`; el servidor integrado
   fija explícitamente este valor aunque exista HOST en el entorno. Un servidor
   independiente todavía puede configurar otro HOST explícitamente: esto **no**
   instala TLS, firewall ni autentica a los equipos de la red.
2. Los trabajos de importación y sus errores solo los consulta quien los creó,
   mientras conserve acceso al grupo de destino. La regla también limita al
   superadministrador; los trabajos sin creador no son accesibles desde estas
   rutas. No modifica los registros de auditoría ni limita por sí sola las
   escrituras de las importaciones.
3. El instalador advierte que el borrado afecta a la base del usuario efectivo y
   que configuración, registros y copias externas pueden permanecer. No cambia
   el alcance del borrado ni demuestra recuperación. Los cambios requieren
   comprobación real en Windows antes de entregarse.

## Pendientes obligatorios por sección

- **Base:** sustituir `trust`, roles separados para migración y aplicación,
  secretos seguros, ACL y actualización segura sin poner en riesgo bases previas.
- **Red:** diseñar TLS verificable, identidad de equipos, aislamiento y pruebas
  de clientes; hasta entonces solo red aislada con datos ficticios.
- **Respaldo:** diseñar y ejecutar restauración en una base aislada, incluyendo
  seguridad de archivos, roles, extensiones, claves y pruebas de interrupción.
  Un volcado creado sin restaurarlo no es una recuperación demostrada.
- **Instalador:** probar conservación, borrado, usuario efectivo, silencioso,
  desinstalación y escenarios de fallos. Copias externas no se eliminan.
- **Permisos:** revisar todas las rutas y el control por ficha; CSV y XML pueden
  actualizar registros existentes por código sin comprobación integral por
  ficha. También revisar concurrencia, conflictos y ubicaciones. No importar
  datos reales mientras se investiga.
- **Auditoría:** revisar completitud, privacidad y atomicidad de operaciones;
  importación y registro de trabajo/auditoría son transacciones separadas.
- **Fallos:** el arranque puede interpretar un health HTTP ajeno como API propia;
  no confiar en servicios por su puerto o respuesta. Identificar de forma
  segura los procesos propios y verificar puertos ocupados, migraciones y cortes.

## Verificación

Registrar commit, resultados y enlaces concretos de CI, PostGIS y Windows en
`docs/CONTINUIDAD_VIGIA.md` al terminar cada bloque. Una prueba de CI con datos
ficticios no equivale a una auditoría, una prueba en el equipo del usuario ni
una garantía de preservación de datos.

## Prueba aislada de restauración (0.8.9 publicada)

[Windows 51108675819](https://github.com/StudioLexair/lexair-geo/actions/runs/51108675819)
creó una copia de la base ficticia y la restauró en otra base del mismo runner.
Coincidieron ficha, coordenadas y membresía; se comprobó existencia de la
cuenta y de auditoría. No prueba inicio de sesión sobre la copia, instalación
independiente ni procedimiento para el usuario; véase continuidad.
