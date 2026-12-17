# VIGÍA · Estado del desarrollo y prioridades

Documento de continuidad: resume lo revisado en el repositorio y las evidencias registradas; no sustituye una auditoría exhaustiva de todas las funciones ni pruebas en el entorno final.

## Punto de partida

- Release de prueba **0.8.7+15**, commit `e35fe2812cf7e4ab1f21aa59861de64bbbec9f71`: https://github.com/StudioLexair/lexair-geo/releases/tag/v0.8.7. Es pre-release, solo para datos ficticios en red aislada, no apta para producción.
- Sobre ese commit pasaron CI `49585135495`, PostGIS `49585140651` y distribución `49585144627`. La distribución probó instalación del servidor y el portable en runner Windows. La CI adicional `49595021535` probó el instalador TodoEnUno del mismo artefacto. No demuestra instalación individual del Cliente ni equivale a prueba en equipos finales.
- La etiqueta `v0.8.7` apunta al commit compilado y la publicación incluye Cliente, Servidor, TodoEnUno, portable, web y servidor Linux; las sumas Windows coinciden con los hashes informados para los activos. El ZIP web se completó manualmente desde el artefacto íntegro de esa ejecución porque el workflow había publicado solo los archivos raíz. El paquete Linux no incluye cartografía.
- Verificación anterior de 0.8.6 (código `b4699e5`): CI `49553756011`, PostGIS `49553413577` y Windows `49553752019` correctos en GitHub Actions; no equivalen a pruebas en los equipos finales.
- **No apto para producción**: usar únicamente datos ficticios en entorno aislado hasta resolver seguridad y validación.

## Hecho o corregido en la línea verificada

| Área | Resultado | Límite |
|---|---|---|
| Mapa y ficha | Panel redimensionable, polígono de cierre manual, pin movible, ficha y fotografía. | Dirección inversa aproximada; validar posición cuando importa la precisión. |
| Mapa operativo | Municipio/localidad, frescura de clústeres y pin por teclado. | Rendimiento y visualización pendientes en equipos y datos de destino. |
| Ubicaciones | Cola de pendientes/rechazadas, verificación y rechazo con motivo, lote auditado. | No reemplaza verificación de campo. |
| Vistas | Guardar y abrir vistas por usuario. | Compartir vistas y guardar filtros de búsqueda no implementados. |
| Calidad | Tablero de faltantes y detector de parejas con puntuación y motivos. | Detección no demuestra identidad; no fusiona fichas. |
| Instalación | Ensayos automatizados de instalación y arranque en Windows. | No prueban todo el instalador ni sustituyen una prueba en Windows real. |

La comparación de dos fichas añadida después de 0.8.6 es preliminar y de solo lectura. Incluye una consulta opcional de diagnóstico al servidor, reservada al superadministrador, con inventario parcial de datos relacionados y simulación de cuál ficha sería la principal. No es vista previa completa ni confirmación de fusión; no guarda la selección ni modifica fichas.

## Corrección actual de seguridad del tablero

Se detectó que los motivos y la puntuación de duplicados, y las listas de faltantes, podían revelar indirectamente información sobre teléfonos y direcciones a quien no tenía `locations.exact.read`. La corrección en desarrollo exige `persons.read` **y** `locations.exact.read` en las rutas de calidad. Esto restringe el acceso al tablero de consultores y roles de solo lectura sin dicho permiso; una futura vista de calidad limitada debe diseñarse y probarse sin revelar inferencias.

También se protege el conteo global de importaciones: sin `imports.run` los campos son `null` y la API no consulta esos datos. `null` significa «no autorizado», no «cero». Para el código `80bbb00`, las pruebas unitarias usan la ruta y prehandlers reales con base simulada; pasaron 48 pruebas API y 53 Flutter localmente. Además pasaron en GitHub Actions la integración PostGIS `49568268414` y CI `49568263782`. La compilación Windows `49568273683` estaba en curso al redactar este estado; no considerarla aprobada sin consultar su resultado.

## Refuerzo de auditoría

