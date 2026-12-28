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
});
