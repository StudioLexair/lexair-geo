import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { auth, integrationEnabled, setupHarness, teardown, type Harness } from './helpers.js';
import { invalidateAllSessions } from '../../src/plugins/auth.js';

describe.skipIf(!integrationEnabled)('visibilidad al escribir fichas de interno y pases', () => {
  let h: Harness;
  let hadPermission = false;
  beforeAll(async () => {
    h = await setupHarness();
    const previous = await h.db.query(`SELECT 1 FROM security.role_permissions
      WHERE role_id=(SELECT id FROM security.roles WHERE code='operator') AND permission_code='passes.write'`);
    hadPermission = (previous.rowCount ?? 0) > 0;
    await h.db.query(`INSERT INTO security.role_permissions (role_id, permission_code)
      SELECT id, 'passes.write' FROM security.roles WHERE code='operator' ON CONFLICT DO NOTHING`);
    invalidateAllSessions();
  });
  afterAll(async () => {
    if (h && !hadPermission) await h.db.query(`DELETE FROM security.role_permissions
      WHERE role_id=(SELECT id FROM security.roles WHERE code='operator') AND permission_code='passes.write'`);
    invalidateAllSessions();
    await teardown(h);
  });

  it('rechaza escritura fuera del grupo de origen y en fichas restringidas', async () => {
    const admin = auth(h.tokens.admin!);
    const operator = auth(h.tokens.operator!);
    const send = (method: 'POST' | 'PATCH', url: string, payload: Record<string, unknown>, headers = admin) =>
      h.app.inject({ method, url, headers, payload });
    const named = await send('POST', '/api/v1/groups', { name: 'Cohorte ficticia' });
    expect(named.statusCode).toBe(201);
    const code = named.json().code as string;
    const makePerson = async (personCode: string, groups: string[], visibility = 'normal') => {
      const result = await send('POST', '/api/v1/persons', {
        code: personCode, givenNames: 'Nombre', familyNames: 'Ficticio', groups, visibility,
        dataSource: 'ensayo', consentStatus: 'not_required',
      });
      expect(result.statusCode).toBe(201);
      const id = result.json().id as string;
      const inmate = await send('POST', `/api/v1/persons/${id}/inmate`, { facility: 'Instalación ficticia' });
      expect(inmate.statusCode).toBe(201);
      const pass = await send('POST', '/api/v1/passes', { personId: id,
        startsAt: '2030-01-01T00:00:00.000Z', endsAt: '2030-01-02T00:00:00.000Z' });
      expect(pass.statusCode).toBe(201);
      return { id, pass: pass.json().id as string };
    };
    const aPerson = await makePerson('SEC-PA', ['A', code]);
    const bPerson = await makePerson('SEC-PB', ['B']);
    const restricted = await makePerson('SEC-PR', ['A'], 'restricted');
    const a = h.app.ctx.groups.find((g) => g.code === 'A')!;
    const b = h.app.ctx.groups.find((g) => g.code === 'B')!;
    const originalA = a.readPermission;
    const originalB = b.readPermission;
    const passBody = (personId: string) => ({ personId,
      startsAt: '2030-03-01T00:00:00.000Z', endsAt: '2030-03-02T00:00:00.000Z' });
    try {
      // El operador tiene solo origen A; conocer el UUID de B no permite escribir.
      b.readPermission = 'prueba.denegada';
      const denied = [
        await send('POST', `/api/v1/persons/${bPerson.id}/inmate`, { notes: 'No autorizada' }, operator),
        await send('POST', '/api/v1/passes', passBody(bPerson.id), operator),
        await send('PATCH', `/api/v1/passes/${bPerson.pass}`, { notes: 'No autorizada' }, operator),
        await send('POST', `/api/v1/passes/${bPerson.pass}/return`, {}, operator),
        await send('POST', `/api/v1/passes/${bPerson.pass}/cancel`, {}, operator),
        await send('POST', `/api/v1/persons/${restricted.id}/inmate`, { notes: 'No autorizada' }, operator),
        await send('POST', '/api/v1/passes', passBody(restricted.id), operator),
        await send('PATCH', `/api/v1/passes/${restricted.pass}`, { notes: 'No autorizada' }, operator),
      ];
      expect(denied.map((r) => r.statusCode)).toEqual(Array(8).fill(404));
      expect((await send('PATCH', `/api/v1/passes/${aPerson.pass}`, { notes: 'Autorizada' }, operator)).statusCode).toBe(200);
      // Una clasificación que hereda B no debe habilitar la escritura de una ficha solo A.
      b.readPermission = originalB;
      a.readPermission = 'prueba.denegada';
      expect((await send('PATCH', `/api/v1/passes/${aPerson.pass}`, { notes: 'No autorizada' }, operator)).statusCode).toBe(404);
      const saved = await h.db.query('SELECT notes, returned_at, cancelled_at FROM directory.passes WHERE id=$1', [bPerson.pass]);
      expect(saved.rows[0]).toEqual({ notes: null, returned_at: null, cancelled_at: null });
      const count = await h.db.query('SELECT count(*)::int AS n FROM directory.passes WHERE person_id=$1', [bPerson.id]);
      expect(count.rows[0].n).toBe(1);
    } finally { a.readPermission = originalA; b.readPermission = originalB; }
  });
});
