import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { auth, integrationEnabled, setupHarness, teardown, type Harness } from './helpers.js';

describe.skipIf(!integrationEnabled)('cambio concurrente de origen y escrituras', () => {
  let h: Harness;
  beforeAll(async () => { h = await setupHarness(); });
  afterAll(async () => teardown(h));

  for (const kind of ['ficha', 'ubicación'] as const) {
    it(`rechaza escritura de ${kind} si la ficha deja de ser visible mientras espera el bloqueo`, async () => {
      const create = await h.app.inject({ method: 'POST', url: '/api/v1/persons', headers: auth(h.tokens.admin!),
        payload: { code: kind === 'ficha' ? 'RACE-001' : 'RACE-002', givenNames: 'Original', familyNames: 'Ficticia',
          groups: ['A'], dataSource: 'ensayo', consentStatus: 'not_required',
          location: { lat: 22.4, lon: -79.95, coordSource: 'map_pick', precisionLevel: 'high', addressGranularity: 'street' } } });
      expect(create.statusCode).toBe(201);
      const id = create.json().id as string;
      const groupB = h.app.ctx.groups.find((g) => g.code === 'B')!;
      const original = groupB.readPermission;
      groupB.readPermission = 'permiso.ficticio.no.concedido';
      const holder = await h.db.connect();
      let waited = false;
      try {
        await holder.query('BEGIN');
        await holder.query('SELECT id FROM directory.persons WHERE id=$1 FOR UPDATE', [id]);
        const pending = kind === 'ficha'
          ? h.app.inject({ method: 'PATCH', url: `/api/v1/persons/${id}`, headers: auth(h.tokens.operator!),
            payload: { givenNames: 'Cambio' } })
          : h.app.inject({ method: 'PUT', url: `/api/v1/persons/${id}/location`, headers: auth(h.tokens.operator!),
            payload: { lat: 22.41, lon: -79.95, coordSource: 'map_pick', precisionLevel: 'high', addressGranularity: 'street' } });
        for (let attempt = 0; attempt < 100; attempt += 1) {
          const check = await h.db.query<{ n: number }>(`SELECT count(*)::int AS n FROM pg_stat_activity
            WHERE wait_event_type='Lock' AND query LIKE 'SELECT visibility, is_active FROM directory.persons WHERE id = % FOR UPDATE%'`);
          if (check.rows[0]!.n > 0) { waited = true; break; }
          await new Promise((resolve) => setTimeout(resolve, 20));
        }
        await holder.query('DELETE FROM directory.person_memberships WHERE person_id=$1', [id]);
        await holder.query(`INSERT INTO directory.person_memberships (person_id, group_id, source)
          SELECT $1,id,'manual' FROM directory.person_groups WHERE code='B'`, [id]);
        await holder.query('COMMIT');
        const res = await pending;
        expect(waited).toBe(true);
        expect(res.statusCode).toBe(404);
        const check = await h.db.query<{ given_names: string; lat: number }>(`SELECT p.given_names,
          ST_Y(l.geom::geometry) AS lat FROM directory.persons p
          JOIN geo.person_locations l ON l.person_id=p.id WHERE p.id=$1`, [id]);
        expect(check.rows[0]!.given_names).toBe('Original');
        expect(check.rows[0]!.lat).toBeCloseTo(22.4, 6);
      } finally {
        await holder.query('ROLLBACK').catch(() => undefined);
        holder.release();
        groupB.readPermission = original;
      }
    });
  }
  it('el recálculo no asigna una ficha que pierde el origen autorizado mientras espera', async () => {
    const headers = auth(h.tokens.admin!);
    const person = await h.app.inject({ method: 'POST', url: '/api/v1/persons', headers, payload: {
      code: 'RACE-003', givenNames: 'Zona', familyNames: 'Ficticia', groups: ['A'],
      dataSource: 'ensayo', consentStatus: 'not_required',
      location: { lat: 22.5, lon: -79.95, coordSource: 'map_pick', precisionLevel: 'high', addressGranularity: 'street' },
    } });
    expect(person.statusCode).toBe(201);
    const id = person.json().id as string;
    const zone = await h.app.inject({ method: 'POST', url: '/api/v1/zones', headers,
      payload: { name: 'Zona concurrente ficticia', geometry: { kind: 'circle', lat: 22.5, lon: -79.95, radiusM: 10 } } });
    expect(zone.statusCode).toBe(201);
    const zoneId = zone.json().id as string;
    const groupB = h.app.ctx.groups.find((g) => g.code === 'B')!;
    const original = groupB.readPermission;
    groupB.readPermission = 'permiso.ficticio.no.concedido';
    const holder = await h.db.connect();
    let waited = false;
    try {
      await holder.query('BEGIN');
      await holder.query('SELECT id FROM directory.persons WHERE id=$1 FOR UPDATE', [id]);
      const pending = h.app.inject({ method: 'POST', url: `/api/v1/zones/${zoneId}/recompute`,
        headers: auth(h.tokens.operator!) });
      for (let attempt = 0; attempt < 100; attempt += 1) {
        const check = await h.db.query<{ n: number }>(`SELECT count(*)::int AS n FROM pg_stat_activity
          WHERE wait_event_type='Lock' AND query LIKE 'SELECT p.id FROM directory.persons p%'`);
        if (check.rows[0]!.n > 0) { waited = true; break; }
        await new Promise((resolve) => setTimeout(resolve, 20));
      }
      await holder.query('DELETE FROM directory.person_memberships WHERE person_id=$1', [id]);
      await holder.query(`INSERT INTO directory.person_memberships (person_id, group_id, source)
        SELECT $1,id,'manual' FROM directory.person_groups WHERE code='B'`, [id]);
      await holder.query('COMMIT');
      const res = await pending;
      expect(waited).toBe(true);
      expect([200, 409]).toContain(res.statusCode);
      const members = await h.db.query('SELECT 1 FROM geo.zone_members WHERE zone_id=$1 AND person_id=$2', [zoneId, id]);
      expect(members.rowCount).toBe(0);
    } finally {
      await holder.query('ROLLBACK').catch(() => undefined);
      holder.release();
      groupB.readPermission = original;
    }
  });

});
