import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { withTransaction } from '../../src/db/pool.js';
import { writeAudit } from '../../src/modules/audit/audit-writer.js';
import { integrationEnabled, setupHarness, teardown, type Harness } from './helpers.js';

describe.skipIf(!integrationEnabled)('restricciones de base de datos', () => {
  let h: Harness;
  let pid = '';
  beforeAll(async () => {
    h = await setupHarness();
    const { rows } = await h.db.query(`INSERT INTO directory.persons (code, given_names, family_names, data_source)
      VALUES ('DB-001', 'Ficticio', 'Restricciones', 'pruebas') RETURNING id`);
    pid = rows[0].id;
  });
  afterAll(async () => teardown(h));

  const insertLoc = (lon: number, lat: number, extra = '') => h.db.query(
    `INSERT INTO geo.person_locations (person_id, geom, coord_source ${extra ? ', precision_level, validation_status' : ''})
     VALUES ($1, ST_SetSRID(ST_MakePoint($2, $3), 4326)::geography, 'manual_coordinates' ${extra})`, [pid, lon, lat]);

  it('rechaza coordenadas fuera de Cuba', async () => {
    await expect(insertLoc(-3.7, 40.4)).rejects.toThrow(/person_locations_in_cuba/);
  });

  it('exact_verified exige verificación', async () => {
    await expect(insertLoc(-79.95, 22.4, ", 'exact_verified', 'pending'")).rejects.toThrow(/exact_requires_verification/);
  });

  it('rechaza códigos con formato inválido', async () => {
    await expect(h.db.query(`INSERT INTO directory.persons (code, given_names, family_names, data_source)
      VALUES ('x', 'a', 'b', 'pruebas')`)).rejects.toThrow(/check/i);
  });

  it('rechaza contraseñas que no sean hash argon2id', async () => {
    await expect(h.db.query(`INSERT INTO identity.users (username, display_name, password_hash, role_id)
      VALUES ('t_plano', 'x', 'textoplano', 1)`)).rejects.toThrow(/check/i);
  });

  it('la auditoría es de solo inserción', async () => {
    await h.db.query(`INSERT INTO audit.audit_logs (action, entity_type) VALUES ('test.insert', 'test')`);
    await expect(h.db.query('DELETE FROM audit.audit_logs')).rejects.toThrow(/solo inserción/);
    await expect(h.db.query("UPDATE audit.audit_logs SET action = 'x.y'")).rejects.toThrow(/solo inserción/);
  });

  it('auditoría sanea datos anidados y se revierte si falla la transacción', async () => {
    const details = { context: { lat: 22.4, token: 'dato-que-no-se-guarda', code: 'DB-001' },
      changes: [{ coordinates: [-79, 22], result: 'ok' }] };
    await writeAudit(h.apiDb, null, { action: 'test.sanitized', entityType: 'test',
      entityId: 'audit-safe', details });
    const { rows } = await h.db.query<{ details: unknown }>(
      "SELECT details FROM audit.audit_logs WHERE action = 'test.sanitized' AND entity_id = 'audit-safe'");
    expect(rows).toHaveLength(1);
    expect(rows[0]!.details).toEqual({ context: { code: 'DB-001' }, changes: [{ result: 'ok' }] });

    await expect(withTransaction(h.apiDb, async (client) => {
      await writeAudit(client, null, { action: 'test.rollback', entityType: 'test', entityId: 'audit-rollback' });
      throw new Error('fallo intencional');
    })).rejects.toThrow('fallo intencional');
    const reverted = await h.db.query("SELECT 1 FROM audit.audit_logs WHERE entity_id = 'audit-rollback'");
    expect(reverted.rowCount).toBe(0);
  });

  it('el inventario de dependencias para fusión no omite claves foráneas nuevas', async () => {
    const { rows } = await h.db.query<{ reference: string }>(
      `SELECT n.nspname || '.' || t.relname || '.' || a.attname AS reference
         FROM pg_constraint c
         JOIN pg_class t ON t.oid = c.conrelid
         JOIN pg_namespace n ON n.oid = t.relnamespace
         JOIN pg_attribute a ON a.attrelid = t.oid AND a.attnum = ANY(c.conkey)
        WHERE c.contype = 'f'
          AND c.confrelid IN ('directory.persons'::regclass, 'directory.inmates'::regclass)
        ORDER BY reference`);
    expect(rows.map((r) => r.reference)).toEqual([
      'directory.inmates.person_id', 'directory.passes.intern_id', 'directory.passes.person_id',
      'directory.person_memberships.person_id', 'directory.person_photos.person_id',
      'geo.person_locations.person_id', 'geo.zone_members.person_id',
    ]);
  });

  it('una sola ubicación fija por persona', async () => {
    await insertLoc(-79.95, 22.4);
    await expect(insertLoc(-79.96, 22.41)).rejects.toThrow(/duplicate key|person_locations_pkey/);
  });

  it('existen los índices espaciales y trigram', async () => {
    const { rows } = await h.db.query(`SELECT indexname FROM pg_indexes WHERE schemaname IN ('geo','directory')`);
    const names = rows.map((r) => r.indexname);
    for (const n of ['person_locations_geom_gix', 'addresses_geom_gix', 'persons_name_trgm', 'addresses_search_trgm']) {
      expect(names).toContain(n);
    }
  });

  it('normalize_text coincide con la versión TypeScript', async () => {
    const { normalizeText } = await import('../../src/lib/text.js');
    const samples = ['Calle Martí #45', '  ÁVILA   Ñañez ', 'Reparto José Martí, Santa Clara'];
    for (const s of samples) {
      const { rows } = await h.db.query('SELECT catalog.normalize_text($1) AS n', [s]);
      expect(rows[0].n).toBe(normalizeText(s));
    }
  });
});
