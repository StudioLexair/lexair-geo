import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { withTransaction } from '../../db/pool.js';
import { notFound } from '../../lib/errors.js';
import { guard, requireUser } from '../../plugins/auth.js';
import { writeAudit } from '../audit/audit-writer.js';
import { lockVisiblePerson } from '../passes/write-access.js';
import { buildPage } from '../../lib/pagination.js';
import { PERSON_JOINS, PERSON_VISIBLE, toPersonDto } from '../persons/dto.js';
import { COUNT_CAP, findPersonById, searchVerificationQueue } from '../persons/repo.js';
import { visibilityFor } from '../persons/routes.js';
import { LocationInput, VerificationQueueQuery, VerifyBatchBody, VerifyBody } from '../persons/schemas.js';
import { upsertLocation, verifyLocation, verifyLocationsBatch } from './location-service.js';

const IdParams = z.object({ id: z.uuid() });

export async function locationRoutes(app: FastifyInstance): Promise<void> {
  const { ctx } = app;

  app.put('/persons/:id/location', { preHandler: guard('locations.write') }, async (req) => {
    const { id } = IdParams.parse(req.params);
    const body = LocationInput.parse(req.body);
    const user = requireUser(req);
    const v = visibilityFor(ctx, req);
    if (!(await findPersonById(ctx.db, id, v))) throw notFound('Persona no encontrada o sin permiso');
    const allowed = await ctx.settings.allowedBBox();
    await withTransaction(ctx.db, async (c) => {
      await lockVisiblePerson(c, ctx, user, id);
      await upsertLocation(c, id, body, user.id, allowed);
      await writeAudit(c, req, {
        action: 'location.set', entityType: 'person', entityId: id,
        details: {
          coordSource: body.coordSource, precisionLevel: body.precisionLevel,
          addressGranularity: body.addressGranularity,
        },
      });
    });
    return toPersonDto((await findPersonById(ctx.db, id, v))!, user);
  });

  app.post('/persons/:id/location/verify', { preHandler: guard('locations.verify') }, async (req) => {
    const { id } = IdParams.parse(req.params);
    const body = VerifyBody.parse(req.body ?? {});
    const user = requireUser(req);
    const v = visibilityFor(ctx, req);
    if (!(await findPersonById(ctx.db, id, v))) throw notFound('Persona no encontrada o sin permiso');
    await withTransaction(ctx.db, async (c) => {
      await lockVisiblePerson(c, ctx, user, id);
      const ok = await verifyLocation(c, id, user.id, body.status, body.precisionLevel, body.reason);
      if (!ok) throw notFound('La persona no tiene ubicación registrada');
      await writeAudit(c, req, {
        action: 'location.verify', entityType: 'person', entityId: id,
        details: { status: body.status, precisionLevel: body.precisionLevel,
          ...(body.reason ? { reason: body.reason } : {}) },
      });
    });
    return toPersonDto((await findPersonById(ctx.db, id, v))!, user);
  });

  /** Cola de verificación (VIG-10): pendientes/rechazadas visibles, lo más antiguo primero. */
  app.get('/locations/verification-queue', { preHandler: guard('locations.verify') }, async (req) => {
    const q = VerificationQueueQuery.parse(req.query);
    const v = visibilityFor(ctx, req);
    const { rows, total, pending, rejected } = await searchVerificationQueue(ctx.db, q, v);
    const user = requireUser(req);
    return { ...buildPage(rows.map((r) => toPersonDto(r, user)), q, total, COUNT_CAP), pending, rejected };
  });

  /** Verificación o rechazo en bloque (VIG-10/VIG-16): lote auditable persona a persona. */
  app.post('/locations/verify-batch', { preHandler: guard('locations.verify') }, async (req) => {
    const body = VerifyBatchBody.parse(req.body);
    const user = requireUser(req);
    const v = visibilityFor(ctx, req);
    const uniqueIds = [...new Set(body.ids)];
    const result = await withTransaction(ctx.db, async (c) => {
      // Bloquear las fichas y sus grupos en orden antes de volver a filtrar.
      await c.query("SELECT set_config('lock_timeout', '5s', true)");
      await c.query('SELECT id FROM directory.persons WHERE id=ANY($1::uuid[]) ORDER BY id FOR UPDATE', [uniqueIds]);
      await c.query(`SELECT person_id FROM directory.person_memberships
        WHERE person_id=ANY($1::uuid[]) ORDER BY person_id, group_id FOR UPDATE`, [uniqueIds]);
      const { rows } = await c.query<{ id: string }>(
        `SELECT p.id ${PERSON_JOINS} WHERE p.id = ANY($3::uuid[]) AND ${PERSON_VISIBLE}`,
        [v.groupIds, v.restricted, uniqueIds],
      );
      const visibleIds = rows.map((r) => r.id);
      const updatedIds = await verifyLocationsBatch(c, visibleIds, user.id, body.status,
        body.precisionLevel, body.reason);
      for (const updatedId of updatedIds) {
        await writeAudit(c, req, {
          action: 'location.verify', entityType: 'person', entityId: updatedId,
          details: { status: body.status, precisionLevel: body.precisionLevel, batch: true,
            ...(body.reason ? { reason: body.reason } : {}) },
        });
      }
      return updatedIds;
    });
    return { updated: result.length, skipped: uniqueIds.length - result.length, ids: result };
  });

  app.delete('/persons/:id/location', { preHandler: guard('locations.write') }, async (req) => {
    const { id } = IdParams.parse(req.params);
    const v = visibilityFor(ctx, req);
    if (!(await findPersonById(ctx.db, id, v))) throw notFound('Persona no encontrada o sin permiso');
    await withTransaction(ctx.db, async (c) => {
      await lockVisiblePerson(c, ctx, requireUser(req), id);
      await c.query('DELETE FROM geo.person_locations WHERE person_id = $1', [id]);
      await writeAudit(c, req, { action: 'location.delete', entityType: 'person', entityId: id });
    });
    return { ok: true };
  });
}
