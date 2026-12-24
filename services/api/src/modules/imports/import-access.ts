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
         WHERE m.person_id=p.id AND m.group_id=ANY($2::smallint[]))) LIMIT 1`,
  [ids, v.groupIds, v.restricted]);
  if (denied.rowCount) throw importConflict();
}

export const importConflict = () => conflict(
  'No se puede aplicar el lote: alguna ficha existente no está disponible o cambió. Revise antes de continuar.',
);
