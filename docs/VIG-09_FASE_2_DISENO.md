# VIG-09 · Fase 2: fusión asistida — diseño en revisión

**Estado: no habilitada.** La versión 0.8.6 únicamente informa de posibles duplicados. Este documento inicia la siguiente fase; no representa una fusión ya implementada o probada. No ejecutar el borrador de implementación guardado fuera del repositorio sin corregir y verificar los riesgos identificados.

## Resultado buscado

Desde el informe de parejas, un usuario autorizado revisa ambas fichas, elige la superviviente, revisa una vista previa de datos y conflictos y confirma con un motivo obligatorio. El servidor vuelve a validar permisos, estado y versión de la vista previa, aplica todos los cambios en una transacción y registra la operación. La ficha absorbida se desactiva y se conserva su trazabilidad; las búsquedas y fichas muestran coherentemente el resultado.

## Reglas que deben resolverse antes de habilitar escritura

1. **Sin pérdida de datos:** inventariar todos los campos y relaciones, incluidos nombres, códigos, consentimiento, fuente, retención, notas y los metadatos de creación/verificación. Los valores diferentes deben aparecer como conflictos; no basta con rellenar campos vacíos. No afirmar reversibilidad sin guardar evidencia suficiente y probar una restauración.
2. **Foto y ubicación:** cada tabla admite una sola fila por persona. Si ambas fichas las tienen, conservar ambas en un historial protegido o bloquear la fusión hasta una resolución explícita que no descarte ninguna. No exponer coordenadas a roles no autorizados; respetar permisos específicos de ubicación y foto.
3. **Internos y pases:** `passes.intern_id` referencia a `inmates.person_id`; cambiar el identificador de un interno referenciado puede fallar y existen casos en que ambas fichas tienen interno. Diseñar una secuencia que mantenga las claves foráneas, preserve campos y pases de ambos, y bloquee conflictos no resueltos. Probarlos con PostGIS real.
4. **Membresías y zonas:** unir sin duplicar conservando procedencia. Una persona visible puede tener grupos que el usuario no ve; no trasladar grupos ocultos ni hacerlos visibles inadvertidamente. Definir autorización explícita sobre **todos** los recursos afectados.
5. **Vista previa consistente:** calcular en el servidor los campos, conflictos, grupos, fotos, ubicaciones, zonas, internos y pases afectados. Entregar un token o versión ligada a ambas fichas y sus dependencias. Al confirmar, bloquear filas en orden estable y volver a comprobar versiones, permisos y estado; si algo cambió, cancelar y pedir nueva vista previa. Una vista previa en el cliente basada en datos parciales no es suficiente.
6. **Auditoría y recuperación:** registrar identificadores, motivo, usuario, fecha, decisiones, versiones y resumen no sensible; no incluir coordenadas ni secretos. El saneador elimina recursivamente claves sensibles conocidas (entre ellas las que contienen `pass`); no detecta secretos en texto libre. Hay que elegir metadatos permitidos y comprobarlos. Diseñar y probar un mecanismo de reversión completo; un mero puntero a la ficha superviviente no revierte relaciones transferidas.
7. **Ciclo de vida:** impedir auto-fusión, fusiones repetidas, cadenas/ciclos y reactivación inconsistente de una ficha absorbida. Definir el comportamiento para referencias externas y búsquedas por códigos anteriores.

## Incidencias detectadas en el primer borrador

- Cambiar la clave del interno directamente puede violar la FK de los pases; la consulta propuesta tampoco trasladaba todos los casos de pases.
- La regla de «mantener la foto/ubicación superviviente» dejaba las otras asociadas a una ficha inactiva, sin una vista clara ni una política de recuperación; no equivale a una fusión sin pérdida.
- Copiar todas las membresías con solo comprobar visibilidad de ambas fichas podría ampliar acceso a datos de grupos no autorizados.
- La vista previa del cliente no incluía información completa y su texto afirmaba que todos los pases se trasladaban. Tampoco había control de concurrencia sobre dependencias.
- El motivo era opcional y el puntero `merged_into` no bastaba para revertir la operación. El endpoint de escritura y su botón se retiraron del código activo; se conserva un borrador fuera del repositorio solo como referencia de trabajo.

## Avance local: comparación preliminar

Se añadió al informe de duplicados el botón «Comparar fichas». Presenta lado a lado datos ya entregados por el informe, con una indicación de valores distintos. Es **solo lectura**, usa la visibilidad aplicada previamente por la API y advierte que la información puede estar desactualizada y no incluye todas las relaciones. No constituye una vista previa de fusión ni selecciona superviviente o modifica datos. Pruebas locales: `flutter analyze` sin incidencias y suite Flutter 53/53; falta comprobar este cambio en CI y en Windows. La fusión sigue deshabilitada.

## Diagnóstico preliminar desde servidor

