import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { invalidateAllSessions } from '../../src/plugins/auth.js';
import { auth, integrationEnabled, setupHarness, teardown, type Harness } from './helpers.js';

describe.skipIf(!integrationEnabled)('seguridad de zonas: detalles y recálculo', () => {
  let h: Harness;
  let zoneId = '';
  let visibleId = '';
  let restrictedId = '';
  beforeAll(async () => {
    h = await setupHarness();
    const headers = auth(h.tokens.admin!);
    const zone = await h.app.inject({ method: 'POST', url: '/api/v1/zones', headers,
      payload: { name: 'Zona seguridad ficticia', geometry: { kind: 'circle', lat: 22.4, lon: -79.95, radiusM: 100 } } });
    expect(zone.statusCode).toBe(201);
    zoneId = zone.json().id as string;
    const create = async (code: string, visibility: string, lon: number) => {
      const person = await h.app.inject({ method: 'POST', url: '/api/v1/persons', headers, payload: {
        code, givenNames: 'Persona', familyNames: 'Ficticia', groups: ['A'], visibility,
        dataSource: 'ensayo', consentStatus: 'not_required',
        location: { lat: 22.4, lon, coordSource: 'map_pick', precisionLevel: 'high', addressGranularity: 'street' },
      } });
      expect(person.statusCode).toBe(201);
      const id = person.json().id as string;
      const inmate = await h.app.inject({ method: 'POST', url: `/api/v1/persons/${id}/inmate`, headers,
        payload: { facility: 'Prueba', internCode: code.replace('-', ''), riskLevel: 'Alto' } });
      expect(inmate.statusCode).toBe(201);
      const pass = await h.app.inject({ method: 'POST', url: '/api/v1/passes', headers, payload: {
        personId: id, authorizedZoneId: zoneId,
        startsAt: new Date(Date.now() - 60_000).toISOString(), endsAt: new Date(Date.now() + 86_400_000).toISOString(),
      } });
      expect(pass.statusCode).toBe(201);
      return id;
    };
    visibleId = await create('ZSEC-001', 'normal', -79.95);
    restrictedId = await create('ZSEC-002', 'restricted', -79.94);
    await h.db.query(`INSERT INTO geo.zone_members (zone_id, person_id, source)
      VALUES ($1,$2,'manual'), ($1,$3,'geometry')`, [zoneId, visibleId, restrictedId]);
  });
  afterAll(async () => teardown(h));

  it('restringe fichas, pases y recuentos según visibilidad y preserva los ajenos al recalcular', async () => {
    const get = (token: string, path: string) => h.app.inject({ method: 'GET', url: path, headers: auth(token) });
    const adminZones = await get(h.tokens.admin!, '/api/v1/zones');
    expect(adminZones.statusCode).toBe(200);
    expect(adminZones.json().items[0].membersCount).toBe(2);
    expect(adminZones.json().items[0].passesInside).toBe(2);
    const operatorZones = await get(h.tokens.operator!, '/api/v1/zones');
    expect(operatorZones.statusCode).toBe(200);
    expect(operatorZones.json().items[0].membersCount).toBe(1);
    expect(operatorZones.json().items[0].passesInside).toBe(1);
    const persons = await get(h.tokens.operator!, `/api/v1/zones/${zoneId}/persons`);
    expect(persons.statusCode).toBe(200);
    expect(persons.json().items.map((p: { id: string }) => p.id)).toEqual([visibleId]);
    const passes = await get(h.tokens.operator!, `/api/v1/zones/${zoneId}/passes`);
    expect(passes.statusCode).toBe(200);
    expect(passes.json().items.map((p: { person_id: string }) => p.person_id)).toEqual([visibleId]);
    const recompute = await h.app.inject({ method: 'POST', url: `/api/v1/zones/${zoneId}/recompute`,
      headers: auth(h.tokens.operator!) });
    expect(recompute.statusCode).toBe(200);
    expect(recompute.json()).toEqual({ added: 0, removedStale: 0 });
    const remaining = await h.db.query('SELECT person_id FROM geo.zone_members WHERE zone_id=$1', [zoneId]);
    expect(remaining.rows.map((r: { person_id: string }) => r.person_id).sort()).toEqual([visibleId, restrictedId].sort());
  });

  it('sin passes.read no revela información de pases en fichas visibles ni en recuentos', async () => {
    await h.db.query(`DELETE FROM security.role_permissions WHERE permission_code='passes.read'
      AND role_id=(SELECT id FROM security.roles WHERE code='operator')`);
    invalidateAllSessions();
    try {
      const headers = auth(h.tokens.operator!);
      const persons = await h.app.inject({ method: 'GET', url: `/api/v1/zones/${zoneId}/persons`, headers });
      expect(persons.statusCode).toBe(200);
      expect(persons.json().items).toHaveLength(1);
      expect(persons.json().items[0].internCode).toBeNull();
      expect(persons.json().items[0].riskLevel).toBeNull();
      expect(persons.json().items[0].onPass).toBeNull();
      const zones = await h.app.inject({ method: 'GET', url: '/api/v1/zones', headers });
      expect(zones.json().items[0].passesInside).toBeNull();
      const passes = await h.app.inject({ method: 'GET', url: `/api/v1/zones/${zoneId}/passes`, headers });
      expect(passes.statusCode).toBe(403);
    } finally {
      await h.db.query(`INSERT INTO security.role_permissions (role_id, permission_code)
        SELECT id, 'passes.read' FROM security.roles WHERE code='operator' ON CONFLICT DO NOTHING`);
      invalidateAllSessions();
    }
  });
  it('rechaza todo el recálculo si supera el límite, sin cambios parciales', async () => {
    const previous = await h.db.query<{ value: number }>(
      "SELECT value FROM catalog.system_settings WHERE key='zones.max_results'");
    const setting = (value: number) => h.app.inject({ method: 'PUT',
      url: '/api/v1/admin/settings/zones.max_results', headers: auth(h.tokens.admin!), payload: { value } });
    expect((await setting(10)).statusCode).toBe(200);
    try {
      const added = await h.db.query<{ id: string }>(`INSERT INTO directory.persons
        (code, given_names, family_names, data_source, is_synthetic)
        SELECT 'ZLIM-' || lpad(n::text, 3, '0'), 'Prueba', 'Ficticia', 'ensayo', true
          FROM generate_series(1, 10) n RETURNING id`);
      const ids = added.rows.map((r) => r.id);
      await h.db.query(`INSERT INTO directory.person_memberships (person_id, group_id, source)
        SELECT x, g.id, 'manual' FROM unnest($1::uuid[]) x
        JOIN directory.person_groups g ON g.code='A'`, [ids]);
      await h.db.query(`INSERT INTO geo.person_locations (person_id, geom, coord_source)
        SELECT x, ST_SetSRID(ST_MakePoint(-79.95, 22.4), 4326)::geography, 'map_pick'
        FROM unnest($1::uuid[]) x`, [ids]);
      const before = await h.db.query('SELECT person_id FROM geo.zone_members WHERE zone_id=$1 ORDER BY person_id', [zoneId]);
      const run = await h.app.inject({ method: 'POST', url: `/api/v1/zones/${zoneId}/recompute`,
        headers: auth(h.tokens.admin!) });
      expect(run.statusCode).toBe(409);
      const after = await h.db.query('SELECT person_id FROM geo.zone_members WHERE zone_id=$1 ORDER BY person_id', [zoneId]);
      expect(after.rows).toEqual(before.rows);
    } finally {
      expect((await setting(previous.rows[0]!.value)).statusCode).toBe(200);
    }
  });

});
