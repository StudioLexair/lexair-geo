import type { PoolClient } from 'pg';
import { notFound } from '../../lib/errors.js';
import type { AppContext, AuthUser } from '../../types.js';

/**
 * Bloquea persona y membresías antes de comprobar acceso de origen A/B.
 * Los grupos adicionales clasifican, pero no amplían el permiso de origen.
 * La sesión puede conservar permisos hasta el vencimiento de su caché.
 */
export async function lockVisiblePerson(c: PoolClient, ctx: AppContext, user: AuthUser,
    personId: string, activeOnly = false): Promise<void> {
  const person = await c.query<{ visibility: string; is_active: boolean }>(
    'SELECT visibility, is_active FROM directory.persons WHERE id = $1 FOR UPDATE', [personId]);
  if (!person.rows[0]) throw notFound('Persona no encontrada o sin permiso');
  const memberships = await c.query<{ group_id: number }>(
    'SELECT group_id FROM directory.person_memberships WHERE person_id = $1 ORDER BY group_id FOR UPDATE', [personId]);
  const permitted = new Set(ctx.groups.filter((g) => (g.code === 'A' || g.code === 'B') &&
    user.permissions.has(g.readPermission)).map((g) => g.id));
  if ((activeOnly && !person.rows[0].is_active) ||
      (person.rows[0].visibility !== 'normal' && user.rank < 80) ||
      !memberships.rows.some((m) => permitted.has(m.group_id))) {
    throw notFound('Persona no encontrada o sin permiso');
  }
}

/** Bloquea primero la ficha y después el pase, evitando modificar fichas ajenas. */
export async function lockVisiblePass(c: PoolClient, ctx: AppContext, user: AuthUser, passId: string):
    Promise<{ starts_at: Date; ends_at: Date }> {
  const current = await c.query<{ person_id: string }>('SELECT person_id FROM directory.passes WHERE id = $1', [passId]);
  const personId = current.rows[0]?.person_id;
  if (!personId) throw notFound('Pase no encontrado o sin permiso');
  await lockVisiblePerson(c, ctx, user, personId);
  const locked = await c.query<{ starts_at: Date; ends_at: Date }>(
    'SELECT starts_at, ends_at FROM directory.passes WHERE id = $1 AND person_id = $2 FOR UPDATE', [passId, personId]);
  if (!locked.rows[0]) throw notFound('Pase no encontrado o sin permiso');
  return locked.rows[0];
}
