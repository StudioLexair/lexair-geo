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
