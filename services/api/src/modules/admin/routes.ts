import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { withTransaction } from '../../db/pool.js';
import { badRequest, forbidden, notFound } from '../../lib/errors.js';
import { slugifyGroupCode } from '../../lib/group-code.js';
import { guard, invalidateAllSessions, requireUser } from '../../plugins/auth.js';
import { writeAudit } from '../audit/audit-writer.js';
import { serverStatus } from './status.js';
import { GroupTermsSchema } from './group-terms.js';

const SettingBody = z.object({ value: z.unknown() });
const KeyParams = z.object({ key: z.string().regex(/^[a-z][a-z0-9_.]{2,63}$/) });
const RolePermsBody = z.object({ permissions: z.array(z.string().regex(/^[a-z][a-z0-9_.]{2,63}$/)).max(64) });
const RoleParams = z.object({ code: z.string().regex(/^[a-z_]{3,32}$/) });
/** Grupo con nombre libre (0016): el código se deriva del nombre en el servidor. */
const CreateGroupBody = z.object({
  name: z.string().trim().min(2).max(60),
  colorHex: z.string().regex(/^#[0-9A-Fa-f]{6}$/).optional(),
});
/** Colores para grupos nuevos cuando el cliente no elige ninguno. */
const GroupParams = z.object({ code: z.string().regex(/^[A-Z0-9][A-Z0-9_-]{0,30}$/) });
const RenameGroupBody = z.object({ name: z.string().trim().min(2).max(60) }).strict();
const GROUP_PALETTE = ['#6A1B9A', '#EF6C00', '#2E7D32', '#00838F', '#AD1457', '#4527A0'];

/** Validadores por clave para no aceptar configuraciones absurdas. */
const SETTING_VALIDATORS: Record<string, z.ZodType> = {
  'ui.group_terms': GroupTermsSchema,
  'proximity.radii_m': z.array(z.number().int().min(10).max(50000)).min(1).max(12),
  'proximity.max_custom_radius_m': z.number().int().min(100).max(50000),
  'proximity.max_results': z.number().int().min(10).max(5000),
  'map.default_center': z.object({ lat: z.number().min(19.5).max(23.6), lon: z.number().min(-85.2).max(-74) }),
  'map.default_zoom': z.number().int().min(5).max(18),
  'map.max_points': z.number().int().min(100).max(10000),
  'privacy.retention_days_inactive': z.number().int().min(30).max(36500),
  'security.session_hours': z.number().int().min(1).max(24),
  'security.max_failed_logins': z.number().int().min(3).max(20),
  'geo.allowed_bbox': z.object({ west: z.number(), south: z.number(), east: z.number(), north: z.number() }),
  // Operación de pases (0011): todo editable desde la administración.
  'personnel.near_radius_m': z.number().int().min(100).max(200000),
  'personnel.max_results': z.number().int().min(5).max(500),
  'passes.default_days': z.number().int().min(1).max(365),
  'passes.max_active_per_person': z.number().int().min(1).max(20),
  'passes.marker_icon': z.object({
    icon: z.string().trim().min(1).max(60),
    colorHex: z.string().regex(/^#[0-9A-Fa-f]{6}$/),
    size: z.number().int().min(10).max(64),
  }),
  'personnel.marker_icon': z.object({
    icon: z.string().trim().min(1).max(60),
    colorHex: z.string().regex(/^#[0-9A-Fa-f]{6}$/),
    size: z.number().int().min(10).max(64),
  }),
  'zones.palette': z.array(z.string().regex(/^#[0-9A-Fa-f]{6}$/)).min(1).max(24),
  'zones.max_radius_m': z.number().int().min(100).max(200000),
  'zones.max_results': z.number().int().min(10).max(20000),
  'inmate.statuses': z.array(z.string().trim().min(1).max(60)).max(24),
  'inmate.risk_levels': z.array(z.string().trim().min(1).max(40)).max(24),
  'oracle.row_cap': z.number().int().min(100).max(500000),
  'oracle.timeout_ms': z.number().int().min(1000).max(300000),
};

export async function adminRoutes(app: FastifyInstance): Promise<void> {
  const { ctx } = app;

  app.get('/admin/dashboard', { preHandler: guard('system.status') }, async () => {
    const { rows } = await ctx.db.query(`SELECT
      (SELECT count(*)::int FROM directory.persons) AS persons_total,
      (SELECT count(*)::int FROM directory.persons WHERE is_active) AS persons_active,
      (SELECT count(*)::int FROM directory.persons WHERE is_synthetic) AS persons_synthetic,
      (SELECT json_object_agg(g.code, (SELECT count(*) FROM directory.person_memberships m WHERE m.group_id = g.id))
         FROM directory.person_groups g) AS by_group,
      (SELECT count(*)::int FROM geo.person_locations) AS locations_total,
      (SELECT coalesce(json_object_agg(precision_level, n), '{}') FROM
         (SELECT precision_level, count(*) n FROM geo.person_locations GROUP BY 1) t) AS by_precision,
      (SELECT coalesce(json_object_agg(validation_status, n), '{}') FROM
         (SELECT validation_status, count(*) n FROM geo.person_locations GROUP BY 1) t) AS by_validation,
      (SELECT count(*)::int FROM identity.users WHERE is_active) AS users_active,
      (SELECT count(*)::int FROM geo.addresses) AS addresses,
      (SELECT count(*)::int FROM geo.municipalities) AS municipalities,
      (SELECT count(*)::int FROM geo.points_of_interest) AS pois,
      (SELECT count(*)::int FROM directory.import_jobs WHERE created_at > now() - interval '7 days') AS imports_7d,
      (SELECT count(*)::int FROM geo.zones WHERE is_active) AS zones_active,
      (SELECT count(*)::int FROM directory.inmates WHERE is_active) AS inmates_active,
      (SELECT count(*)::int FROM directory.passes WHERE returned_at IS NULL AND cancelled_at IS NULL
         AND now() >= starts_at AND now() <= ends_at) AS passes_active,
      (SELECT count(*)::int FROM directory.personnel WHERE is_active) AS personnel_active,
      (SELECT count(*)::int FROM directory.oracle_connectors WHERE enabled) AS oracle_connectors`);
    return rows[0];
  });

  app.get('/admin/status', { preHandler: guard('system.status') }, async () => serverStatus(ctx));

  app.get('/admin/settings', { preHandler: guard('settings.manage') }, async () => {
    const { rows } = await ctx.db.query(
      `SELECT key, value, description, updated_at AS "updatedAt" FROM catalog.system_settings ORDER BY key`,
    );
    return { items: rows };
  });

  app.put('/admin/settings/:key', { preHandler: guard('settings.manage') }, async (req) => {
    const { key } = KeyParams.parse(req.params);
    const validator = SETTING_VALIDATORS[key];
    if (!validator) throw badRequest('Clave de configuración no editable');
    const value = validator.parse(SettingBody.parse(req.body).value);
    await withTransaction(ctx.db, async (c) => {
      await c.query(
        `INSERT INTO catalog.system_settings (key, value, description, updated_at, updated_by)
         VALUES ($1, $2::jsonb, $1, now(), $3)
         ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = now(), updated_by = EXCLUDED.updated_by`,
        [key, JSON.stringify(value), requireUser(req).id],
      );
      await writeAudit(c, req, { action: 'settings.update', entityType: 'setting', entityId: key });
    });
    ctx.settings.invalidate();
    return { key, value };
  });

  app.get('/admin/roles', { preHandler: guard('users.manage') }, async () => {
    const { rows } = await ctx.db.query(
      `SELECT r.code, r.name, r.rank, r.description,
              ARRAY(SELECT permission_code FROM security.role_permissions rp WHERE rp.role_id = r.id
                    ORDER BY 1) AS permissions,
              (SELECT count(*)::int FROM identity.users u WHERE u.role_id = r.id) AS users
         FROM security.roles r ORDER BY r.rank DESC`,
    );
    const perms = await ctx.db.query('SELECT code, description FROM security.permissions ORDER BY code');
    return { roles: rows, permissions: perms.rows };
  });

  app.put('/admin/roles/:code/permissions', { preHandler: guard('users.manage') }, async (req) => {
    const actor = requireUser(req);
    if (actor.role !== 'superadmin') throw forbidden('Solo el superadministrador modifica roles');
    const { code } = RoleParams.parse(req.params);
    if (code === 'superadmin') throw badRequest('El rol superadministrador no se modifica');
    const { permissions } = RolePermsBody.parse(req.body);
    await withTransaction(ctx.db, async (c) => {
      const role = await c.query<{ id: number }>('SELECT id FROM security.roles WHERE code = $1', [code]);
      if (!role.rows[0]) throw notFound('Rol inexistente');
      const id = role.rows[0].id;
      await c.query('DELETE FROM security.role_permissions WHERE role_id = $1', [id]);
      await c.query(
        `INSERT INTO security.role_permissions (role_id, permission_code)
         SELECT $1, p FROM unnest($2::text[]) AS p`, [id, permissions],
      );
      await writeAudit(c, req, { action: 'role.permissions_set', entityType: 'role', entityId: code,
        details: { permissions } });
    });
    invalidateAllSessions();
    return { ok: true };
  });

  app.get('/groups', { preHandler: guard('persons.read') }, async (req) => {
    const user = requireUser(req);
    const visible = ctx.groups.filter((g) => user.permissions.has(g.readPermission));
    const { rows } = await ctx.db.query<{ group_id: number; n: number }>(
      `SELECT group_id, count(*)::int AS n FROM directory.person_memberships m
         JOIN directory.persons p ON p.id = m.person_id AND p.is_active
        WHERE group_id = ANY($1::smallint[]) AND (p.visibility = 'normal' OR $2::boolean)
          AND EXISTS (SELECT 1 FROM directory.person_memberships origin
            WHERE origin.person_id = p.id AND origin.group_id = ANY($1::smallint[])
              AND origin.group_id IN (SELECT id FROM directory.person_groups WHERE code IN ('A','B')))
        GROUP BY group_id`, [visible.map((g) => g.id), user.rank >= 80],
    );
    const counts = new Map(rows.map((r) => [r.group_id, r.n]));
    return { items: visible.map((g) => ({ code: g.code, name: g.name, colorHex: g.colorHex,
      activeMembers: counts.get(g.id) ?? 0 })) };
  });

  /**
   * Crea un grupo con nombre libre («Estudiantes», «Profesores»…).
   * El código es el slug del nombre (si ya existe, se devuelve ese grupo:
   * la operación es idempotente). El grupo hereda `groups.b.read`, así que
   * lo ve quien puede consultar los registros propios. Tras crear, se
   * recarga la lista de grupos en memoria: sin reiniciar el API.
   */
  app.post('/groups', { preHandler: guard('groups.manage') }, async (req, reply) => {
    requireUser(req);
    const body = CreateGroupBody.parse(req.body);
    const baseCode = slugifyGroupCode(body.name);
    if (!baseCode) throw badRequest('El nombre del grupo no contiene letras ni dígitos válidos');
    let created = false;
    const group = await withTransaction(ctx.db, async (c) => {
      await c.query("SELECT pg_advisory_xact_lock(hashtext('lexair.person_groups_create'))");
      let code = baseCode;
      for (let n = 2; ; n++) {
        const { rows } = await c.query<{ id: number; code: string; name: string; color_hex: string }>(
          'SELECT id, code, name, color_hex FROM directory.person_groups WHERE code = $1', [code]);
        if (!rows[0]) break;
        if (rows[0].name.toLowerCase() === body.name.toLowerCase()) return rows[0];
        code = `${baseCode.slice(0, 28)}-${n}`;
      }
      const { rows: all } = await c.query<{ n: number }>(
        'SELECT count(*)::int AS n FROM directory.person_groups');
      const colorHex = (body.colorHex ?? GROUP_PALETTE[(all[0]?.n ?? 0) % GROUP_PALETTE.length])!.toUpperCase();
      const { rows } = await c.query<{ id: number; code: string; name: string; color_hex: string }>(
        `INSERT INTO directory.person_groups (code, name, description, read_permission, color_hex)
         VALUES ($1, $2, $3, 'groups.b.read', $4)
         RETURNING id, code, name, color_hex`,
        [code, body.name, `Grupo con nombre creado desde la aplicación`, colorHex],
      );
      created = true;
      await writeAudit(c, req, {
        action: 'group.create', entityType: 'person_group', entityId: code,
        details: { name: body.name, readPermission: 'groups.b.read' },
      });
      return rows[0]!;
    });
    // Refrescar la caché cargada al arrancar para que el grupo sea usable ya.
    const { rows } = await ctx.db.query<{ id: number; code: string; name: string;
        read_permission: string; color_hex: string }>(
      'SELECT id, code, name, read_permission, color_hex FROM directory.person_groups ORDER BY id');
    ctx.groups = rows.map((r) => ({ id: r.id, code: r.code, name: r.name,
      readPermission: r.read_permission, colorHex: r.color_hex }));
    reply.code(created ? 201 : 200);
    return { id: group.id, code: group.code, name: group.name, colorHex: group.color_hex,
      readPermission: 'groups.b.read', created };
  });
  // Cambia únicamente el nombre visible; no cambia el código ni los permisos.
  app.patch('/groups/:code', { preHandler: guard('groups.manage') }, async (req) => {
    const user = requireUser(req);
    const { code } = GroupParams.parse(req.params);
    const { name } = RenameGroupBody.parse(req.body);
    const visible = ctx.groups.find((g) => g.code === code && user.permissions.has(g.readPermission));
    if (!visible) throw notFound('Grupo no encontrado o sin permiso');
    const updated = await withTransaction(ctx.db, async (c) => {
      const { rows } = await c.query<{ id: number; code: string; name: string; color_hex: string }>(
        'UPDATE directory.person_groups SET name = $2 WHERE code = $1 RETURNING id, code, name, color_hex',
        [code, name]);
      if (!rows[0]) throw notFound('Grupo no encontrado');
      await writeAudit(c, req, { action: 'group.rename', entityType: 'person_group', entityId: code,
        details: { name } });
      return rows[0];
    });
    ctx.groups = ctx.groups.map((g) => g.code === code ? { ...g, name: updated.name } : g);
    return { code: updated.code, name: updated.name, colorHex: updated.color_hex };
  });

}
