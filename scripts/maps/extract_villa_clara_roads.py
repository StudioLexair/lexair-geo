#!/usr/bin/env python3
"""Extrae vías públicas con nombre de OSM para pruebas y catálogo sin conexión.

No extrae direcciones de vivienda ni datos personales. Vías marcadas como
puente/túnel se excluyen para no inventar cruces por superposición. El catálogo
municipal existente aporta los polígonos; solo se admiten vías contenidas por
completo en un municipio. Fuente: OpenStreetMap, licencia ODbL 1.0.
"""
import csv
import hashlib
import json
import sys
from pathlib import Path

import osmium
from shapely import wkt
from shapely.geometry import LineString
from shapely.prepared import prep

csv.field_size_limit(sys.maxsize)
pbf, catalog_sql, output = map(Path, sys.argv[1:4])
sql = catalog_sql.read_text(encoding='utf-8')
start = sql.index('COPY s_mun FROM STDIN WITH (FORMAT csv, HEADER true);')
body = sql[sql.index('\n', start) + 1:sql.index('\n\\.\n', start)]
municipalities = [(r['osm_id'], prep(wkt.loads(r['wkt']))) for r in csv.DictReader(body.splitlines())]
if len(municipalities) != 13:
    raise SystemExit('Se esperaban los trece polígonos municipales')

with output.open('w', encoding='utf-8', newline='') as f:
    out = csv.writer(f)
    out.writerow(['osm_id', 'municipality_osm_id', 'name', 'layer', 'wkt'])

    class Handler(osmium.SimpleHandler):
        count = 0

        def way(self, obj):
            name = obj.tags.get('name', '').strip()
            if not obj.tags.get('highway') or not name or len(name) > 200:
                return
            if obj.tags.get('bridge', 'no') != 'no' or obj.tags.get('tunnel', 'no') != 'no':
                return
            try:
                layer = int(obj.tags.get('layer', '0'))
                if layer < -20 or layer > 20:
                    return
                coords = [(n.lon, n.lat) for n in obj.nodes]
                if len(coords) < 2 or not all(-80.79 <= x <= -78.79 and 21.92 <= y <= 23.47 for x, y in coords):
                    return
                line = LineString(coords)
                if line.is_empty or line.length == 0:
                    return
                for mid, boundary in municipalities:
                    if boundary.covers(line):
                        out.writerow([obj.id, mid, name, layer, line.wkt])
                        self.count += 1
                        return
            except (ValueError, RuntimeError, osmium.InvalidLocationError):
                return

    handler = Handler()
    handler.apply_file(str(pbf), locations=True, idx='sparse_file_array')
    count = handler.count

if count < 1000:
    raise SystemExit(f'Insuficientes segmentos: {count}')
sha = hashlib.file_digest(pbf.open('rb'), 'sha256').hexdigest()
manifest = {'source': 'Geofabrik Cuba / OpenStreetMap', 'license': 'ODbL-1.0',
            'attribution': '© OpenStreetMap contributors', 'pbf_sha256': sha,
            'road_segments': count, 'municipalities': 13,
            'limitation': 'Vías con nombre totalmente dentro de un municipio, sin puentes ni túneles etiquetados.'}
output.with_suffix('.json').write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
print(json.dumps(manifest, ensure_ascii=False))
