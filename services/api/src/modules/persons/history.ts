import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { notFound } from '../../lib/errors.js';
import { guard, requireUser } from '../../plugins/auth.js';
import { findPersonById } from './repo.js';
import { visibilityFor } from './visibility.js';

// Solo metadatos documentados; no se muestran valores previos ni detalles
// libres que podrían contener información sensible no autorizada.
const FIELDS = new Set(['givenNames', 'familyNames', 'phone', 'notes', 'cdr', 'defenseZone',
  'visibility', 'consentStatus', 'dataSource', 'retentionUntil']);
const ACTIONS = ['person.create', 'person.update', 'person.deactivate', 'person.reactivate',
  'person.groups_set', 'person.photo.set', 'person.photo.delete', 'person.import'];
const LOCATION_ACTIONS = ['location.set', 'location.verify', 'location.delete'];
const PRIVATE_FIELDS = new Set(['phone', 'notes', 'cdr', 'defenseZone']);

export async function personHistoryRoutes(app: FastifyInstance): Promise<void> {
  app.get('/persons/:id/history', { preHandler: guard('persons.read', 'audit.read') }, async (req) => {
    const { id } = z.object({ id: z.uuid() }).parse(req.params);
    const { beforeId } = z.object({ beforeId: z.string().regex(/^[1-9][0-9]{0,18}$/).optional() }).strict().parse(req.query);
    const permissions = requireUser(req).permissions;
    const exact = permissions.has('locations.exact.read');
    const actions = exact || permissions.has('locations.verify') ? [...ACTIONS, ...LOCATION_ACTIONS] : ACTIONS;
    if (!(await findPersonById(app.ctx.db, id, visibilityFor(app.ctx, req)))) {
      throw notFound('Persona no encontrada o sin permiso');
    }
    const { rows } = await app.ctx.db.query<{
      eventId: string; occurredAt: string; actor: string | null; action: string; fields: unknown;
    }>(
      `SELECT id::text AS "eventId", occurred_at AS "occurredAt", actor_username AS actor, action, details->'fields' AS fields
         FROM audit.audit_logs
        WHERE entity_type = 'person' AND entity_id = $1 AND action = ANY($2::text[]) AND success = true
          AND ($3::bigint IS NULL OR (occurred_at, id) < (
            SELECT a.occurred_at, a.id FROM audit.audit_logs a
             WHERE a.id = $3::bigint AND a.entity_type = 'person' AND a.entity_id = $1
               AND a.action = ANY($2::text[]) AND a.success = true))
        ORDER BY occurred_at DESC, id DESC LIMIT 101`, [id, actions, beforeId ?? null],
    );
    const page = rows.slice(0, 100);
    return { truncated: rows.length > 100, nextBeforeId: rows.length > 100 ? page.at(-1)?.eventId : null,
      items: page.map((r) => ({
      occurredAt: r.occurredAt, actor: r.actor, action: r.action,
      fields: Array.isArray(r.fields) ? r.fields.filter((f): f is string => typeof f === 'string' && FIELDS.has(f) && (exact || !PRIVATE_FIELDS.has(f))) : [],
    })) };
  });
}
