import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { auth, integrationEnabled, setupHarness, teardown, type Harness } from './helpers.js';

describe.skipIf(!integrationEnabled)('escritura de fichas y visibilidad', () => {
  let h: Harness;
  beforeAll(async () => { h = await setupHarness(); });
  afterAll(async () => teardown(h));

  it('impide crear o convertir a restringida una ficha que el operador no puede consultar', async () => {
    const payload = { code: 'VIS-001', givenNames: 'Persona', familyNames: 'Ficticia', groups: ['A'],
      dataSource: 'prueba', consentStatus: 'not_required' };
    const post = (body: Record<string, unknown>) => h.app.inject({ method: 'POST', url: '/api/v1/persons',
      headers: auth(h.tokens.operator!), payload: body });
    const denied = await post({ ...payload, visibility: 'restricted' });
    expect(denied.statusCode).toBe(403);
    const count = await h.db.query("SELECT count(*)::int AS n FROM directory.persons WHERE code='VIS-001'");
    expect(count.rows[0].n).toBe(0);
    const created = await post(payload);
    expect(created.statusCode).toBe(201);
    const edit = await h.app.inject({ method: 'PATCH', url: `/api/v1/persons/${created.json().id}`,
      headers: auth(h.tokens.operator!), payload: { visibility: 'restricted' } });
    expect(edit.statusCode).toBe(403);
    const row = await h.db.query("SELECT visibility FROM directory.persons WHERE code='VIS-001'");
    expect(row.rows[0].visibility).toBe('normal');
  });

  it('al editar un campo conserva visibilidad y consentimiento no enviados', async () => {
    const create = await h.app.inject({ method: 'POST', url: '/api/v1/persons', headers: auth(h.tokens.admin!),
      payload: { code: 'VIS-003', givenNames: 'Persona', familyNames: 'Ficticia', groups: ['A'],
        dataSource: 'prueba', visibility: 'restricted', consentStatus: 'not_required' } });
    expect(create.statusCode).toBe(201);
    const edit = await h.app.inject({ method: 'PATCH', url: `/api/v1/persons/${create.json().id}`,
      headers: auth(h.tokens.admin!), payload: { familyNames: 'Otra' } });
    expect(edit.statusCode).toBe(200);
    expect(edit.json().visibility).toBe('restricted');
    expect(edit.json().consentStatus).toBe('not_required');
  });

  it('no asigna grupos que el gestor ya no está autorizado a consultar', async () => {
    const created = await h.app.inject({ method: 'POST', url: '/api/v1/persons', headers: auth(h.tokens.admin!),
      payload: { code: 'VIS-002', givenNames: 'Persona', familyNames: 'Prueba', groups: ['A'],
        dataSource: 'prueba', consentStatus: 'not_required' } });
    expect(created.statusCode).toBe(201);
    const b = h.app.ctx.groups.find((g) => g.code === 'B')!;
    const previous = b.readPermission;
    try {
      b.readPermission = 'grupo.de.prueba.no.autorizado';
      const res = await h.app.inject({ method: 'PUT', url: `/api/v1/persons/${created.json().id}/groups`,
        headers: auth(h.tokens.admin!), payload: { groups: ['A', 'B'] } });
      expect(res.statusCode).toBe(403);
      const members = await h.db.query(`SELECT g.code FROM directory.person_memberships m
        JOIN directory.person_groups g ON g.id=m.group_id WHERE m.person_id=$1 ORDER BY g.code`, [created.json().id]);
      expect(members.rows.map((r) => r.code)).toEqual(['A']);
    } finally { b.readPermission = previous; }
  });
});
