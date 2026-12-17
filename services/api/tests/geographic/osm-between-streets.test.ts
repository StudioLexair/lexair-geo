import { readFileSync, writeFileSync } from 'node:fs';
import { parse } from 'csv-parse/sync';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { normalizeText } from '../../src/lib/text.js';
import { parseReclusosXml } from '../../src/modules/imports/reclusos-xml-parser.js';
import { auth, setupHarness, teardown, type Harness } from '../integration/helpers.js';

type Muni = { osm_id: string; code: string; name: string; wkt: string };
type Road = { osm_id: string; municipality_osm_id: string; name: string; layer: string; wkt: string };
type Case = { municipalityOsmId: number; address: string; lon: number; lat: number };
const base = new URL('../../../../', import.meta.url);
const enabled = process.env.LEXAIR_INTEGRATION === '1' && process.env.LEXAIR_REAL_ROADS_TEST === '1';

describe.skipIf(!enabled)('tramos públicos de Villa Clara derivados de OpenStreetMap', () => {
  let h: Harness;
  const byOsm = new Map<number, number>();
  const byName = new Map<string, number>();
  const cases = JSON.parse(readFileSync(new URL('services/api/tests/fixtures/geografia/casos_tramos_osm.json', base), 'utf8')) as Case[];
  const report = { source: '© OpenStreetMap contributors, ODbL 1.0', publicStreetCases: cases.length,
    publicResults: { found: 0, not_found: 0, ambiguous: 0, invalid: 0, wrong: 0 },
    xmlRows: 0, xmlResults: { found: 0, not_found: 0, ambiguous: 0, invalid: 0, missing_municipality: 0 },
    xmlPublicRows: 0, xmlPublicResults: { found: 0, not_found: 0, ambiguous: 0, invalid: 0, wrong: 0 },
    imported: { rows: 0, streetCandidates: 0, streetApplied: 0, streetUnresolved: 0, mapPoints: 0, wrong: 0 } };
  beforeAll(async () => {
    h = await setupHarness();
    await h.db.query(`INSERT INTO geo.data_sources(code,name,license,attribution,is_synthetic)
      VALUES ('osm_public_test','Calles OSM de prueba','ODbL-1.0','© OpenStreetMap contributors',false)
      ON CONFLICT (code) DO NOTHING`);
    const catalog = readFileSync(new URL('datos/catalogo_vc/cargar_catalogo.sql', base), 'utf8');
    const start = catalog.indexOf('COPY s_mun FROM STDIN WITH (FORMAT csv, HEADER true);');
    const end = catalog.indexOf('\n\\.\n', start);
    const data = catalog.slice(catalog.indexOf('\n', start) + 1, end);
    const munis = parse(data, { columns: true, skip_empty_lines: true, max_record_size: 5_000_000 }) as Muni[];
    expect(munis).toHaveLength(13);
    for (const m of munis) {
      const result = await h.db.query<{id:number}>(`INSERT INTO geo.municipalities(code,name,boundary,source_code)
        VALUES($1,$2,ST_GeomFromText($3,4326),'osm_public_test') RETURNING id`, [`public-${m.code}`,m.name,m.wkt]);
      byOsm.set(Number(m.osm_id), result.rows[0]!.id);
      byName.set(normalizeText(m.name), result.rows[0]!.id);
    }
    const roads = parse(readFileSync(new URL('datos/catalogo_vc/vias_osm.csv', base), 'utf8'),
      { columns: true, skip_empty_lines: true }) as Road[];
    expect(roads.length).toBeGreaterThan(6000);
    for (let i=0; i<roads.length; i+=500) {
      const batch = roads.slice(i,i+500).map((r) => ({ id:Number(r.osm_id), muni:byOsm.get(Number(r.municipality_osm_id)),
        name:r.name, layer:Number(r.layer), wkt:r.wkt }));
      await h.db.query(`INSERT INTO geo.road_segments(osm_id,municipality_id,name,layer,geom,source_code)
        SELECT id,muni,name,layer,ST_GeomFromText(wkt,4326),'osm_public_test'
        FROM jsonb_to_recordset($1::jsonb) AS x(id bigint,muni int,name text,layer int,wkt text)`, [JSON.stringify(batch)]);
    }
    await h.db.query('ANALYZE geo.road_segments');
  }, 120_000);
  afterAll(async () => { if (h) await teardown(h); });

  async function lookup(address: string, muni: number) {
    const url = `/api/v1/geocoding/between-streets?municipalityId=${muni}&address=${encodeURIComponent(address)}`;
    const res = await h.app.inject({ method:'GET',url,headers:auth(h.tokens.admin!) });
    if (res.statusCode !== 200) throw new Error(`API respondió ${res.statusCode}: ${res.body}`);
    return res.json() as {status:'found'|'not_found'|'ambiguous'|'invalid'; lon?:number; lat?:number};
  }
  function saveReport() {
    if (process.env.GEO_REPORT_PATH) writeFileSync(process.env.GEO_REPORT_PATH,JSON.stringify(report,null,2)+'\n');
  }
  it.skipIf(process.env.GEO_XML_ONLY === '1')('evalúa 1200 tramos OSM distintos contra un oráculo geométrico independiente', async () => {
    expect(cases.length).toBeGreaterThan(1000);
    for (const c of cases) {
      const result = await lookup(c.address, byOsm.get(c.municipalityOsmId)!);
      report.publicResults[result.status]++;
      if (result.status === 'found') {
        const errorM = Math.hypot(((result.lon ?? 0)-c.lon)*103000,((result.lat ?? 0)-c.lat)*111000);
        if (errorM > 5) report.publicResults.wrong++;
      }
    }
    saveReport();
    expect(report.publicResults.found).toBeGreaterThan(0);
    expect(report.publicResults.wrong).toBe(0);
  }, 900_000);
  it('comprueba cinco copias ficticias con tramos públicos reales', async () => {
    const oracle = new Map(cases.map((c) => [`${c.municipalityOsmId}|${c.address}`, c]));
    const osmByMuni = new Map([...byOsm.entries()].map(([osm,id]) => [id,osm]));
    for (let i=1;i<=5;i++) {
      const file = new URL(`services/api/tests/fixtures/xml_tramos_osm/DATOS_EJEMPLO_0${i}.xml`,base);
      const rows = parseReclusosXml(readFileSync(file,'utf8')).rows;
      for (const row of rows) {
        report.xmlPublicRows++;
        const muni = byName.get(normalizeText(row.municipio))!;
        const expected = oracle.get(`${osmByMuni.get(muni)}|${row.direccion}`)!;
        const actual = await lookup(row.direccion,muni);
        report.xmlPublicResults[actual.status]++;
        if (actual.status === 'found') {
          const errorM = Math.hypot(((actual.lon ?? 0)-expected.lon)*103000,((actual.lat ?? 0)-expected.lat)*111000);
          if (errorM > 5) report.xmlPublicResults.wrong++;
        }
      }
    }
    saveReport();
    expect(report.xmlPublicRows).toBe(121);
    expect(report.xmlPublicResults.found).toBeGreaterThan(100);
    expect(report.xmlPublicResults.wrong).toBe(0);
  }, 300_000);
  it('analiza las 121 fichas ficticias de los cinco XML sobre calles reales sin modificar personas', async () => {
    for (let i=1;i<=5;i++) {
      const file = new URL(`datos/ejemplo/DATOS_EJEMPLO_0${i}.xml`,base);
      const rows = parseReclusosXml(readFileSync(file,'utf8')).rows;
      for (const row of rows) {
        report.xmlRows++;
        const muni = byName.get(normalizeText(row.municipio));
        if (!muni) report.xmlResults.missing_municipality++;
        else report.xmlResults[(await lookup(row.direccion,muni)).status]++;
      }
    }
    saveReport();
    expect(report.xmlRows).toBe(121);
    const count = await h.db.query<{n:number}>('SELECT count(*)::int AS n FROM geo.person_locations');
    expect(count.rows[0]!.n).toBe(0);
  }, 300_000);
  it('valida, importa y consulta en el mapa los cinco XML con tramos públicos reales', async () => {
    const expectedByCode = new Map<string, Case>();
    const osmByMuni = new Map([...byOsm.entries()].map(([osm,id]) => [id,osm]));
    const oracle = new Map(cases.map((c) => [`${c.municipalityOsmId}|${c.address}`, c]));
    for (let i=1;i<=5;i++) {
      const name = `DATOS_EJEMPLO_0${i}.xml`;
      const xml = readFileSync(new URL(`services/api/tests/fixtures/xml_tramos_osm/${name}`,base),'utf8');
      for (const row of parseReclusosXml(xml).rows) {
        const muni = byName.get(normalizeText(row.municipio))!;
        expectedByCode.set(row.nidentidad,oracle.get(`${osmByMuni.get(muni)}|${row.direccion}`)!);
      }
      const post = (dryRun: boolean) => h.app.inject({ method:'POST',
        url:`/api/v1/imports/reclusos-xml?group=B&dryRun=${dryRun}&geocodeStreets=true&filename=${name}`,
        headers:{...auth(h.tokens.admin!), 'content-type':'application/xml'},payload:xml });
      const preview = await post(true);
      expect(preview.statusCode).toBe(200);
      expect(preview.json().streetApplied).toBe(0);
      const result = await post(false);
      expect(result.statusCode).toBe(201);
      report.imported.rows += result.json().okRows as number;
      report.imported.streetCandidates += result.json().streetCandidates as number;
      report.imported.streetApplied += result.json().streetApplied as number;
      report.imported.streetUnresolved += result.json().streetUnresolved as number;
    }
    const locs = await h.db.query<{code:string;lon:number;lat:number;granularity:string;status:string}>(
      `SELECT p.code,ST_X(l.geom::geometry) AS lon,ST_Y(l.geom::geometry) AS lat,
              l.address_granularity AS granularity,l.validation_status AS status
       FROM geo.person_locations l JOIN directory.persons p ON p.id=l.person_id`);
    for (const loc of locs.rows) {
      if (loc.granularity !== 'street') continue;
      const expected = expectedByCode.get(loc.code)!;
      const errorM = Math.hypot((loc.lon-expected.lon)*103000,(loc.lat-expected.lat)*111000);
      if (errorM > 5 || loc.status !== 'pending') report.imported.wrong++;
    }
    const map = await h.app.inject({ method:'GET',
      url:'/api/v1/maps/points?bbox=-81,22,-79,23.3&zoom=16&groups=B',headers:auth(h.tokens.admin!) });
    expect(map.statusCode).toBe(200);
    report.imported.mapPoints = (map.json().items as unknown[]).length;
    saveReport();
    expect(report.imported.rows).toBe(121);
    expect(report.imported.streetApplied).toBe(report.xmlPublicResults.found);
    expect(report.imported.streetUnresolved).toBe(121-report.xmlPublicResults.found);
    expect(report.imported.wrong).toBe(0);
    expect(report.imported.mapPoints).toBe(121);
  }, 600_000);

});
