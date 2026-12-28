import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { auth, integrationEnabled, setupHarness, teardown, type Harness } from './helpers.js';

describe.skipIf(!integrationEnabled)('privacidad de ubicación en pases', () => {
  let h: Harness;
  let personId = '';
  let passId = '';
  let hiddenPassId = '';
  let zoneId = '';
  beforeAll(async () => {
    h = await setupHarness();
    const headers = auth(h.tokens.admin!);
    const zone = await h.app.inject({ method: 'POST', url: '/api/v1/zones', headers,
      payload: { name: 'Zona ficticia', geometry: { kind: 'circle', lat: 22.4, lon: -79.95, radiusM: 100 } } });
    expect(zone.statusCode).toBe(201);
    zoneId = zone.json().id as string;
    const create = async (code: string, visibility: string) => {
      const person = await h.app.inject({ method: 'POST', url: '/api/v1/persons', headers, payload: {
        code, givenNames: 'Nombre', familyNames: 'Ficticio', groups: ['A'], visibility,
        phone: '555 01234', dataSource: 'ensayo', consentStatus: 'not_required',
        location: { lat: 22.4, lon: -79.95, coordSource: 'map_pick', precisionLevel: 'high',
          addressGranularity: 'street', addressText: 'Calle ficticia 1' },
      } });
      expect(person.statusCode).toBe(201);
      const id = person.json().id as string;
      const inmate = await h.app.inject({ method: 'POST', url: `/api/v1/persons/${id}/inmate`, headers,
        payload: { notes: 'Domicilio ficticio', facility: 'Prueba' } });
      expect(inmate.statusCode).toBe(201);
      const pass = await h.app.inject({ method: 'POST', url: '/api/v1/passes', headers, payload: {
        personId: id, passTypeId: 1, authorizedZoneId: zoneId,
        authorizedAddress: 'Dirección ficticia', notes: 'Nota ficticia sensible',
        startsAt: new Date(Date.now() - 60_000).toISOString(), endsAt: new Date(Date.now() + 86_400_000).toISOString(),
      } });
      expect(pass.statusCode).toBe(201);
      return { id, pass: pass.json().id as string };
    };
    const visible = await create('PPRIV-001', 'normal');
    const hidden = await create('PPRIV-002', 'restricted');
    personId = visible.id;
    passId = visible.pass;
    hiddenPassId = hidden.pass;
  });
  afterAll(async () => teardown(h));

  it('oculta coordenadas, dirección, teléfono, zona y texto libre sin permiso exacto', async () => {
    const get = (token: string, url: string) => h.app.inject({ method: 'GET', url, headers: auth(token) });
    const consultant = h.tokens.consultant!;
    const detail = await get(consultant, `/api/v1/passes/${passId}`);
    expect(detail.statusCode).toBe(200);
    for (const key of ['lat', 'lon', 'address_text', 'authorizedAddress', 'authorizedZoneId', 'authorizedZoneName', 'notes']) {
      expect(detail.json()[key]).toBeNull();
    }
    expect((await get(consultant, `/api/v1/passes/${hiddenPassId}`)).statusCode).toBe(404);
    const list = await get(consultant, '/api/v1/passes?state=all');
    expect(list.statusCode).toBe(200);
    expect(list.json().items).toHaveLength(1);
    for (const key of ['phone', 'authorizedAddress', 'authorizedZoneId', 'authorizedZoneName', 'notes']) {
      expect(list.json().items[0][key]).toBeNull();
    }
    expect((await get(consultant, `/api/v1/passes?zoneId=${zoneId}`)).statusCode).toBe(403);
    const byPerson = await get(consultant, `/api/v1/persons/${personId}/passes`);
    expect(byPerson.statusCode).toBe(200);
    expect(byPerson.json().inmate.notes).toBeNull();
    expect(byPerson.json().passes[0].lat).toBeNull();
    expect(byPerson.json().passes[0].authorizedAddress).toBeNull();
    const adminDetail = await get(h.tokens.admin!, `/api/v1/passes/${passId}`);
    expect(adminDetail.statusCode).toBe(200);
    expect(adminDetail.json().lat).toBeCloseTo(22.4, 6);
    expect(adminDetail.json().authorizedAddress).toBe('Dirección ficticia');
  });

  it('los recuentos por tipo solo incluyen los pases visibles', async () => {
    const getTypes = (token: string) => h.app.inject({ method: 'GET', url: '/api/v1/passes/types', headers: auth(token) });
    const consultant = await getTypes(h.tokens.consultant!);
    expect(consultant.statusCode).toBe(200);
    expect(consultant.json().items.find((x: { id: number }) => x.id === 1).passCount).toBe(1);
    const admin = await getTypes(h.tokens.admin!);
    expect(admin.statusCode).toBe(200);
    expect(admin.json().items.find((x: { id: number }) => x.id === 1).passCount).toBe(2);
  });
});