En `1169b1f` el saneador de auditoría se amplió a estructuras anidadas: elimina claves sensibles conocidas y limita profundidad y cantidad de elementos; no detecta secretos o coordenadas incrustados en texto libre ni modifica registros previos. Se probaron localmente 59 pruebas unitarias de API y, en GitHub Actions, CI `49577760002` y PostGIS `49577764727`; este último comprueba también que un fallo de transacción revierte la entrada de auditoría. El build Windows de ese código `49578060158` está pendiente. Sigue siendo obligatorio que cada operación envíe únicamente metadatos autorizados, y falta diseñar y probar recuperación de fusiones.

## Preparación para conservación de fichas

En el código `0135daa` se añadió una captura interna experimental de las dos fichas y relaciones para estudiar la futura recuperación, sin exposición por API ni persistencia. Captura también bytes de fotos, geometrías y pases cruzados; los datos son sensibles y la captura original queda en claro en memoria. CI `49579217259` y PostGIS `49579221037` pasaron. Después se añadió una primitiva experimental de cifrado autenticado: en `1c04fb2` pasaron CI `49581034251` y PostGIS `49581038778`, sin almacenamiento ni gestión de claves. **No es un respaldo ni existe restauración**. Ver límites y responsabilidades en `VIG-09_FASE_2_DISENO.md`.

## Avance local pendiente de verificación

El almacenamiento interno experimental de evidencia cifrada tiene una migración cerrada por defecto al rol de API. Pasaron localmente 67 unitarias, tipos, lint y build. La integración PostGIS `49585140651` probó con datos ficticios migración, permisos, alteración y rollback sobre el commit `e35fe28`. El formato experimental cambia de 1 a 2 y autentica también el identificador de clave. No existe gestión de claves ni restauración y la fusión continúa deshabilitada; detalles en `VIG-09_FASE_2_DISENO.md`.

## Continuación posterior a 0.8.7

En la rama de desarrollo se amplía la comparación preliminar: clasifica valores visibles como iguales, ausentes, solo en A/B o diferentes, y permite filtrar campos por revisar. Es comparación exacta y parcial, sin normalizar ni resolver conflictos; no cambia ni fusiona fichas. Para el código `3c4fa4e` pasaron 69 unitarias API, tres pruebas de la pantalla de calidad, lint, tipos, build API y análisis Flutter; también CI `49598237238` y PostGIS `49598241494`. El build Windows `49598245539` terminó correctamente; su captura automática no demuestra el diálogo de duplicados ni equivale a una prueba en Windows real. Se amplió y aprobó un ensayo del filtro con diagnóstico en pantalla pequeña; pasó localmente y en CI `49598593510` sobre `60158a8`, pero no es prueba visual en Windows. La release 0.8.7 publicada **no incluye** esta mejora posterior.

## Seguridad de la sugerencia de dirección (desarrollo posterior a 0.8.7)

La ficha, el diálogo y el marcador provisional identifican la dirección cercana como **sugerencia aproximada**; la vivienda real debe comprobarse. El panel descarta respuestas asíncronas tardías de otro punto y muestra los errores sin mantener un indicador de búsqueda indefinido. Si falla la consulta inversa y hay una dirección anterior, un traslado de más de 50 m, o cuya distancia se desconozca, se cancela sin escribir y se pide revisar mediante «Cambiar ubicación»; en un ajuste menor se conserva la dirección anterior. Si no hay dirección previa, esta protección específica no bloquea el movimiento. No se garantiza que la dirección anterior siga siendo correcta incluso para un cambio menor.

El diálogo rechaza coordenadas no finitas y bloquea cambios de coordenadas cuando proceden de una dirección de catálogo ya seleccionada, para no mezclar sus metadatos. En ese caso hay que cancelar y elegir el punto de nuevo o introducir coordenadas sin una dirección seleccionada. Se hizo desplazable el diálogo y se corrigió un desbordamiento en una ventana pequeña simulada. Sobre el código `87d1008` pasaron localmente `flutter analyze` y 59 pruebas Flutter con datos ficticios; también CI `49607351045` e integración PostGIS `49607354636`. El build Windows `49607360850` estaba en curso al registrar este estado; no confundir pruebas simuladas con ensayo visual real. Este cambio no compara varias candidatas, no confirma identidad de vivienda, no implementa un historial ni prueba visualmente los equipos reales. La consulta existente aún puede seleccionar una dirección cercana de otra vivienda y, al tener éxito, sustituir texto anterior: revisar antes de usar y no presentar VIG-07 como terminado.

