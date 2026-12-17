#!/usr/bin/env python3
"""Prepara casos de cruces públicos OSM, sin domicilios ni personas.

Oráculo independiente en Shapely: agrupa vías, conecta líneas, usa nodos
compartidos y calcula el punto a mitad de la polilínea entre cada par. El
resultado debe comprobarse luego en CI mediante la implementación PostGIS.
"""
import csv
import hashlib
import itertools
import json
import math
import re
import sys
import unicodedata
from collections import defaultdict
from pathlib import Path
from shapely.geometry import MultiLineString, Point
from shapely.ops import linemerge, unary_union
from shapely import wkt

source, target = map(Path, sys.argv[1:3])

def norm(s):
    s = ''.join(c for c in unicodedata.normalize('NFD', s.lower()) if unicodedata.category(c) != 'Mn')
    return re.sub(r'\s+', ' ', re.sub(r'[^a-z0-9#/-]+', ' ', s)).strip()

def usable(name):
    n = norm(name)
    return (len(n) > 1 and not re.search(r'\b(entre|y)\b', n)
            and not re.search(r'[,;\n\r]', name)
            and (not re.search(r'\s\d+[a-z]?$', n) or bool(re.match(r'^(calle|avenida|av|ave)\s+\d+[a-z]?$', n))))

roads = defaultdict(list)
nodes = defaultdict(set)
with source.open(encoding='utf8', newline='') as f:
    for r in csv.DictReader(f):
        name = r['name'].strip()
        if not usable(name):
            continue
        key = (int(r['municipality_osm_id']), int(r['layer']), norm(name))
        line = wkt.loads(r['wkt'])
        roads[key].append(line)
        for pt in line.coords:
            nodes[(key[0], key[1], pt)].add(key[2])

candidates = defaultdict(dict)
for key, segments in roads.items():
    merged = unary_union(MultiLineString(segments))
    if merged.geom_type == 'MultiLineString':
        merged = linemerge(merged)
    lines = [merged] if merged.geom_type == 'LineString' else list(merged.geoms)
    for line in lines:
        if line.geom_type != 'LineString' or line.is_ring:
            continue
        crossings = []
        for coordinate in line.coords:
            for other in nodes.get((key[0], key[1], coordinate), set()) - {key[2]}:
                crossings.append((other, coordinate))
        for (a, pa), (b, pb) in itertools.combinations(crossings, 2):
            if a == b or pa == pb:
                continue
            if a > b:
                a, b, pa, pb = b, a, pb, pa
            d1, d2 = line.project(Point(pa)), line.project(Point(pb))
            # Aproximación para descartar tramos demasiado largos o diminutos;
            # la implementación de producción comprueba metros con geography.
            meters = abs(d1-d2) * 105000
            if not 15 <= meters <= 1300:
                continue
            midpoint = line.interpolate((d1+d2)/2)
            casekey = (key[0], key[2], a, b)
            geomkey = (tuple(round(x, 7) for x in pa), tuple(round(x, 7) for x in pb))
            candidates[casekey][geomkey] = (midpoint.x, midpoint.y)

cases = []
for (mun, main, a, b), options in candidates.items():
    if len(options) != 1:
        continue
    lon, lat = next(iter(options.values()))
    cases.append({'municipalityOsmId': mun, 'address': f'{main} entre {a} y {b}', 'lon': lon, 'lat': lat})
# Orden estable y repartido entre calles y municipios, sin números de vivienda.
cases.sort(key=lambda c: hashlib.sha256((str(c['municipalityOsmId'])+c['address']).encode()).digest())
if len(cases) < 1001:
    raise SystemExit(f'Solo se pudieron construir {len(cases)} casos únicos independientes')
cases = cases[:1200]
target.write_text(json.dumps(cases, ensure_ascii=False, separators=(',', ':'))+'\n', encoding='utf8')
print(f'{len(cases)} tramos públicos únicos preparados; todavía no se han ejecutado las pruebas')
