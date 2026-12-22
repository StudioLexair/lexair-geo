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

- Personalizar la palabra genérica «grupo» de manera consistente sin modificar
  identificadores, permisos o membresías; contempla estado de sesión y caché.
- Verificar creación y renombrado en Windows real con roles diferentes.
- Ficha más clara, evitando exponer campos fuera de permisos.
- Historial por ficha: verificar el bloque de metadatos y estudiar, por separado,
  qué eventos faltan y cómo conservar valores anteriores sin revelar datos.
- Acciones masivas: vista previa, permisos por ficha, concurrencia, confirmación,
  resultados, límites y auditoría antes de permitir escritura.
- Fusión: vista previa, permisos, conflictos, bloqueo de concurrencia,
  trazabilidad y recuperación probada. No habilitar la ruta de escritura.
- Probar la interacción y el API con datos sintéticos en GitHub Actions;
  documentar también resultados fallidos y la versión exacta. No publicar una
  release hasta autorización expresa y validación.
