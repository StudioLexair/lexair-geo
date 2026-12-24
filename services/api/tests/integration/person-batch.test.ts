import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { auth, integrationEnabled, setupHarness, teardown, type Harness } from './helpers.js';

describe.skipIf(!integrationEnabled)('acciones de personas en lote', () => {
  let h: Harness;
  beforeAll(async () => { h = await setupHarness(); });
  afterAll(async () => teardown(h));

  async function create(code: string, visibility = 'normal') {
    const r = await h.app.inject({ method: 'POST', url: '/api/v1/persons', headers: auth(h.tokens.admin!),
      payload: { code, givenNames: 'Persona', familyNames: 'Ficticia', groups: ['A'],
        dataSource: 'prueba', visibility, consentStatus: 'not_required' } });
    expect(r.statusCode).toBe(201);
    return r.json().id as string;
  }
  const preview = (token: string, ids: string[], active = false) => h.app.inject({
    method: 'POST', url: '/api/v1/persons/batch-preview', headers: auth(token), payload: { ids, active },
  });
  const apply = (token: string, items: { id: string; revision: string }[], active = false) => h.app.inject({
    method: 'POST', url: '/api/v1/persons/batch-active', headers: auth(token), payload: { items, active },
  });
  const revisions = (r: { json: () => { items: { id: string; revision: string }[] } }) =>
    r.json().items.map((x) => ({ id: x.id, revision: x.revision }));

  it('exige permisos, evita duplicados y no revela fichas invisibles', async () => {
    const a = await create('LOT-001');
    const secret = await create('LOT-002', 'restricted');
    expect((await preview(h.tokens.readonly!, [a])).statusCode).toBe(403);
    expect((await preview(h.tokens.admin!, [a, a])).statusCode).toBe(400);
    expect((await preview(h.tokens.operator!, [a, secret])).statusCode).toBe(409);
    expect((await preview(h.tokens.admin!, Array.from({ length: 21 }, () => a))).statusCode).toBe(400);
  });

  it('si una ficha cambió no modifica ninguna; luego audita cada cambio y permite reactivar', async () => {
    const a = await create('LOT-003');
    const b = await create('LOT-004');
    const first = await preview(h.tokens.admin!, [a, b]);
    expect(first.statusCode).toBe(200);
    expect(first.json().items).toHaveLength(2);
    await h.db.query("UPDATE directory.persons SET family_names='Modificada' WHERE id=$1", [b]);
    expect((await apply(h.tokens.admin!, revisions(first))).statusCode).toBe(409);
    let states = await h.db.query('SELECT is_active FROM directory.persons WHERE id=ANY($1::uuid[])', [[a, b]]);
    expect(states.rows.every((r) => r.is_active)).toBe(true);
    const second = await preview(h.tokens.admin!, [a, b]);
    const accepted = await apply(h.tokens.admin!, revisions(second));
    expect(accepted.statusCode).toBe(200);
    expect(accepted.json().updated).toBe(2);
    states = await h.db.query('SELECT is_active FROM directory.persons WHERE id=ANY($1::uuid[])', [[a, b]]);
    expect(states.rows.every((r) => !r.is_active)).toBe(true);
    const logs = await h.db.query(`SELECT entity_id, actor_username, details FROM audit.audit_logs
      WHERE action='person.deactivate' AND entity_id=ANY($1::text[])`, [[a, b]]);
    expect(logs.rows).toHaveLength(2);
    expect(logs.rows.every((r) => r.actor_username === 't_admin' && r.details.batch === true)).toBe(true);
    expect((await apply(h.tokens.admin!, revisions(second))).statusCode).toBe(409);
    const restore = await preview(h.tokens.admin!, [a, b], true);
    expect((await apply(h.tokens.admin!, revisions(restore), true)).statusCode).toBe(200);
  });

  it('vuelve a comprobar visibilidad y no deja cambios parciales', async () => {
    const a = await create('LOT-005');
    const b = await create('LOT-006');
    const p = await preview(h.tokens.operator!, [a, b]);
    expect(p.statusCode).toBe(200);
    await h.db.query("UPDATE directory.persons SET visibility='restricted' WHERE id=$1", [b]);
    expect((await apply(h.tokens.operator!, revisions(p))).statusCode).toBe(409);
    const rows = await h.db.query('SELECT is_active FROM directory.persons WHERE id=ANY($1::uuid[])', [[a, b]]);
    expect(rows.rows.every((r) => r.is_active)).toBe(true);
  });

  it('revierte el lote y su auditoría si una escritura falla a mitad', async () => {
    const a = await create('LOT-007');
    const b = await create('LOT-008');
    const p = await preview(h.tokens.admin!, [a, b]);
    expect(p.statusCode).toBe(200);
    // Trigger solo en la base aislada: provoca un fallo de auditoría en el
    // segundo elemento del orden utilizado por el servidor.
    const failId = [a, b].sort()[1]!;
    await h.db.query(`CREATE OR REPLACE FUNCTION audit.fail_test_batch() RETURNS trigger
      LANGUAGE plpgsql AS $$ BEGIN
        IF NEW.action='person.deactivate' AND NEW.entity_id = '${failId}' THEN
          RAISE EXCEPTION 'fallo sintético de auditoría';
        END IF;
        RETURN NEW;
      END $$`);
    await h.db.query(`CREATE TRIGGER fail_test_batch BEFORE INSERT ON audit.audit_logs
      FOR EACH ROW EXECUTE FUNCTION audit.fail_test_batch()`);
    try {
      expect((await apply(h.tokens.admin!, revisions(p))).statusCode).toBe(500);
      const rows = await h.db.query('SELECT is_active FROM directory.persons WHERE id=ANY($1::uuid[])', [[a, b]]);
      expect(rows.rows.every((r) => r.is_active)).toBe(true);
      const logs = await h.db.query(`SELECT entity_id FROM audit.audit_logs
        WHERE action='person.deactivate' AND entity_id=ANY($1::text[])`, [[a, b]]);
      expect(logs.rows).toHaveLength(0);
    } finally {
      await h.db.query('DROP TRIGGER fail_test_batch ON audit.audit_logs');
      await h.db.query('DROP FUNCTION audit.fail_test_batch()');
    }
  });


  it('si otra transacción cambia la ficha mientras espera el bloqueo, rechaza todo', async () => {
    const a = await create('LOT-009');
    const b = await create('LOT-010');
    const p = await preview(h.tokens.admin!, [a, b]);
    expect(p.statusCode).toBe(200);
    const other = await h.db.connect();
    let committed = false;
    try {
      await other.query('BEGIN');
      await other.query("UPDATE directory.persons SET family_names='Concurrente' WHERE id=$1", [b]);
      const applying = apply(h.tokens.admin!, revisions(p));
      let blocked = false;
      for (let i = 0; i < 40 && !blocked; i++) {
        const waiting = await h.db.query(`SELECT 1 FROM pg_stat_activity
          WHERE application_name='lexair-geo-api' AND wait_event_type='Lock'
            AND query LIKE 'SELECT id FROM directory.persons%'`);
        blocked = waiting.rowCount !== 0;
        if (!blocked) await new Promise((resolve) => setTimeout(resolve, 50));
      }
      expect(blocked).toBe(true);
      await other.query('COMMIT');
      committed = true;
      expect((await applying).statusCode).toBe(409);
      const rows = await h.db.query('SELECT is_active FROM directory.persons WHERE id=ANY($1::uuid[])', [[a, b]]);
      expect(rows.rows.every((r) => r.is_active)).toBe(true);
    } finally {
      if (!committed) await other.query('ROLLBACK');
      other.release();
    }
  });

  it('si se pierde la membresía después de revisar, no cambia el resto', async () => {
    const a = await create('LOT-011');
    const b = await create('LOT-012');
    const p = await preview(h.tokens.operator!, [a, b]);
    expect(p.statusCode).toBe(200);
    await h.db.query('DELETE FROM directory.person_memberships WHERE person_id=$1', [b]);
    expect((await apply(h.tokens.operator!, revisions(p))).statusCode).toBe(409);
    const rows = await h.db.query('SELECT is_active FROM directory.persons WHERE id=ANY($1::uuid[])', [[a, b]]);
    expect(rows.rows.every((r) => r.is_active)).toBe(true);
  });

});
