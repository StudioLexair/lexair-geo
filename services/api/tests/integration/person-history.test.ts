import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { invalidateAllSessions } from '../../src/plugins/auth.js';
import { auth, integrationEnabled, setupHarness, teardown, type Harness } from './helpers.js';

describe.skipIf(!integrationEnabled)('historial limitado de una ficha', () => {
  let h: Harness;
  beforeAll(async () => { h = await setupHarness(); });
  afterAll(async () => teardown(h));

  it('muestra acciones y campos editados sin valores ni detalles libres; exige permisos', async () => {
    const created = await h.app.inject({ method: 'POST', url: '/api/v1/persons', headers: auth(h.tokens.admin!),
      payload: { code: 'HIST-001', givenNames: 'Ficha', familyNames: 'Ficticia', groups: ['A'],
        dataSource: 'prueba', consentStatus: 'not_required' } });
    expect(created.statusCode).toBe(201);
    const id = created.json().id as string;
    const edit = await h.app.inject({ method: 'PATCH', url: `/api/v1/persons/${id}`, headers: auth(h.tokens.admin!),
      payload: { familyNames: 'Editada', notes: 'texto privado ficticio' } });
    expect(edit.statusCode).toBe(200);
    expect(edit.json().consentStatus).toBe('not_required');
    expect(edit.json().visibility).toBe('normal');
    const get = (token: string) => h.app.inject({ method: 'GET', url: `/api/v1/persons/${id}/history`, headers: auth(token) });
    const forbidden = await get(h.tokens.readonly!);
    expect(forbidden.statusCode).toBe(403);
    const res = await get(h.tokens.admin!);
    expect(res.statusCode).toBe(200);
    expect(res.body).not.toContain('texto privado ficticio');
    expect(res.body).not.toContain('Editada');
    expect(res.json().items).toEqual(expect.arrayContaining([
      expect.objectContaining({ action: 'person.create', actor: 't_admin' }),
      expect.objectContaining({ action: 'person.update', actor: 't_admin', fields: ['familyNames', 'notes'] }),
    ]));
    expect(Object.keys(res.json().items[0]).sort()).toEqual(['action', 'actor', 'fields', 'occurredAt']);
    const groupA = h.app.ctx.groups.find((g) => g.code === 'A')!;
    const oldPermission = groupA.readPermission;
    try {
      // Simula pérdida de acceso al grupo sin alterar roles persistentes.
      groupA.readPermission = 'grupo.de.prueba.no.autorizado';
      expect((await get(h.tokens.admin!)).statusCode).toBe(404);
    } finally {
      groupA.readPermission = oldPermission;
    }
    const missing = await h.app.inject({ method: 'GET', url: '/api/v1/persons/00000000-0000-4000-8000-000000000099/history', headers: auth(h.tokens.admin!) });
    expect(missing.statusCode).toBe(404);
  });

  it('pagina auditoría existente, protege eventos de ubicación y no muestra detalles privados', async () => {
    const created = await h.app.inject({ method: 'POST', url: '/api/v1/persons', headers: auth(h.tokens.admin!),
      payload: { code: 'HIST-002', givenNames: 'Ficha', familyNames: 'Paginada', groups: ['A'],
        dataSource: 'prueba', consentStatus: 'not_required' } });
    expect(created.statusCode).toBe(201);
    const id = created.json().id as string;
    await h.db.query(`INSERT INTO audit.audit_logs (actor_username, action, entity_type, entity_id, details)
      SELECT 'actor-' || n, 'person.update', 'person', $1, '{"fields":["givenNames","notes"]}'::jsonb
      FROM generate_series(1,105) n`, [id]);
    const location = await h.app.inject({ method: 'PUT', url: `/api/v1/persons/${id}/location`,
      headers: auth(h.tokens.admin!), payload: { lat: 22.4, lon: -79.95, coordSource: 'synthetic',
        precisionLevel: 'approximate', addressGranularity: 'street', addressText: 'dirección ficticia privada' } });
    expect(location.statusCode).toBe(200);
    const get = (query = '') => h.app.inject({ method: 'GET', url: `/api/v1/persons/${id}/history${query}`,
      headers: auth(h.tokens.admin!) });
    const first = await get();
    expect(first.statusCode).toBe(200);
    expect(first.json().items).toHaveLength(100);
    expect(first.json().items.some((x: { action: string }) => x.action === 'location.set')).toBe(true);
    expect(first.body).not.toContain('dirección ficticia privada');
    expect(first.body).not.toContain('-79.95');
    const cursor = first.json().nextBeforeId as string;
    expect(cursor).toMatch(/^[0-9]+$/);
    const second = await get(`?beforeId=${cursor}`);
    expect(second.statusCode).toBe(200);
    expect(second.json().items).toHaveLength(7);
    expect(second.json().nextBeforeId).toBeNull();
    expect((await get('?beforeId=invalid')).statusCode).toBe(400);

    // La auditoría sin permiso de ubicación no revela eventos de ubicación ni
    // siquiera los nombres de campos personales protegidos por dicho permiso.
    await h.db.query(`DELETE FROM security.role_permissions WHERE role_id=(SELECT id FROM security.roles WHERE code='admin')
      AND permission_code IN ('locations.exact.read', 'locations.verify')`);
    invalidateAllSessions();
    try {
      const limited = await get();
      expect(limited.statusCode).toBe(200);
      expect(limited.json().items.some((x: { action: string }) => x.action.startsWith('location.'))).toBe(false);
      expect(limited.body).not.toContain('notes');
      expect(limited.body).toContain('givenNames');
    } finally {
      await h.db.query(`INSERT INTO security.role_permissions (role_id, permission_code)
        SELECT r.id, p.code FROM security.roles r CROSS JOIN security.permissions p
         WHERE r.code='admin' AND p.code IN ('locations.exact.read', 'locations.verify') ON CONFLICT DO NOTHING`);
      invalidateAllSessions();
    }
  });

});
