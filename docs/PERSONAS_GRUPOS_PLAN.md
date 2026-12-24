# Personas, grupos y funcionamiento · trabajo posterior a 0.8.9

Rama de desarrollo, sin nueva publicación. Parte de la rama de seguridad
integral, que sigue incompleta; ver `SEGURIDAD_089_PLAN.md`. Solo datos ficticios.

## Primer bloque

La creación ofrece una revisión orientativa de hasta 10 fichas visibles con
nombres parecidos antes de realizar cualquier escritura o crear un grupo. Se
basa exclusivamente en similitud de nombres, sin buscar teléfono o dirección.
No identifica a las personas, no garantiza encontrar duplicados y no verifica
fichas que el usuario no tiene permiso para ver. Permite volver o continuar;
si falta `persons.read`, se pide confirmar que no se pudo revisar. Si falla
la consulta, no guarda. Ante un cambio de nombre durante la revisión se pide
repetirla. Las escrituras siguen autorizándose en el servidor.

Se incorpora una consulta de historial limitada a eventos existentes de la
ficha, reservada a quienes tienen `persons.read`, `audit.read` y visibilidad de
la persona. Muestra acción, usuario, fecha y nombres de campos registrados en algunas ediciones; pueden incluir campos que
no cambiaron (especialmente en entradas anteriores). No muestra valores previos,
ubicaciones ni historial completo.

La fusión continúa desactivada. Los nombres visibles de grupos y mensajes de
error de creación ya existían, pero falta verificar el problema concreto en el
equipo del usuario.

## Pendiente

- Completar la personalización de «grupo» en los textos restantes y revisar
  concordancia y propagación entre clientes; ver el avance posterior.
- Verificar creación y renombrado en Windows real con roles diferentes.
- Completar la revisión visual y de accesibilidad de la ficha, además de
  comprobar permisos y relaciones con roles y datos ficticios adicionales.
- Historial por ficha: verificar el bloque de metadatos y estudiar, por separado,
  qué eventos faltan y cómo conservar valores anteriores sin revelar datos.
- Acciones masivas: ampliar el primer bloque de activar/desactivar a otras
  operaciones solo después de diseñar sus permisos, conflictos, recuperación
  y auditoría; no se admite borrar personas en lote.
- Fusión: vista previa, permisos, conflictos, bloqueo de concurrencia,
  trazabilidad y recuperación probada. No habilitar la ruta de escritura.
- Probar la interacción y el API con datos sintéticos en GitHub Actions;
  documentar también resultados fallidos y la versión exacta. No publicar una
  release hasta autorización expresa y validación.

## Denominación configurable · avance

En `7b08976` administración permite cambiar dos etiquetas de interfaz
(singular y plural, p. ej. Equipo/Equipos), con permiso `settings.manage`.
Se guardan juntas como `ui.group_terms`, auditadas; el perfil `/auth/me` las
entrega a usuarios autenticados. Los valores predeterminados son Grupo/Grupos.
Los nombres concretos personalizados de A, B y otros se conservan. Solo los
nombres de origen exactamente iguales a los predeterminados «Grupo A/B» se
presentan usando la nueva denominación. La etiqueta no modifica las claves
internas, permisos ni membresías. Los demás clientes la reciben al refrescar
el perfil o volver a iniciar sesión; hay caché de ajustes de hasta 30 segundos
en cada proceso API. No se ha probado propagación en red real ni actualización
instantánea de múltiples clientes.

Se adaptaron los principales rótulos de grupos en administración, alta y
búsqueda de personas, ficha, mapa, importación/exportación, kárdex, vistas y
comparación/historial. Los mensajes del servidor, documentación, registros,
formatos exportados y textos de seguridad pueden seguir diciendo «grupo»;
no se ha revisado cada pantalla visualmente ni tratado concordancia gramatical
para todos los nombres. En el perfil ausente/servidor antiguo se usa Grupo.
Pruebas: CI `51123365811` y Windows `51123374528` success sobre `7b08976`;
integración `51124882222` success sobre `126159d` (solo añade prueba de
membresías); CI `51125940297` success sobre `9fbebde` (solo añade prueba de
formulario). La compilación Windows no demuestra interacción visual completa ni
uso en el equipo del usuario. CI `51122595696` falló análisis por dos avisos
de llaves, corregidos en `7b08976`.


## Organización de ficha · avance sin publicar

En `22bfad1` la ficha ofrece navegación por Todo, Datos, Ubicación, Acciones y
Relaciones e historial (estos últimos solo si corresponden a permisos). La foto
continúa en la cabecera. Las ubicaciones aproximadas por calle o generales
avisan que no prueban la vivienda; la dirección detallada y teléfono se muestran
según el contrato de permisos del servidor. El servidor sigue siendo la barrera
de autorización, no la ocultación visual. Activar/desactivar requiere confirmar;
se bloquean acciones de la ficha mientras se espera una respuesta y se evita
reemplazar la persona seleccionada si llegó la respuesta de otra ficha.
Los cambios de selección al terminar los diálogos de edición, ubicación y rechazo
se comprueban también; esto no es una garantía general frente a concurrencia,
operaciones desde otros clientes o cambios del servidor durante el diálogo.

