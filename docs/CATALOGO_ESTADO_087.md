# VIGÍA · Catálogo de mejoras, correcciones y pendientes

**Base:** candidata 0.8.7 de la rama `feat/fusion-duplicados-087`, frente a la última release pública de prueba 0.8.0. Este catálogo resume lo revisado, no certifica todas las funciones. El resultado de las pruebas y de la publicación debe comprobarse para el commit y los artefactos exactos; la compilación en CI no equivale a una prueba en los equipos finales.

**Claves:** Hecho = código incorporado, no necesariamente validado en todos los entornos. Parcial = existe una parte, faltan requisitos o pruebas. Pendiente/revisar = objetivo del catálogo original sin constancia de aceptación completa; no significa que no exista ninguna función relacionada. P0 = imprescindible antes de uso real; P1 = operativo; P2/P3 = posteriores o decisión.

## 1. Mejoras y correcciones incorporadas desde 0.8.0

| Área | Cambios | Límites |
|---|---|---|
| Mapa y panel | Panel lateral reducible, pestañas más legibles, barra del mapa sin solapes, polígono con cierre manual y deshacer. | Comprobar tamaños y navegación en los equipos reales. |
| Búsqueda y grupos | Foco para Ctrl+K, errores visibles, búsqueda filtrada por grupo y creación de grupos con nombre y permisos. | Mantener prueba de visibilidad para cada rol y búsqueda. |
| Ficha y dirección | Campos de persona separados, datos de ubicación y dirección inversa al mover el pin. | La dirección procedente del catálogo es aproximada, no prueba de domicilio. |
| Mapa operativo | Pin mediante ratón y teclado, aviso de desplazamiento grande, información de frescura de clústeres. | Validar operativa, precisión y rendimiento en el destino. |
| Foto | Foto visible en la ficha lateral, según permisos. | Revisar permisos y visualización en los puestos reales. |
| Verificación de ubicación | Cola de pendientes, verificación o rechazo y operación por lote auditada. | No sustituye la comprobación de campo; no generaliza a todos los cambios en bloque. |
| Vistas | Guardar y recuperar vistas personales en servidor. | Preferencias locales y filtros de búsqueda no se sincronizan todos. |
| Calidad | Tablero de faltantes y duplicados probables, con puntuación y motivos. Corrección de errores SQL en la recuperación de parejas. | Una coincidencia no confirma identidad. Permisos restringidos para evitar inferencias de teléfono/dirección; los conteos no autorizados se muestran como `null`. |
| Duplicados | Comparación lado a lado, diagnóstico parcial y simulación de ficha principal A/B, sin escrituras. | La fusión no está habilitada. No es vista previa completa ni prueba de conservación. |
| Auditoría | Saneamiento recursivo de claves sensibles conocidas y límites de estructuras. | No detecta todos los secretos en texto libre ni corrige registros anteriores. |
| Investigación de conservación | Prototipos internos de captura y cifrado autenticado y una tabla cerrada al rol API por defecto. | No hay gestión de claves, restauración ni respaldo. La persistencia experimental requiere integración PostGIS; no usar con datos reales. |
| Distribución | Automatización de compilación de cliente, servidor, portable e instaladores; sumas SHA-256 y pruebas de arranque en runners. | Comprobar activos de la ejecución concreta; CI no es prueba física ni firma digital. |

## 2. Bloqueantes antes de uso real — P0

1. Sustituir autenticación PostgreSQL `trust`, limitar privilegios y exposición de API/firewall, gestionar secretos y habilitar TLS verificable. Ensayar clientes en LAN aislada.
2. Demostrar actualización desde 0.7.0 intacta sin reparaciones manuales, conservación de datos y plan de retroceso. No asumir que una reinstalación con datos ficticios demuestra una actualización segura.
3. Probar respaldo independiente y restauración completa: datos, permisos, mapas, claves y servicio; definir retención, cifrado y responsables.
4. Ejecutar recorrido real en Windows 10/11: instalación, pantallas, audio/altavoz, portable, desinstalación, reinstalación y tamaños de pantalla; ensayar segundo equipo y servidor objetivo.
5. Validar y documentar el ciclo de distribución: compilación del commit exacto, SHA-256, activos descargables, antivirus/firma y procedimiento de actualización. La descarga de una pre-release no implica aprobación para producción.

## 3. Catálogo completo VIG-01 a VIG-47

