import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { auth, integrationEnabled, setupHarness, teardown, type Harness } from './helpers.js';

describe.skipIf(!integrationEnabled)('privacidad de residencias y cercanía del personal', () => {
  let h: Harness;
  let staffId = '';
  let zoneId = '';
  let personA = '';
  let personB = '';
  let restricted = '';
  beforeAll(async () => {
    h = await setupHarness();
    const headers = auth(h.tokens.admin!);
    const zone = await h.app.inject({ method: 'POST', url: '/api/v1/zones', headers,
      payload: { name: 'Zona ficticia de prueba', geometry: { kind: 'circle', lat: 22.4, lon: -79.95, radiusM: 100 } } });
    expect(zone.statusCode).toBe(201);
    zoneId = zone.json().id as string;
    const staff = await h.app.inject({ method: 'POST', url: '/api/v1/personnel', headers,
      payload: { fullName: 'Personal Ficticio', rank: 'Teniente', phone: '555 01234',
        addressText: 'Calle ficticia', roleNote: 'Otra dirección ficticia', zoneId } });
    expect(staff.statusCode).toBe(201);
    staffId = staff.json().id as string;
    const located = await h.app.inject({ method: 'PUT', url: `/api/v1/personnel/${staffId}/location`, headers,
      payload: { lat: 22.4, lon: -79.95 } });
    expect(located.statusCode).toBe(200);
    const create = async (code: string, group: string, visibility: string) => {
      const result = await h.app.inject({ method: 'POST', url: '/api/v1/persons', headers, payload: {
        code, givenNames: 'Persona', familyNames: 'Ficticia', groups: [group], visibility,
        dataSource: 'ensayo', consentStatus: 'not_required',
        location: { lat: 22.4, lon: -79.95, coordSource: 'map_pick', precisionLevel: 'high', addressGranularity: 'street' },
      } });
      expect(result.statusCode).toBe(201);
      return result.json().id as string;
    };
    personA = await create('PNPR-001', 'A', 'normal');
    personB = await create('PNPR-002', 'B', 'normal');
    restricted = await create('PNPR-003', 'A', 'restricted');
  });
  afterAll(async () => teardown(h));

  it('sin permiso exacto no revela coordenadas mediante áreas o distancias', async () => {
    const headers = auth(h.tokens.consultant!);
    const detail = await h.app.inject({ method: 'GET', url: `/api/v1/personnel/${staffId}`, headers });
    expect(detail.statusCode).toBe(200);
    expect(detail.json().phone).toBe('555 01234');
    expect(detail.json().addressText).toBeNull();
    expect(detail.json().roleNote).toBeNull();
    expect(detail.json().location.lat).toBeNull();
    expect(detail.json().location.lon).toBeNull();
    for (const url of [
      '/api/v1/personnel?bbox=-80,22.3,-79.8,22.5',
      '/api/v1/personnel/near?lat=22.4&lon=-79.95&radius=500',
      `/api/v1/persons/${personA}/nearby-personnel?radius=500`,
      `/api/v1/zones/${zoneId}/personnel`,
    ]) {
      const res = await h.app.inject({ method: 'GET', url, headers });
      expect(res.statusCode).toBe(403);
    }
  });

  it('la cercanía de una persona exige permiso para su origen y visibilidad', async () => {
    const headers = auth(h.tokens.operator!);
    const groupB = h.app.ctx.groups.find((g) => g.code === 'B')!;
    const original = groupB.readPermission;
    try {
      groupB.readPermission = 'permiso.ficticio.no.concedido';
      const near = (id: string) => h.app.inject({ method: 'GET',
        url: `/api/v1/persons/${id}/nearby-personnel?radius=500`, headers });
      const visible = await near(personA);
      expect(visible.statusCode).toBe(200);
      expect(visible.json().items.map((p: { id: string }) => p.id)).toContain(staffId);
      const otherGroup = await near(personB);
      expect(otherGroup.statusCode).toBe(200);
      expect(otherGroup.json().items).toHaveLength(0);
      const hidden = await near(restricted);
      expect(hidden.statusCode).toBe(200);
      expect(hidden.json().items).toHaveLength(0);
    } finally {
      groupB.readPermission = original;
    }
  });
});
