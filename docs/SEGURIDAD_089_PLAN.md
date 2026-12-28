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


## Refuerzo posterior · candidata 0.8.10, seguridad aún incompleta

En `d0578bd` las importaciones CSV/XML bloquean las fichas y membresías
existentes de cada lote, comprueban visibilidad y vuelven a exigirla en el
conflicto de inserción, y el XML requiere `locations.write` para escribir
ubicaciones incluso sin geocodificación por calles. Las filas válidas, su
trabajo y auditoría por ficha se guardan en una transacción por solicitud:
un fallo de acceso o auditoría revierte los cambios y la auditoría anteriores
de esa solicitud. Los errores de validación pueden seguir dando lugar a una
importación de las filas válidas con estado `completed_with_errors`; no es
un modo de importar todo o nada respecto a las filas inválidas. No se registran
valores anteriores. La prueba incluye conflicto después de 500 filas y fallo
de auditoría final. No se ha probado con 50.000 filas ni todos los patrones de
concurrencia, pérdida de conectividad o procesos en red. Las reglas existentes
de sesión pueden conservar permisos en caché hasta 5 segundos.

CI `51586747523` success (82 unitarias API, 73 Flutter); PostGIS `51586750077`
success (156 de integración); Windows `51586752672` success, todos en
`e404673`. `51585783482` y `51585786510` fallaron compilación por un tipo
incorrecto; se corrigió en `b9e0d5d`. Estos ensayos no eliminan la deuda de
`trust`, TLS, identidad de servicio, otros permisos, restauración completa y
pruebas en equipo real. La candidata no es apta para datos reales ni redes.


## Identidad de arranque local · avance parcial

`9279f33` dejó de dar por propio cualquier servicio HTTP que responda 200.
Para el proceso API recién iniciado comprueba desafío efímero mediante HMAC y
usa conexión directa al bucle local. El secreto no se envía en la petición;
no protege contra quien pueda leer el entorno del proceso, no autentica el
servidor de mapas y no reemplaza TLS ni identidad integral de procesos.
La prueba Windows `51598673950` simuló un HTTP 200 ajeno en el puerto 3000:
la aplicación inició su API en 3001 y no se observó una solicitud a la ruta de autenticación en el servicio ajeno. El registro solo incluía la primera línea de cada solicitud y el inicio de sesión se efectuó directamente contra la API propia, por lo que no demuestra que nunca se enviaran credenciales.
No cubre todos los tiempos de carrera ni ataques locales. Al no reutilizar API
previas pueden acumularse procesos y puertos; resolver cierre y propiedad segura
antes de distribuir. CI `51594928982`, PostGIS `51593748776`, Windows build
`51594932022` y actualización `51598673806` success; ver commits en continuidad.

En `46e75f9` el API y mosaicos locales nuevos escuchan el cierre del canal de su
cliente. Windows `51603315613` comprobó que esos Node finalizan después de
terminar forzosamente el cliente en un runner aislado. No cubre procesos
anteriores, el cierre normal, concurrencia, PostgreSQL o todas las carreras.
`51603315691` probó la actualización ficticia y terminó correctamente. La
identidad del servidor, el ciclo de vida y la seguridad integral siguen siendo
asuntos separados; no usar esta prueba como justificación para publicar.

## Entorno y fallos al consultar PostgreSQL · avance parcial

El modo integrado `7bf64f5` fija la URL local de migración, filtra `PG*`,
`MIGRATION_DATABASE_URL` y `NODE_OPTIONS` heredadas en los procesos que pasan
por el entorno controlado, y comprueba códigos de salida y respuestas antes de
interpretar la base o recuentos. El ensayo ficticio Windows `51610494845`
arrancó con tres variables PG/migración deliberadamente incompatibles; la
actualización ficticia `51610494760` pasó. No es una auditoría de todas las
variables ni resuelve identidad de PostgreSQL, confidencialidad o autorización.
`trust`, la separación de roles y la protección de contraseñas siguen pendientes.


## Rol limitado del API integrado (avance parcial)

`1041ef8` separa el rol del pool API (`vigia_local_api`) del superusuario que
migra y prepara la base en Windows. `51615346132` comprobó la sesión real y
varios permisos en un runner ficticio; `51616309558` ensayó rechazo de un rol
preexistente SUPERUSER y reapertura posterior con una ficha ficticia. No cubre
todos los privilegios directos ni todas las rutas. `trust` sigue activo y
permite suplantar usuarios locales de PostgreSQL, incluido el propietario: el
cambio NO resuelve autenticación ni autoriza uso con datos reales. Actualización
ficticia desde 0.8.9 `51615346148` success.

## Ensayos de SCRAM y DPAPI, no integrados

El runner Windows `51627615483` probó transición de una base ficticia a SCRAM,
rechazo sin clave/clave incorrecta, reinicio, restauración a otra base y
reversión HBA. `51630123033` probó clúster SCRAM nuevo usando temporal de
contraseña ficticia en carpeta con ACL restringida. `initdb -W` por tubería en
Windows no terminó (`51629325792`); no usar ese enfoque sin otra demostración.
El almacenamiento DPAPI `f7be847` superó pruebas `51628824046` pero no se usa
por el arranque, no cubre robo bajo el mismo usuario, recuperación en otro
perfil, eliminación de temporales tras caída ni integridad frente a ese usuario.
La instalación existente sigue con `trust`; no presentar estos ensayos como
sustitución terminada ni como restauración integral.

## Segundo clúster ficticio para restauración

El ensayo [52309029055](https://github.com/StudioLexair/lexair-geo/actions/runs/52309029055)
restauró en un clúster independiente dentro del mismo runner Windows una
copia y roles sintéticos sin contraseñas. Comprobó ficha, ubicación,
membresías, auditoría y permisos del rol, y el acceso con cuenta y foto mediante
un API separado. El destino usó `trust`. No demuestra recuperación en otro
equipo, de claves DPAPI o de todos los datos, ni constituye una herramienta
para usuarios o una validación de resiliencia frente a interrupciones.
