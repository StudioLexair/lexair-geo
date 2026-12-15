-- LEXAIR GEO · 0017 · Motivo de la verificación/rechazo de una ubicación
--
-- La cola de verificación (VIG-10) permite validar o rechazar ubicaciones
-- en bloque; al rechazar se pide un motivo breve («el pin quedó en la
-- manzana vecina», «dirección de otra vivienda»…). El motivo se guarda en
-- la propia ubicación para verlo en la ficha junto a quién verificó y
-- cuándo (`verified_by`/`verified_at` ya existían desde 0004), y se borra
-- al sustituir la ubicación (vuelve a 'pending' sin verificar).

ALTER TABLE geo.person_locations
  ADD COLUMN IF NOT EXISTS verification_reason text
    CHECK (verification_reason IS NULL OR length(verification_reason) <= 300);

-- La cola lista primero lo más antiguo de cada estado: índice para no
-- ordenar toda la tabla en cada consulta del panel de verificación.
CREATE INDEX IF NOT EXISTS person_locations_queue_idx
  ON geo.person_locations (validation_status, updated_at);
