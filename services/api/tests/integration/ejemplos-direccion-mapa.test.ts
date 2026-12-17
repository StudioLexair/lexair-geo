import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { parse } from 'csv-parse/sync';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { composeAddress, parseReclusosXml } from '../../src/modules/imports/reclusos-xml-parser.js';
import { auth, integrationEnabled, setupHarness, teardown, type Harness } from './helpers.js';

type Municipality = { osm_id: string; code: string; name: string; wkt: string };

// Ensayo aislado: usa los cinco ficheros de ejemplo distribuidos con el
// instalador y los polígonos municipales OSM que vienen en el catálogo.
// Nunca apunta a una base de usuario y no muestra identidades en el log.
describe.skipIf(!integrationEnabled)('documentos de ejemplo: direcciones y puntos del mapa', () => {
  let h: Harness;
  const docs = Array.from({ length: 5 }, (_, i) => {
    const name = `DATOS_EJEMPLO_0${i + 1}.xml`;
    const content = readFileSync(fileURLToPath(new URL(`../../../../datos/ejemplo/${name}`, import.meta.url)), 'utf8');
    return { name, content, parsed: parseReclusosXml(content) };
  });

  beforeAll(async () => {
    h = await setupHarness();
    const catalog = readFileSync(fileURLToPath(new URL('../../../../datos/catalogo_vc/cargar_catalogo.sql', import.meta.url)), 'utf8');
    const start = catalog.indexOf('COPY s_mun FROM STDIN WITH (FORMAT csv, HEADER true);');
    const end = catalog.indexOf('\n\\.\n', start);
    if (start < 0 || end < 0) throw new Error('No se encontraron polígonos municipales del catálogo');
    const csv = catalog.slice(catalog.indexOf('\n', start) + 1, end);
    const municipalities = parse(csv, { columns: true, skip_empty_lines: true }) as Municipality[];
    expect(municipalities).toHaveLength(13);
    for (const m of municipalities) {
      await h.db.query(`INSERT INTO geo.municipalities (code, name, boundary, source_code)
        VALUES ($1, $2, ST_GeomFromText($3,4326), 'test_fixture')`,
      [`fx-${m.code}`, m.name, m.wkt]);
    }
  });
  afterAll(async () => teardown(h));

  it('valida e importa los documentos y verifica direcciones y puntos consultables', async () => {
    let total = 0;
    let located = 0;
    const expectedCodes: string[] = [];
    for (const doc of docs) {
      const base = `/api/v1/imports/reclusos-xml?group=B&filename=${doc.name}`;
      const headers = { ...auth(h.tokens.admin!), 'content-type': 'application/xml' };
      const preview = await h.app.inject({ method: 'POST', url: `${base}&dryRun=true`, headers, payload: doc.content });
      expect(preview.statusCode).toBe(200);
      const dry = preview.json();
      expect(dry.sheet).toBe('BBDD_CON_DIRECCION');
      expect(dry.okRows).toBe(doc.parsed.rows.length);
      const imported = await h.app.inject({ method: 'POST', url: `${base}&dryRun=false`, headers, payload: doc.content });
      expect(imported.statusCode).toBe(201);
      const result = imported.json();
      expect(result.okRows).toBe(dry.okRows);
      expect(result.located).toBe(dry.located);
      total += result.okRows as number;
      located += result.located as number;
      expectedCodes.push(...doc.parsed.rows.map((r) => r.nidentidad));
      const withoutMunicipality = doc.parsed.rows.filter((r) => !r.municipio).length;
      expect(result.errorRows).toBe(withoutMunicipality);
      if (withoutMunicipality > 0) expect(result.errors).toEqual(expect.arrayContaining([
        expect.objectContaining({ message: expect.stringContaining('falta municipio') }),
      ]));
    }
    expect(total).toBe(121);
    expect(new Set(expectedCodes).size).toBe(total);

    const persons = await h.db.query<{ n: number }>(
      `SELECT count(*)::int AS n FROM directory.persons WHERE code = ANY($1::text[])`, [expectedCodes]);
    expect(persons.rows[0]!.n).toBe(total);
    const locs = await h.db.query<{ n: number; equal_municipality_point: number; general_area: number; pending: number; text_count: number }>(
      `SELECT count(*)::int AS n,
         count(*) FILTER (WHERE ST_Equals(l.geom::geometry, ST_PointOnSurface(m.boundary)))::int AS equal_municipality_point,
         count(*) FILTER (WHERE l.precision_level='general_area' AND l.address_granularity='municipality')::int AS general_area,
         count(*) FILTER (WHERE l.validation_status='pending')::int AS pending,
         count(*) FILTER (WHERE l.address_text IS NOT NULL)::int AS text_count
       FROM geo.person_locations l JOIN directory.persons p ON p.id=l.person_id
       JOIN geo.municipalities m ON m.id=l.municipality_id WHERE p.code = ANY($1::text[])`, [expectedCodes]);
    expect(locs.rows[0]).toMatchObject({ n: located, equal_municipality_point: located, general_area: located, pending: located, text_count: located });

    const sample = docs.flatMap((d) => d.parsed.rows).find((r) => r.municipio && r.direccion)!;
    const result = await h.app.inject({ method: 'GET', url: `/api/v1/persons?q=${sample.nidentidad}`, headers: auth(h.tokens.admin!) });
    expect(result.statusCode).toBe(200);
    const person = result.json().items.find((x: { code: string }) => x.code === sample.nidentidad);
    expect(person.location.addressText).toBe(composeAddress(sample));
    expect(person.location.precisionLevel).toBe('general_area');
    expect(person.location.addressGranularity).toBe('municipality');
    expect(person.location.validationStatus).toBe('pending');

    const map = await h.app.inject({ method: 'GET', url: '/api/v1/maps/points?bbox=-81,22,-79,23.3&zoom=16&groups=B', headers: auth(h.tokens.admin!) });
    expect(map.statusCode).toBe(200);
    expect(map.json().mode).toBe('points');
    const mapCodes = new Set((map.json().items as { code: string }[]).map((p) => p.code));
    expect(mapCodes.has(sample.nidentidad)).toBe(true);
    expect(located).toBe(119);
    expect(total - located).toBe(2);
    expect(mapCodes.size).toBe(119);
    const sinMunicipio = docs.flatMap((d) => d.parsed.rows).filter((r) => !r.municipio);
    expect(sinMunicipio).toHaveLength(2);
    const noLocations = await h.db.query<{ n: number }>(
      `SELECT count(*)::int AS n FROM directory.persons p
       LEFT JOIN geo.person_locations l ON l.person_id=p.id
       WHERE p.code = ANY($1::text[]) AND l.person_id IS NULL`,
      [sinMunicipio.map((r) => r.nidentidad)]);
    expect(noLocations.rows[0]!.n).toBe(2);
  }, 60000);
});
