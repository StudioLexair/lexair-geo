import type { FastifyInstance } from 'fastify';
import { createHmac } from 'node:crypto';
import { z } from 'zod';
import { singleFlight } from '../../lib/single-flight.js';
import { readManifest } from '../maps/manifest.js';
import { tileServiceHealth } from '../admin/status.js';

/**
 * Health checks públicos (sin datos personales): los usan el instalador,
 * Nginx, docker compose y el indicador de conexión de los clientes.
 */
export async function healthRoutes(app: FastifyInstance): Promise<void> {
  const { ctx } = app;

  app.get('/health/live', { config: { rateLimit: false } }, async () => ({ status: 'ok' }));

  // Solo el arranque integrado conoce esta clave efímera. El cliente envía
  // un desafío nuevo, nunca la clave; la respuesta no identifica el equipo
  // ni sustituye TLS o la protección del sistema operativo.
  app.get('/health/instance', async (req, reply) => {
    const secret = process.env['LEXAIR_INSTANCE_SECRET'];
    if (!secret || !/^[A-Za-z0-9_-]{64}$/.test(secret)) return reply.code(404).send({ error: 'NOT_FOUND' });
    const parsed = z.object({ nonce: z.string().regex(/^[0-9a-f]{32}$/) }).strict().safeParse(req.query);
    if (!parsed.success) return reply.code(400).send({ error: 'BAD_REQUEST' });
    reply.header('Cache-Control', 'no-store');
    return { proof: createHmac('sha256', secret).update(`vigia-local:${parsed.data.nonce}`).digest('hex') };
  });


  // Compartir solo las comprobaciones simultáneas, sin almacenar resultados.
  const checkHealth = singleFlight(async () => {
    let dbOk: boolean;
    try {
      await ctx.db.query('SELECT 1');
      dbOk = true;
    } catch {
      dbOk = false;
    }
    const [tiles, manifest] = await Promise.all([
      tileServiceHealth(ctx.cfg.tileServiceUrl),
      readManifest(ctx.cfg.mapManifestPath),
    ]);
    const status = dbOk ? (tiles.ok ? 'ok' : 'degraded') : 'down';
    return {
      httpStatus: dbOk ? 200 : 503,
      body: {
        status,
        version: ctx.cfg.appVersion,
        time: new Date().toISOString(),
        services: {
          api: 'ok',
          database: dbOk ? 'ok' : 'down',
          tiles: tiles.ok ? 'ok' : 'down',
          search: dbOk ? 'ok' : 'down',
        },
        mapData: manifest
          ? { version: manifest.version, generatedAt: manifest.generatedAt,
              sourceTimestamp: manifest.source.timestamp ?? null, isSynthetic: manifest.isSynthetic }
          : null,
      },
    };
  });

  app.get('/health', { config: { rateLimit: false } }, async (_req, reply) => {
    reply.header('Cache-Control', 'no-store');
    const result = await checkHealth();
    return reply.code(result.httpStatus).send(result.body);
  });
}