Se implementó `GET /quality/duplicates/review?a=<uuid>&b=<uuid>` y un botón en la comparación. En una única consulta de solo lectura reúne las diferencias de algunos campos y presencia/conteos de grupos, fotos, ubicación, interno, zonas y pases relacionados tanto por `person_id` como por `intern_id`. Exige superadministrador, permisos explícitos y visibilidad de ambas fichas y de todos sus grupos. No cambia datos, no compara el contenido de todas las relaciones y no emite token; responde explícitamente `complete: false` y `canMerge: false`. La interfaz advierte que puede quedar desactualizado. No es la vista previa completa y consistente necesaria para autorizar la fusión.

El diagnóstico incorpora señales conservadoras cuando ambas fichas tienen foto, ubicación o interno; hay pases o zonas relacionados; difieren grupos, consentimiento, visibilidad o retención. Son avisos de revisión humana, no decisiones automáticas. La interfaz muestra los valores devueltos por el servidor por separado de los datos del informe anterior. Una lista de avisos vacía no implica que sea seguro fusionar ni que la revisión esté completa.

Se puede proponer A o B como ficha principal de una **simulación descriptiva** (`survivor` opcional en la consulta): muestra la unión de grupos que habría que revisar y en qué ficha existe foto, ubicación e interno, sin decidir qué conservar ni trasladar. Los pases relacionados se cuentan por ficha y un pase cruzado puede aparecer en ambos conteos. Al cambiar la selección se descarta el resultado anterior y se exige consultar de nuevo. El plan declara `hypothetical: true` y `canExecute: false`; no persiste la elección, no genera token, no verifica concurrencia y no equivale a una vista previa completa ni a una fusión.

Sobre el código `519f54e`, que incluye la simulación: 54 pruebas Flutter y 54 pruebas unitarias API locales, `flutter analyze`, lint y tipos sin incidencias; CI `49575761009` e integración PostGIS `49575765529` correctos en GitHub Actions. El build Windows `49576136495` se solicitó y está pendiente de resultado y revisión de captura. Esto no equivale a prueba en Windows real.

Para comparación, el build Windows `49568273683` del código anterior `80bbb00` terminó correctamente y su captura general muestra la aplicación y el mapa, no el diálogo de duplicados. El build `49572278347` corresponde al código intermedio `2606bf8`, no a las señales nuevas.

## Clasificación descriptiva de campos y filtro de revisión

El diagnóstico incorpora `comparison` por campo: iguales exactos, ausentes en ambas, solo en A, solo en B o diferentes. Solo se consideran ausentes `null` y cadenas vacías o de espacios; `false` es un dato. La comparación de valores presentes es exacta: no normaliza teléfonos, nombres ni fechas y no demuestra que pertenezcan a la misma persona. El indicador previo `different` conserva su comparación estricta por compatibilidad, por lo que puede diferir de `comparison` con valores vacíos.

La interfaz puede mostrar únicamente campos por revisar y mantener visibles los de un servidor antiguo que no proporcione clasificación. El conteo abarca solo campos visibles del diagnóstico parcial; excluye los iguales o ausentes en ambas y no revisa fotos, ubicaciones ni relaciones. El filtro no guarda decisiones, no cambia permisos y no autoriza una fusión. Puede quedar desactualizado. Para el código `3c4fa4e`: 69 unitarias API, lint, tipos y build locales; tres pruebas de la pantalla de calidad y `flutter analyze`. En GitHub Actions pasaron CI `49598237238` y PostGIS `49598241494`. El build Windows `49598245539` terminó correctamente; la captura automática no verifica el diálogo de duplicados y no sustituye una prueba visual real. Se amplió además la prueba de pantalla pequeña para recorrer el filtro con diagnóstico cargado: pasó localmente y la CI `49598593510` también pasó para el commit de prueba `60158a8`, sin equivaler a una prueba visual en Windows.

## Captura interna experimental previa a una posible fusión

`captureMergeSnapshot` reúne en una única consulta de solo lectura dos personas y sus filas relacionadas: membresías, ubicaciones (geometría EWKB), fotografías (bytes en base64), membresías de zona, internos y pases referenciados por cualquiera de los dos identificadores. Un pase cruzado se captura una sola vez. Rechaza fichas ausentes, IDs repetidos y capturas que superen 24 MiB, sin devolver una captura parcial. Se añadió una comprobación de claves foráneas del esquema que falla si se incorpora una dependencia de persona/interno sin actualizar el inventario.

**Límites importantes:** esta función es interna y no está conectada a rutas ni a la interfaz. No guarda datos, no implementa restauración ni reversión y no es una copia de seguridad. El resultado contiene datos sensibles sin cifrar; el futuro llamador deberá comprobar permisos completos, proteger la memoria y diseñar almacenamiento/cifrado y retención. La consulta ofrece una instantánea de lectura, pero no bloquea escrituras, no detecta cambios posteriores y no incluye necesariamente datos de entidades externas referenciadas. No puede utilizarse como token de confirmación ni habilita fusión.