CI `51132607472` success en `22bfad1` (análisis y 67 pruebas Flutter, entre
ellas secciones estrechas, permisos visuales, cancelación/confirmación de
activar y respuesta tardía), Windows `51132613431` success en el mismo commit
(compilación, instaladores y prueba automatizada de arranque/acceso). La
integración PostGIS `51129443616` success en `5b0a9f1`; los cambios posteriores
son de Flutter y sus pruebas. Estas pruebas usan datos ficticios y no demuestran
una revisión visual integral, accesibilidad completa ni funcionamiento en el
equipo del usuario. CI `51129436730` falló una regla de estilo; `51130304947`
detectó desbordamiento en pantalla estrecha y una expectativa fuera de pantalla;
`51131394043` falló por seleccionar varios scrollables en la prueba. Se
corrigieron antes de la CI final. Ninguna publicación nueva fue autorizada.


## Acciones de estado en lote · avance sin publicar

El código `93aa839` permite seleccionar explícitamente hasta 20 fichas de la
página actual de búsqueda y revisar sus nombres y códigos antes de confirmar
una única operación: desactivar o reactivar. No elimina personas, no incluye
selección de todas las páginas ni cambia datos, grupos o ubicaciones. La
selección debe contener fichas del mismo estado. Si se busca o cambia de página,
se limpia. En caso de respuesta perdida o error ambiguo se pide revisar las
fichas antes de volver a intentar y no se reenvía automáticamente.

El servidor exige `persons.read` y `persons.write`, limita a 20 IDs sin
repetición, comprueba visibilidad tanto en la revisión como al ejecutar,
bloquea filas de personas y membresías en orden y vuelve a comprobar estado y
revisión. Es un lote transaccional: si una ficha cambió, ya no es visible o
falla una escritura/auditoría, se revierte completo. Cada cambio confirmado
registra el actor, identificador y acción, sin registrar valores de campos
personales ni coordenadas adicionales. Una confirmación recibida muestra el resultado por
cada ficha. Estos controles no son auditoría integral ni garantizan que los
permisos externos entre procesos sean instantáneos: existe caché de sesión de
hasta 5 s, y una desconexión deja el resultado desconocido para el cliente.

Pruebas con datos ficticios: CI `51577993991` success (72 pruebas Flutter y 82
unitarias API) e integración PostGIS `51577996508` success (150 pruebas), ambas
en `93aa839`. Se probaron confirmación, cancelación, pantalla estrecha,
estados mezclados, falta de permiso, selección inválida, revisión obsoleta,
pérdida de visibilidad/membresía, una edición concurrente bloqueante,
reversión ante fallo de auditoría y reactivación. La primera integración
`51577098330` falló por comparar `entity_id` de auditoría (texto) con UUID en
una prueba; corregida. CI `51577442864` falló por dos avisos de llaves Dart;
corregida antes de la CI final. Windows `51578204326` success en `93aa839` (compilación, instaladores y
ensayo automatizado de arranque/acceso; no prueba interacción visual del lote).

Faltan pruebas de interacción visual completa, cargas más amplias, escenarios
multiinstancia y equipo real; no es una garantía general contra fallos o
concurrencia en otras rutas. La fusión sigue desactivada. No publicar ni usar
datos reales antes de atender la deuda de seguridad existente.


## Historial ampliado · candidata 0.8.10

En `2ccaae2` se pueden recorrer páginas de hasta 100 entradas antiguas de
la auditoría existente sin depender de timestamps redondeados. Usuarios con
permiso de ubicación exacta o verificación pueden ver eventos registrados de
ubicación sin dirección, coordenadas, motivos ni valores previos; para cuentas
sin permiso exacto se ocultan nombres de campos sensibles. En `d0578bd` nuevas
importaciones CSV/XML registran una acción por ficha dentro de su transacción.
No se han reconstruido cambios que nunca se auditaron, valores anteriores ni
operaciones ajenas al registro de ficha. No es un historial completo.

CI y PostGIS de candidata `e404673`: `51586747523` y `51586750077`, success.
La integración previa `51585206670` falló porque el origen de coordenadas del
fixture no era admitido por el API; se corrigió en `c09e2c4`.

### Avance XLSX · alcance inicial

`d96c71b` añadió un flujo de XLSX de una hoja con cabeceras predefinidas,
vista de hasta cinco filas, validación y confirmación mediante el importador CSV.
No hay mapeo manual, selección entre hojas ni XLS, Word o PDF. CI `51618507952`,
PostGIS `51618511092`, build Windows `51618514642` y ensayo de API empaquetada
`51622027565` success con datos ficticios; no se automatizó la selección en la
interfaz ni se ha probado con los archivos o el equipo del usuario. Sigue sin
vista integral de cambios antes/después de fichas existentes.
