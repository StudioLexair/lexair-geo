# Continuidad de VIGÍA

Antes de modificar, compilar, probar, instalar o publicar este proyecto, lea
[docs/CONTINUIDAD_VIGIA.md](docs/CONTINUIDAD_VIGIA.md). Contiene el estado de
la versión entregada, decisiones del usuario, limitaciones y evidencias.

Reglas importantes:

- No utilizar datos reales ni destruir, sobrescribir o trasladar datos del
  usuario para depuración. Use únicamente datos ficticios en CI aislado.
- No afirmar que la seguridad de red, SQLite o la migración de datos están
  terminados: no lo están. No publicar nuevas versiones sin autorización.
- No subir credenciales, tokens, datos privados, volcados ni archivos locales
  de usuario. Este repositorio es público.
- Ejecutar compilación, empaquetado y pruebas en GitHub Actions; registrar las
  ejecuciones y distinguir lo realmente probado de lo que aún falta.
- La rama `main` no contiene necesariamente las correcciones más recientes.
  Consulte la rama y el commit indicados en el documento de continuidad.
