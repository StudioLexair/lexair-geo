import Fastify from 'fastify';
import jwt from '@fastify/jwt';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { qualityRoutes } from '../../src/modules/quality/routes.js';
import { invalidateAllSessions } from '../../src/plugins/auth.js';
import type { AppContext } from '../../src/types.js';

/** Simula únicamente la BD; las rutas y sus prehandlers son los reales. */
async function setup(perms: string[], role = 'prueba') {
  const query = vi.fn(async (sql: string) => {
    if (sql.includes('FROM security.sessions')) {
      return { rows: [{ id: 'user-1', username: 'prueba', display_name: 'Prueba',
        must_change_password: false, role, rank: 60, perms }] };
    }
    if (sql.includes('FROM directory.import_jobs')) {
      return { rows: [{ failed_jobs: 4, error_rows: 9 }] };
    }
    if (sql.includes('AS with_location')) {
      return { rows: [{ total: 0, with_location: 0, validated: 0, pending: 0, rejected: 0,
        missing_phone: 0, missing_address: 0, missing_photo: 0, no_location: 0 }] };
    }
    if (sql.includes('SELECT count(*)::int AS n FROM filtered')) return { rows: [{ n: 0 }] };
    return { rows: [] };
  });
  const app = Fastify();
  await app.register(jwt, { secret: 'test-secret-'.repeat(5) });
  app.decorate('ctx', {
    db: { query },
    groups: [{ id: 1, code: 'A', name: 'A', readPermission: 'groups.a.read', colorHex: '#000000' }],
  } as unknown as AppContext);
  await app.register(qualityRoutes);
  await app.ready();
  const token = app.jwt.sign({ sid: 'session-1', sub: 'user-1' });
  return { app, query, headers: { authorization: `Bearer ${token}` } };
}

afterEach(() => invalidateAllSessions());

describe('permisos del informe de calidad', () => {
  it('rechaza inferencias sensibles antes de consultar datos sin permiso exacto', async () => {
    const { app, query, headers } = await setup(['persons.read', 'groups.a.read']);
    try {
      for (const url of ['/quality/summary', '/quality/duplicates',
        '/quality/persons?kind=missing-phone', '/quality/persons?kind=missing-address']) {
        const response = await app.inject({ method: 'GET', url, headers });
        expect(response.statusCode, url).toBe(403);
      }
      expect(query.mock.calls.every(([sql]) => sql.includes('FROM security.sessions'))).toBe(true);
    } finally {
      await app.close();
    }
  });

  it('reserva el diagnóstico de fusión al superadministrador aun con permisos parciales', async () => {
    const perms = ['persons.read', 'persons.write', 'locations.exact.read', 'groups.manage',
      'zones.read', 'passes.read', 'groups.a.read'];
    const { app, query, headers } = await setup(perms, 'admin');
    try {
      const response = await app.inject({ method: 'GET',
        url: '/quality/duplicates/review?a=00000000-0000-4000-8000-000000000001&b=00000000-0000-4000-8000-000000000002',
        headers });
      expect(response.statusCode).toBe(403);
      expect(query.mock.calls.every(([sql]) => sql.includes('FROM security.sessions'))).toBe(true);
    } finally {
      await app.close();
    }
  });

  it('no consulta ni expone importaciones globales sin imports.run', async () => {
    const { app, query, headers } = await setup(['persons.read', 'groups.a.read', 'locations.exact.read']);
    try {
      const response = await app.inject({ method: 'GET', url: '/quality/summary', headers });
      expect(response.statusCode).toBe(200);
      expect(response.json().failedImportJobs30d).toBeNull();
      expect(response.json().importErrorRows30d).toBeNull();
      expect(query.mock.calls.some(([sql]) => sql.includes('FROM directory.import_jobs'))).toBe(false);
    } finally {
      await app.close();
    }
  });

  it('entrega estadísticas de importación únicamente con el permiso correspondiente', async () => {
    const { app, headers } = await setup(['persons.read', 'groups.a.read', 'locations.exact.read', 'imports.run']);
    try {
      const response = await app.inject({ method: 'GET', url: '/quality/summary', headers });
      expect(response.statusCode).toBe(200);
      expect(response.json().failedImportJobs30d).toBe(4);
      expect(response.json().importErrorRows30d).toBe(9);
    } finally {
      await app.close();
    }
  });
});
