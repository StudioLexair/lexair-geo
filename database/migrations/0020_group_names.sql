-- Permitir solamente el cambio del nombre visible. El código, permisos,
-- pertenencias y grupos de origen A/B no se alteran por el renombrado.
GRANT UPDATE (name) ON directory.person_groups TO lexair_api;