Verificación sobre `0135daa`: 62 pruebas unitarias de API, lint, tipos y build locales; CI `49579217259` e integración PostGIS `49579221037` correctos. Las pruebas con base real contrastan las fotos, geometrías, membresías de zona y el pase cruzado, además de las dependencias FK; no comprueban una restauración. El build Windows `49579510253` estaba en curso al registrar estos datos.

## Cifrado experimental de la captura

`merge-evidence-crypto.ts` añade cifrado autenticado AES-256-GCM interno: clave externa de 32 bytes, nonce aleatorio por cifrado y autenticación del identificador de evidencia, actor y orden de las fichas. Rechaza alteraciones, clave incorrecta, formatos no canónicos y tamaños excesivos; no devuelve texto parcial si falla la autenticación. El límite de tamaño se comparte con la captura. Las pruebas usan exclusivamente claves efímeras y datos ficticios.

No existe todavía una instalación de claves, almacenamiento persistente, autorización de lectura, política de retención, rotación, respaldo de claves ni restauración de datos. La captura original sigue existiendo en memoria en texto claro, y la primitiva no elimina ese texto ni actúa como token. No está conectada a rutas ni a una fusión. Antes de usarla habrá que diseñar y verificar toda la gestión de claves (independientes del JWT), recuperación y permisos, incluida la posible pérdida de claves; no afirmar que los datos ya se guarden cifrados.

Sobre `1c04fb2` pasaron 65 pruebas unitarias de API locales, lint, tipos y build; CI `49581034251` e integración PostGIS `49581038778` pasaron, incluyendo cifrado y descifrado de la captura sintética con clave efímera. El build Windows `49581336453` estaba en curso al registrar estos datos.

## Almacenamiento de evidencia: prototipo interno experimental

Se prepara `0019_merge_evidence.sql` y funciones internas de captura, cifrado e inserción/lectura. La tabla guarda ciphertext AES-256-GCM, nonce, etiqueta y UUID de contexto, pero no guarda la clave. El contexto autenticado incluye ahora `keyId`; se usa **formato 2**, incompatible con el formato 1 anterior, que era experimental y no se persistía. Los identificadores y fechas siguen siendo metadatos sensibles. La unicidad `(key_id, nonce)` solo ayuda si cada identificador representa de forma consistente una clave: todavía no hay un gestor que lo garantice.

La migración **no concede acceso** a la tabla a `lexair_api` ni a `PUBLIC`; otros roles privilegiados o heredados deben revisarse. El código no tiene rutas ni está conectado a la interfaz o a una fusión. `storeMergeEvidence` requiere que el llamador abra una transacción, pero el tipo del cliente no demuestra que se haya ejecutado `BEGIN`; no resuelve autorización ni auditoría y no bloquea escrituras concurrentes. La lectura no restaura datos. No habilitar permisos ni utilizar datos reales antes de resolver autorización fina, auditoría, custodia/rotación/recuperación de claves, retención, respaldo y restauración verificable. La captura sensible permanece en memoria en claro; su límite de salida tampoco evita que PostgreSQL materialice una consulta grande.

**Verificación:** 67 pruebas unitarias de API, lint, tipos y build locales correctos, con base simulada para las nuevas funciones. La integración PostGIS `49585140651` pasó sobre el commit `e35fe28` con datos y claves sintéticos; comprueba la migración, permisos por defecto, concesión temporal al usuario de prueba, descifrado, alteración y rollback. CI `49585135495` también pasó. No confundir este prototipo con respaldo, recuperación, fusión atómica o capacidad preparada para producción.

## Plan y pruebas mínimas de aceptación

1. Acordar y documentar permisos y resolución de conflictos; crear esquema de historial y trazabilidad con migración y estrategia de rollback.
2. Implementar vista previa de solo lectura, autorizada, sin revelar datos protegidos; probar ausencia de efectos laterales y cambios concurrentes.
3. Implementar confirmación transaccional atómica con motivo obligatorio, token vigente, bloqueos, auditoría y gestión explícita de conflictos.
4. Probar en PostgreSQL/PostGIS real: dos fotos/ubicaciones/internos; pases en ambos lados; grupos ocultos; operaciones concurrentes; fallo intermedio y rollback; reintento; usuario sin permisos; relaciones sin pérdida; integridad y restauración.
5. Añadir UI y pruebas de selección, vista previa completa, cancelación, errores y confirmación. Ejecutar CI, integración y build/captura Windows sobre el commit final.

Hasta superar estos pasos, la fusión debe permanecer deshabilitada. No hay release ni etiqueta nueva autorizada.
