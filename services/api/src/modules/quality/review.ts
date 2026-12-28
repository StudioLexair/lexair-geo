import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { conflict, forbidden, notFound } from '../../lib/errors.js';
import { guard, requireUser } from '../../plugins/auth.js';
import { visibilityFor } from '../persons/routes.js';
import { compareReviewField } from './review-fields.js';
import { reviewFlags } from './review-flags.js';
import { reviewPlan } from './review-plan.js';

const uuid = z.uuid().transform((value) => value.toLowerCase());
const Query = z.object({ a: uuid, b: uuid, survivor: uuid.optional() })
  .refine((v) => v.a !== v.b, { message: 'Las dos fichas deben ser distintas' })
  .refine((v) => !v.survivor || v.survivor === v.a || v.survivor === v.b,
    { message: 'La ficha propuesta debe pertenecer a la pareja' });

const FIELDS = ['code', 'given_names', 'family_names', 'phone', 'notes', 'cdr', 'defense_zone',
  'is_synthetic', 'visibility', 'consent_status', 'consent_recorded_at', 'data_source',
  'retention_until'] as const;
type Field = typeof FIELDS[number];
type Value = string | boolean | null;
type ReviewRow = Record<Field, Value> & {
  id: string; is_active: boolean; all_groups_visible: boolean; groups: string[];
  has_photo: boolean; has_location: boolean; has_inmate: boolean;
  zone_count: number; related_pass_count: number;
};

/**
 * Diagnóstico preliminar de solo lectura. No emite token de confirmación,
 * no resuelve conflictos y no permite fusionar; sus resultados caducan tan
 * pronto cambie cualquier dato. Una sola consulta ofrece una instantánea PG.
 */
export async function duplicateReviewRoutes(app: FastifyInstance): Promise<void> {
  app.get('/quality/duplicates/review', {
    preHandler: guard('persons.read', 'persons.write', 'locations.exact.read',
      'groups.manage', 'zones.read', 'passes.read'),
  }, async (req) => {
    const user = requireUser(req);
    // Restricción deliberadamente conservadora mientras no haya autorización
    // granular para TODAS las relaciones, incluidas referencias cruzadas.
    if (user.role !== 'superadmin') throw forbidden('Diagnóstico reservado al superadministrador');
    const q = Query.parse(req.query);
    const v = visibilityFor(app.ctx, req);
    const { rows } = await app.ctx.db.query<ReviewRow>(
      `SELECT p.id, p.code, p.given_names, p.family_names, p.phone, p.notes,
              p.cdr, p.defense_zone, p.is_synthetic, p.visibility, p.consent_status,
              p.consent_recorded_at::text, p.data_source, p.retention_until::text, p.is_active,
              NOT EXISTS (SELECT 1 FROM directory.person_memberships m
                WHERE m.person_id = p.id AND NOT (m.group_id = ANY($1::smallint[]))) AS all_groups_visible,
              ARRAY(SELECT g.code FROM directory.person_memberships m
                JOIN directory.person_groups g ON g.id = m.group_id
                WHERE m.person_id = p.id AND m.group_id = ANY($1::smallint[]) ORDER BY g.code) AS groups,
              EXISTS (SELECT 1 FROM directory.person_photos ph WHERE ph.person_id = p.id) AS has_photo,
              EXISTS (SELECT 1 FROM geo.person_locations l WHERE l.person_id = p.id) AS has_location,
              EXISTS (SELECT 1 FROM directory.inmates i WHERE i.person_id = p.id) AS has_inmate,
              (SELECT count(*)::int FROM geo.zone_members z WHERE z.person_id = p.id) AS zone_count,
              (SELECT count(*)::int FROM directory.passes pa
                WHERE pa.person_id = p.id OR pa.intern_id = p.id) AS related_pass_count
         FROM directory.persons p
        WHERE p.id = ANY($3::uuid[])
          AND EXISTS (SELECT 1 FROM directory.person_memberships m
            WHERE m.person_id = p.id AND m.group_id = ANY($1::smallint[]) AND m.group_id IN (SELECT id FROM directory.person_groups WHERE code IN ('A','B')))
          AND (p.visibility = 'normal' OR $2::boolean)`,
      [v.groupIds, v.restricted, [q.a, q.b]],
    );
    if (rows.length !== 2 || rows.some((r) => !r.all_groups_visible)) {
      throw notFound('Una de las fichas no existe o no es completamente visible');
    }
    const a = rows.find((r) => r.id === q.a)!;
    const b = rows.find((r) => r.id === q.b)!;
    if (!a.is_active || !b.is_active) throw conflict('Ambas fichas deben estar activas');

    const summary = (r: ReviewRow) => ({
      id: r.id, groups: r.groups,
      hasPhoto: r.has_photo, hasLocation: r.has_location, hasInmate: r.has_inmate,
      zoneCount: r.zone_count, relatedPassCount: r.related_pass_count,
    });
    const sideA = summary(a);
    const sideB = summary(b);
    // Se conservan valores nulos tal cual: no deben confundirse con datos ocultos.
    const fields = FIELDS.map((field) => ({ field, a: a[field], b: b[field],
      different: a[field] !== b[field], comparison: compareReviewField(a[field], b[field]) }));
    const differences = new Set(fields.filter((field) => field.different).map((field) => field.field));
    return {
      kind: 'preliminary-read-only',
      canMerge: false,
      complete: false,
      a: sideA,
      b: sideB,
      fields,
      reviewFlags: reviewFlags(sideA, sideB, differences),
      // La selección no produce una autorización ni habilita escritura.
      plan: !q.survivor ? null : q.survivor === q.a
        ? reviewPlan(q.a, q.b, sideA, sideB)
        : reviewPlan(q.b, q.a, sideB, sideA),
      warnings: [
        'Solo lectura: este diagnóstico no permite fusionar ni garantiza conservación o reversión.',
        'No compara contenido de fotografías, ubicaciones, internos, zonas ni pases.',
        'Los datos pueden cambiar; antes de fusionar se requiere una nueva vista previa transaccional.',
      ],
    };
  });
}
