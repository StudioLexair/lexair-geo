import { describe, expect, it, vi } from 'vitest';
import { loadConfig } from '../../src/config.js';
import { sanitizeDetails, writeAudit } from '../../src/modules/audit/audit-writer.js';
import type { DbClient } from '../../src/db/pool.js';
import {
  checkPasswordPolicy, generateTemporaryPassword, hashPassword, verifyPassword,
} from '../../src/modules/auth/password.js';
import { csvCell } from '../../src/modules/exports/routes.js';
import { fromPgError } from '../../src/lib/errors.js';

describe('contraseñas', () => {
  it('hash argon2id verificable', async () => {
    const h = await hashPassword('Clave-De-Prueba-123');
    expect(h.startsWith('$argon2id$')).toBe(true);
    expect(await verifyPassword(h, 'Clave-De-Prueba-123')).toBe(true);
    expect(await verifyPassword(h, 'otra')).toBe(false);
    expect(await verifyPassword('basura', 'x')).toBe(false);
  });
  it('política de contraseñas', () => {
    expect(checkPasswordPolicy('corta', 'ana').ok).toBe(false);
    expect(checkPasswordPolicy('solominusculaslargas', 'ana').ok).toBe(false);
    expect(checkPasswordPolicy('Operador-2026-xyz', 'operador').ok).toBe(false);
    expect(checkPasswordPolicy('Buena-Clave-2026', 'ana').ok).toBe(true);
  });
  it('contraseñas temporales aleatorias y distintas', () => {
    const a = generateTemporaryPassword();
    expect(a).toMatch(/^[A-Za-z0-9]{6}-[A-Za-z0-9]{6}-[A-Za-z0-9]{6}!$/);
    expect(generateTemporaryPassword()).not.toBe(a);
  });
});

describe('auditoría', () => {
  it('elimina claves sensibles', () => {
    expect(sanitizeDetails({ password: 'x', lat: 1, lon: 2, token: 't', code: 'A1', fields: ['phone', 'lat'] }))
      .toEqual({ code: 'A1', fields: ['phone'] });
  });
  it('omite variantes frecuentes de claves de coordenadas y secretos', () => {
    expect(sanitizeDetails({ latitud: 22, long: -79, geo_json: '{}', coords: [1, 2],
      bounding_box: [1, 2], api_token: 'x', data: { geometry: {}, lat: 22 }, valid: true }))
      .toEqual({ data: {}, valid: true });
  });
  it('sanea objetos y listas anidados sin modificar los originales', () => {
    const source = { info: { code: 'A1', token: 'oculto', point: { lat: 22, lon: -79, label: 'punto' } },
      changes: [{ password: 'x', name: 'ok' }, ['lat', 'phone', { secret: 'x', ok: true }]] };
    expect(sanitizeDetails(source)).toEqual({
      info: { code: 'A1', point: { label: 'punto' } },
      changes: [{ name: 'ok' }, ['phone', { ok: true }]],
    });
    expect(source.info.token).toBe('oculto');
  });
  it('limita profundidad y longitud y soporta ciclos y referencias compartidas', () => {
    const circular: Record<string, unknown> = { ok: true };
    circular.self = circular;
    const shared = { safe: 7, token: 'x' };
    let deep: Record<string, unknown> = { secret: 'x' };
    for (let i = 0; i < 10; i++) deep = { level: deep };
    const result = sanitizeDetails({ circular, first: shared, second: shared,
      many: Array.from({ length: 60 }, (_, i) => i), deep });
    expect(result.circular).toEqual({ ok: true, self: '[circular]' });
    expect(result.first).toEqual({ safe: 7 });
    expect(result.second).toEqual({ safe: 7 });
    expect(result.many).toHaveLength(50);
    expect(JSON.stringify(result.deep)).not.toContain('secret');
    expect(JSON.stringify(result.deep)).toContain('[truncado]');
  });
  it('no serializa objetos especiales ni propiedades peligrosas', () => {
    const nested = JSON.parse('{"__proto__":{"polluted":true},"constructor":"x","ok":1}') as Record<string, unknown>;
    const result = sanitizeDetails({ nested, bytes: Buffer.from('no registrar'), date: new Date('2026-01-01T00:00:00Z') });
    expect(result).toEqual({ nested: { ok: 1 }, bytes: '[tipo no admitido]', date: '2026-01-01T00:00:00.000Z' });
    expect(({} as Record<string, unknown>).polluted).toBeUndefined();
  });
  it('escribe solo detalles saneados en la consulta de auditoría', async () => {
    const query = vi.fn(async (_sql: string, _params: unknown[]) => ({ rows: [] }));
    const db = { query } as unknown as DbClient;
    await writeAudit(db, null, { action: 'person.test', entityType: 'person',
      details: { context: { coordinates: [22, -79], token: 'x', result: 'ok' } } });
    expect(query).toHaveBeenCalledTimes(1);
    const params = query.mock.calls[0]![1] as unknown[];
    expect(JSON.parse(params[7] as string)).toEqual({ context: { result: 'ok' } });
  });
});

describe('configuración', () => {
  it('exige secretos', () => {
    expect(() => loadConfig({ DATABASE_URL: 'postgres://x/y' })).toThrow(/JWT_SECRET/);
    expect(() => loadConfig({ DATABASE_URL: 'postgres://x/y', JWT_SECRET: 'corto' })).toThrow();
    const cfg = loadConfig({ DATABASE_URL: 'postgres://x/y', JWT_SECRET: 'z'.repeat(40) });
    expect(cfg.dbPoolMax).toBe(12);
    expect(cfg.port).toBe(3000);
  });
});

describe('exportación y errores', () => {
  it('neutraliza fórmulas CSV y escapa comillas', () => {
    expect(csvCell('=CMD()')).toBe("'=CMD()");
    expect(csvCell('a,"b"')).toBe('"a,""b"""');
    expect(csvCell(null)).toBe('');
  });
  it('traduce errores PostgreSQL', () => {
    expect(fromPgError({ code: '23505', constraint: 'x' })?.statusCode).toBe(409);
    expect(fromPgError({ code: '23514' })?.statusCode).toBe(400);
    expect(fromPgError({ code: '57014' })?.statusCode).toBe(503);
    expect(fromPgError({})).toBeNull();
  });
});
