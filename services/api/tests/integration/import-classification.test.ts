import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { invalidateAllSessions } from '../../src/plugins/auth.js';
import { auth, integrationEnabled, setupHarness, teardown, type Harness } from './helpers.js';

describe.skipIf(!integrationEnabled)('importación con grupo adicional', () => {
  let h: Harness;
  let extra = '';
  let original: string[] = [];
  const changes = ['groups.a.read', 'groups.manage', 'imports.run', 'passes.write'];
  const xml = readFileSync(fileURLToPath(new URL('./fixtures/reclusos_ejemplo.xml', import.meta.url)), 'utf8');
  const csvBody = (code: string) => `code,given_names,family_names,data_source\n${code},Persona,Ficticia,prueba`;
  const csv = (token: string, query: string, body = csvBody('CLAS-001')) => h.app.inject({
    method: 'POST', url: `/api/v1/imports/persons?${query}`,
    headers: { ...auth(token), 'content-type': 'text/csv' }, payload: body,
  });
  const postXml = (token: string, query: string) => h.app.inject({
    method: 'POST', url: `/api/v1/imports/reclusos-xml?${query}`,
    headers: { ...auth(token), 'content-type': 'application/xml' }, payload: xml,
  });
  async function codesFor(code: string): Promise<string[]> {
    const { rows } = await h.db.query<{ code: string }>(`SELECT g.code FROM directory.persons p
      JOIN directory.person_memberships m ON m.person_id=p.id
      JOIN directory.person_groups g ON g.id=m.group_id WHERE p.code=$1 ORDER BY g.code`, [code]);
    return rows.map((r) => r.code);
  }
  beforeAll(async () => {
    h = await setupHarness();
    const created = await h.app.inject({ method: 'POST', url: '/api/v1/groups',
      headers: auth(h.tokens.superadmin!), payload: { name: 'Clasificación ficticia' } });
    expect(created.statusCode).toBe(201);
    extra = created.json().code as string;
    const result = await h.db.query<{ permission_code: string }>(`SELECT permission_code FROM security.role_permissions
      WHERE role_id=(SELECT id FROM security.roles WHERE code='operator') AND permission_code=ANY($1::text[])`, [changes]);
    original = result.rows.map((r) => r.permission_code);
    await h.db.query(`DELETE FROM security.role_permissions WHERE role_id=(SELECT id FROM security.roles WHERE code='operator')
      AND permission_code='groups.a.read'`);
    await h.db.query(`INSERT INTO security.role_permissions (role_id, permission_code)
      SELECT r.id, p.code FROM security.roles r CROSS JOIN security.permissions p WHERE r.code='operator'
      AND p.code IN ('groups.manage','imports.run','passes.write') ON CONFLICT DO NOTHING`);
    invalidateAllSessions();
  });
  afterAll(async () => {
    if (h) {
      await h.db.query(`DELETE FROM security.role_permissions WHERE role_id=(SELECT id FROM security.roles WHERE code='operator')
        AND permission_code=ANY($1::text[])`, [changes]);
      await h.db.query(`INSERT INTO security.role_permissions (role_id, permission_code)
        SELECT r.id, p.code FROM security.roles r CROSS JOIN security.permissions p
        WHERE r.code='operator' AND p.code=ANY($1::text[]) ON CONFLICT DO NOTHING`, [original]);
      invalidateAllSessions();
    }
    await teardown(h);
  });

  it('CSV: añade origen y clasificación, permite reimportar sin duplicar y audita ambos', async () => {
    const q = `group=A&classification=${extra}&dryRun=false`;
    const res = await csv(h.tokens.superadmin!, q);
    expect(res.statusCode).toBe(201);
    expect(res.json().okRows).toBe(1);
    expect(res.json()).toMatchObject({ targetGroup: 'A', classification: extra });
    expect(await codesFor('CLAS-001')).toEqual(['A', extra].sort());
    expect((await csv(h.tokens.superadmin!, q)).statusCode).toBe(201);
    expect(await codesFor('CLAS-001')).toEqual(['A', extra].sort());
    const audit = await h.db.query<{ details: { group: string; classification: string } }>(
      `SELECT details FROM audit.audit_logs WHERE action='import.run' AND entity_id=$1`, [res.json().jobId]);
    expect(audit.rows[0]?.details).toMatchObject({ group: 'A', classification: extra });
  });

  it('XML: añade origen y clasificación en la misma transacción', async () => {
    const res = await postXml(h.tokens.superadmin!, `group=A&classification=${extra}&dryRun=false`);
    expect(res.statusCode).toBe(201);
    expect(res.json().okRows).toBe(2);
    expect(res.json()).toMatchObject({ targetGroup: 'A', classification: extra });
    expect(await codesFor('00010100001')).toEqual(['A', extra].sort());
    expect(await codesFor('00010100002')).toEqual(['A', extra].sort());
  });

  it('no admite origen ausente, clasificación inexistente ni A/B como clasificación', async () => {
    expect((await csv(h.tokens.superadmin!, `classification=${extra}&dryRun=false`)).statusCode).toBe(400);
    expect((await postXml(h.tokens.superadmin!, `classification=${extra}&dryRun=false`)).statusCode).toBe(400);
    expect((await csv(h.tokens.superadmin!, 'group=A&classification=NO_EXISTE&dryRun=false')).statusCode).toBe(403);
    expect((await csv(h.tokens.superadmin!, 'group=A&classification=B&dryRun=false')).statusCode).toBe(400);
  });

  it('no permite el origen A ni revela una ficha A mediante el grupo adicional al operador B', async () => {
    const token = h.tokens.operator!;
    expect((await csv(token, `group=A&classification=${extra}&dryRun=false`, csvBody('DENEG-001'))).statusCode).toBe(403);
    expect((await postXml(token, `group=A&classification=${extra}&dryRun=false`)).statusCode).toBe(403);
    const search = await h.app.inject({ method: 'GET', url: `/api/v1/persons?groups=${extra}&q=CLAS-001`, headers: auth(token) });
    expect(search.statusCode).toBe(200);
    expect(search.json().items).toHaveLength(0);
    const mixed = `${csvBody('CLAS-002')}\nCLAS-001,Nombre,Cambiado,prueba`;
    expect((await csv(token, `group=B&classification=${extra}&dryRun=false`, mixed)).statusCode).toBe(409);
    expect(await codesFor('CLAS-002')).toEqual([]);
    expect(await codesFor('CLAS-001')).toEqual(['A', extra].sort());
    expect((await postXml(token, `group=B&classification=${extra}&dryRun=false`)).statusCode).toBe(409);
    expect(await codesFor('00010100001')).toEqual(['A', extra].sort());
    expect(await codesFor('00010100002')).toEqual(['A', extra].sort());
  });

  it('revierte la ficha y las dos membresías si falla la auditoría final', async () => {
    await h.db.query(`CREATE OR REPLACE FUNCTION audit.fail_classification_test() RETURNS trigger
      LANGUAGE plpgsql AS $$ BEGIN
        IF NEW.action='import.run' THEN RAISE EXCEPTION 'fallo sintético'; END IF;
        RETURN NEW;
      END $$`);
    await h.db.query(`CREATE TRIGGER fail_classification_test BEFORE INSERT ON audit.audit_logs
      FOR EACH ROW EXECUTE FUNCTION audit.fail_classification_test()`);
    try {
      const res = await csv(h.tokens.superadmin!, `group=A&classification=${extra}&dryRun=false`, csvBody('ROLL-001'));
      expect(res.statusCode).toBe(500);
      expect(await codesFor('ROLL-001')).toEqual([]);
      const people = await h.db.query("SELECT count(*)::int AS n FROM directory.persons WHERE code='ROLL-001'");
      expect(people.rows[0].n).toBe(0);
    } finally {
      await h.db.query('DROP TRIGGER fail_classification_test ON audit.audit_logs');
      await h.db.query('DROP FUNCTION audit.fail_classification_test()');
    }
  });

  it('requiere groups.manage también durante la validación', async () => {
    await h.db.query(`DELETE FROM security.role_permissions WHERE role_id=(SELECT id FROM security.roles WHERE code='operator')
      AND permission_code='groups.manage'`);
    invalidateAllSessions();
    expect((await csv(h.tokens.operator!, `group=B&classification=${extra}&dryRun=true`)).statusCode).toBe(403);
    expect((await postXml(h.tokens.operator!, `group=B&classification=${extra}&dryRun=true`)).statusCode).toBe(403);
  });
});
