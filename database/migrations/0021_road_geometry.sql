-- Geometría OSM para futuras búsquedas de tramos entre cruces.
-- No carga datos, no cambia posiciones existentes y no habilita geocodificación.
-- Se conserva cada vía como línea: los puntos de geo.addresses no permiten
-- calcular cruces. Municipio obligatorio para evitar cruces entre municipios.
CREATE TABLE IF NOT EXISTS geo.road_segments (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  osm_id bigint NOT NULL,
  municipality_id integer NOT NULL REFERENCES geo.municipalities(id),
  name text NOT NULL CHECK (length(name) BETWEEN 1 AND 200),
  name_norm text GENERATED ALWAYS AS (catalog.normalize_text(name)) STORED,
  layer integer,
  geom geometry(LineString, 4326) NOT NULL,
  source_code text NOT NULL REFERENCES geo.data_sources(code),
  UNIQUE (source_code, osm_id, municipality_id),
  CHECK (NOT ST_IsEmpty(geom))
);
CREATE INDEX IF NOT EXISTS road_segments_geom_gix ON geo.road_segments USING gist (geom);
CREATE INDEX IF NOT EXISTS road_segments_name_muni_idx ON geo.road_segments (municipality_id, name_norm);
