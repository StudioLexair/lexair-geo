import { afterAll, beforeAll, describe, expect, it } from 'vitest';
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
});