## Pendientes priorizados

1. **Seguridad P0:** sustituir `trust` de PostgreSQL, definir secretos y privilegios, restringir API y firewall y ofrecer TLS verificable para clientes. Probar en red aislada con datos ficticios.
2. **Copias y recuperación P0:** demostrar respaldo, restauración y actualización desde 0.7.0 intacta; documentar recuperación y casos de puertos/servicios desconocidos. El ensayo previo necesitó reparar 0.7.0 y no demostró restauración.
3. **Equipos reales P0:** probar Windows real, un segundo cliente y servidor Ubuntu objetivo de 8 GB; medir carga y memoria, además del instalador completo, audio, portable y desinstalación.
4. **Fusión asistida VIG-09:** vista previa de servidor y selección de superviviente; conservar conflictos, fotos, ubicaciones, grupos, zonas, internos y pases; permisos completos, concurrencia, motivo obligatorio, auditoría, recuperación y pruebas PostGIS. Sigue deshabilitada; ver `VIG-09_FASE_2_DISENO.md`.
5. **Modo independiente SQLite:** diseñar equivalencia espacial y traslado al servidor con vista previa, respaldo, revisión y aprobación. No implementado.
6. **IA offline:** es una posibilidad futura, no implementada; continuar definiendo alcance con el usuario y medirla en el equipo servidor elegido.
7. **Resto de mejoras:** revisar individualmente VIG-01…VIG-47 en `catalogo-mejoras-vigia.md`; el catálogo original se basó en 0.8.2 y no es un registro de finalización actualizado.

## Verificaciones y próximos pasos

- El build Windows `49576136495` del código anterior `519f54e` terminó correctamente; la captura general revisada muestra mapa y panel, no el diálogo de duplicados. Consultar el build `49581336453` del código `1c04fb2` e inspeccionar su captura; no confundirlo con Windows real. Los builds `49579510253` y `49578060158` corresponden a código intermedio.
- Continuar VIG-09 de forma incremental sin habilitar escritura hasta resolver y probar los casos de pérdida de datos y permisos.
- Consultar `CONTINUIDAD_VIGIA.md` para historial detallado. Su sección inicial describe el punto de partida 0.8.0 y no debe confundirse con el estado más reciente.

### Corrección de reinstalación posterior a 0.8.7 (en verificación)

La 0.8.7 podía abortar al solicitar borrar la base mientras PostgreSQL seguía
activo; no intentaba cerrar los procesos. El candidato 0.8.8 pide confirmación
antes de cerrar VIGÍA y sus servicios, limita el cierre a la instalación
seleccionada e intenta parar PostgreSQL mediante `pg_ctl` únicamente tras
verificar PID, ruta de ejecutable y carpeta de datos. En instalación silenciosa
se conservan los datos. La opción interactiva de borrado exige confirmación y
no debe continuar si no se verifica el cierre; el borrado no es reversible y
un fallo de sistema puede dejarlo parcial. El borrado afecta a la base del
usuario actual, no garantiza borrar configuración, registros, copias ni datos
externos. En caso de PID huérfano o instalación distinta se bloquea de forma
conservadora. Falta prueba Windows de los dos caminos interactivos y de las
condiciones de error. No modificar ni reemplazar el instalador 0.8.7 publicado.

