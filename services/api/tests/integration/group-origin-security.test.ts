import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { auth, integrationEnabled, setupHarness, teardown, type Harness } from './helpers.js';

describe.skipIf(!integrationEnabled)('grupos de clasificación y permiso de origen', () => {
  let h: Harness;
  beforeAll(async () => { h = await setupHarness(); });
  afterAll(async () => teardown(h));

  it('una etiqueta compartida no concede acceso al otro grupo de origen', async () => {
    const headers = auth(h.tokens.admin!);
    const group = await h.app.inject({ method: 'POST', url: '/api/v1/groups', headers,
      payload: { name: 'Etiqueta ficticia' } });
    expect(group.statusCode).toBe(201);
    const code = group.json().code as string;
    const create = async (personCode: string, origin: string, lon: number) => {
      const res = await h.app.inject({ method: 'POST', url: '/api/v1/persons', headers, payload: {
        code: personCode, givenNames: personCode === 'ORI-001' ? 'Unicornio' : 'Otra',
        familyNames: 'Ficticia', groups: [origin, code], dataSource: 'ensayo', consentStatus: 'not_required',
        location: { lat: 22.4, lon, coordSource: 'map_pick', precisionLevel: 'high', addressGranularity: 'street' },
      } });
      expect(res.statusCode).toBe(201);
      return res.json().id as string;
    };
    const aId = await create('ORI-001', 'A', -79.9500);
    const bId = await create('ORI-002', 'B', -79.9501);
    const both = await h.app.inject({ method: 'GET', url: `/api/v1/persons?groups=${code}`, headers });
    expect(both.statusCode).toBe(200);
    expect(both.json().items.map((p: { id: string }) => p.id)).toEqual(expect.arrayContaining([aId, bId]));
    const inmate = await h.app.inject({ method: 'POST', url: `/api/v1/persons/${aId}/inmate`, headers,
      payload: { facility: 'Prueba' } });
    expect(inmate.statusCode).toBe(201);
    const pass = await h.app.inject({ method: 'POST', url: '/api/v1/passes', headers,
      payload: { personId: aId, startsAt: '2020-01-01T00:00:00Z', endsAt: '2090-01-02T00:00:00Z' } });
    expect(pass.statusCode).toBe(201);
    const inmateB = await h.app.inject({ method: 'POST', url: `/api/v1/persons/${bId}/inmate`, headers,
      payload: { facility: 'Prueba' } });
    expect(inmateB.statusCode).toBe(201);
    const passB = await h.app.inject({ method: 'POST', url: '/api/v1/passes', headers,
      payload: { personId: bId, startsAt: '2020-01-01T00:00:00Z', endsAt: '2090-01-02T00:00:00Z' } });
    expect(passB.statusCode).toBe(201);
    const zone = await h.app.inject({ method: 'POST', url: '/api/v1/zones', headers,
      payload: { name: 'Zona ficticia', geometry: { kind: 'circle', lat: 22.4, lon: -79.95, radiusM: 100 } } });
    expect(zone.statusCode).toBe(201);
    const zoneId = zone.json().id as string;
    const assign = (add: string[], remove: string[]) => h.app.inject({ method: 'PUT',
      url: `/api/v1/zones/${zoneId}/persons`, headers, payload: { add, remove } });
    expect((await assign([aId], [])).statusCode).toBe(200);
    const narrowZone = await h.app.inject({ method: 'POST', url: '/api/v1/zones', headers,
      payload: { name: 'Zona ficticia pequeña', geometry: { kind: 'circle', lat: 22.4, lon: -79.9501, radiusM: 5 } } });
    expect(narrowZone.statusCode).toBe(201);
    const narrowId = narrowZone.json().id as string;
    await h.db.query("INSERT INTO geo.zone_members (zone_id, person_id, source) VALUES ($1,$2,'geometry')", [narrowId, aId]);
    const groupA = h.app.ctx.groups.find((g) => g.code === 'A')!;
    const old = groupA.readPermission;
    try {
      groupA.readPermission = 'permiso.ficticio.no.concedido';
      const get = (url: string) => h.app.inject({ method: 'GET', url, headers });
      expect((await get(`/api/v1/persons/${aId}`)).statusCode).toBe(404);
      expect((await get(`/api/v1/passes/${pass.json().id}`)).statusCode).toBe(404);
      const filtered = await get(`/api/v1/persons?groups=${code}`);
      expect(filtered.statusCode).toBe(200);
      expect(filtered.json().items.map((p: { id: string }) => p.id)).toEqual([bId]);
      const dashboard = await get('/api/v1/admin/dashboard');
      expect(dashboard.statusCode).toBe(200);
      expect(dashboard.json().persons_total).toBe(1);
      expect(dashboard.json().by_group[code]).toBe(1);
      expect(dashboard.json().by_group.A).toBeUndefined();
      expect(dashboard.json().locations_total).toBe(1);
      expect((await assign([bId], [aId])).statusCode).toBe(404);
      const membership = await h.db.query('SELECT person_id FROM geo.zone_members WHERE zone_id=$1', [zoneId]);
      expect(membership.rows.map((r: { person_id: string }) => r.person_id)).toEqual([aId]);
      expect((await assign([bId], [])).statusCode).toBe(200);
      const recompute = await h.app.inject({ method: 'POST', url: `/api/v1/zones/${narrowId}/recompute`, headers });
      expect(recompute.statusCode).toBe(200);
      expect(recompute.json()).toEqual({ added: 1, removedStale: 0 });
      const narrowMembers = await h.db.query('SELECT person_id FROM geo.zone_members WHERE zone_id=$1', [narrowId]);
      expect(narrowMembers.rows.map((r: { person_id: string }) => r.person_id).sort()).toEqual([aId, bId].sort());
      const zones = await get('/api/v1/zones');
      expect(zones.statusCode).toBe(200);
      const zoneItem = zones.json().items.find((z: { id: string }) => z.id === zoneId);
      expect(zoneItem.membersCount).toBe(1);
      expect(zoneItem.manualCount).toBe(1);
      expect(zoneItem.passesInside).toBe(1);
      const containing = await get('/api/v1/zones/containing?lat=22.4&lon=-79.95');
      expect(containing.statusCode).toBe(200);
      expect(containing.json().items.find((z: { id: string }) => z.id === zoneId).membersCount).toBe(1);
      const zonePasses = await get(`/api/v1/zones/${zoneId}/passes`);
      expect(zonePasses.statusCode).toBe(200);
      expect(zonePasses.json().items.map((p: { id: string }) => p.id)).toEqual([passB.json().id]);
      const zonePersons = await get(`/api/v1/zones/${zoneId}/persons`);
      expect(zonePersons.statusCode).toBe(200);
      expect(zonePersons.json().items.map((p: { id: string }) => p.id)).toEqual([bId]);
      const readonlyHeaders = auth(h.tokens.readonly!);
      const readonlyZones = await h.app.inject({ method: 'GET', url: '/api/v1/zones', headers: readonlyHeaders });
      expect(readonlyZones.statusCode).toBe(200);
      const masked = readonlyZones.json().items.find((z: { id: string }) => z.id === zoneId);
      expect(masked.membersCount).toBeNull();
      expect(masked.manualCount).toBeNull();
      expect(masked.passesInside).toBeNull();
      expect(masked.personnelCount).toBeNull();
      const deniedDetail = await h.app.inject({ method: 'GET', url: `/api/v1/zones/${zoneId}/persons`, headers: readonlyHeaders });
      expect(deniedDetail.statusCode).toBe(403);
      const deniedRecompute = await h.app.inject({ method: 'POST',
        url: `/api/v1/zones/${narrowId}/recompute`, headers: readonlyHeaders });
      expect(deniedRecompute.statusCode).toBe(403);
      const groups = await get('/api/v1/groups');
      expect(groups.statusCode).toBe(200);
      const named = groups.json().items.find((g: { code: string }) => g.code === code);
      expect(named.activeMembers).toBe(1);
      const map = await get(`/api/v1/maps/points?bbox=-80,22.3,-79.8,22.5&zoom=16&groups=${code}`);
      expect(map.statusCode).toBe(200);
      expect(map.json().mode).toBe('points');
      expect(map.json().items.map((p: { id: string }) => p.id)).toEqual([bId]);
      const exported = await get(`/api/v1/exports/persons.csv?groups=${code}`);
      expect(exported.statusCode).toBe(200);
      expect(exported.body).not.toContain('ORI-001');
      expect(exported.body).toContain('ORI-002');
      const nearby = await get(`/api/v1/persons/${bId}/nearby?radius=500&groups=${code}`);
      expect(nearby.statusCode).toBe(200);
      expect(nearby.json().items).toHaveLength(0);
      const suggestions = await h.app.inject({ method: 'POST', url: '/api/v1/persons/duplicate-suggestions',
        headers, payload: { givenNames: 'Unicornio', familyNames: 'Ficticia' } });
      expect(suggestions.statusCode).toBe(200);
      expect(suggestions.json().items.map((p: { id: string }) => p.id)).not.toContain(aId);
      const batch = await h.app.inject({ method: 'POST', url: '/api/v1/persons/batch-preview',
        headers, payload: { ids: [aId], active: false } });
      expect(batch.statusCode).toBe(409);
      const update = await h.app.inject({ method: 'POST', url: '/api/v1/imports/persons?group=B&dryRun=false',
        headers: { ...headers, 'content-type': 'text/csv' },
        payload: 'code,given_names,family_names,data_source\nORI-001,Cambio,Ficticio,ensayo' });
      expect(update.statusCode).toBe(409);
      const original = await h.db.query('SELECT given_names FROM directory.persons WHERE id=$1', [aId]);
      expect(original.rows[0].given_names).toBe('Unicornio');
    } finally { groupA.readPermission = old; }
  });
});
