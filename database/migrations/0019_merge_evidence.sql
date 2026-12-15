-- Infraestructura experimental para evidencia cifrada de una futura fusión.
-- No habilita fusión, restauración, rutas ni gestión de claves. Los UUID son
-- metadatos sensibles. La clave NO se guarda en esta tabla.
-- Las referencias son UUID sin FK deliberadamente: una política de baja,
-- retención y eliminación aún debe definirse antes de uso con datos reales.

CREATE TABLE IF NOT EXISTS audit.person_merge_evidence (
  id              uuid PRIMARY KEY,
  actor_id        uuid NOT NULL,
  survivor_id     uuid NOT NULL,
  other_id        uuid NOT NULL,
  key_id          uuid NOT NULL,
  format_version  smallint NOT NULL CHECK (format_version = 2),
  nonce           bytea NOT NULL CHECK (octet_length(nonce) = 12),
  auth_tag        bytea NOT NULL CHECK (octet_length(auth_tag) = 16),
  ciphertext      bytea NOT NULL CHECK (octet_length(ciphertext) BETWEEN 1 AND 25165824),
  created_at      timestamptz NOT NULL DEFAULT now(),
  CHECK (survivor_id <> other_id),
  UNIQUE (key_id, nonce)
);

-- Cerrado por defecto: no dar acceso al rol de aplicación hasta resolver
-- autorización fina, auditoría, custodia y recuperación de claves y retención.
-- El propietario conserva control administrativo. Otros roles con privilegios
-- especiales o heredados requieren revisión por el administrador de BD.
REVOKE ALL ON audit.person_merge_evidence FROM PUBLIC;
REVOKE ALL ON audit.person_merge_evidence FROM lexair_api;
