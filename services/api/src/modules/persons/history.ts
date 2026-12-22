import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { notFound } from '../../lib/errors.js';
import { guard } from '../../plugins/auth.js';
import { findPersonById } from './repo.js';
import { visibilityFor } from './visibility.js';

// Solo metadatos documentados; no se muestran valores previos ni detalles
// libres que podrían contener información sensible no autorizada.
const FIELDS = new Set(['givenNames', 'familyNames', 'phone', 'notes', 'cdr', 'defenseZone',
  'visibility', 'consentStatus', 'dataSource', 'retentionUntil']);
const ACTIONS = ['person.create', 'person.update', 'person.deactivate', 'person.reactivate',
  'person.groups_set', 'person.photo.set', 'person.photo.delete'];

export async function personHistoryRoutes(app: FastifyInstance): Promise<void> {
  app.get('/persons/:id/history', { preHandler: guard('persons.read', 'audit.read') }, async (req) => {
    const { id } = z.object({ id: z.uuid() }).parse(req.params);
    if (!(await findPersonById(app.ctx.db, id, visibilityFor(app.ctx, req)))) {
      throw notFound('Persona no encontrada o sin permiso');
    }
    const { rows } = await app.ctx.db.query<{
      occurredAt: string; actor: string | null; action: string; fields: unknown;
    }>(
      `SELECT occurred_at AS "occurredAt", actor_username AS actor, action, details->'fields' AS fields
         FROM audit.audit_logs
        WHERE entity_type = 'person' AND entity_id = $1 AND action = ANY($2::text[]) AND success = true
        ORDER BY occurred_at DESC, id DESC LIMIT 101`, [id, ACTIONS],
    );
    return { truncated: rows.length > 100, items: rows.slice(0, 100).map((r) => ({
      occurredAt: r.occurredAt, actor: r.actor, action: r.action,
      fields: Array.isArray(r.fields) ? r.fields.filter((f): f is string => typeof f === 'string' && FIELDS.has(f)) : [],
    })) };
  });
}
