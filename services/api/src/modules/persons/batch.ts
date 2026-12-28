import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { withTransaction, type DbClient } from '../../db/pool.js';
import { conflict } from '../../lib/errors.js';
import { guard, requireUser } from '../../plugins/auth.js';
import { writeAudit } from '../audit/audit-writer.js';
import type { Visibility } from './repo.js';
import { visibilityFor } from './visibility.js';

// Límite pequeño y sin "seleccionar todos": solo identificadores explícitos.
const ids = z.array(z.uuid()).min(1).max(20)
  .refine((a) => new Set(a).size === a.length, 'No repita fichas');
const previewBody = z.object({ ids, active: z.boolean() }).strict();
const entry = z.object({ id: z.uuid(), revision: z.string().min(1).max(64) }).strict();
const applyBody = z.object({
  items: z.array(entry).min(1).max(20)
    .refine((a) => new Set(a.map((i) => i.id)).size === a.length, 'No repita fichas'),
  active: z.boolean(),
}).strict();

type BatchRow = {
  id: string; code: string; name: string; active: boolean; revision: string;
};

async function visibleRows(db: DbClient, selected: string[], v: Visibility): Promise<BatchRow[]> {
  const { rows } = await db.query<BatchRow>(
    `SELECT p.id, p.code, p.given_names || ' ' || p.family_names AS name,
            p.is_active AS active, extract(epoch FROM p.updated_at)::text AS revision
       FROM directory.persons p
      WHERE p.id = ANY($1::uuid[])
        AND (p.visibility = 'normal' OR $3::boolean)
        AND EXISTS (SELECT 1 FROM directory.person_memberships m
                     WHERE m.person_id = p.id AND m.group_id = ANY($2::smallint[]) AND m.group_id IN (SELECT id FROM directory.person_groups WHERE code IN ('A','B')))
      ORDER BY p.id`, [selected, v.groupIds, v.restricted],
  );
  return rows;
}

const changed = () => conflict('La selección cambió o alguna ficha ya no está disponible. Vuelva a revisarla.');

export async function personBatchRoutes(app: FastifyInstance): Promise<void> {
  app.post('/persons/batch-preview', { preHandler: guard('persons.read', 'persons.write') }, async (req) => {
    const body = previewBody.parse(req.body);
    const rows = await visibleRows(app.ctx.db, body.ids, visibilityFor(app.ctx, req));
    if (rows.length !== body.ids.length || rows.some((r) => r.active === body.active)) throw changed();
    return { active: body.active, items: rows };
  });

  app.post('/persons/batch-active', { preHandler: guard('persons.read', 'persons.write') }, async (req) => {
    const body = applyBody.parse(req.body);
    const v = visibilityFor(app.ctx, req);
    const user = requireUser(req);
    const selected = body.items.map((i) => i.id).sort();
    const revisions = new Map(body.items.map((i) => [i.id, i.revision]));
    await withTransaction(app.ctx.db, async (c) => {
      // Bloqueos ordenados para evitar modificaciones concurrentes de fichas y
      // membresías; luego se vuelve a comprobar visibilidad y revisión.
      await c.query("SELECT set_config('lock_timeout', '5s', true)");
      await c.query('SELECT id FROM directory.persons WHERE id = ANY($1::uuid[]) ORDER BY id FOR UPDATE', [selected]);
      await c.query(`SELECT person_id FROM directory.person_memberships
                      WHERE person_id = ANY($1::uuid[]) ORDER BY person_id, group_id FOR UPDATE`, [selected]);
      const rows = await visibleRows(c, selected, v);
      if (rows.length !== selected.length || rows.some((r) => r.active === body.active || revisions.get(r.id) !== r.revision)) {
        throw changed();
      }
      for (const row of rows) {
        await c.query(`UPDATE directory.persons SET is_active = $2,
          deactivated_at = CASE WHEN $2 THEN NULL ELSE now() END,
          deactivated_by = CASE WHEN $2 THEN NULL ELSE $3::uuid END WHERE id = $1`,
        [row.id, body.active, user.id]);
        await writeAudit(c, req, {
          action: body.active ? 'person.reactivate' : 'person.deactivate', entityType: 'person', entityId: row.id,
          details: { batch: true },
        });
      }
    });
    return { updated: selected.length };
  });
}
