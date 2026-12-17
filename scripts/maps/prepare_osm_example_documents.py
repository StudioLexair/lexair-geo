#!/usr/bin/env python3
"""Copias sintéticas: sustituye direcciones inventadas por tramos públicos OSM.
No corresponde a viviendas y no demuestra que nadie resida en ellos.
"""
import csv
import json
import re
import sys
import unicodedata
import xml.etree.ElementTree as ET
from collections import defaultdict
from pathlib import Path

repo = Path(__file__).resolve().parents[2]
output = Path(sys.argv[1])
output.mkdir(parents=True, exist_ok=True)
sql = (repo / 'datos/catalogo_vc/cargar_catalogo.sql').read_text(encoding='utf8')
a = sql.index('COPY s_mun FROM STDIN WITH (FORMAT csv, HEADER true);')
data = sql[sql.index('\n', a)+1:sql.index('\n\\.\n',a)]
csv.field_size_limit(sys.maxsize)

def norm(s):
    return ''.join(c for c in unicodedata.normalize('NFD', s.lower()) if unicodedata.category(c) != 'Mn')

munis = {norm(r['name']): int(r['osm_id']) for r in csv.DictReader(data.splitlines())}
cases = defaultdict(list)
for c in json.loads((repo / 'services/api/tests/fixtures/geografia/casos_tramos_osm.json').read_text(encoding='utf8')):
    cases[c['municipalityOsmId']].append(c['address'])
ns = 'urn:schemas-microsoft-com:office:spreadsheet'
ET.register_namespace('ss', ns)
q = lambda tag: f'{{{ns}}}{tag}'  # noqa: E731
seen = defaultdict(int)
for i in range(1,6):
    source = repo / f'datos/ejemplo/DATOS_EJEMPLO_0{i}.xml'
    tree = ET.parse(source)
    sheet = next(w for w in tree.getroot().findall(q('Worksheet')) if w.get(q('Name')) == 'BBDD_CON_DIRECCION')
    rows = sheet.findall('.//' + q('Row'))
    header = [cell.find(q('Data')).text for cell in rows[0].findall(q('Cell'))]
    for row in rows[1:]:
        cells = row.findall(q('Cell'))
        if len(cells) != len(header) or any(c.find(q('Data')) is None for c in cells):
            raise SystemExit('Estructura de ejemplo inesperada; no se modifica el original')
        fields = {name: cell.find(q('Data')) for name, cell in zip(header, cells)}
        municipality = fields['MUNICIPIO'].text or 'Santa Clara'
        muni_id = munis[norm(municipality)]
        if not cases[muni_id]:
            raise SystemExit(f'No hay ejemplos públicos de {municipality}')
        fields['MUNICIPIO'].text = municipality
        fields['DIRECCION'].text = cases[muni_id][seen[muni_id] % len(cases[muni_id])]
        fields['CONSEJO'].text = ''
        fields['CDR'].text = ''
        seen[muni_id] += 1
    body = ET.tostring(tree.getroot(), encoding='unicode')
    (output / source.name).write_text('<?xml version="1.0" encoding="UTF-8"?>\n<?mso-application progid="Excel.Sheet"?>\n'+body+'\n',encoding='utf8')
print('Cinco copias sintéticas preparadas; direcciones de tramos públicos, no viviendas:',sum(seen.values()))