| ID | Tema | Estado y siguiente paso |
|---|---|---|
| 01 | Seguridad del servidor | **P0 pendiente:** quitar `trust`, TLS, privilegios, secretos y firewall. |
| 02 | Actualización y retroceso | **P0 pendiente:** ensayar desde 0.7.0 intacta, sin reparación. |
| 03 | Respaldo y restauración | **P0 pendiente:** restauración completa y verificable. |
| 04 | Windows real | **P0 pendiente:** pruebas físicas y recorrido completo. |
| 05 | Proceso de release | **Parcial:** automatización y sumas; falta descargar/ensayar cada activo, firma y actualización real. |
| 06 | Frescura de clústeres | **Parcial:** indicador implementado; verificar refresco y carga en destino. |
| 07 | Geocodificación inversa | **Parcial:** dirección cercana; falta desambiguación fiable y elección de candidatas. |
| 08 | Catálogo de direcciones | **Pendiente/revisar:** cobertura, actualización y administración de catálogo real. |
| 09 | Duplicados y fusión | **Parcial:** informe, comparación y diagnóstico; falta fusión segura, conflictos, permisos, concurrencia, auditoría y recuperación. |
| 10 | Cola de verificación | **Hecho en código:** verificar/rechazar y lote auditado; validar flujo en destino. |
| 11 | Foto en ficha | **Hecho en código:** respetar permisos y comprobar en puestos reales. |
| 12 | Pases y personal | **Pendiente/revisar:** calidad operativa y escenarios reales. |
| 13 | Pin con teclado | **Hecho en código:** verificar accesibilidad integral en Windows. |
| 14 | Protección de movimientos grandes | **Hecho en código:** probar umbrales y confirmación en destino. |
| 15 | Vistas guardadas | **Parcial:** vistas personales sincronizadas; filtros de búsqueda no completos. |
| 16 | Acciones en bloque | **Parcial:** lote de verificación; falta generalizar de forma segura. |
| 17 | Edición y concurrencia | **Pendiente/revisar:** control optimista y resolución de conflictos entre operadores. |
| 18 | Comentarios y tareas | **Pendiente:** responsables, vencimientos y seguimiento. |
| 19 | Actividad de ficha | **Pendiente:** cronología contextual con protección de datos. |
| 20 | Accesibilidad | **Parcial:** mejoras de panel y teclado; falta recorrido accesible completo. |
| 21 | Preferencias por usuario | **Parcial:** preferencias de presentación por dispositivo y vistas por usuario; falta sincronización integral. |
| 22 | Comandos y atajos | **Parcial:** Ctrl+K; falta paleta y atajos ampliados. |
| 23 | Oracle | **Pendiente/revisar:** sincronización repetible, previsualización, credenciales, reintentos e idempotencia en entorno real. |
| 24 | Importación CSV | **Pendiente/revisar:** asistente de mapeo, previsualización, errores y recuperación. |
| 25 | Informes y exportación | **Pendiente/revisar:** informes imprimibles y permisos por campo. |
| 26 | Intercambio GIS | **Pendiente/revisar:** GeoJSON/KML offline, validación y origen. |
| 27 | Respaldo externo y salud LAN | **P0/P1 pendiente:** destino externo cifrado y monitorización. |
| 28 | Identidad LAN | **Decisión pendiente:** valorar AD/LDAP o segundo factor local. |
| 29 | Avisos internos | **Pendiente:** bandeja por usuario/rol y vencimientos. |
| 30 | Paquete de diagnóstico | **Pendiente:** ZIP redactado sin secretos ni datos personales. |
| 31 | Calidad de datos | **Parcial:** tablero y listas implementados; completar indicadores/filtros originales y validar. |
| 32 | Automatizaciones | **Pendiente:** reglas auditables con vista previa. |
| 33 | Presencia de edición | **Pendiente:** coordinación o bloqueo suave entre usuarios. |
| 34 | Consultas guardadas | **Pendiente:** búsquedas y proximidad reutilizables. |
| 35 | Analítica de zonas | **Pendiente:** resúmenes sin seguimiento individual. |
| 36 | Estilos y capas | **Pendiente/revisar:** comparación y gestión de capas. |
| 37 | Correcciones cartográficas | **Pendiente:** buzón local con revisión. |
| 38 | SQLite independiente | **No implementado:** diseñar equivalencia espacial, traslado seguro y aprobación. |
| 39 | IA offline | **No implementada:** acordar alcance, permisos y medición antes de construir. |
| 40 | Escalado | **Pendiente:** medir primero; no asumir arquitectura distribuida. |
| 41 | Vector tiles | **Decisión pendiente:** comparar frente a raster offline. |
| 42 | Servidor de 8 GB | **Pendiente:** medir memoria, carga, mapas y concurrencia en el equipo objetivo. |
| 43 | Navegadores | **Pendiente:** matriz de compatibilidad real. |
| 44 | Pruebas del instalador | **Parcial:** automatización en runners; ampliar recorridos visuales, audio y equipos reales. |
| 45 | Dependencias y seguridad | **Continuo:** auditorías, actualizaciones y verificación de dependencias y binarios. |
| 46 | Rama canónica | **Pendiente:** acordar revisión, integración a main y flujo de cambios. |
| 47 | Ayuda y práctica | **Pendiente/revisar:** guía integrada y datos ficticios reproducibles. |

## 4. Requisitos específicos para poder fusionar fichas

Necesita vista previa completa y vigente; selección de superviviente; resolución expresa de cada conflicto; motivo obligatorio; autorización para todos los grupos y relaciones; control de concurrencia y bloqueos; tratamiento seguro de fotos, ubicaciones, zonas, internos y pases; operación y auditoría transaccionales; conservación y recuperación probadas. El cifrado experimental no aporta por sí solo ninguna de estas garantías.

## 5. Cómo interpretar los ensayos

- **Unitarias locales:** verifican partes aisladas; las que usan base simulada no validan SQL, permisos ni rollback reales.
- **PostGIS en CI:** valida la base efímera y casos cubiertos, no el servidor del usuario.
- **Build y smoke Windows en CI:** comprueban el runner y los pasos automatizados, no todos los equipos, periféricos o pantallas del instalador.
- **Entrega de prueba:** usar únicamente datos ficticios y una red aislada. No exponer el servicio a Internet.
