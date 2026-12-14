-- LEXAIR GEO · 0016 · Grupos de personas con nombre libre (cohortes)
--
-- Hasta ahora `directory.person_groups.code` solo admitía 'A' y 'B'. Esos dos
-- códigos son los grupos de ORIGEN y de permiso (directorio importado y
-- registros propios: `groups.a.read` / `groups.b.read`), y siguen existiendo
-- tal cual. Lo que esta migración añade es la posibilidad de crear grupos
-- con nombre (p. ej. «Estudiantes» o «Profesores») como clasificación
-- adicional: el API exige que toda ficha conserve al menos un grupo de
-- origen A/B, así que los agregados precalculados del mapa (0010, bits A/B)
-- no pierden a ninguna persona, y el filtrado por un grupo con nombre usa
-- la agregación en vivo.
--
-- Un grupo con nombre hereda el permiso de lectura `groups.b.read` (registros
-- propios): quien puede consultar el Grupo B puede consultar también estos
-- grupos, y quien solo tiene `groups.a.read` no los ve. Crear grupos exige
-- además el permiso `groups.manage` en el API (POST /groups).

ALTER TABLE directory.person_groups
  DROP CONSTRAINT IF EXISTS person_groups_code_check;
ALTER TABLE directory.person_groups
  ADD CONSTRAINT person_groups_code_check
  CHECK (code ~ '^[A-Z0-9][A-Z0-9_-]{0,30}$');

-- Ids nuevos para grupos creados en tiempo de ejecución (sin ocupar los 1/2
-- de los grupos de origen, que importaciones antiguas referencian).
CREATE SEQUENCE IF NOT EXISTS directory.person_groups_id_seq;
SELECT setval('directory.person_groups_id_seq',
              GREATEST((SELECT COALESCE(max(id), 0) FROM directory.person_groups), 2) + 1,
              false);
ALTER TABLE directory.person_groups
  ALTER COLUMN id SET DEFAULT nextval('directory.person_groups_id_seq');
ALTER SEQUENCE directory.person_groups_id_seq OWNED BY directory.person_groups.id;

-- El rol de la aplicación solo puede INSERTAR grupos nuevos (nunca
-- modificar ni borrar los grupos de origen) y usar la secuencia de ids.
GRANT INSERT ON directory.person_groups TO lexair_api;
GRANT USAGE ON SEQUENCE directory.person_groups_id_seq TO lexair_api;
