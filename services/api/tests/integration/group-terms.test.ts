import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { auth, integrationEnabled, setupHarness, teardown, type Harness } from './helpers.js';

describe.skipIf(!integrationEnabled)('personalizar nombres genéricos', () => {
  let h: Harness;
  beforeAll(async () => {
    h = await setupHarness();
    await h.db.query("DELETE FROM catalog.system_settings WHERE key='ui.group_terms'");
    h.app.ctx.settings.invalidate();
  });
  afterAll(async () => {
    await h.db.query("DELETE FROM catalog.system_settings WHERE key='ui.group_terms'");
    h.app.ctx.settings.invalidate();
    await teardown(h);
  });

  it('solo un administrador cambia los términos; permisos y grupos se conservan', async () => {
    const me = (token: string) => h.app.inject({ method: 'GET', url: '/api/v1/auth/me', headers: auth(token) });
    const put = (token: string, value: unknown) => h.app.inject({ method: 'PUT',
      url: '/api/v1/admin/settings/ui.group_terms', headers: auth(token), payload: { value } });
    const created = await h.app.inject({ method: 'POST', url: '/api/v1/persons', headers: auth(h.tokens.superadmin!),
      payload: { code: 'TERMS-001', givenNames: 'Caso', familyNames: 'Ficticio', groups: ['A'],
        dataSource: 'prueba', consentStatus: 'not_required' } });
    expect(created.statusCode).toBe(201);
    const memberships = () => h.db.query(`SELECT m.person_id, g.code, g.read_permission
      FROM directory.person_memberships m JOIN directory.person_groups g ON g.id=m.group_id
      WHERE m.person_id=$1 ORDER BY g.code`, [created.json().id]);
    const savedMemberships = (await memberships()).rows;
    const before = (await me(h.tokens.readonly!)).json();
    expect(before.groupTerms).toEqual({ singular: 'Grupo', plural: 'Grupos' });
    expect((await put(h.tokens.readonly!, { singular: 'Equipo', plural: 'Equipos' })).statusCode).toBe(403);
    expect((await put(h.tokens.superadmin!, { singular: ' ', plural: 'Equipos' })).statusCode).toBe(400);
    expect((await put(h.tokens.superadmin!, { singular: 'Equipo', plural: 'Equipos' })).statusCode).toBe(200);
    const after = (await me(h.tokens.readonly!)).json();
    expect(after.groupTerms).toEqual({ singular: 'Equipo', plural: 'Equipos' });
    expect(after.groups).toEqual(before.groups);
    expect(after.permissions).toEqual(before.permissions);
    expect((await memberships()).rows).toEqual(savedMemberships);
    const audit = await h.db.query("SELECT count(*)::int AS n FROM audit.audit_logs WHERE action='settings.update' AND entity_id='ui.group_terms'");
    expect(audit.rows[0].n).toBe(1);
  });
});
