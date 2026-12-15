import type { FastifyRequest } from 'fastify';
import type { DbClient } from '../../db/pool.js';

export type AuditEntry = {
  action: string;
  entityType: string;
  entityId?: string | null;
  success?: boolean;
  /** Solo metadatos: nunca contraseñas ni coordenadas. */
  details?: Record<string, unknown>;
};

const FORBIDDEN_KEYS =
  /^(.*pass(word)?.*|.*token.*|.*secret.*|lat|lon|lng|long|latitude|longitude|latitud|longitud|coord(?:inate)?s?|coordenadas?|geom(?:etry)?|geography|geografia|wkt|geojson|bbox|boundingbox)$/i;

const forbiddenName = (key: string): boolean => FORBIDDEN_KEYS.test(key.replace(/[_\s-]/g, ''));

const MAX_DEPTH = 8;
const MAX_ITEMS = 50;
const SKIP = Symbol('skip');

/**
 * Defensa en profundidad: elimina nombres sensibles también en objetos y
 * listas anidadas. No detecta secretos o coordenadas escondidos en texto libre;
 * los llamadores deben enviar solo metadatos explícitamente autorizados.
 * Se limitan profundidad y longitud, y se bloquean ciclos y objetos especiales.
 */
export function sanitizeDetails(details: Record<string, unknown> = {}): Record<string, unknown> {
  const active = new WeakSet<object>();
  function clean(value: unknown, depth: number, inArray = false): unknown {
    if (typeof value === 'string') return inArray && forbiddenName(value) ? SKIP : value;
    if (value === null || typeof value === 'boolean' || typeof value === 'number') return value;
    if (typeof value !== 'object') return SKIP;
    if (depth >= MAX_DEPTH) return '[truncado]';
    if (active.has(value)) return '[circular]';
    if (value instanceof Date) return Number.isNaN(value.getTime()) ? null : value.toISOString();
    if (!Array.isArray(value) && Object.getPrototypeOf(value) !== Object.prototype &&
        Object.getPrototypeOf(value) !== null) return '[tipo no admitido]';
    active.add(value);
    try {
      if (Array.isArray(value)) {
        const list: unknown[] = [];
        for (const item of value) {
          const safe = clean(item, depth + 1, true);
          if (safe !== SKIP) list.push(safe);
          if (list.length >= MAX_ITEMS) break;
        }
        return list;
      }
      const out: Record<string, unknown> = {};
      for (const [key, item] of Object.entries(value)) {
        if (forbiddenName(key) || ['__proto__', 'prototype', 'constructor'].includes(key)) continue;
        const safe = clean(item, depth + 1);
        if (safe !== SKIP) out[key] = safe;
        if (Object.keys(out).length >= MAX_ITEMS) break;
      }
      return out;
    } finally {
      active.delete(value);
    }
  }
  return clean(details, 0) as Record<string, unknown>;
}

export async function writeAudit(db: DbClient, req: FastifyRequest | null, e: AuditEntry): Promise<void> {
  const user = req?.auth ?? null;
  await db.query(
    `INSERT INTO audit.audit_logs
       (actor_user_id, actor_username, action, entity_type, entity_id, success, ip, details)
     VALUES ($1, $2, $3, $4, $5, $6, $7::inet, $8::jsonb)`,
    [
      user?.id ?? null,
      user?.username ?? (e.details?.['username'] as string | undefined) ?? null,
      e.action,
      e.entityType,
      e.entityId ?? null,
      e.success ?? true,
      req?.ip ?? null,
      JSON.stringify(sanitizeDetails(e.details)),
    ],
  );
}
