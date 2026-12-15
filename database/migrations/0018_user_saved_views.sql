-- LEXAIR GEO · 0018 · Vistas guardadas del espacio de trabajo (VIG-15)
--
-- Cada usuario guarda sus propias vistas («Guardia norte», «Verificar
-- Santa Clara»…): grupo, estilo de mapa, pestaña, centro/zoom y capas
-- visibles, como un objeto JSON validado en el API. Al ser por usuario,
-- la misma vista se abre igual en otro equipo con la misma cuenta.
-- Nadie ve ni modifica las vistas de otra cuenta: el API filtra siempre
-- por el usuario autenticado.

CREATE TABLE IF NOT EXISTS identity.user_saved_views (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id    uuid NOT NULL REFERENCES identity.users(id) ON DELETE CASCADE,
  name       text NOT NULL CHECK (length(btrim(name)) BETWEEN 1 AND 80),
  payload    jsonb NOT NULL
             CHECK (jsonb_typeof(payload) = 'object' AND octet_length(payload::text) <= 8192),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX IF NOT EXISTS user_saved_views_user_name_uq
  ON identity.user_saved_views (user_id, lower(name));
CREATE INDEX IF NOT EXISTS user_saved_views_user_idx
  ON identity.user_saved_views (user_id, created_at);

GRANT SELECT, INSERT, UPDATE, DELETE ON identity.user_saved_views TO lexair_api;
