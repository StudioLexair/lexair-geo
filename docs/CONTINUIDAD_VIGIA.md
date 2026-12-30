# VIGÍA: entrega y continuidad para el siguiente agente

## Preparación de VIGÍA 0.8.11

El usuario pidió subir la versión a 0.8.11 después de publicar la prueba 2. Se
actualizó `pubspec.yaml` a `0.8.11+19`, commit `091ee76`. Actions CI general
`52552511446`, PostGIS `52552514821` y build Windows `52552508199` success;
el build comprueba también la versión nativa instalada. El ensayo TodoEnUno
`52555564537` pasó con PID residual y PostgreSQL ficticio activo. La publicación
se publicó como **prerelease** [v0.8.11](https://github.com/StudioLexair/lexair-geo/releases/tag/v0.8.11),
etiqueta al commit `091ee76feed04f159b9cfa646600f98af717ef68`. El instalador
`Vigia-0.8.11-TodoEnUno-x64.exe` tiene 621.120.533 bytes y SHA-256
`c42ad9214f46b4e67054fb62257f00c29de5b034ed15a212300a095a1adab4d7`;
preparación `52557210972` success, digest remoto y accesos anónimos comprobados.
Solo máquina limpia y aislada con datos ficticios: el cambio de número no
resuelve concurrencia, migración, restauración ni autenticación `trust`. No
instalar sobre la máquina con instalación previa ni datos reales.

## Incidencia: instalador y PID antiguo (investigación)

El usuario desinstaló VIGÍA y borró la carpeta del programa/servidor. El
instalador encontró una base en el perfil, preguntó por conservar/borrar y,
tras confirmar borrar, bloqueó el proceso al no verificar el cierre. El usuario
observó `postmaster.pid`; consultó el PID y no encontró un proceso con ese ID,
y su consulta de procesos `postgres.exe` no devolvió resultados. La hipótesis
es un PID residual, no una demostración completa de la causa o de que ningún
proceso pueda acceder a la carpeta. No pedir ni publicar datos de la base.

Se agregó `scripts/windows/test-installer-stale-pid-ci.ps1`, ensayo aislado
con PID ficticio inexistente y un marcador, para reproducir el bloqueo del
helper actual y verificar que no borra el marcador. Actions Windows
`52532459601`, commit `fec2c9b`: success. Esa misma ejecución probó las
opciones de conservar y borrar mediante la interfaz con datos ficticios, y
que un PID ocupado por un proceso ajeno se rechace sin borrar. El caso de PID
inexistente se probó directamente en el helper, no en el flujo UI completo.

Hay una corrección candidata en desarrollo: reconocer un PID residual solo si
la ruta del archivo coincide, el PID no está en uso y no se ve ningún proceso
PostgreSQL, Node o VIGÍA; el helper no elimina datos y emite una marca de estado.
Para borrar, el instalador debe recibir confirmación y repite la comprobación;
para conservar deja intacto el archivo. Este criterio es intencionalmente
conservador y podría bloquear por un Node o PostgreSQL ajeno. Actions Windows
`52534352810` (commit `027ef4f`) success: instalador Cliente mínimo, interfaz
conservar/borrar con y sin PID residual, PID reutilizado, ruta distinta y
proceso `postgres.exe` ajeno simulado que permanece activo. Son datos y procesos
ficticios; no demuestra el caso completo de TodoEnUno ni concurrencia.

Se preparó `pid-residual-todo-ci.yml` / `test-stale-pid-todo-ci.ps1` para
ensayar TodoEnUno con un clúster PostgreSQL y una fila ficticios, PID residual,
binarios anteriores eliminados, instalación conservando y lectura de la fila,
y borrado confirmado. Build Windows `52535472988` sobre `c600170` success;
la primera ejecución `52534437220` falló por seleccionar un paquete de mapa
incompatible, no por el instalador. La ejecución TodoEnUno `52539322038` se
canceló tras quedar bloqueada la tubería de `pg_ctl`; el ensayo se corrigió.
La ejecución `52545194611` confirmó conservar el PID y una fila PostgreSQL
ficticia, y arrancar la base después; falló antes de probar borrar al retirar
una DLL del programa de prueba, que seguía bloqueada. Tras ajustar el cierre
del programa exacto del runner, la ejecución `52546253460` success: TodoEnUno,
PID residual y binarios anteriores ausentes, conservar, arrancar PostgreSQL y
leer una fila ficticia, y borrar la base después de confirmar. La ejecución
`52547521814` también success: repitió esas pruebas y añadió borrado confirmado
con PostgreSQL ficticio realmente activo, comprobando que el proceso terminó y
la carpeta se eliminó. Build Windows `52535472988` pasó `smoke-install`, que
comprueba cierre de una instalación activa con conservación en servidor.
Ninguna prueba demuestra seguridad ante reapertura concurrente.

El usuario solicitó expresamente lanzar una instalación. Se prepara la
prerelease `v0.8.10-prueba.2` exclusivamente para máquinas de prueba limpias y
aisladas con datos ficticios, con advertencias expresas y sin sustituir la
release anterior. Publicaciones Actions `52550172246` y `52550528072` fallaron con HTTP 403 al
crear la release, tras validar y preparar el artefacto. Se preparó el artefacto
reducido mediante Actions `52550990921` y se publicó con la credencial
expresamente autorizada, comprobando tamaño y digest remoto. La prerelease
pública es [v0.8.10-prueba.2](https://github.com/StudioLexair/lexair-geo/releases/tag/v0.8.10-prueba.2),
etiqueta al commit `c6001701b18a6d8ba92a49a4a6543bf935488490`, build
`52535472988`. Descarga TodoEnUno: `Vigia-0.8.10-prueba.2-TodoEnUno-x64.exe`,
621.128.690 bytes, SHA-256
`f9b03758be45f0832778ddbb3e4cf281cad0678b3afea8baa8ed3ad34198e3d3`.
Se comprobó acceso anónimo a la página y a la descarga mediante HTTP 206.
Solo máquina limpia aislada y datos ficticios; la publicación anterior no se
reemplazó.

No considerar terminado ni apto para uso real: faltan resolver y probar
concurrencia y fallo de borrado, y aclarar el perfil de usuario elevado. La doble
comprobación no elimina por sí sola la carrera entre ella y la eliminación. No
recomendar borrar el PID manualmente ni usar la prerelease con datos reales o
instalaciones existentes.

## Entre calles integrado en candidato de prueba (sin release)

Rama `feat/fusion-duplicados-087`: se integró al buscador y a la importación
XML opcional la ubicación aproximada sobre la calle principal entre dos cruces.
No es una vivienda ni comprueba un número. El XML tiene validación previa y
confirmación; exige `locations.write`, limita la búsqueda a 200 filas por libro,
avisa de coincidencias inexistentes/ambiguas y para ellas mantiene el punto
municipal anterior. No sustituye ubicaciones verificadas, manuales ni precisas.
Dos filas originales sin municipio todavía no guardan texto de dirección.
La importación sigue actualizando por código: usar solo base aislada.

Catálogo: 6.228 segmentos OSM con nombre (`datos/catalogo_vc/vias_osm.csv`),
13 municipios, excluidos puentes/túneles etiquetados y vías que no están
completamente en un municipio. SHA-256 del PBF en `vias_osm.json`, licencia
ODbL, © OpenStreetMap contributors. Se usa nodo compartido y mismo nivel;
se devuelven solo tramos únicos con longitud razonable. No garantiza que OSM
esté completo, tenga nombres actuales o que el cruce represente una vivienda.
Falta selección manual de ambigüedades y resolución fiable de alias/números.
La carga del catálogo en una base ya existente no se probó en equipo de usuario;
puede fallar si faltan los municipios OSM necesarios. No apto para producción.

Resultados:
- 1.200 tramos públicos distintos, oráculo Shapely independiente usando los
  mismos datos OSM: 1.190 encontrados, 3 no encontrados, 7 ambiguos, 0
  discrepancias de más de 5 m entre puntos devueltos. No es inspección física.
  GitHub Actions `50138387218` success.
- Los 5 XML originales: 121 filas, 0 tramos encontrados, 116 no encontrados,
  3 entrada inválida y 2 sin municipio. No son direcciones reales verificadas.
- Copias sintéticas bajo `services/api/tests/fixtures/xml_tramos_osm`: los
  nombres y personas son ficticios, direcciones reemplazadas por tramos OSM,
  municipios faltantes completados con Santa Clara, consejo/CDR vaciados.
  CI `50142253816` success: 121 fichas importadas, 119 tramos guardados y
  2 municipales por ambigüedad; 121 puntos en API mapa, 0 desviaciones >5 m
  en los 119 tramos comparados al oráculo.
- CI general `50145494294`, PostGIS `50141852826`, carga idempotente de vías
  `50139880835`, Windows `50142341260` y captura de importación Windows
  `50145427021` success. La captura visual procede del instalador Servidor en
  runner efímero con datos ficticios; no prueba TodoEnUno ni máquina del usuario.
  [Captura y resultados](capturas-pruebas/README.md). ZIP de ejemplos en
  `/home/user/Prueba_VIGIA_calles_OSM.zip`.
- No se ha publicado una nueva versión: release 0.8.8 no trae esta función.
  El artefacto Windows de CI no es release y requiere acceso de GitHub Actions.

## Inicio de ubicación entre calles (sin terminar ni publicar)

El usuario aclaró que quiere un punto en la calle principal entre dos
transversales, y más de 1.000 pruebas geográficas con calles reales de Villa
Clara, además de ensayar los cinco XML ficticios. Los XML tienen 121 fichas;
sus combinaciones de nombres/direcciones no se deben dar por reales sin
verificación contra el trazado. No utilizar viviendas o datos personales
reales, solo cruces públicos OSM y fichas ficticias. No multiplicar las mismas
121 filas y anunciarlo como mil direcciones reales independientes.

Primer paso `6cf376d`: analizador conservador de la columna DIRECCION en
`services/api/src/modules/geocoding/between-streets.ts`, pruebas de formatos,
casos incompletos/ambiguos y los cinco XML, y migración 0021 que prepara una
tabla de líneas sin cargar datos. El analizador aún no se llama en importación
ni calcula intersecciones. La tabla está vacía: falta extraer las líneas OSM,
empaquetar/cargar el catálogo, resolver cruces y ambigüedad/continuidad,
controlar pasos a distinto nivel, integrar importación y revisión, evitar
sobrescribir ubicaciones verificadas, y probar el resultado visual y con API.
CI `50134851291` y PostGIS `50134855821` pasaron para este primer paso.
No se han hecho las >1.000 pruebas geográficas ni existe todavía una mejora
funcional del marcador; no hay release. La app sigue ubicando por municipio.

## Ensayo de documentos y direcciones

Usuario solicitó importar los libros de ejemplo y ver si la dirección lleva al
mapa correctamente. En CI PostGIS se importaron los cinco XML sintéticos con los
13 polígonos municipales OSM: 121 fichas, 119 puntos devueltos por API de mapa,
2 sin ubicación ni dirección almacenada por faltar municipio. Los 119 puntos son
`ST_PointOnSurface` municipal, NO viviendas ni cruces. No se hizo prueba visual
ni se importó en la base del usuario. `a5690e8` añade aviso al faltar/no coincidir
municipio; CI `50079175033` y PostGIS `50079170518` success. No está publicado
en 0.8.8. Texto sin coordenadas aún se pierde; falta diseñar solución segura.
ZIP `/home/user/Prueba_documentos_VIGIA.zip`, con guía: usar instalación aislada;
importar puede actualizar fichas por código. Detalles en `ESTADO_DESARROLLO.md`.

## Trabajo posterior a 0.8.8: incidencias y mejoras solicitadas

Usuario: crear personas y grupos no respondía; quiere renombrar A/B y el
concepto «grupo», importar documentos/tablas (Excel, CSV, Word, PDF) y ubicar
una persona entre dos calles con punto medio aproximado. Rama `feat/fusion-duplicados-087`,
ver `ESTADO_DESARROLLO.md` para el detalle. Código `d698b36`: formulario con
errores visibles, creación/renombre de grupos con permisos/auditoría, recarga
de administración corregida e importación CSV/XML más clara. Migración 0020.
No está en descarga 0.8.8. CI `50056705981` y PostGIS `50056709783` success;
Windows `50056713779` success (instalador Servidor y portable en runner). La causa del fallo
reportado en el equipo del usuario no está verificada. Siguen pendientes
terminología global, XLS/XLSX/Word/PDF y geocodificación entre cruces; la
importación existente actualiza por código y requiere revisión adicional de
permisos y concurrencia antes de ampliarse o usarse con datos reales.

## Actualización: 0.8.8 de prueba (instalador corregido)

El usuario reportó que 0.8.7 no detenía PostgreSQL y abortaba al pedir borrado.
Se publicó el hotfix [0.8.8 TodoEnUno](https://github.com/StudioLexair/lexair-geo/releases/tag/v0.8.8),
compilado de `4a254238e7ce13fa549bca62e43ec67562b14c0e`, SHA-256
`03be69506da91c52fefa3eaf453c7aefffc62481c46f6c686ff390411a8b51ef`.
Cierra VIGÍA/Node de la instalación seleccionada y detiene PostgreSQL solo si
se verifica PID, ruta y datos; conserva o, con confirmación, borra la base del
usuario actual. No elimina necesariamente configuración, logs o copias externas.
Un fallo bloquea y permite reintentar. Ver detalles y límites en
`ESTADO_DESARROLLO.md`: UI de elecciones `49616673574`, Windows
`49615901243`, TodoEnUno `49619422137`, CI `49615904683` success. Ensayos UI
de borrar y apagado de PostgreSQL activo se hicieron por separado; no consta
prueba integral de borrado con base activa ni prueba en equipo real. No se
sustituyó 0.8.7. Solo datos ficticios/red aislada; no apto para producción.

## Estado anterior: release 0.8.7 de prueba

La información de 0.8.0 más abajo es histórica. Con autorización del usuario se publicó [VIGÍA 0.8.7](https://github.com/StudioLexair/lexair-geo/releases/tag/v0.8.7) como pre-release sobre `e35fe2812cf7e4ab1f21aa59861de64bbbec9f71`. CI `49585135495`, PostGIS `49585140651` y distribución `49585144627` pasaron. El runner Windows probó el instalador Servidor y el portable; la ejecución adicional `49595021535` probó TodoEnUno con el mismo artefacto. No se probó individualmente Cliente ni un equipo real. Usar solo datos ficticios, red aislada; no apto para producción. Ver `ESTADO_DESARROLLO.md`, `RELEASE_0.8.7.md` y `CATALOGO_ESTADO_087.md`.

## Punto de partida

- Repositorio público: <https://github.com/StudioLexair/lexair-geo>.
- Código de la entrega 0.8.0: commit
  [`5761678360a2d287289f5eb8bb1414eae6db259c`](https://github.com/StudioLexair/lexair-geo/commit/5761678360a2d287289f5eb8bb1414eae6db259c),
  rama `fix/windows-diagnostico-070`. La rama `main` puede estar desactualizada;
  no asumir que contiene estas correcciones.
- Versión del cliente: `apps/flutter_client/pubspec.yaml`, `0.8.0+8`.
- Release pública **de prueba**:
  <https://github.com/StudioLexair/lexair-geo/releases/tag/v0.8.0>.
  El activo publicado es `Vigia-0.8.0-TodoEnUno-x64.exe`, SHA-256
  `aa4ef845d64b6a69ad1d640379491cb50dd8373ca00b012a3f39e5d263cddae9`.
  Solo se publicó este instalador y un archivo de sumas; no afirmar que estén
  publicados los otros instaladores o el ZIP del build.
- La release anterior sigue en
  <https://github.com/StudioLexair/lexair-geo/releases/tag/v0.7.0> y no fue
  sustituida. No mover etiquetas ni publicar otra release sin autorización.
- La compilación y pruebas se hicieron en GitHub Actions, no en el sandbox.
  Las capturas de esta carpeta proceden de runners efímeros con datos ficticios.

## Objetivo y decisiones ya acordadas

VIGÍA es un GIS de Villa Clara completamente offline para Windows. Debe admitir:

1. Un **modo independiente local con SQLite** y posibilidad posterior de pasar
   sus datos al servidor. **Todavía no está implementado**. El traslado deberá
   conservar los datos locales, presentar un resumen y conflictos para revisión,
   pedir aprobación antes de aplicar y respaldar el servidor. PostgreSQL/PostGIS
   y SQLite/SpatiaLite no son intercambiables sin diseño y pruebas específicas.
2. Un equipo servidor con PostgreSQL/PostGIS, aplicación servidora y cliente,
   y en el futuro IA; otros equipos funcionan como clientes del servidor.
3. Un asistente con múltiples propósitos, opción personalizada escribible y
   enviable y una pregunta a la vez. Se corrigieron problemas de materialización
   y de entrada de dirección, pero aún falta verificar visualmente todo el flujo.
4. Barra nativa normal de Windows; configuración de servidor aplicable sin
   obligar al usuario a reiniciar manualmente. El candidato incorpora cambios.
5. Instalador: mapa visible en **todas** las páginas, incluso extracción,
   bienvenida y final; música audible en bucle; botón de icono de altavoz con
   estado correcto, alternancia y descripción accesible. Bienvenida capturada;
   las demás páginas, controles y audio audible aún requieren pruebas reales.
6. Versión de interfaz derivada de la versión instalada, sin constante fija.
   El build usa `APP_VERSION` desde `pubspec.yaml`; captura 0.8.0 disponible.
7. IA offline futura en el equipo servidor, también accesible a clientes con
   permisos; puede ser proceso separado. Conversación breve, configuración de
   fichas con vista previa, aprobación configurable, memoria controlable,
   informes de error y reposo manual/automático. Objetivo orientativo de hasta
   4 GB de RAM del agente en un equipo de 8 GB; hay que medirlo de verdad.
   **Seguir conversando con el usuario antes de implementarla**; el equipo final
   del servidor aún no se ha especificado. El PC de prueba comunicado es Windows
   10 x64, i3-12100, 8 GB RAM e Intel UHD 730, no necesariamente el servidor.

## Seguridad: no apto para producción

- El servidor integrado aún usa PostgreSQL con autenticación local `trust`.
  La API escucha en red y el rol de servidor puede abrir el firewall; no hay
  HTTPS integrado listo para producción. Usar solo datos ficticios en entorno
  aislado; no exponer a Internet ni a redes no confiables.
- Se sustituyó el secreto JWT fijo por uno criptográficamente aleatorio por
  arranque; reiniciar la API invalida sesiones. La primera cuenta nueva solicita
  usuario y contraseña sin un valor fijo y exige cambiar la contraseña inicial.
  La retirada de `claveAdmin` guardada por versiones anteriores es best-effort:
  si falla, se registra una advertencia; no garantiza su eliminación.
- Revisar autenticación PostgreSQL, privilegios, exposición de API/firewall,
  TLS y funcionamiento entre equipos antes de cualquier despliegue real.
- No añadir datos personales, credenciales, claves privadas, tokens, bases,
  volcados ni los archivos del entorno del usuario a este repositorio público.

## Qué se ha validado y límites

### Build 0.8.0

- [Build Windows completo 46431921576](https://github.com/StudioLexair/lexair-geo/actions/runs/46431921576):
  compiló Cliente, Servidor, Todo en Uno y ZIP portable. El instalador Servidor
  pasó arranque, cuenta ficticia, acceso visual, mapa real y reinstalación.
  El portable descomprimido pasó arranque, acceso mediante API y respuesta del
  mapa; no equivale a una prueba visual completa de navegación del portable.
- [CI 46435563966](https://github.com/StudioLexair/lexair-geo/actions/runs/46435563966):
  la variante **Todo en Uno** se instaló en runner Windows, creó una cuenta
  ficticia mediante la ventana, inició sesión visualmente y sirvió mapa. Una
  reinstalación silenciosa conservó la cuenta y la contraseña cambiada. Pasaron
  Flutter/analyze/tests, API, scripts y servicio de mosaicos.
- `vigia-ci-acceso.png` demuestra que la pantalla de la versión instalada
  mostraba `v0.8.0` en el ensayo de la variante Servidor.
  [Captura](evidencias-vigia-080/acceso-servidor.png),
  [mapa tras acceso](evidencias-vigia-080/mapa-servidor.png),
  [bienvenida](evidencias-vigia-080/bienvenida-instalador.png) y
  [portable](evidencias-vigia-080/portable.png).
- El paquete cartográfico completo se reutilizó desde el build de mapa
  [46033377546](https://github.com/StudioLexair/lexair-geo/actions/runs/46033377546),
  artefacto `paquete-cartografico-37`. Estos artefactos CI tienen caducidad.
  El mapa usa datos © OpenStreetMap contributors (ODbL); ver `docs/MAP_DATA.md`.

### Actualización desde 0.7.0: alcance limitado

- La prueba en CI instaló el EXE **real** publicado 0.7.0, pero esa release omitió
  las migraciones y tres DLL de PostGIS. Para generar un estado legado funcional
  hubo que añadir temporalmente esas DLL desde el candidato y proporcionar las
  migraciones exactas de la etiqueta `v0.7.0`, solo en el runner desechable.
- Con esa preparación, se creó una cuenta ficticia, se cambió la contraseña,
  se creó una ficha sintética con ubicación y se hizo respaldo de prueba. Tras
  actualizar al candidato, sobrevivieron ficha, ubicación, credenciales y
  hashes de migraciones; el mapa respondió. Ejecuciones:
  [46426749389](https://github.com/StudioLexair/lexair-geo/actions/runs/46426749389)
  y [46435563966](https://github.com/StudioLexair/lexair-geo/actions/runs/46435563966).
- Esto **no demuestra** actualización sin intervención desde una instalación
  0.7.0 intacta ni restauración de un respaldo: la 0.7.0 publicada no arrancó
  sin reparación en el ensayo. No tocar instalaciones ni datos reales para
  depurar. [Captura tras actualización preparada](evidencias-vigia-080/actualizacion-070-ensayo-preparado.png)
  muestra el login conectado, no un acceso visual completo al mapa.

## Correcciones tras las pruebas visuales (2026-12-14, sin publicar)

Rama `fix/pruebas-visuales-081` (desde `continuidad/vigia-080`), versión
candidata `0.8.1+9` en `pubspec.yaml`. **No hay release nueva**: ningún
activo publicado corresponde a estos cambios hasta que el usuario lo
autorice y se compile en GitHub Actions.

- **Panel lateral encogible:** botón ««» en la cabecera del panel lo reduce
  a una tira de iconos (Personas/Direcciones/Zonas) y cualquier icono lo
  expande; las etiquetas de las pestañas ya no se parten en dos líneas.
- **Barra superior del mapa sin solapes:** los modos de mapa
  (Estándar/Oscuro/Alto contraste) bajan del centro —donde tapaban las
  herramientas de dibujo— a la izquierda bajo la barra de dibujo, y en
  ventanas estrechas quedan solo iconos. Los avisos de dibujo/selección
  bajan al centro inferior con botones con texto.
- **Polígono con cierre manual:** los toques solo añaden vértices; la vista
  previa es una polilínea abierta hasta el cursor y nunca se cierra sola
  (ni al tercer toque ni al tocar el primer vértice). Cierra únicamente el
  botón «Cerrar polígono» (barra de dibujo y aviso inferior), habilitado con
  3+ vértices; «Deshacer» quita el último vértice.
- **Pin arrastrable (residencia exacta):** como la dirección geocodificada
  suele llegar solo a municipio/localidad (varias personas agrupadas en el
  mismo punto), el pin naranja de la persona seleccionada se puede arrastrar
  sobre el mapa con `locations.write`; al soltar se guarda ahí como
  residencia fija (`map_pick`, pendiente de verificar). La ficha avisa
  cuando la ubicación es aproximada y ofrece «Mover el pin en el mapa».
- **Búsqueda:** Ctrl+K toma el foco al abrir la app (sin foco el atajo no
  llegaba a ningún sitio) y el botón de cabecera lleva texto. El panel de
  personas busca con botón y limpiar explícitos, muestra el error si la
  búsqueda falla (nada silencioso) y filtra por el grupo elegido (con el
  nombre real del grupo, no solo A/B). La búsqueda global ofrece «Nueva
  persona» con el texto buscado cuando no hay resultados.
- **Nueva persona y grupos con nombre (migración `0016`):** el botón
  «Nueva persona» es ahora principal y visible. El formulario lista los
  grupos reales del servidor (nombre y color) y, con `groups.manage`,
  permite crear un grupo escribiendo su nombre («Estudiantes»,
  «Profesores»…; `POST /groups`, código = slug del nombre, idempotente si
  ya existe). Los grupos A/B siguen siendo los de origen/permiso: todo
  grupo con nombre acompaña a un A o B, hereda `groups.b.read` y, al
  filtrar el mapa por él, los puntos se agregan en vivo (los agregados
  precalculados de `0010` solo guardan bits A/B). Sin el permiso
  `groups.b.read` no se ven estos grupos.

Límites: todo lo anterior está probado con `flutter analyze`/`flutter test`
y las unitarias del API en el sandbox de desarrollo, con el SDK 3.50.1
descargado solo para verificar (nada de esto es una compilación Windows).
La prueba visual en Windows y la de integración con
PostgreSQL/PostGIS quedan para GitHub Actions; no repetir como hecho lo que
solo pasa en pruebas con API falsa o sin base de datos real.

## Ficha de persona rediseñada y dirección automática (2026-12-14, sin publicar)

Rama `feat/ficha-persona-diseno-082`, versión candidata `0.8.2+10` en
`pubspec.yaml`. **No hay release nueva**: ningún activo publicado
corresponde a estos cambios hasta que el usuario lo autorice.

- **Ficha lateral con campos:** al tocar una persona, el panel muestra una
  cabecera con iniciales, nombre completo, código, estado y grupos, y los
  datos en tarjetas de campos separados y legibles: **Nombres** y
  **Apellidos** en su propio campo (la API conserva `givenNames` y
  `familyNames`), Código, Teléfono, CDR y Zona de defensa si existen,
  Consentimiento, Fuente del dato y Notas. La ubicación va en su propia
  tarjeta: dirección destacada y, en campos, Municipio, Localidad,
  Coordenadas, Granularidad, Origen y fecha de actualización, con chips de
  precisión y validación. Las listas de personas, zonas y direcciones usan
  tarjetas con avatar/icono y la dirección visible cuando existe.
- **Dirección automática al mover el pin:** el cliente ahora consume
  tipado `GET /geocoding/reverse` (`ReverseGeocodeResult`). Mientras se
  arrastra el pin naranja, el controlador pide la dirección con debounce
  de 350 ms y la ficha muestra en vivo la calle cercana, la localidad y el
  municipio de ese punto (descartando respuestas tardías). Al soltar se
  recalcula en el punto final y se guarda junto a las coordenadas en
  `PUT /persons/:id/location` (`addressText` compuesto por calle cercana,
  localidad y municipio, `municipalityId`, `localityId`,
  `geocodeConfidence` y granularidad de la dirección cercana; sigue
  `pending` hasta Verificar). Si el catálogo no conoce el punto y el
  movimiento es mínimo se conserva el texto tecleado; si la inversa falla,
  el punto soltado se guarda igualmente. El panel de Direcciones describe
  solo el marcador provisional (antes exigía pulsar «¿Qué hay aquí?») y el
  diálogo de ubicación rellena la dirección desde el catálogo, sin pisar
  el texto que el usuario escriba a mano.
- **Personalización local de la vista:** desde el menú de cuenta,
  «Personalizar vista» permite elegir color de acento (Petrol, Azul, Verde
  bosque, Cobre, Púrpura), densidad de controles (Compacta/Cómoda) y ancho
  del panel lateral (Estrecho/Normal/Amplio). Se aplica al instante y se
  guarda **solo en este dispositivo** (SharedPreferences); no viaja al
  servidor ni cambia permisos ni datos.

La geocodificación inversa sigue siendo aproximada salvo fijación manual
del pin: la dirección guardada es la del catálogo más cercano al punto
soltado, no una comprobación de vivienda.

Verificación en GitHub Actions sobre el commit de código `2b12ad2`:
[CI 49398402568](https://github.com/StudioLexair/lexair-geo/actions/runs/49398402568)
(success), [integración PostGIS 49398405914](https://github.com/StudioLexair/lexair-geo/actions/runs/49398405914)
(success) y [build Windows 49398410528](https://github.com/StudioLexair/lexair-geo/actions/runs/49398410528)
(success; artefacto `lexair-geo-windows` 16814255688, 1.978.893.929 bytes,
expira 2027-01-13). En sandbox: `flutter analyze` limpio y 41/41 pruebas
Flutter. El artefacto es de CI y **no es una release publicada**.

## Mejoras de operación: pin por teclado, foto en ficha y frescura de clústeres (2026-12-14, sin publicar)

Rama `feat/mejoras-operacion-083`, versión candidata `0.8.3+11` en
`pubspec.yaml`. **No hay release nueva**: ningún activo publicado
corresponde a estos cambios hasta que el usuario lo autorice.
Primera tanda del catálogo de mejoras (`VIG-06`, `VIG-11`, `VIG-13`,
`VIG-14`).

- **Pin ajustable por teclado y protegido contra arrastres accidentales:**
  el botón «Mover el pin en el mapa» de la ficha centra el pin naranja y le
  da el foco; con las flechas se desplaza en metros (1 m por paso, Mayús
  10 m, Ctrl/Cmd 25 m), Enter guarda y Esc cancela y devuelve el pin a su
  sitio. La dirección inversa en vivo funciona igual que al arrastrar con
  el ratón. Si el movimiento supera **100 m**, el mapa pide confirmación
  («¿Mover la residencia tan lejos?» con distancia y dirección actual)
  antes de guardar; al guardar, el aviso ofrece **«Deshacer»**, que
  restaura la ubicación anterior (coordenadas, texto, municipio y
  localidad) mientras siga seleccionada la misma persona. El deshacer
  vive solo en memoria de sesión, y una precisión `exact_verified` vuelve
  como `high` pendiente de verificar porque el API no acepta restaurarla
  directamente. Para ello el DTO de persona ahora expone también
  `localityId` junto a `municipalityId`.
- **Foto en la ficha lateral:** la cabecera muestra la fotografía de la
  persona cuando el servidor la entrega al usuario actual (vía la caché
  de sesión `PhotoCache`); si no hay foto o no hay permiso, se ven las
  iniciales, como antes. Con `persons.write` un botón de cámara sobre el
  avatar permite cambiar la imagen (jpeg/png/webp, máx. 3 MB). De paso se
  corrigió una carrera en `PhotoCache`: la limpieza del futuro en curso
  podía ejecutarse antes de guardarlo en el mapa y dejar un resultado
  vacío permanente para esa persona en la sesión.
- **Frescura de clústeres en el mapa:** el cliente consume la metadata que
  `GET /maps/points` ya devolvía (`mode`, `aggregatedAt`,
  `pendingChanges`, `truncated`). El overlay del mapa muestra ahora si la
  agregación está actualizada («clústeres actualizados ahora», «hace X
  min/h» o fecha) o si hay **cambios pendientes de refresco**, y un botón
  de refresco manual recarga las personas de la vista cuando el usuario
  lo necesita, sin esperar al siguiente movimiento del mapa.

Verificación sobre el commit de código `7dc9193`:
[CI 49527816610](https://github.com/StudioLexair/lexair-geo/actions/runs/49527816610)
(success), [integración PostGIS 49527820944](https://github.com/StudioLexair/lexair-geo/actions/runs/49527820944)
(success) y [build Windows 49527824148](https://github.com/StudioLexair/lexair-geo/actions/runs/49527824148)
(success; artefacto `lexair-geo-windows` 16871744422, 1.978.887.832 bytes,
expira 2027-01-14). En sandbox: `flutter analyze` limpio, **44/44** pruebas
Flutter (nuevas: desplazamiento del pin por teclado y cancelación,
confirmación/`Deshacer` del movimiento, foto entregada por el servidor en
la ficha, frescura de clústeres tras el refresco manual) y API con lint,
tipos y build limpios y 45/45 unitarias. La captura de CI muestra la app
en Windows con el estado de clústeres en el overlay del mapa. El artefacto
es de CI y **no es una release publicada**. El deshacer conserva el texto
y los ids anteriores, pero no la marca de verificación exacta (ver arriba).

## Cola de verificación de ubicaciones (2026-12-15, sin publicar)

Rama `feat/cola-verificacion-084`, versión candidata `0.8.4+12` en
`pubspec.yaml`. **No hay release nueva**: ningún activo publicado
corresponde a estos cambios hasta que el usuario lo autorice.
Segunda tanda de operación del catálogo (`VIG-10`, y la parte de
ubicaciones de `VIG-16`).

- **Pestaña «Verificar» en el panel lateral:** lista las ubicaciones
  pendientes (o rechazadas) de las personas visibles, **lo más antiguo
  primero**, con conteos de ambos estados bajo los mismos filtros:
  municipio (del catálogo), origen de la coordenada, confianza máxima de
  la geocodificación y búsqueda por nombre/código/dirección. Cada tarjeta
  muestra la dirección, origen, granularidad, confianza si la hubo y la
  antigüedad en cola («hace 3 d»); las rechazadas enseñan quién las
  rechazó y el motivo. Solo aparece con sentido para roles con
  `locations.verify`; sin el permiso el panel lo explica y no llama.
- **Verificar/rechazar sin abrir fichas:** cada tarjeta verifica al
  instante o rechaza pidiendo un **motivo** breve (obligatorio). Con las
  casillas se procesa un **lote** (vista previa y confirmación; máx. 100
  por envío) que devuelve cuántas se actualizaron y cuántas se omitieron
  (sin ubicación o fuera de la vista del operador). «Abrir ficha» salta a
  la persona seleccionada en el mapa. La ficha gana el botón «Rechazar»
  junto a «Verificar», la confianza de la dirección automática y una
  tarjeta «Verificada/Rechazada por … · fecha» con el motivo.
- **API:** `GET /locations/verification-queue` y
  `POST /locations/verify-batch` (rechazo en lote sin motivo → 400; cada
  persona procesada queda auditada como `location.verify` con
  `batch: true`). El DTO de persona expone ahora en `location`:
  `geocodeConfidence`, `verifiedAt`, `verifiedBy` (nombre visible) y
  `verificationReason` (estos tres últimos solo con `locations.verify`).
  Migración `0017`: columna `verification_reason` (≤300 caracteres) e
  índice de la cola por estado/antigüedad; sustituir la ubicación borra
  motivo y verificación, como hasta ahora.

Verificación en GitHub Actions:
[CI 49538671619](https://github.com/StudioLexair/lexair-geo/actions/runs/49538671619)
(success, sobre `d258275`),
[integración PostGIS 49536363685](https://github.com/StudioLexair/lexair-geo/actions/runs/49536363685)
(success, sobre `b5e41d0`; el backend no cambió entre ese commit y
`d258275`) y [build Windows 49538676011](https://github.com/StudioLexair/lexair-geo/actions/runs/49538676011)
(success; artefacto `lexair-geo-windows` 16879829039, 1.978.985.121 bytes,
expira 2027-01-14). En sandbox: `flutter analyze` limpio, **48/48** pruebas
Flutter (nuevas en `verification_queue_test.dart`: lote con recarga,
rechazo con motivo obligatorio, ficha con verificador/motivo/confianza,
`Labels.ageOf`) y API con lint, tipos y build limpios y 45/45 unitarias.
La primera captura de Windows de esta tanda cazó un defecto real (la
pestaña «Verificar» no se renderizaba porque su entrada en la lista se
había perdido al editar); quedó corregido en `d258275` derivando las
pestañas de `ToolTab.values`, y la captura final sí muestra los cuatro
iconos. El artefacto es de CI y **no es una release publicada**.

## Vistas guardadas del espacio de trabajo (2026-12-15, sin publicar)

Rama `feat/vistas-guardadas-085`, versión candidata `0.8.5+13` en
`pubspec.yaml`. **No hay release nueva**: ningún activo publicado
corresponde a estos cambios hasta que el usuario lo autorice.
Tercera tanda del catálogo (`VIG-15`).

- **Vistas por usuario, sincronizadas:** desde el botón de marcador del
  panel lateral se abre «Vistas guardadas»: se guarda la vista actual
  (grupo, estilo de mapa, pestaña, centro y zoom, capas visibles y panel
  encogido o no) con un nombre («Guardia norte», «Verificar Santa
  Clara»…), se abre cualquiera de la cuenta en un clic y se borran las
  que sobren. Al abrir una se reproduce el espacio de trabajo tal cual;
  si el estilo guardado no lo trae el paquete cartográfico actual se
  omite, y si el grupo guardado ya no es consultable por la cuenta se
  aplica con «Todos los grupos» avisándolo.
- **API (migración `0018`):** tabla `identity.user_saved_views` con
  `payload` JSON validado en el servidor (forma, rangos de zoom/
  coordenadas y ≤8 KB; nombre único por usuario sin importar
  mayúsculas). `GET/POST /views` y `PUT/DELETE /views/:id` exigen solo
  sesión iniciada y filtran siempre por el usuario autenticado: otra
  cuenta no ve tus vistas ni recibe 403 al tocar su id, sino 404 (para
  ella no existe). Alta, cambio y borrado quedan en auditoría
  (`view.create/update/delete`, solo el nombre; nunca el payload).

Verificación sobre el commit de código `b116071`:
[CI 49543888402](https://github.com/StudioLexair/lexair-geo/actions/runs/49543888402)
(success), [integración PostGIS 49543892236](https://github.com/StudioLexair/lexair-geo/actions/runs/49543892236)
(success; incluye el aislamiento por usuario, el duplicado de nombre y la
validación del payload) y [build Windows 49543895792](https://github.com/StudioLexair/lexair-geo/actions/runs/49543895792)
(success; artefacto `lexair-geo-windows` 16882973522, 1.979.043.232 bytes,
expira 2027-01-14). En sandbox: `flutter analyze` limpio, **51/51** pruebas
Flutter (captura/aplicación de vista, serialización y diálogo completo
con API falsa) y API con lint, tipos y build limpios y 45/45 unitarias.
La captura de CI muestra las cuatro pestañas del panel y el nuevo botón
de vistas guardadas. El artefacto es de CI y **no es una release
publicada**. Quedan fuera, como siguientes pasos naturales: compartir
vistas entre cuentas y guardar también los filtros de búsqueda de cada
pestaña.

## Calidad de datos y duplicados probables en informe (2026-12-15, sin publicar)

Rama `feat/calidad-duplicados-086`, versión candidata `0.8.6+14` en
`pubspec.yaml`. **No hay release nueva**: ningún activo publicado
corresponde a estos cambios hasta que el usuario lo autorice.
Cuarta tanda del catálogo (`VIG-31` completa y `VIG-09` en su primera
parte: detector en modo informe, sin fusionar todavía).

- **Pestaña «Calidad»:** tablero sobre las personas **activas** que la
  cuenta puede consultar, donde cada cifra enlaza a su lista accionable:
  ubicaciones verificadas (con su porcentaje) y pendientes/rechazadas
  llevan a la cola de verificación; sin teléfono, sin dirección textual,
  sin foto y sin ubicación abren su lista de personas (con «Abrir ficha»
  a cada una); duplicados probables abre el informe. Abajo van los
  desgloses de pendientes por municipio, por origen y por antigüedad
  (menos de 8 días, 8–30, más de 30) y, si las hubo, las importaciones
  con errores de los últimos 30 días.
- **Detector de duplicados (informe):** parejas de fichas visibles cuya
  puntuación (0–100) combina teléfono normalizado igual a dígitos
  (45 puntos), similitud trigramática del nombre normalizado (hasta 30),
  de la dirección normalizada (hasta 15) y del código (10), con umbral
  60. Cada pareja enseña puntuación, motivos («Mismo teléfono», «Nombre
  parecido»…) y ambas fichas con botón «Abrir». **No fusiona ni borra
  nada**: la fusión asistida de `VIG-09` (conservar grupos, foto,
  ubicación, pases y auditoría, con vista previa) queda como tanda
  siguiente sobre este mismo informe.
- **API:** `GET /quality/summary`, `GET /quality/duplicates` y
  `GET /quality/persons?kind=…`, todos con `persons.read` y con la
  visibilidad de grupos aplicada también dentro del detector (nadie ve
  parejas de personas que no puede consultar). Sin migración nueva: se
  apoya en `pg_trgm` y las columnas normalizadas existentes.

Verificación sobre `b4699e5`: en sandbox, `flutter analyze` limpio,
**53/53** pruebas Flutter (parseo del resumen y navegación resumen →
lista de faltas → informe de duplicados con apertura de ficha) y API
con lint, tipos y build limpios y 45/45 unitarias. En GitHub Actions:
integración PostGIS `49553413577` (el detector contra base real:
pareja duplicada señalada con puntuación y motivos, persona sin
teléfono ni ubicación fuera de las parejas, resumen y listas),
CI `49553756011` y Windows `49553752019`, todos en verde. Artefacto
`lexair-geo-windows` 16887851571 (1.979.098.637 bytes, expira
2027-01-14) y capturas `vigia-pantalla-windows` 16887701882; la
captura a 1024 px confirma las cinco pestañas del panel sin
truncación. La integración cazó tres errores de SQL del detector
antes de darlo por bueno (un paréntesis abierto en la puntuación, un
parámetro sin tipo al recuperar las personas de la pareja y el
`$1::smallint[]` de grupos de `PERSON_SELECT`), corregidos en
`8aaeece`, `d0de54c` y `b4699e5`.

## Próximos trabajos recomendados

1. Planificar autenticación PostgreSQL, aislamiento de procesos, TLS y firewall;
   probar permisos y acceso entre equipos. No prometer seguridad actual.
2. Diseñar SQLite/espacial, equivalencias SQL y migración revisable con respaldo,
   pruebas de conflictos, aprobación y preservación local. Implementar solo
   después de resolver diferencias con PostgreSQL/PostGIS.
3. Hacer prueba de cliente en otro equipo y visual completa de asistente,
   instalación y portable. Cubrir páginas de extracción/final, mapa y música
   física; comprobar exactamente el estado accesible del botón.
4. Preparar y ensayar un procedimiento de actualización/respaldo/restauración
   desde 0.7.0 intacta con datos exclusivamente ficticios. Probar casos de
   puerto ocupado y no reutilizar un servicio desconocido.
5. Seguir conversación sobre IA antes de implementarla; medir RAM y calidad en
   el equipo elegido.

## Archivos y comandos de orientación

- Inicio, secretos y procesos integrados: `apps/flutter_client/lib/core/runtime/`.
- Asistente y primera cuenta: `apps/flutter_client/lib/features/bootstrap/`.
- Instalador: `apps/flutter_client/windows/installer/lexair_geo.iss`.
- Verificaciones Windows: `scripts/windows/smoke-install.ps1`,
  `smoke-portable.ps1`, `smoke-upgrade-070.ps1`, `capture-installer.ps1`.
- Workflows `.github/workflows/ci.yml`, `build-windows.yml`, `build-map.yml`;
  la compilación manual de Windows acepta `mapa_run` para reutilizar mapa.
  Los jobs opcionales `instalador_run`, `upgrade_run` y `portable_run` de CI
  reciben el ID de una ejecución que contenga el artefacto Windows apropiado.
- API y mosaicos: `services/api/`, `services/tile_service/`; datos de prueba
  permitidos: `datos/ejemplo/`. No confundir SQLite de MBTiles con un motor
  SQLite para las fichas de la aplicación.
- La rama de continuidad que contiene este documento también conserva el
  historial de commits de las correcciones. Ver la actividad de GitHub Actions
  para los detalles completos de diagnóstico y errores anteriores.

## Qué no se subió

No se subieron archivos privados del entorno, credenciales, tokens, datos del
usuario, respaldos, cachés, dependencias generadas ni grandes paquetes locales.
El instalador público está en la release enlazada arriba. Solo se incorporaron
capturas automatizadas seleccionadas de runners con datos ficticios; las demás
capturas o registros locales no forman parte de este repositorio.

## Bloque inicial de seguridad integral (desarrollo posterior a 0.8.9)

Rama `feat/seguridad-integral-089`. No se ha publicado una nueva release; la
0.8.9 publicada sigue sin estas correcciones. Los siete puntos solicitados NO
están terminados; leer `docs/SEGURIDAD_089_PLAN.md` para riesgos y pendientes.

Código `b54b483`: API escucha por defecto en 127.0.0.1 y el servidor integrado
fuerza ese valor. Un HOST independiente explícito puede seguir exponer la API;
no hay TLS, firewall ni autenticación de equipos implementados. La lista y
el detalle de importaciones solo muestran trabajos creados por el usuario,
en grupos que puede consultar; también se aplica al superadministrador. Los
avisos del instalador indican que borrar base no equivale a borrar configuración,
registros o copias externas. La API sigue teniendo el riesgo de importación
por código sin autorización integral por ficha y auditoría transaccional.
CI `51107562403` e integración PostGIS `51107566700`: success sobre `b54b483`.
Build Windows `51107570267`: success para `b54b483` (runner Windows; no es ensayo en el equipo del usuario). Los cambios no están en la release 0.8.9.

Prueba `51108675819` success sobre `f14bcd4`: Windows efímero instaló el
TodoEnUno publicado 0.8.9 del artefacto `51083914469`, creó una cuenta y
ficha ficticias, exportó PostgreSQL y restauró en **otra base del mismo runner**;
comparó ficha, coordenadas y membresía y comprobó existencia de cuenta y
entradas de auditoría. No reemplazó la base original ni probó restaurar en
otro equipo, iniciar sesión con la base restaurada, fotos, roles externos,
claves o una aplicación de restauración para usuarios. No cargar datos reales.

Siguen pendientes PostgreSQL trust, gestión de secretos y roles, autenticación
entre equipos y TLS, copia/recuperación para usuarios con ensayos completos,
pruebas de borrado y desinstalación, permisos y concurrencia por ficha,
auditoría transaccional y recuperación ante fallos/servicios desconocidos.
La restricción a loopback impide usar sin configuración la opción de servidor
para otros equipos, decisión preventiva mientras no haya transporte seguro.


Prueba adicional `51110236830` success: instalador mínimo de cliente compilado
con el script de esta rama y ensayo interactivo sobre archivos ficticios de
conservar, borrar con doble confirmación y bloqueo/reintento ante PID incierto.
No prueba desinstalación, todos los perfiles ni eliminación de copias externas.

## Personas, grupos y funcionamiento (trabajo parcial sin publicar)

Rama `feat/personas-grupos-089`, parte de la rama de seguridad incompleta; no
hay release nueva. El bloque del usuario no está terminado. Ver también
`docs/PERSONAS_GRUPOS_PLAN.md`.

- En `fb1ad97` se agregó revisión orientativa previa al alta por similitud de
  nombre, limitada a 10 fichas visibles y sin consultar teléfono ni dirección.
  El aviso permite volver o continuar, y no crea ni fusiona nada antes de la
  revisión. Si el nombre cambia durante la consulta, exige repetirla; si no
  hay permiso de lectura avisa que no se pudo comprobar. No detecta todos los
  duplicados, ni las fichas que la cuenta no puede ver. El formulario anterior
  ya mostraba errores, pero no se ha diagnosticado el equipo del usuario.
- En `9cb8e11` se incorporó historial limitado en la ficha para usuarios con
  `persons.read`, `audit.read` y visibilidad de esa persona. Muestra acción,
  actor, fecha y campos registrados, no valores previos. No incluye todos los
  eventos y los campos registrados pueden no haber cambiado. En `83739f3` se
  aclaró este límite. La fusión y acciones masivas siguen sin habilitarse.
- En `89051df` se corrigió un fallo previo: Zod aplicaba valores por defecto a
  `visibility` y `consentStatus` en PATCH parcial aunque no se enviaran. Una
  edición parcial podía cambiar visibilidad restringida a normal o restablecer
  consentimiento. La 0.8.9 publicada sigue afectada; no usar con datos reales.
  Se rechaza crear o convertir fichas a restringidas si el usuario no puede
  consultarlas, y se validan los grupos solicitados al cambiar membresías.
  Son comprobaciones concretas, no una auditoría integral de permisos ni de
  concurrencia. El formulario existente envía normalmente esos dos campos;
  el defecto afecta especialmente a clientes que omiten campos en PATCH.
- Pruebas: integración PostGIS `51116559022` success y Windows build/instalador
  `51116564351` success sobre `83739f3`. CI `51117370194` success sobre
  `55bb0a7`, cuya única diferencia respecto a `83739f3` es una corrección de
  texto esperado en prueba. `51113964062` falló lint (archivo de prueba largo),
  `51114721691` falló por setState devolviendo un Future y `51114726821` reveló
  defaults inesperados de PATCH; corregidos y vueltos a probar. `51116553863`
  falló por diferencia de mayúsculas en texto esperado, corregida en `55bb0a7`.
  Las pruebas son automatizadas con datos ficticios, no en el equipo del usuario.
- Falta personalizar la palabra genérica «Grupo» en toda la app, mejorar la
  ficha de forma completa, comprobar creación/renombre en el equipo real y
  terminar historial, acciones masivas y diseño de fusión con recuperación.
  No publicar sin autorización y pruebas de distribución; seguridad/red y
  respaldo integral también siguen pendientes.

### Denominación visual configurable de grupos (continuación, sin publicar)

Rama `feat/personas-grupos-089`. `7b08976` agrega nombres singulares/plurales
editables para `settings.manage`, almacenados juntos y auditados en
`ui.group_terms`, y distribuidos en `/auth/me`. Se adaptaron etiquetas de las
pantallas principales; nombres particulares y códigos de grupos permanecen.
Otros clientes necesitan refrescar perfil o iniciar sesión nuevamente; la caché
servidor en otros procesos puede tardar 30 s. No se cambian permisos ni
membresías; pruebas PostGIS con ficha ficticia `51124882222` success en
`126159d`. La CI `51125940297` success en `9fbebde` prueba también el
formulario con Equipo/Equipos. Windows `51123374528` success en `7b08976`,
cuya aplicación es idéntica a los dos commits posteriores de pruebas solamente.
La primera CI `51122595696` falló dos reglas de estilo Dart y se corrigió.

Quedan posibles textos del servidor y documentación que dicen «grupo», además
de concordancias gramaticales, prueba de múltiples clientes y revisión visual
completa. Sin release ni instalación en el equipo del usuario. Esta mejora no
termina la fusión, el historial integral, las acciones masivas ni los problemas
de seguridad previos. Véase `docs/PERSONAS_GRUPOS_PLAN.md`.


### Ficha de persona organizada (continuación, sin publicar)

Rama `feat/personas-grupos-089`, código `22bfad1`. La ficha ahora agrupa
secciones, advierte que una ubicación aproximada no confirma una vivienda y
pide confirmación para desactivar/reactivar. Restringe datos según el contrato
del servidor y evita sustituir otra ficha al llegar una respuesta tardía; no
sustituye una auditoría de permisos ni resuelve toda la concurrencia.
CI `51132607472` success (67 pruebas Flutter), compilación/ensayo Windows
`51132613431` success, ambos en `22bfad1`; integración `51129443616` success
sobre `5b0a9f1`, con cambios posteriores solo del cliente y sus pruebas.
`51129436730`, `51130304947` y `51131394043` fallaron durante el desarrollo y
se corrigieron como se detalla en `docs/PERSONAS_GRUPOS_PLAN.md`. Todo fue en
Actions con datos ficticios, no en el equipo del usuario. Quedan revisión
visual y accesibilidad completas, acciones masivas, historial completo, seguridad
y respaldo; la fusión sigue desactivada. No se ha publicado nueva versión.


### Acciones limitadas de estado en lote (continuación, sin publicar)

Código `93aa839`: selección explícita de hasta 20 fichas de la página actual;
revisión por nombre y código, confirmación para desactivar o reactivar,
resultado por ficha y sin reintento automático ante resultado incierto. No
borra ni cambia grupos, datos personales o ubicaciones. El servidor exige
lectura y escritura, revalida visibilidad/estado/revisión y aplica el lote con
auditoría individual dentro de una transacción. Las pruebas incluyen cambio
concurrente bloqueado, pérdida de membresía y reversión ante fallo de auditoría.
CI `51577993991` success (72 Flutter y 82 unitarias API), integración PostGIS
`51577996508` success (150 pruebas), ambas en `93aa839`; Windows
`51578204326` success en `93aa839` (compilación e inicio/acceso automatizados,
sin prueba visual completa del lote). Son pruebas aisladas con datos ficticios, no en el
equipo del usuario. En `docs/PERSONAS_GRUPOS_PLAN.md` se detallan fallos y
límites. La caché de sesión existente puede demorar hasta 5 s permisos entre
procesos; no se ha validado despliegue multiinstancia. Quedan otras acciones en
lote, historial completo y seguridad integral; fusión desactivada y sin release.


### Candidata 0.8.10 (no publicada, solo pruebas aisladas)

El usuario autorizó preparar y desplegar una nueva versión y solicitó completar
historial y seguridad. No se ha completado la seguridad integral y no debe
presentarse como final ni apta para datos reales. Se preparó `e404673`, que
amplía y pagina auditoría existente, incluye eventos de ubicación sin valores
privados cuando hay permiso, y registra importaciones por ficha. Lo que nunca
se auditó no se puede reconstruir. Fusión sigue desactivada.

Las importaciones CSV/XML validan visibilidad de fichas existentes y exigen
permiso de ubicación para XML; todas las filas válidas, trabajo y auditoría de
una solicitud se ejecutan en una sola transacción. Puede haber filas inválidas
no importadas e informadas por separado. Ensayos: CI `51586747523` success,
PostGIS `51586750077` success, Windows `51586752672` success; todos del commit
`e404673`, 73 pruebas Flutter, 82 unitarias API, 156 integración. Se ensayó
reversión tras 500 filas y error de auditoría, no 50.000 ni red multiinstancia.
Faltan PostgreSQL `trust`, TLS, identidad del servicio, respaldo completo,
permisos de todas las rutas, historial completo y otras acciones de lote. No
instalar encima de una instalación real. Véanse `SEGURIDAD_089_PLAN.md`,
`PERSONAS_GRUPOS_PLAN.md` y `RELEASE_0.8.10_PRUEBA.md`.

Ensayo de actualización Windows `51591466592` success: instaló 0.8.9 publicada
con datos ficticios y actualizó al artefacto `51586752672` de `e404673`.
Conservó la cuenta, una ficha y coordenadas y verificó 6.228 vías. No prueba
fotos, todos los perfiles, copias externas, escenarios de fallo ni el equipo
del usuario; no se autorizó sobreescribir una instalación con datos reales.


### Identidad del API local (avance, aún sin publicación)

El usuario eligió explícitamente esperar una versión completa y no publicar la
candidata de prueba. Código `9279f33`: el arranque integrado deja de confiar en
un HTTP 200 ajeno y selecciona un puerto libre. Cada API recién lanzada firma
un desafío efímero que el cliente verifica sin enviar el secreto ni usar proxy;
esto no es TLS, protección ante un usuario que controle el proceso, ni prueba de
identidad del servidor de mosaicos o de todos los procesos de PostgreSQL.

CI `51594928982` success en `9279f33` (75 Flutter y 82 unitarias API); PostGIS
`51593748776` success (157 pruebas) en `31d9b93`, el cambio posterior al API
fue una opción de conexión directa del cliente. Build/ensayo Windows
`51594932022` success en `9279f33`. Con ese artefacto, Windows
`51598673950` success simuló servicio HTTP 200 ajeno en el puerto 3000,
comprobó inicio propio y acceso ficticio en 3001 y no observó solicitudes a la ruta de autenticación en el
servicio ajeno; solo se registró la primera línea de cada solicitud, no todo su contenido. Actualización Windows `51598673806` success desde 0.8.9 con
cuenta, ficha y coordenadas ficticias conservadas. No se probó el equipo real,
todos los procesos, fallos simultáneos, ni una auditoría de seguridad general.

**Regresión/límite pendiente:** ya no se reutiliza una API preexistente sin
prueba; al reiniciar el cliente, los procesos separados de ejecuciones previas
pueden permanecer y ocupar puertos. Falta una gestión segura de propiedad y
cierre de procesos que no termine servicios ajenos ni pierda datos; no publicar
esta revisión como final. Continúan sin resolver `trust`, TLS, claves protegidas,
respaldos/restauración completos, permisos integrales e historial anterior no
registrado. La fusión sigue desactivada. No usar datos reales.

### Ciclo de vida de procesos · avance posterior

En `46e75f9` los servicios Node nuevos del cliente integrado terminan al
cerrarse la entrada estándar que conserva su cliente; no se buscan ni matan
procesos ajenos por PID. El cierre del mapa y del API se solicitó también ante
fallo de arranque. La compilación Windows `51600050404`, CI `51600047033` y
PostGIS `51600053596` terminaron satisfactoriamente para ese commit.

En un runner Windows efímero, `51603315613` arrancó con un servicio ajeno en
3000, comprobó API en 3001 y, tras terminar forzosamente el cliente, comprobó
que los procesos Node de esa instalación habían acabado. La prueba no verifica
el cierre normal, procesos heredados de versiones anteriores, múltiples
instancias, PostgreSQL ni todos los fallos y condiciones de carrera. La
actualización ficticia `51603315691` terminó con éxito. Ninguna prueba se ha
realizado en el equipo del usuario. El registro del servicio ajeno solo guarda
la primera línea y no se introdujeron credenciales en el formulario de acceso;
no demuestra una protección integral frente a la filtración de credenciales.

Persisten los pendientes de seguridad, funcionalidad, importación y restauración
señalados arriba; no publicar ni activar la fusión mientras sigan sin resolver.

### Arranque de PostgreSQL: validaciones y entorno (avance parcial)

`7bf64f5` evita que la variable heredada `MIGRATION_DATABASE_URL` redirija las
migraciones del modo integrado: fija explícitamente la URL local. El entorno
usado para los procesos del servidor filtra variables `PG*` y `NODE_OPTIONS`
heredadas, y psql ignora configuración interactiva y se detiene ante errores
SQL. Antes de crear la base o interpretar recuentos como cero, se comprueba el
código de salida y el formato de la respuesta; si fallan estas consultas se
aborta el arranque en lugar de inferir que faltan datos. Las pruebas unitarias
simulan errores y respuestas inesperadas; no ejercitan todas las averías reales
ni garantizan identidad del servidor PostgreSQL.

En el commit `7bf64f5`: CI `51606952255` success (77 Flutter y 82 API),
integración PostGIS `51606958376` success (157 pruebas) y build/ensayos Windows
`51606955497` success. La prueba Windows `51610494845` arrancó en runner
ficticio con `MIGRATION_DATABASE_URL` apuntando a una dirección no válida y
`PGSERVICE`/`PGOPTIONS` incompatibles, además de un HTTP ajeno en el puerto
habitual; el arranque y el acceso de prueba terminaron correctamente. La
actualización desde 0.8.9 `51610494760` conservó la cuenta, una ficha y sus
coordenadas ficticias y verificó 6.228 vías. No se probó el equipo del usuario,
todos los casos de configuración ni recuperación tras interrupciones.

**No se ha sustituido `trust`**: las conexiones locales de PostgreSQL siguen
sin contraseña; en ese commit el proceso de aplicación aún usaba el superusuario
(véase el avance posterior). Faltan credenciales protegidas y migración reversible con
interrupciones. No instalar sobre datos reales ni publicar. La fusión continúa
desactivada; siguen pendientes las demás funciones y puntos de seguridad.


### Separación parcial del rol del API integrado

`1041ef8` mantiene al propietario para migraciones y preparación y hace que
el pool del API integrado utilice `vigia_local_api`, miembro del rol de
privilegios de aplicación `lexair_api`, sin atributos de superusuario,
creación de bases o roles, replicación ni bypass de RLS. Si ese rol preexiste
con atributos o membresías directas incompatibles, el arranque falla; no se
corrige silenciosamente. La comprobación no audita todos los privilegios
concedidos directamente ni todas las propiedades del rol. PostgreSQL aún usa
`trust`: cualquier proceso local que alcance la base podría hacerse pasar por
el propietario. No hay contraseñas protegidas ni migración segura de `trust`
todavía, y esto no es seguridad frente a usuarios locales hostiles.

Sobre el código `1041ef8`: CI `51611803457`, integración PostGIS `51611814118`
y build/ensayos Windows `51611810903` success. Windows `51615346132` comprobó
que una conexión real del pool usa el rol limitado, que no tiene varios
privilegios específicos, e inició sesión y creó una ficha ficticia.
`51615346148` actualizó desde 0.8.9 y conservó cuenta, ficha y coordenadas
ficticias. La ampliación de ensayo `51616309558` asignó temporalmente
SUPERUSER al rol en un runner desechable: se rechazó el arranque; tras retirar
ese atributo, se reabrió y se recuperó la ficha ficticia. No cubre todos los
permisos, las funciones ni el equipo real. No se publicó una nueva versión.

No confundir el permiso del usuario para lanzar la versión terminada con que
ya esté terminada: siguen pendientes autenticación PostgreSQL, TLS, respaldo y
restauración integrales, importación Excel/Word/PDF, historial y revisión de
permisos completos. Fusión desactivada; no instalar sobre datos reales.

### Importación XLSX de personas: primer alcance funcional

`d96c71b` agrega selección XLSX y una vista de encabezados y hasta cinco filas.
El API primero convierte sin escribir, luego la pantalla obliga a validar y
confirmar usando el mismo endpoint CSV y sus permisos, transacción y auditoría.
Acepta un libro `.xlsx` de una hoja con encabezados exactos del CSV, hasta
5.000 filas, 64 columnas y 10 MiB comprimidos/25 MiB descomprimidos. Rechaza
fórmulas, celdas combinadas, filas/hojas ocultas detectadas, varias hojas y
códigos y otros campos textuales numéricos, para evitar conversiones silenciosas
(como perder ceros). No hay asignación de columnas, selector de hojas ni
soporte de XLS binario, Word, PDF o tablas arbitrarias; la vista previa solo
muestra cinco filas y no muestra una comparación completa con fichas existentes.
La confirmación advierte que pueden actualizarse fichas y ubicaciones.

CI `51618507952` success: 78 pruebas Flutter y 85 API; PostGIS `51618511092`
success: 158 pruebas incluyendo previsualizar sin escribir, validar y confirmar
XLSX ficticio con controles de permiso. Build Windows `51618514642` success.
Windows `51622027565` success convirtió, validó e importó dos fichas ficticias
mediante el API empaquetado; no automatizó el selector de archivos ni inspeccionó
la vista gráfica. Actualización ficticia `51622027738` success desde 0.8.9.
La prueba de análisis de dependencias de producción no reportó vulnerabilidades.
No se ha probado en el equipo del usuario ni con todos los libros o amenazas;
se requiere más revisión de archivos maliciosos y casos de error/interrupción.

Siguen pendientes sustituir `trust`, restauración integral probada, Word/PDF,
XLS, mapeo de columnas y el resto de alcance. No publicar como versión completa
ni usar datos reales. La fusión sigue desactivada.

### Preparación SCRAM y DPAPI · todavía no integrada al arranque

En `726d616`, el ensayo Windows ficticio `51627615483` configuró los roles de
una base de prueba con SCRAM, comprobó rechazo sin clave o con clave errónea,
acceso del propietario y rol limitado, reinicio, volcado y restauración a otra
base del mismo clúster y reversión del archivo HBA. La ficha ficticia y sus
coordenadas se comprobaron en la base restaurada. No es restauración integral:
no se probó el equipo de usuario, fotos, claves transferibles ni recuperación
en otro equipo, ni se conectó el API real al clúster con SCRAM.

El intento `51629325792` de pasar la contraseña a `initdb -W` por tubería en
Windows se agotó y falló. `6fad58f`/`51630123033` logró crear un clúster nuevo
SCRAM mediante archivo temporal *ficticio* en carpeta NTFS con ACL restringida;
comprobó que rechaza conexión sin contraseña y acepta la correcta. Esto no
resuelve limpieza tras caída o recuperación forense del archivo temporal en un
producto real. Dos pruebas anteriores `51623891717` y `51625983534` se
cancelaron por bloqueo al reiniciar PostgreSQL; se cambió a esperar el proceso
`pg_ctl`, y el ensayo posterior terminó correctamente.

`13963fe` implementa cifrado DPAPI ligado al perfil actual y `f7be847` prepara
un almacén de dos claves distintas: crea una sola vez y no regenera ante
pérdida o archivo dañado. `51628824046` pasó las pruebas Windows de cifrado,
modificación, persistencia y no sobrescritura; CI `51628822133` pasó. El almacén
**no está conectado al arranque ni a PostgreSQL**. DPAPI no protege contra
procesos del mismo usuario y una copia DPAPI no garantiza recuperación en otro
perfil o equipo. Falta una estrategia de recuperación de claves verificable.

Por tanto el producto continúa utilizando `trust`. Antes de integrarlo hay que
resolver la creación y eliminación segura de la clave temporal, interrupciones,
concurrencia, migración sin pérdida y restauración en otro entorno; aún no se
ha completado Word, PDF ni XLS y no se ha publicado una nueva versión.

### Actualización: Word, XLS binario y primer experimento PDF (sin publicar)

Rama `feat/personas-grupos-089`: Word DOCX en `7436d06` pasó CI
`52301855552` e integración `52301859650`; se limita a una tabla simple.
XLS binario `4bc0e93` usa SheetJS 0.20.3 obtenido de su CDN oficial,
conversión en worker limitado y validación CSV. CI `52302505005` e integración
`52302508245` pasaron con datos ficticios. A la fecha de esta nota la
compilación Windows `52302511580` y la de Word `52301226051` seguían en
curso: consultar resultados, no anunciar pruebas Windows hasta comprobarlos.
Estas pruebas no cubren todos los archivos XLS, amenazas ni equipos reales.
La auditoría de npm no necesariamente conoce avisos del paquete obtenido fuera
 del registro npm: vigilar su seguridad por separado.

El trabajo posterior añade un primer extractor PDF textual, una sola página,
con límites y pruebas sintéticas. Es **experimental**, no es OCR ni admite
cualquier PDF y la extracción puede diferir de lo que aparece visualmente;
la interfaz permite paginar las filas extraídas, pero esto no demuestra que la
extracción corresponda con el original. Requiere pruebas adicionales de
integración/Windows, archivos variados y revisión de seguridad antes
 de considerarse terminado o usarse con datos reales. No hay release nueva.

Siguen pendientes integrar SCRAM/secretos DPAPI al producto y migrar de forma
recuperable el `trust` actual, restauración completa independiente, revisión de
permisos/TLS y verificación de borrado integral. La fusión permanece desactivada.
No declarar terminada ni desplegar la versión hasta resolver y validar pendientes.

Pruebas posteriores: DOCX `2fff90b` build Windows `52301226051` success;
esto prueba el build/instalador de ese commit, no la interacción DOCX. PDF y
paginación de filas en `e46c209`: CI `52304861927` (análisis y pruebas Flutter,
tipos, lint, unitarias y build API) e integración PostGIS `52304864792` success
con datos ficticios. Build Windows de ese commit `52304867667` en curso al
escribir esta nota. Estos resultados no comprueban fidelidad visual general del
PDF ni el selector gráfico; sigue siendo experimental y no hay release.

### Ensayo de formatos en instalador Windows

El build Windows `52304867667` para `e46c209` terminó success. El ensayo
manual `52307457362` instaló ese artefacto en un runner Windows efímero e hizo
contra el API empaquetado la conversión, validación e importación de dos filas
ficticias por formato XLSX, DOCX, XLS y PDF. No automatizó los selectores ni la
vista gráfica paginada, no usó documentos reales y no demuestra extracción
correcta para otros archivos. El PDF continúa experimental: una sola página,
texto seleccionable, cabeceras conocidas y columnas alineadas; no hace OCR.
La prueba de identidad `52305577211` también pasó, pero usa el artefacto
anterior indicado en su workflow. No confundirla con el nuevo instalador.

Resultados disponibles en Actions: CI `52304861927`, integración
`52304864792`, build `52304867667` y ensayo `52307457362`. No se ha publicado
nueva versión; siguen pendientes los cambios y pruebas de seguridad y
restauración descritos arriba. No usar esta candidata con datos reales.

### Restauración a otro clúster aislado · ensayo ficticio

El usuario eligió expresamente esperar una versión completa; no publicar la
candidata. El ensayo `400f7ac` / [Actions 52309029055](https://github.com/StudioLexair/lexair-geo/actions/runs/52309029055)
terminó success en un runner Windows efímero con el instalador ficticio de
`e46c209`. Exportó la base y roles sintéticos sin contraseñas, creó **otro
clúster PostgreSQL en el mismo runner** y restauró la copia sin reemplazar la
fuente. Comprobó la ficha, coordenadas, membresías, auditoría, concesiones del
rol limitado y, mediante un API separado, el inicio de sesión y los bytes de
una foto de un píxel. No es una utilidad de restauración para el usuario, ni
prueba otro equipo, recuperación de claves/DPAPI, interrupciones, todos los
archivos, perfiles o datos. El clúster de prueba de destino utilizó `trust`.

No sustituye los pendientes de restauración integral e integración de SCRAM,
TLS, permisos, borrado y demás comprobaciones. No instalar sobre datos reales,
no activar fusión, no publicar ni declarar versión completa antes de resolverlos.

### Autorización transversal · avance, todavía incompleto

No publicar ni instalar sobre datos reales. La asignación de una clasificación
personalizada no debe por sí sola conferir acceso a una persona de origen A/B.
`ce04419` modifica consultas de personas, importaciones, pases, calidad, zonas,
exportación, proximidad, mapa y grupos para exigir origen autorizado además de
aplicar el filtro por clasificación. Para ese commit, CI `52314095305` y
PostGIS `52314098231` pasaron; Windows `52314101521` seguía en curso al
redactar esta nota. No es una demostración de cobertura completa ni de ausencia
de carreras.

`a6c8668` limita los recuentos sensibles del resumen según permisos y personas
visibles; CI `52314898461` y PostGIS `52314901127` pasaron. El Windows
`52314903738` continuaba en curso. El recuento de importaciones solo incluye
las propias y no es el total global. Los valores sin acceso se presentan como
no disponibles, no como cero. Revisar cambios en clientes y consumidores del
API.

`a5d5ca7` comprueba y bloquea las fichas visibles antes de agregar o quitar
personas manualmente de una zona; los identificadores se bloquean en orden
estable y una ficha inaccesible revierte toda la operación. CI `52316263479` y
PostGIS `52316266913` pasaron con datos ficticios. Esto no cubre el recálculo
geométrico de zonas ni todos los patrones de concurrencia. Windows de este
último commit aún no se ha ejecutado. Los Windows anteriores `52311681249` y
`52312754434` terminaron correctamente en sus respectivos commits.

**Hallazgos pendientes prioritarios:** los recuentos `members_count`,
`manual_count` y `passes_inside` de `ZONE_SELECT` son globales y pueden filtrar
información agregada a quien solo tenga acceso a una parte de las fichas.
El recálculo `POST /zones/:id/recompute` opera globalmente y debe revisarse
para permisos, concurrencia y ausencia de efectos sobre fichas no autorizadas.
La sincronización Oracle `modules/oracle/sync.ts` realiza upserts y asociaciones
por código que no se han sometido a la misma comprobación de visibilidad; debe
revisarse y probarse antes de considerarla segura. La autorización general,
mapas y agregados, permisos de escritura y escenarios de cambios concurrentes
siguen sin auditoría integral. También quedan SCRAM/DPAPI integrados y su
migración recuperable, restauración integral, TLS y borrado verificado. No
activar fusión ni presentar la candidata como terminada.

### Permisos de zonas y pases; escrituras concurrentes · avance posterior

Rama `feat/personas-grupos-089`, código hasta `8e6faae`. Sin publicación ni
instalación sobre datos reales. Para ese commit, CI
[52321390127](https://github.com/StudioLexair/lexair-geo/actions/runs/52321390127)
y PostGIS
[52321393352](https://github.com/StudioLexair/lexair-geo/actions/runs/52321393352)
terminaron success con datos ficticios. El build/ensayo Windows
[52321396396](https://github.com/StudioLexair/lexair-geo/actions/runs/52321396396)
estaba en curso al escribir esta nota. Windows `52317923444` en `c18d525` y
`52316907480` en `a5d5ca7` terminaron success; no prueban el commit más nuevo.

- `17cb28c`/`c18d525` filtran recuentos de zonas por origen y visibilidad y
  devuelven `null` cuando faltan permisos; el detalle geométrico requiere acceso
  exacto. Se filtran también los pases por zona y, sin `passes.read`, se
  ocultan datos de internos. Este cambio restringe funcionalidad en roles que
  antes recibían información que no debían. PostGIS `52317646016` pasó; la
  primera ejecución `52317297945` falló por un fixture sin interno, corregido.
- `987e282`/`47ddce8` recalculan asignaciones geométricas solo para fichas
  visibles; bloquean zona, fichas y membresías, vuelven a comprobar permisos
  y rechazan el lote completo si supera `zones.max_results`. La prueba cubre
  que una ficha no visible conserva su asignación y el límite no causa cambios
  parciales; no demuestra todas las carreras. El panel indica explícitamente
  que los resultados son de fichas visibles, no necesariamente totales.
- `32a01f3` revalida bajo bloqueo escrituras de fichas, fotos y ubicaciones y
  bloquea fichas/membresías antes de filtrar verificación de ubicaciones en
  lote. `8e6faae` añade un ensayo de carreras de recálculo y cambio de origen.
  Los ensayos de fichas y ubicaciones comprobaron rechazo al perder el origen
  mientras esperaba el bloqueo. No incluyen todos los clientes, todas las
  rutas, cambios de permisos en caché ni procesos que escriban directamente.
- `c20dd8e` distingue en el cliente zonas vacías, prohibidas y con error;
  carga sus secciones independientemente y descarta respuestas tardías.
  CI `52319571207` y PostGIS `52319574952` pasaron. Los permisos se aplican
  también en el servidor; la interfaz no reemplaza la autorización.
- `f4c1645` oculta coordenadas, direcciones, teléfono y texto libre en rutas de
  pases sin `locations.exact.read`, rechaza filtrar por zona sin ese permiso y
  limita recuentos por tipo a pases visibles. CI `52320151519` y PostGIS
  `52320154925` pasaron. La información libre puede aparecer en otros campos o
  rutas: queda pendiente una revisión integral.
- `88f1648` **desactiva temporalmente la sincronización Oracle con escritura**
  tanto en el motor como en el cliente, porque el upsert todavía no verifica
  integralmente permisos, colisiones y atomicidad. Probar conexión y simular
  siguen disponibles, pero la simulación escribe metadatos de ejecución. El
  bloqueo consultivo usa ahora una sola conexión del pool y la descarta si no
  puede liberarlo. PostGIS `52320673384` pasó con driver/servidor Oracle no
  disponible; no se ha probado contra Oracle real. CI `52320670539` detectó
  un `const` inválido en Flutter, corregido en `ad0830a`: CI `52321005408` y
  PostGIS `52321009247` pasaron. No reactivar escritura Oracle sin diseñar y
  probar autorización por ficha, concurrencia, atomicidad y recuperación.

No confundir estos resultados con una auditoría de seguridad ni con un producto
terminado: siguen pendientes revisión de todas las rutas y de carreras,
SCRAM/DPAPI integrados con migración recuperable, restauración integral entre
equipos y claves, TLS, eliminación y ensayos con interrupciones. PDF sigue
experimental y la fusión está desactivada. No publicar ni utilizar datos reales.

### Cambio de decisión: publicación preliminar solicitada

El usuario ha cambiado su decisión anterior: pide una versión pública para
probar ya y que el trabajo continúe después. Se prepara una **prerelease**
`v0.8.10-prueba.1`, no una versión terminada, con el instalador Todo en Uno
compilado de `8e6faaefe15fd4325062f63924b9c551d0e4b3ba`. El binario muestra la
versión interna 0.8.10. Solo para datos ficticios en una máquina virtual limpia;
no instalar sobre instalaciones existentes ni datos reales y no exponer a redes.
Las limitaciones de seguridad, restauración y funcionalidad de arriba siguen
vigentes. Oracle con escritura y fusión continúan desactivados.

Antes de publicar deben estar aprobados CI `52321390127`, integración
`52321393352` y build Windows `52321396396`, además de ensayar el instalador
Todo en Uno de ese build con formatos ficticios y verificar su SHA-256. El
workflow `publicar-0810-prueba.yml` está preparado para realizar esas
comprobaciones antes de crear una release pública marcada como preliminar.
Al preparar esta nota todavía no consta la publicación ni ha terminado el build
Windows: no presentar el enlace como disponible hasta comprobar la release.

### Publicada 0.8.10 de prueba por solicitud expresa

La versión preliminar **pública**, no apta para producción, es
[v0.8.10-prueba.1](https://github.com/StudioLexair/lexair-geo/releases/tag/v0.8.10-prueba.1).
Descarga directa: [Vigia-0.8.10-TodoEnUno-x64.exe](https://github.com/StudioLexair/lexair-geo/releases/download/v0.8.10-prueba.1/Vigia-0.8.10-TodoEnUno-x64.exe),
621.138.102 bytes, SHA-256
`fe38b0864daa7289284f77aefba7ac28b97506516b3c59c02049762d14a070f9`.
La etiqueta apunta a `8e6faaefe15fd4325062f63924b9c551d0e4b3ba`, la
aplicación muestra versión 0.8.10, la release es pública y marcada
`prerelease`. La suma se publicó junto al instalador y se verificó el digest
remoto; los enlaces respondieron HTTP 200 sin autenticación.

Evidencias con datos ficticios: CI `52321390127`, PostGIS `52321393352`, build
Windows `52321396396` y ensayo Todo en Uno / publicación `52324064271`, todos
success. El último probó arranque con servicio HTTP ajeno y por API conversiones
XLSX, DOCX, XLS y PDF ficticias; no automatizó los selectores gráficos ni
prueba todos los documentos o todas las condiciones. El build Windows ensayó
instalador Servidor y ZIP portable; el ensayo separado usó Todo en Uno. No
se han probado todos los equipos, recuperación entre equipos ni datos reales.

El usuario pidió continuar el desarrollo: mantener aislados los ensayos y
corregir SCRAM/DPAPI, migración recuperable, restauración completa, TLS,
permisos y borrado antes de declarar una versión terminada. Oracle con
escritura y fusión siguen desactivados; PDF experimental. No instalar esta
prerelease sobre instalaciones o datos existentes ni en redes compartidas.

### Continuación posterior a la publicación: ubicación de personal

En `a239ca2`, posterior a la versión pública (por tanto **no incluido** en
`v0.8.10-prueba.1`), las búsquedas geográficas de personal requieren
`locations.exact.read`, el filtro por bounding box se rechaza sin ese permiso,
y la consulta de personal cercano a una persona comprueba el grupo de origen
y la visibilidad de la ficha en la misma consulta. También se oculta la nota
libre de personal sin permiso exacto. La CI `52326271238` y PostGIS
`52326273662` pasaron con datos ficticios; se solicitó build Windows de ese
commit, pendiente de resultado. No es una auditoría de todas las rutas.
La publicación de prueba sigue siendo para una VM limpia con datos ficticios,
con las advertencias anteriores. No sustituir ni actualizar el instalador
público sin indicar claramente qué commit y pruebas contiene.

### Trabajo posterior a 0.8.11 (en curso; no publicado)

Se trabaja en la carga de grupos de «Nueva persona», el estado del servidor y
la presentación de importación. El proveedor `WorkspaceController` está bajo
el `Navigator` raíz; el formulario ahora recibe el repositorio desde el contexto
que abre el diálogo y la búsqueda global vuelve a exponer el proveedor en su
ruta. Se añadió una prueba que reproduce esa jerarquía y verifica nombres y
grupos devueltos por el servidor. El estado muestra métricas del API y barras
solo cuando hay datos suficientes; el límite de conexiones es global, mientras
que la cifra corresponde únicamente a la base actual. El texto de importación
es más general, pero el XML conserva su función especializada, claramente
indicada. Estas modificaciones necesitan verificación de Actions.

Está pendiente acordar qué significa «sin grupo»: las importaciones y permisos
actuales requieren origen A/B, que no es lo mismo que una clasificación
adicional ni que su color. No se debe asignar un origen oculto ni habilitar
registros sin un modelo de autorización revisado. Tampoco se ha autorizado
publicar una nueva versión. Siguen pendientes todos los trabajos de seguridad,
instalador, concurrencia, importaciones y recuperación indicados arriba.

Decisión posterior del usuario: «Sin selección no se importa». El selector de
importación empieza sin origen, en gris; exige elegir explícitamente un origen
A o B antes de validar/importar. XML también debe exigir el parámetro en el
servidor, sin origen A predeterminado. Un grupo con nombre es una clasificación
adicional y aún no se puede elegir como destino de importación: falta diseñar e
implementar su asignación junto con un origen autorizado y ensayar permisos,
rollback y cambios de selección. No representar esa función como terminada.

La primera corrección de formulario/estado se verificó en Actions CI
https://github.com/StudioLexair/lexair-geo/actions/runs/52613721187 (éxito;
sin ensayo de instalador). Los cambios posteriores del selector requieren
nuevas pruebas de Flutter y de integración PostGIS; no publicar todavía.

Verificación del selector en curso: PostGIS
https://github.com/StudioLexair/lexair-geo/actions/runs/52752116493 pasó en
`881e429`, con datos ficticios y el rechazo de XML/CSV sin origen. La CI general
https://github.com/StudioLexair/lexair-geo/actions/runs/52752113836 falló el
análisis Flutter por inferencia dinámica; se corrigió en `8f6e69d`. La CI
https://github.com/StudioLexair/lexair-geo/actions/runs/52752430826 pasó para
`8f6e69d` (análisis y pruebas Flutter, API, mosaicos y scripts; sin pruebas de
instalador). Los cambios no están en el instalador público 0.8.11. Permanece
pendiente importar a una clasificación adicional con origen explícito y sus
pruebas de seguridad; solo A/B se ofrecen como origen por ahora.

### Asignación de clasificación al importar (en desarrollo)

El usuario autorizó comenzar el trabajo pendiente. Se está implementando una
clasificación adicional seleccionable para CSV y el XML especializado, siempre
acompañada de un origen A/B escogido explícitamente. El API vuelve a comprobar
permisos sobre ambos grupos y exige `groups.manage` para asignar la clasificación;
las escrituras y la auditoría deben ser transaccionales y no habilitar acceso a
fichas de otro origen. No darlo por terminado hasta que CI, integración PostGIS
y pruebas de permisos/rollback ficticias pasen. No se ha autorizado publicar
una nueva versión.

La clasificación adicional de importaciones está implementada en el árbol de
`4482e18`: el origen A/B sigue siendo obligatorio; la clasificación exige
`groups.manage` y permiso de lectura del grupo, se añade sin sustituir otras
membresías y se registra en la auditoría. El servidor devuelve el grupo
confirmado; si el cliente nuevo conecta con un servidor antiguo que no lo
confirma, no habilita la importación con clasificación. Cambiar una selección
invalida la validación; también se descartan respuestas que lleguen tarde tras
un cambio asíncrono. Se carga la lista actual de grupos cuando se dispone de
`persons.read`, con aviso si se recurre a la sesión.

Verificación con datos ficticios:
- CI https://github.com/StudioLexair/lexair-geo/actions/runs/52757796444 pasó
  en `4482e18`, incluida prueba de widget de respuesta tardía.
- PostGIS https://github.com/StudioLexair/lexair-geo/actions/runs/52757517988
  pasó en `9f5339f`: CSV/XML con origen y clasificación, rechazo de permisos,
  aislamiento entre orígenes, rollback y auditoría; `4482e18` solo cambia
  interfaz/pruebas de interfaz respecto de ese commit.
- Build y smoke Windows https://github.com/StudioLexair/lexair-geo/actions/runs/52757799603
  pasó en `4482e18`. Esto no prueba automáticamente todas las funciones en la
  GUI ni corrige los riesgos de seguridad e instalador pendientes.
- Prueba aislada del instalador
  https://github.com/StudioLexair/lexair-geo/actions/runs/52761314760 estaba en
  curso al registrar esta nota; consultar su conclusión antes de afirmarla.

Estos cambios no están en 0.8.11 publicada; el artefacto de CI conserva esa
versión en sus metadatos y no debe confundirse con una nueva release. No se ha
publicado nada nuevo ni autorizado actualizar la release. Seguir utilizando
solo datos ficticios en VM/equipo limpio aislado; sin instalación previa ni
red compartida. Continúan las tareas de seguridad, concurrencia de borrado,
recuperación y auditoría integral de permisos.

Resultado posterior: https://github.com/StudioLexair/lexair-geo/actions/runs/52761314760
terminó con éxito para el build `52757799603` (`4482e18`). El log registra
conservar y borrar con PID residual y borrar con PostgreSQL ficticio activo en
un runner aislado. Esto no demuestra ausencia de carreras al detener/borrar y
no autoriza uso con datos reales.

### Estado del servidor y actualización automática (en desarrollo)

El usuario pregunta si se ha arreglado un servidor que «no responde» y pide
actualización en tiempo real. No se conoce la causa de su fallo ni se puede
asegurar que el servidor real esté reparado. La pantalla anterior solo se
recargaba manualmente. Se prepara sondeo automático de estado cada 10 segundos
sin consultas superpuestas, con marca de última lectura y señalización clara de
datos antiguos; el indicador general evita superponer comprobaciones y separa
fallos de transporte, HTTP y servicios degradados. Pendiente verificar estos
cambios en Actions; sondeo no equivale a reparación ni a actualización
instantánea. No hay nueva release autorizada.

La pantalla «Estado del servidor» se sondea automáticamente cada 10 s mientras
está abierta y no inicia una consulta si la anterior aún está en curso; muestra
la hora de la última lectura y marca expresamente como antiguas las métricas si
falla la siguiente. El indicador global de conexión también evita peticiones
superpuestas y distingue fallo de transporte, respuesta degradada y estado que
no se puede verificar. Un error HTTP no se presenta como si fuera un fallo de
conexión. Se trata de sondeo periódico, no de actualización instantánea.

CI https://github.com/StudioLexair/lexair-geo/actions/runs/52789467094 pasó en
`fd22607` con pruebas ficticias de caída, recuperación, servicios degradados,
respuestas tardías y salida de pantalla. La primera ejecución falló un import
innecesario y la segunda una prueba de tamaño y otra de asincronía, corregidas
antes de esta ejecución. La compilación Windows
https://github.com/StudioLexair/lexair-geo/actions/runs/52789470939 está en
curso: comprobar resultado. No se ha diagnosticado ni reparado una causa real
del servidor que el usuario reporta; no se ha publicado una nueva versión y
estos cambios no están en la 0.8.11 distribuida.

La compilación y smoke Windows
https://github.com/StudioLexair/lexair-geo/actions/runs/52789470939 terminó con
éxito en `fd22607`; no demuestra el comportamiento del servidor del usuario ni
la ausencia de problemas de red, seguridad, datos o de la carrera de borrado.
No se ha publicado ninguna nueva versión.

#### Revisión solicitada: un segundo (pendiente de verificación)

El usuario rechazó diez segundos y pidió un segundo o refresco tras crear o
editar. En desarrollo, la sección de estado intenta consultar cada segundo
solo cuando es visible, sin solapar consultas y con relectura al regresar.
El servidor comparte el trabajo de solicitudes de estado simultáneas, sin
cachear lecturas ni cambiar los permisos. Esto reduce trabajo concurrente,
pero no elimina la carga de una petición por segundo por cliente: hay que
vigilar recursos y límites, sin desactivar controles de seguridad. No equivale
al refresco automático de listas o fichas tras crear/editar; esos flujos
requieren revisión específica. El monitor general conserva sus ajustes.
Pendiente CI, PostGIS y compilación Windows para esta revisión; no se ha
publicado ni diagnosticado el fallo real del servidor.

En `ec70bd1`, CI https://github.com/StudioLexair/lexair-geo/actions/runs/52803399857
(analyze y pruebas Flutter, lint/tipos/unitarias/build API) y PostGIS
https://github.com/StudioLexair/lexair-geo/actions/runs/52803405009 pasaron.
Build Windows https://github.com/StudioLexair/lexair-geo/actions/runs/52803413686
está en curso al escribir esta nota; consultar la conclusión. Las pruebas de
CI no verifican la carga con varios clientes ni el servidor de producción.
No se ha publicado una versión nueva.

#### Conexión global y alcance completo (en desarrollo)

El usuario aclaró que quiere todo actualizado automáticamente y la conexión
«en tiempo real», no solo la pantalla de estado. En desarrollo se cambia el
indicador global para intentar `/health` cada segundo, sin iniciar otra
comprobación lógica mientras espera, con timeout de 4 s y sin cachear la
respuesta. Por tanto, ante una red lenta o caída, detectar el fallo puede tardar
más de un segundo; timeout no demuestra que el servidor esté apagado. Las
comprobaciones simultáneas del servidor comparten trabajo en curso y se siguen
aplicando los controles existentes. Configuraciones antiguas con
`healthPollSeconds` se aceptan pero ese valor deja de utilizarse. La carga con
muchos puestos y respuestas de red que llegan tarde necesita pruebas; un
Future con timeout no garantiza cancelación de la petición HTTP subyacente.

Esto por sí solo no actualiza todos los datos entre clientes ni después de
crear o editar: hace falta implementar y verificar la propagación de cambios,
sin perder filtros ni formularios ni revelar datos entre permisos. Tampoco se
ha diagnosticado el servidor real. No se debe presentar la función completa
como terminada ni publicar nueva versión sin autorización.

La compilación Windows de `ec70bd1`
https://github.com/StudioLexair/lexair-geo/actions/runs/52803413686 pasó;
corresponde a la pantalla de estado, no a los cambios globales posteriores.

Verificación de conexión global: la primera CI
https://github.com/StudioLexair/lexair-geo/actions/runs/52809615667 falló por
esperar un detalle de timeout que no se mostraba. Se corrigió el mensaje en
`d8435e4` y CI https://github.com/StudioLexair/lexair-geo/actions/runs/52809952670
pasó (incluidas pruebas del indicador). La integración PostGIS
https://github.com/StudioLexair/lexair-geo/actions/runs/52809619222 pasó en
`b6713c1`; `d8435e4` solo modifica el texto del cliente para el timeout.
La compilación y empaquetado Windows
https://github.com/StudioLexair/lexair-geo/actions/runs/52809622473 siguen en
curso al registrar esta nota, en `b6713c1`; consultar su conclusión. Ninguno
valida la propagación de todas las ediciones entre clientes ni repara una
causa de desconexión real. No publicar sin autorización.

### Solicitud de registro de actividad y conexión (en desarrollo)

El usuario pidió un log con toda la actividad y la conexión. Existe auditoría
persistente del servidor protegida por `audit.read` para operaciones que cada
ruta registra explícitamente (por ejemplo, accesos, diversas creaciones y
ediciones); no se ha demostrado que cubra todas las rutas, fallos o lecturas.
No incorporar cuerpos completos, contraseñas, tokens, coordenadas ni texto
libre a los registros. Un servicio caído no puede recibir eventos de conexión.

Se desarrolla en la pantalla de auditoría una lectura automática cada segundo
mientras es visible, manteniendo filtros aplicados y descartando respuestas
anticuadas, con detalle desplegable y aviso de errores/datos anteriores. Los
cambios de conexión observados en este cliente se agrupan como registro
separado, en memoria, limitado a 100 cambios y borrado al cerrar; no es
persistente ni prueba qué sucedió en otros puestos. No se deben presentar
estos cambios como un log completo o resistente a interrupciones: faltan el
inventario y las pruebas de cobertura de todas las operaciones, así como una
solución segura para conservar y sincronizar eventos durante desconexiones.
La consulta cada segundo puede generar carga y aún requiere pruebas con varios
puestos. Verificar CI, PostGIS y Windows antes de afirmar que funciona.

El build Windows de conexión global en `b6713c1`
https://github.com/StudioLexair/lexair-geo/actions/runs/52809622473 terminó
con éxito; no incluye el ajuste posterior del texto de timeout de `d8435e4`.
No se ha publicado una nueva versión.

En `195a295` pasaron CI
https://github.com/StudioLexair/lexair-geo/actions/runs/52822112672 y PostGIS
https://github.com/StudioLexair/lexair-geo/actions/runs/52822116687; se
comprobaron el permiso del endpoint, actualización y pausa de la vista, filtro
frente a respuesta tardía, deduplicación y límite del registro local. Windows
https://github.com/StudioLexair/lexair-geo/actions/runs/52822120632 sigue en
curso al anotar esto; consultar el resultado. La auditoría histórica puede
contener identificadores o nombres de archivos ya registrados por rutas
existentes; requiere permisos y no equivale a un registro anónimo.
La cobertura total de acciones y la persistencia fuera de línea siguen
pendientes; los datos del usuario no se han usado para estas pruebas.

### Solicitud de cierre completo y versión 0.8.12

El usuario autorizó publicar 0.8.12 **al final**, después de integrar y probar
todo; no equivale a autorización para publicar un trabajo incompleto o sin
pruebas. La auditoría todavía no cubre demostrablemente todas las acciones y
la sincronización de todas las vistas sigue pendiente. No crear tag ni publicar
hasta completar el alcance, pruebas de CI/PostGIS/Windows y evidencias.

En desarrollo: guardar localmente en preferencias los últimos 1000 cambios de
conexión con categorías limitadas, sin mensajes de red ni cuerpos; reintentar
guardado fallido y advertir en la vista. Es diagnóstico local sujeto a límites
del almacenamiento del puesto, no una auditoría inviolable ni una garantía
ante caída del equipo, ni se sincroniza al servidor. Aún sin verificar en CI.
La UI y logs de servidor existentes pueden contener identificadores y nombres
de archivos previamente registrados; el permiso `audit.read` sigue siendo
obligatorio.

CI https://github.com/StudioLexair/lexair-geo/actions/runs/52825677856 de
`fd29caa` falló en analyze por dos avisos `prefer_initializing_formals`; no
llegaron a ejecutarse las pruebas Flutter. Corrección en desarrollo, volver a
probar. También se trabaja en refrescar resultados de búsqueda al volver de
una ficha, conservando texto, filtros y página; no resuelve las demás vistas.

CI https://github.com/StudioLexair/lexair-geo/actions/runs/52825905752 en
`8c74112` pasó analyze y 110 pruebas, pero falló la prueba nueva de retorno a
búsqueda al no encontrar el texto tras los primeros fotogramas. Ajuste de la
sincronización de la prueba pendiente de verificación; no asumir éxito.
Se detectaron además escrituras no atómicas con su auditoría en vistas guardadas
y tipos de pase: se preparan transacciones y pruebas de rollback con datos
ficticios. Siguen faltando inventario y pruebas de cobertura global.

En `c1dedd9`, PostGIS
https://github.com/StudioLexair/lexair-geo/actions/runs/52826289480 pasó,
incluida reversión de vistas y tipos de pase si falla la auditoría. CI
https://github.com/StudioLexair/lexair-geo/actions/runs/52826286427 pasó
analyze pero volvió a fallar el texto de la prueba de retorno de búsqueda;
se investiga la causa, no dar por concluida la función. Los 110 tests restantes
pasaron, incluidos los nuevos de persistencia local de conexión.

En `6d77622`, CI
https://github.com/StudioLexair/lexair-geo/actions/runs/52826614477 y PostGIS
https://github.com/StudioLexair/lexair-geo/actions/runs/52826617261 pasaron;
la prueba de retorno conserva búsqueda y encuentra la ficha. Los tests PostGIS
verifican también reversión de categorías de zona si falla la auditoría.

Se preparan transacciones de acceso correcto y cambio de contraseña junto a su
auditoría. No se hace depender la revocación de logout ni el contador de
intentos fallidos de que la auditoría funcione, para no debilitar seguridad.
Se prepara un registro adicional, best effort, de escrituras fallidas ya
autenticadas, con ruta plantilla, método y HTTP, sin cuerpo ni URL real.
No cubre fallos sin autenticar, lecturas, caída del servidor o ausencia de BD;
no es sustituto de auditoría transaccional. Pendiente de pruebas.

CI https://github.com/StudioLexair/lexair-geo/actions/runs/52827244136 y
PostGIS https://github.com/StudioLexair/lexair-geo/actions/runs/52827246746
pasaron en `43e0371`; se ensayaron reversión de acceso/cambio de contraseña
y registro sin contenido sensible de operaciones rechazadas autenticadas.
Build Windows https://github.com/StudioLexair/lexair-geo/actions/runs/52822120632
pasó en `195a295`, anterior a estos cambios. Hay otro build Windows en curso
para `43e0371`, consultar su conclusión. Se amplían pruebas del adaptador real
de preferencias y escrituras lentas del log local antes de considerar entrega.

CI https://github.com/StudioLexair/lexair-geo/actions/runs/52827635373 pasó
en `bc32f56`, incluidas pruebas con adaptador de preferencias y escritura
lenta ordenada. Estas pruebas no aseguran integridad del almacenamiento ante
corte eléctrico ni funcionamiento con múltiples procesos simultáneos. El
indicador a un segundo y la auditoría visible generan peticiones periódicas;
no se ha verificado carga con varios clientes ni el límite compartido por IP.
Se añade una prueba adicional para que un fallo al guardar intentos fallidos no
altere la respuesta HTTP ni el control de acceso; pendiente PostGIS.

PostGIS https://github.com/StudioLexair/lexair-geo/actions/runs/52829379933
pasó en `765c13c`, incluida la prueba de que un error al auditar intentos
rechazados no cambia los HTTP 400/403. El build Windows de `43e0371`
https://github.com/StudioLexair/lexair-geo/actions/runs/52827516866 continúa
en curso al registrar esto, en la prueba de instalador y acceso; verificar su
resultado. `bc32f56` y `765c13c` solo añadieron pruebas/documentación desde
`43e0371`, no cambian código de producción.

El permiso del usuario para la release 0.8.12 está concedido, condicionado a
terminar e integrar el alcance y verificarlo; **todavía no se ha publicado**.
Siguen pendientes la cobertura integral de logs, política robusta de registros
durante caída/múltiples procesos, actualización de todas las vistas sin perder
formularios ni filtrar datos, y verificación de carga/límites con varios
clientes. El sondeo cada segundo de `/admin/status` y `/audit` consume el
límite global compartido por IP (600/minuto por defecto); no desactivar ni
rebajar controles para ocultar ese problema. No etiquetar como producto final
ni confundir una CI verde con estas garantías.

Resultado posterior: build y smoke Windows
https://github.com/StudioLexair/lexair-geo/actions/runs/52827516866 terminó con
éxito para `43e0371`. No prueba sincronización entre puestos, carga sostenida
ni elimina los riesgos pendientes de instalación y seguridad.

### Actualización tras escrituras de este puesto (en desarrollo)

Se prepara una señal interna sin datos personales en el cliente después de
respuestas HTTP 2xx de escritura; se excluyen login y previsualizaciones de
solo lectura. Las secciones administrativas basadas en `AsyncSection` se
suscriben, conservan la última lectura mientras recargan, descartan respuestas
anteriores a un cambio, suspenden recarga con un diálogo abierto y limpian datos
si se pierde permiso. No sustituye la notificación entre puestos, y un HTTP 2xx
no garantiza que un trabajo asíncrono haya finalizado. Pendiente de CI y
pruebas de error, inactividad, formularios y concurrencia. El resto de vistas,
la sincronización entre puestos, la carga del servidor y la cobertura de la
bitácora siguen sin verificarse; no publicar 0.8.12 como completa todavía.

La CI https://github.com/StudioLexair/lexair-geo/actions/runs/52832075462 de
`f814304` falló en analyze por llaves y un import innecesario; se corrigen y
hay que repetir CI antes de considerar probado el refresco administrativo.

La CI https://github.com/StudioLexair/lexair-geo/actions/runs/52832288104 de
`d3aa0aa` superó analyze pero falló la primera prueba de concurrencia del
refresco administrativo antes de iniciar la consulta; se ajusta el avance del
reloj simulado y hay que volver a comprobar el comportamiento, no solo el
análisis. `/persons/batch-preview` sí coincide con `endsWith('-preview')`;
se añade una prueba explícita. Esto no acredita que todas las rutas de lectura
POST estén clasificadas correctamente.

Se prepara también suscripción local de búsqueda de personas, con espera si
la pestaña está oculta o hay selección por lote, manteniendo el texto de
búsqueda y descartando respuestas anteriores a la señal. Incluye pruebas aún
no validadas. No propaga cambios de otros clientes ni actualiza todas las
pantallas; deben revisarse formularios, selecciones, cancelaciones, permisos,
rutas POST de solo lectura, carreras y carga antes de entregar.

CI https://github.com/StudioLexair/lexair-geo/actions/runs/52832672169 de
`d056813` falló analyze por dos sentencias sin llaves; no se ejecutaron las
pruebas Flutter. Corregir y repetir antes de tomar como válido este código.

CI https://github.com/StudioLexair/lexair-geo/actions/runs/52832874029 pasó
en `1029818` (analyze y tests Flutter, API, scripts y mosaicos). No cubre
instalador, actualización ni ZIP, ni demuestra cambios entre puestos.
Revisión posterior detectó que la auditoría visible conservaba datos previos
tras un 401/403; se prepara corrección y prueba, pendiente de CI.

CI https://github.com/StudioLexair/lexair-geo/actions/runs/52833235644 pasó
para `f09f08e`: incluye prueba de ocultación de auditoría tras 403 y las pruebas
de refresco local. Los trabajos de instalador, actualización y ZIP se omitieron;
esta CI no valida despliegue. La señal continúa limitada al cliente que hizo la
escritura. Siguen pendientes la sincronización entre puestos, las demás vistas,
la auditoría integral, pruebas de carga a un segundo con límite por IP,
revisión de formularios y selecciones, y pruebas de instalación/actualización.
No se ha publicado 0.8.12.
