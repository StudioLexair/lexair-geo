import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { notFound } from '../../lib/errors.js';
import { withTransaction } from '../../db/pool.js';
import { authenticate, requireUser } from '../../plugins/auth.js';
import { writeAudit } from '../audit/audit-writer.js';

/**
 * Vistas guardadas del espacio de trabajo (VIG-15), por usuario: cada
 * cuenta ve y cambia solo las suyas, en cualquier equipo. El payload solo
 * describe la vista (grupo, estilo, pestaña, centro/zoom, capas); el
 * servidor no lo interpreta más allá de validar forma y tamaño.
 */
const ViewPayload = z.object({
  groupFilter: z.string().trim().max(40).optional(),
  styleId: z.string().trim().max(60).optional(),
  tab: z.enum(['persons', 'addresses', 'zones', 'verification']).optional(),
  center: z.object({
    lat: z.number().min(-90).max(90),
    lon: z.number().min(-180).max(180),
  }).optional(),
  zoom: z.number().min(0).max(22).optional(),
  showPersons: z.boolean().optional(),
  showZones: z.boolean().optional(),
  showPasses: z.boolean().optional(),
  showPersonnel: z.boolean().optional(),
  panelCollapsed: z.boolean().optional(),
});
export type ViewPayload = z.infer<typeof ViewPayload>;

const CreateViewBody = z.object({
  name: z.string().trim().min(1).max(80),
  payload: ViewPayload.default({}),
});

const UpdateViewBody = z.object({
  name: z.string().trim().min(1).max(80).optional(),
  payload: ViewPayload.optional(),
}).refine((b) => b.name !== undefined || b.payload !== undefined, {
  message: 'Indique nombre o payload',
});

const IdParams = z.object({ id: z.uuid() });

type ViewRow = {
  id: string;
  name: string;
  payload: ViewPayload;
  created_at: Date;
  updated_at: Date;
};

const toViewDto = (r: ViewRow) => ({
  id: r.id,
  name: r.name,
  payload: r.payload,
  createdAt: r.created_at.toISOString(),
  updatedAt: r.updated_at.toISOString(),
});

const COLUMNS = 'id, name, payload, created_at, updated_at';

export async function viewRoutes(app: FastifyInstance): Promise<void> {
  const { ctx } = app;
  const own = { preHandler: authenticate() };

  app.get('/views', own, async (req) => {
    const user = requireUser(req);
    const { rows } = await ctx.db.query<ViewRow>(
      `SELECT ${COLUMNS} FROM identity.user_saved_views
        WHERE user_id = $1 ORDER BY lower(name), created_at`,
      [user.id],
    );
    return { items: rows.map(toViewDto) };
  });

  app.post('/views', own, async (req, reply) => {
    const body = CreateViewBody.parse(req.body);
    const user = requireUser(req);
    const created = await withTransaction(ctx.db, async (c) => {
      const { rows } = await c.query<ViewRow>(
        `INSERT INTO identity.user_saved_views (user_id, name, payload)
         VALUES ($1, $2, $3::jsonb) RETURNING ${COLUMNS}`,
        [user.id, body.name, JSON.stringify(body.payload)],
      );
      const result = rows[0]!;
      await writeAudit(c, req, {
        action: 'view.create', entityType: 'saved_view', entityId: result.id,
        details: { name: body.name },
      });
      return result;
    });
    return reply.code(201).send(toViewDto(created));
  });

  app.put('/views/:id', own, async (req) => {
    const { id } = IdParams.parse(req.params);
    const body = UpdateViewBody.parse(req.body ?? {});
    const user = requireUser(req);
    return withTransaction(ctx.db, async (c) => {
      const { rows } = await c.query<ViewRow>(
        `UPDATE identity.user_saved_views SET
           name = COALESCE($2, name),
           payload = COALESCE($3::jsonb, payload),
           updated_at = now()
         WHERE id = $1 AND user_id = $4 RETURNING ${COLUMNS}`,
        [id, body.name ?? null, body.payload ? JSON.stringify(body.payload) : null, user.id],
      );
      if (!rows[0]) throw notFound('Vista no encontrada');
      await writeAudit(c, req, {
        action: 'view.update', entityType: 'saved_view', entityId: id,
        details: body.name ? { name: body.name } : {},
      });
      return toViewDto(rows[0]);
    });
  });

  app.delete('/views/:id', own, async (req) => {
    const { id } = IdParams.parse(req.params);
    const user = requireUser(req);
    await withTransaction(ctx.db, async (c) => {
      const { rows } = await c.query<{ id: string; name: string }>(
        `DELETE FROM identity.user_saved_views WHERE id = $1 AND user_id = $2 RETURNING id, name`,
        [id, user.id],
      );
      if (!rows[0]) throw notFound('Vista no encontrada');
      await writeAudit(c, req, {
        action: 'view.delete', entityType: 'saved_view', entityId: id,
        details: { name: rows[0].name },
      });
    });
    return { ok: true };
  });
}
