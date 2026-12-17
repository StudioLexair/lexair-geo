import { readFileSync } from 'node:fs';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { locateBetweenStreets } from '../../src/modules/geocoding/between-streets-repo.js';
import { auth, integrationEnabled, setupHarness, teardown, type Harness } from './helpers.js';

describe.skipIf(!integrationEnabled)('localización por calles con geometría sintética', () => {
  let h: Harness;
  let muni: number;
  beforeAll(async () => {
    h = await setupHarness();
    const m = await h.db.query<{id:number}>(`INSERT INTO geo.municipalities(code,name,boundary,source_code)
      VALUES ('cruces-prueba','Cruces Prueba',ST_Multi(ST_MakeEnvelope(-80.01,22.39,-79.98,22.41,4326)), 'admin_local')
      ON CONFLICT (code) DO UPDATE SET name=EXCLUDED.name,boundary=EXCLUDED.boundary RETURNING id`);
    muni = m.rows[0]!.id;
    await h.db.query('DELETE FROM geo.road_segments WHERE municipality_id=$1', [muni]);
    await h.db.query(`INSERT INTO geo.road_segments(osm_id,municipality_id,name,layer,geom,source_code)
      SELECT id,$1,name,layer,ST_GeomFromText(wkt,4326),'admin_local' FROM (VALUES
       (1,'Calle 4',0,'LINESTRING(-80 22.4,-79.998 22.4,-79.996 22.4,-79.995 22.4,-79.994 22.4,-79.992 22.4,-79.99 22.4)'),
       (2,'Calle 6',0,'LINESTRING(-79.998 22.399,-79.998 22.4,-79.998 22.401)'),
       (3,'Calle 8',0,'LINESTRING(-79.996 22.399,-79.996 22.4,-79.996 22.401)'),
       (4,'Puente',1,'LINESTRING(-79.995 22.399,-79.995 22.4,-79.995 22.401)'),
       (5,'Duplicada',0,'LINESTRING(-79.994 22.399,-79.994 22.4,-79.994 22.401)'),
       (6,'Duplicada',0,'LINESTRING(-79.992 22.399,-79.992 22.4,-79.992 22.401)')
      ) t(id,name,layer,wkt)`, [muni]);
  });
  afterAll(async () => { if (h) { await h.db.query('DELETE FROM geo.road_segments WHERE municipality_id=$1',[muni]); await teardown(h); } });
  it('sitúa el punto sobre la calle principal entre los cruces', async () => {
    const result = await locateBetweenStreets(h.apiDb, 'Calle 4 entre Calle 6 y Calle 8', muni);
    expect(result.status).toBe('found');
    if (result.status === 'found') { expect(result.lon).toBeCloseTo(-79.997, 5); expect(result.lat).toBeCloseTo(22.4, 5); }
  });
  it('expone la sugerencia con permisos y sin escritura', async () => {
    const url = `/api/v1/geocoding/between-streets?municipalityId=${muni}&address=${encodeURIComponent('Calle 4 entre Calle 6 y Calle 8')}`;
    const forbidden = await h.app.inject({ method: 'GET', url });
    expect(forbidden.statusCode).toBe(401);
    const response = await h.app.inject({ method: 'GET', url, headers: auth(h.tokens.admin!) });
    expect(response.statusCode).toBe(200);
    expect(response.json()).toMatchObject({ status: 'found', precision: 'street', verified: false });
    const count = await h.db.query<{n:number}>('SELECT count(*)::int AS n FROM geo.person_locations');
    expect(count.rows[0]!.n).toBe(0);
  });
  it('muestra la sugerencia en la búsqueda habitual y no reemplaza por municipio si no hay tramo', async () => {
    const search = (q: string) => h.app.inject({ method: 'GET',
      url: `/api/v1/geocoding/search?municipalityId=${muni}&q=${encodeURIComponent(q)}`,
      headers: auth(h.tokens.admin!) });
    const found = await search('Calle 4 entre Calle 6 y Calle 8');
    expect(found.statusCode).toBe(200);
    expect(found.json().items).toHaveLength(1);
    expect(found.json().items[0]).toMatchObject({ granularity: 'street', suggestedPrecision: 'approximate' });
    expect(found.json().items[0].note).toContain('no es una vivienda');
    const missing = await search('Calle 4 entre Calle 6 y Puente');
    expect(missing.json().items).toHaveLength(0);
  });
  it('no confunde niveles diferentes ni cruces inexistentes', async () => {
    expect((await locateBetweenStreets(h.apiDb, 'Calle 4 entre Calle 6 y Puente', muni)).status).toBe('not_found');
  });
  it('no elige arbitrariamente entre varios tramos', async () => {
    expect((await locateBetweenStreets(h.apiDb, 'Calle 4 entre Calle 6 y Duplicada', muni)).status).toBe('ambiguous');
  });
  it('rechaza la misma entrecalle dos veces', async () => {
    expect((await locateBetweenStreets(h.apiDb, 'Calle 4 entre Calle 6 y Calle 6', muni)).status).toBe('invalid');
  });
  it('valida e importa el tramo sin reemplazar una ubicación verificada', async () => {
    const original = readFileSync(new URL('./fixtures/reclusos_ejemplo.xml', import.meta.url), 'utf8');
    const xml = original.replace('>Santa Clara<', '>Cruces Prueba<')
      .replace('Calle Ejemplo 101 entre A y B', 'Calle 4 entre Calle 6 y Calle 8');
    const post = (dry: boolean) => h.app.inject({ method:'POST',
      url: `/api/v1/imports/reclusos-xml?group=B&dryRun=${dry}&geocodeStreets=true`,
      headers:{...auth(h.tokens.admin!), 'content-type':'application/xml'}, payload:xml });
    const preview = await post(true);
    expect(preview.statusCode).toBe(200);
    expect(preview.json().streetCandidates).toBe(1);
    expect((await h.db.query('SELECT * FROM geo.person_locations')).rowCount).toBe(0);
    const imported = await post(false);
    expect(imported.statusCode).toBe(201);
    expect(imported.json().streetApplied).toBe(1);
    const loc = await h.db.query<{lon:number;lat:number;granularity:string;precision:string;status:string}>(
      `SELECT ST_X(l.geom::geometry) AS lon, ST_Y(l.geom::geometry) AS lat,
         l.address_granularity AS granularity, l.precision_level AS precision, l.validation_status AS status
       FROM geo.person_locations l JOIN directory.persons p ON p.id=l.person_id WHERE p.code='00010100001'`);
    expect(loc.rows[0]).toMatchObject({ granularity:'street', precision:'approximate', status:'pending' });
    expect(loc.rows[0]!.lon).toBeCloseTo(-79.997,5);
    const map = await h.app.inject({ method:'GET',
      url:'/api/v1/maps/points?bbox=-80.01,22.39,-79.98,22.41&zoom=16&groups=B', headers:auth(h.tokens.admin!) });
    expect(map.statusCode).toBe(200);
    expect(map.json().items.some((p: {code:string}) => p.code === '00010100001')).toBe(true);
    await h.db.query(`UPDATE geo.person_locations SET geom=ST_SetSRID(ST_MakePoint(-79.999,22.4),4326),
      precision_level='exact_verified', validation_status='validated', coord_source='map_pick',
      verified_at=now(), verified_by=(SELECT id FROM identity.users WHERE username='t_admin')`);
    const again = await post(false);
    expect(again.statusCode).toBe(201);
    expect(again.json().streetApplied).toBe(0);
    const protectedPoint = await h.db.query<{lon:number}>('SELECT ST_X(geom::geometry) AS lon FROM geo.person_locations');
    expect(protectedPoint.rows[0]!.lon).toBeCloseTo(-79.999,5);
  }, 60000);

});
