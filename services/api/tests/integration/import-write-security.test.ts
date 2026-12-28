import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { invalidateAllSessions } from '../../src/plugins/auth.js';
import { auth, integrationEnabled, setupHarness, teardown, type Harness } from './helpers.js';

describe.skipIf(!integrationEnabled)('permisos al escribir importaciones', () => {
  let h: Harness;
  let originalPermissions: string[] = [];
  const xml = readFileSync(fileURLToPath(new URL('./fixtures/reclusos_ejemplo.xml', import.meta.url)), 'utf8');
  beforeAll(async () => {
    h = await setupHarness();
    const existing = await h.db.query<{ permission_code: string }>(`SELECT permission_code FROM security.role_permissions
      WHERE role_id=(SELECT id FROM security.roles WHERE code='operator')
        AND permission_code IN ('imports.run','passes.write')`);
    originalPermissions = existing.rows.map((r) => r.permission_code);
    await h.db.query(`INSERT INTO security.role_permissions (role_id, permission_code)
      SELECT r.id, p.code FROM security.roles r CROSS JOIN security.permissions p
       WHERE r.code='operator' AND p.code IN ('imports.run','passes.write') ON CONFLICT DO NOTHING`);
    invalidateAllSessions();
  });
  afterAll(async () => {
    if (h) {
      await h.db.query(`DELETE FROM security.role_permissions WHERE role_id=(SELECT id FROM security.roles WHERE code='operator')
        AND permission_code IN ('imports.run','passes.write')`);
      await h.db.query(`INSERT INTO security.role_permissions (role_id, permission_code)
        SELECT r.id, p.code FROM security.roles r CROSS JOIN security.permissions p
         WHERE r.code='operator' AND p.code=ANY($1::text[]) ON CONFLICT DO NOTHING`, [originalPermissions]);
      await h.db.query(`INSERT INTO security.role_permissions (role_id, permission_code)
        SELECT r.id, p.code FROM security.roles r CROSS JOIN security.permissions p
         WHERE r.code='operator' AND p.code='locations.write' ON CONFLICT DO NOTHING`);
      invalidateAllSessions();
    }
    await teardown(h);
  });
  const create = (code: string) => h.app.inject({ method: 'POST', url: '/api/v1/persons',
    headers: auth(h.tokens.admin!), payload: { code, givenNames: 'Nombre', familyNames: 'Protegido', groups: ['A'],
      visibility: 'restricted', dataSource: 'prueba', consentStatus: 'not_required' } });
  const csv = (body: string) => h.app.inject({ method: 'POST', url: '/api/v1/imports/persons?group=A&dryRun=false',
    headers: { ...auth(h.tokens.operator!), 'content-type': 'text/csv' }, payload: body });
  const postXml = (dryRun: boolean) => h.app.inject({ method: 'POST',
    url: `/api/v1/imports/reclusos-xml?group=A&dryRun=${dryRun}`,
    headers: { ...auth(h.tokens.operator!), 'content-type': 'application/xml' }, payload: xml });

  it('CSV no modifica una ficha restringida ni crea otra fila del mismo lote', async () => {
    expect((await create('SEG-001')).statusCode).toBe(201);
    const response = await csv('code,given_names,family_names,data_source\nSEG-001,Otro,Nombre,prueba\nSEG-002,Nueva,Ficticia,prueba');
    expect(response.statusCode).toBe(409);
    const rows = await h.db.query("SELECT code, given_names FROM directory.persons WHERE code LIKE 'SEG-%' ORDER BY code");
    expect(rows.rows).toEqual([{ code: 'SEG-001', given_names: 'Nombre' }]);
  });

  it('XML no modifica una ficha restringida ni crea la otra del mismo lote', async () => {
    expect((await create('00010100001')).statusCode).toBe(201);
    expect((await postXml(false)).statusCode).toBe(409);
    const rows = await h.db.query("SELECT code, given_names FROM directory.persons WHERE code LIKE '0001010000%' ORDER BY code");
    expect(rows.rows).toEqual([{ code: '00010100001', given_names: 'Nombre' }]);
    const inmates = await h.db.query('SELECT count(*)::int AS n FROM directory.inmates');
    expect(inmates.rows[0].n).toBe(0);
  });

  it('XML exige permiso para escribir ubicaciones incluso sin geocodificación por calles', async () => {
    await h.db.query(`DELETE FROM security.role_permissions WHERE role_id=(SELECT id FROM security.roles WHERE code='operator')
      AND permission_code='locations.write'`);
    invalidateAllSessions();
    try {
      expect((await postXml(true)).statusCode).toBe(200);
      expect((await postXml(false)).statusCode).toBe(403);
    } finally {
      await h.db.query(`INSERT INTO security.role_permissions (role_id, permission_code)
        SELECT id, 'locations.write' FROM security.roles WHERE code='operator' ON CONFLICT DO NOTHING`);
      invalidateAllSessions();
    }
  });

  it('revierte también las primeras 500 filas si una posterior no es visible', async () => {
    const batch = ['code,given_names,family_names,data_source',
      ...Array.from({ length: 500 }, (_, i) => `MAS-${i.toString().padStart(4, '0')},Persona,Ficticia,prueba`),
      'SEG-001,Otro,Nombre,prueba'].join('\n');
    expect((await csv(batch)).statusCode).toBe(409);
    const count = await h.db.query("SELECT count(*)::int AS n FROM directory.persons WHERE code LIKE 'MAS-%'");
    expect(count.rows[0].n).toBe(0);
    const audit = await h.db.query("SELECT count(*)::int AS n FROM audit.audit_logs WHERE action='person.import'");
    expect(audit.rows[0].n).toBe(0);
  });

  it('revierte fichas y trabajo si falla la auditoría final del XML', async () => {
    await h.db.query(`CREATE OR REPLACE FUNCTION audit.fail_test_import() RETURNS trigger
      LANGUAGE plpgsql AS $$ BEGIN
        IF NEW.action='import.run' THEN RAISE EXCEPTION 'fallo sintético'; END IF;
        RETURN NEW;
      END $$`);
    await h.db.query(`CREATE TRIGGER fail_test_import BEFORE INSERT ON audit.audit_logs
      FOR EACH ROW EXECUTE FUNCTION audit.fail_test_import()`);
    try {
      const response = await h.app.inject({ method: 'POST', url: '/api/v1/imports/reclusos-xml?group=A&dryRun=false',
        headers: { ...auth(h.tokens.admin!), 'content-type': 'application/xml' }, payload: xml });
      expect(response.statusCode).toBe(500);
      const rows = await h.db.query("SELECT code, given_names FROM directory.persons WHERE code LIKE '0001010000%' ORDER BY code");
      expect(rows.rows).toEqual([{ code: '00010100001', given_names: 'Nombre' }]);
      const jobs = await h.db.query("SELECT count(*)::int AS n FROM directory.import_jobs WHERE dry_run=false");
      expect(jobs.rows[0].n).toBe(0);
      const logs = await h.db.query("SELECT count(*)::int AS n FROM audit.audit_logs WHERE action='person.import'");
      expect(logs.rows[0].n).toBe(0);
    } finally {
      await h.db.query('DROP TRIGGER fail_test_import ON audit.audit_logs');
      await h.db.query('DROP FUNCTION audit.fail_test_import()');
    }
  });

});