**Verificación y entrega de 0.8.8:** se publicó únicamente el instalador
[TodoEnUno de prueba](https://github.com/StudioLexair/lexair-geo/releases/tag/v0.8.8),
compilado de `4a254238e7ce13fa549bca62e43ec67562b14c0e`. SHA-256 del EXE:
`03be69506da91c52fefa3eaf453c7aefffc62481c46f6c686ff390411a8b51ef`.
CI `49615904683`, build Windows `49615901243`, UI de opciones/reintento
`49616673574` y TodoEnUno `49619422137` pasaron. En CI Windows, la
reinstalación silenciosa cerró la interfaz, Node y PostgreSQL activos y conservó
la cuenta de prueba. En otro ensayo de UI con instalador cliente mínimo se
verificaron conservar, borrar y reintentar tras PID no verificable; borrar una
base real activa no se probó en un solo escenario integral. No se ha probado en
el equipo del usuario ni una actualización desde 0.7.0. Borrado: solo base del
usuario actual, no copias externas, configuración ni registros. Release solo
para datos ficticios y red aislada, no para producción. No se modificó 0.8.7.

### Solicitud posterior a 0.8.8: personas, grupos, importaciones y ubicación

En la rama `feat/fusion-duplicados-087` se han preparado mejoras no publicadas:

- El formulario de persona muestra los errores junto a los botones, aun con el
  contenido desplazado; valida que haya un origen A/B, evita recrear el grupo
  en un reintento y muestra fallos inesperados. Esto no identifica por sí solo
  la causa exacta del problema del equipo del usuario; no se probó allí.
- Administración permite crear grupos y renombrar el nombre visible de A, B y
  grupos adicionales. La migración 0020 concede UPDATE solo de `name`; el API
  exige permisos, audita y no cambia código, pertenencias ni `read_permission`.
  A/B siguen siendo orígenes de seguridad; los adicionales heredan B. Los
  nombres en componentes que usan el perfil de sesión pueden tardar hasta
  iniciar sesión otra vez. Aún no se ha implementado sustituir el término
  genérico «grupo» en toda la aplicación.
- Se corrigió la recarga de `AsyncSection` (un `setState` devolvía un Future)
  y el diálogo de grupos administra su controlador durante la transición.
- En importación se corrigió la construcción de parámetros de XML, se separan
  los nombres de archivo de XML y CSV, se invalida la validación al cambiar el
  grupo y se confirma una importación con advertencia de actualización y lotes.
  Los formatos admitidos siguen siendo CSV UTF-8 y SpreadsheetML XML específico;
  no se ha implementado importación general XLS/XLSX, Word ni PDF. La validación
  actual no es una vista previa completa de diferencias: el CSV hace upsert por
  código, puede modificar nombres y sustituir ubicaciones en lotes y no se ha
  comprobado integralmente la autorización sobre registros existentes de grupos
  no visibles. No usar con datos reales ni ampliar importaciones antes de
  resolver conflictos, permisos por registro, concurrencia y fallos parciales.
- La localización por una calle entre otras dos y punto medio de su trazado no
  está implementada: el catálogo de calles actual almacena un punto por grupo
  de tramos, no una red topológica consultable. Habrá que conservar geometría,
  resolver cruces ambiguos y mostrarla como aproximada, nunca vivienda verificada.

Verificaciones de `d698b36`: CI `50056705981` y PostGIS `50056709783` success;
Windows `50056713779` success (instalador Servidor y portable en runner). No equivale a prueba
real ni se ha incluido en el instalador publicado 0.8.8. Fusión sigue desactivada.

### Ensayo de los cinco libros de ejemplo y ubicación en mapa

El usuario pidió cargar documentos de prueba y comprobar si la dirección envía
el pin a la vivienda. Se importaron `datos/ejemplo/DATOS_EJEMPLO_01..05.xml`
en PostGIS efímero con los 13 polígonos municipales del catálogo OSM y cuentas
ficticias, mediante la API real. Se verificaron también la ficha y la respuesta
`/maps/points`, no la pantalla de un equipo real. Resultado en CI `50078761083`:
121 filas importadas, 119 ubicaciones y 119 registros en la respuesta del mapa;
las 119 ubicaciones coinciden con `ST_PointOnSurface` del municipio, no con la
calle ni la vivienda. Dos filas con dirección textual carecen de municipio:
no se crea ubicación y la dirección no se guarda. No se debe interpretar ningún
pin como casa confirmada; los puntos de un mismo municipio quedan superpuestos.

La versión anterior mostraba cero avisos para esas dos filas. `a5690e8` añade
aviso en validación e importación si falta municipio o no coincide, indicando
que no se guardará la dirección ni se creará un punto. El aviso se verificó con
CI `50079175033` y PostGIS `50079170518`; no está en la descarga 0.8.8.
No se ha implementado conservación del texto sin coordenadas ni resolución
por cruces. No se importó nada en el equipo o base de datos del usuario.
Se creó `/home/user/Prueba_documentos_VIGIA.zip` con los cinco libros y guía;
la importación escribe en la base y puede actualizar códigos coincidentes, por
lo que debe realizarse solo en una instalación aislada con datos de prueba.
