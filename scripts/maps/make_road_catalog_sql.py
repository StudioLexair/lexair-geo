#!/usr/bin/env python3
"""Construye SQL portable de vías públicas OSM; no toca fichas de personas."""
import hashlib
import json
import sys
from pathlib import Path

csv_path, metadata_path, output = map(Path, sys.argv[1:4])
metadata = json.loads(metadata_path.read_text(encoding='utf8'))
sha = metadata['pbf_sha256']
if len(sha) != 64 or any(c not in '0123456789abcdef' for c in sha):
    raise SystemExit('SHA-256 de origen no válido')
rows = csv_path.read_text(encoding='utf8')
if not rows.startswith('osm_id,municipality_osm_id,name,layer,wkt\n') or '\n\\.\n' in rows:
    raise SystemExit('Formato CSV inesperado')
if not rows.endswith('\n'):
    rows += '\n'
text = f'''-- Vías públicas de Villa Clara. © OpenStreetMap contributors, ODbL 1.0.
-- PBF Geofabrik SHA-256: {sha}
-- No contiene ni cambia fichas, domicilios ni ubicaciones de personas.
\\set ON_ERROR_STOP on
BEGIN;
INSERT INTO geo.data_sources(code,name,license,attribution,sha256,is_synthetic)
VALUES ('osm_vias_geofabrik','Vías públicas OpenStreetMap Villa Clara','ODbL-1.0',
  '© OpenStreetMap contributors','{sha}',false)
ON CONFLICT (code) DO UPDATE SET sha256=EXCLUDED.sha256, imported_at=now();
CREATE TEMP TABLE s_vias(osm_id bigint, municipality_osm_id bigint, name text, layer int, wkt text) ON COMMIT DROP;
COPY s_vias FROM STDIN WITH (FORMAT csv, HEADER true);
{rows}\\.
DO $$ BEGIN
  IF (SELECT count(*) FROM s_vias) <> {int(metadata['road_segments'])} THEN
    RAISE EXCEPTION 'Cantidad de vías inesperada';
  END IF;
  IF EXISTS (SELECT 1 FROM s_vias v LEFT JOIN geo.municipalities m ON m.osm_id=v.municipality_osm_id WHERE m.id IS NULL) THEN
    RAISE EXCEPTION 'Faltan municipios OSM para cargar las vías';
  END IF;
END $$;
INSERT INTO geo.road_segments(osm_id,municipality_id,name,layer,geom,source_code)
SELECT v.osm_id,m.id,v.name,v.layer,ST_GeomFromText(v.wkt,4326),'osm_vias_geofabrik'
FROM s_vias v JOIN geo.municipalities m ON m.osm_id=v.municipality_osm_id
ON CONFLICT(source_code,osm_id,municipality_id) DO UPDATE SET name=EXCLUDED.name, layer=EXCLUDED.layer, geom=EXCLUDED.geom;
COMMIT;
ANALYZE geo.road_segments;
'''
output.write_text(text,encoding='utf8',newline='\n')
print(f'Catálogo de vías generado ({metadata["road_segments"]} segmentos, SHA-256 {hashlib.sha256(output.read_bytes()).hexdigest()})')
