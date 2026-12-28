import type { PoolClient } from 'pg';
import { conflict } from '../../lib/errors.js';
import type { Visibility } from '../persons/repo.js';

/** Bloquea fichas y membresías existentes antes de permitir un upsert.
 * La cláusula ON CONFLICT debe volver a validar acceso para códigos creados
 * de forma concurrente después de este bloqueo. */
export async function lockImportAccess(c: PoolClient, codes: string[], v: Visibility): Promise<void> {
  const existing = await c.query<{ id: string }>(
    'SELECT id FROM directory.persons WHERE code=ANY($1::text[]) ORDER BY id FOR UPDATE', [codes]);
  const ids = existing.rows.map((r) => r.id);
  if (ids.length === 0) return;
  await c.query(`SELECT person_id FROM directory.person_memberships
    WHERE person_id=ANY($1::uuid[]) ORDER BY person_id, group_id FOR UPDATE`, [ids]);
  const denied = await c.query(`SELECT 1 FROM directory.persons p
    WHERE p.id=ANY($1::uuid[]) AND NOT (
      (p.visibility='normal' OR $3::boolean) AND EXISTS (
        SELECT 1 FROM directory.person_memberships m
         WHERE m.person_id=p.id AND m.group_id=ANY($2::smallint[]) AND m.group_id IN (SELECT id FROM directory.person_groups WHERE code IN ('A','B')))) LIMIT 1`,
  [ids, v.groupIds, v.restricted]);
  if (denied.rowCount) throw importConflict();
}

export const importConflict = () => conflict(
  'No se puede aplicar el lote: alguna ficha existente no está disponible o cambió. Revise antes de continuar.',
);

/** Evento sin valores personales; forma parte de la misma transacción que los cambios. */
export async function auditImported(c: PoolClient, codes: string[], userId: string,
    username: string, ip: string, source: 'persons_csv' | 'reclusos_xml'): Promise<void> {
  await c.query(`INSERT INTO audit.audit_logs (actor_user_id, actor_username, action, entity_type, entity_id, ip, details)
    SELECT $2, $3, 'person.import', 'person', p.id::text, $4::inet, jsonb_build_object('source', $5::text)
      FROM directory.persons p WHERE p.code=ANY($1::text[])`, [codes, userId, username, ip, source]);
}
