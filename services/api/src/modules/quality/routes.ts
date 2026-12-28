import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { buildPage, PaginationQuery, offsetOf } from '../../lib/pagination.js';
import { guard, requireUser } from '../../plugins/auth.js';
import { PERSON_JOINS, PERSON_SELECT, PERSON_VISIBLE, toPersonDto, type PersonRow } from '../persons/dto.js';
import { COUNT_CAP } from '../persons/repo.js';
import { visibilityFor } from '../persons/routes.js';
import { duplicateReviewRoutes } from './review.js';

/**
 * Calidad de datos (VIG-31) y duplicados probables en modo informe
 * (VIG-09, primera parte): conteos y listas accionables sobre las
 * personas visibles y activas. Nada aquí fusiona ni borra fichas; el
 * detector solo señala parejas que conviene revisar a mano.
 */

const visibleFor = (alias: string) => `
  EXISTS (SELECT 1 FROM directory.person_memberships vm_${alias}
           WHERE vm_${alias}.person_id = ${alias}.id AND vm_${alias}.group_id = ANY($1::smallint[]) AND vm_${alias}.group_id IN (SELECT id FROM directory.person_groups WHERE code IN ('A','B')))
  AND (${alias}.visibility = 'normal' OR $2::boolean)`;

/** Puntuación mínima para enseñar una pareja como duplicado probable. */
const DUPLICATE_MIN_SCORE = 60;

/** Teléfono normalizado a dígitos (la columna admite espacios, +, -, ( )). */
const phoneDigits = (alias: string) => `regexp_replace(${alias}.phone, '[^0-9]', '', 'g')`;

const DUPLICATES_CTE = `
  WITH candidates AS (
    SELECT ${phoneDigits('p1')} AS phone1,
           ${phoneDigits('p2')} AS phone2,
           similarity(p1.full_name_norm, p2.full_name_norm) AS name_sim,
           CASE WHEN l1.address_norm IS NOT NULL AND l2.address_norm IS NOT NULL
                THEN similarity(l1.address_norm, l2.address_norm) ELSE 0 END AS addr_sim,
           similarity(p1.code, p2.code) AS code_sim,
           (l1.municipality_id IS NOT NULL AND l1.municipality_id = l2.municipality_id) AS same_muni,
           p1.id AS id1, p2.id AS id2
      FROM directory.persons p1
      JOIN directory.persons p2 ON p2.id > p1.id
      LEFT JOIN geo.person_locations l1 ON l1.person_id = p1.id
      LEFT JOIN geo.person_locations l2 ON l2.person_id = p2.id
     WHERE p1.is_active AND p2.is_active
       AND ${visibleFor('p1')} AND ${visibleFor('p2')}
       AND ((${phoneDigits('p1')} <> '' AND length(${phoneDigits('p1')}) >= 7
               AND ${phoneDigits('p1')} = ${phoneDigits('p2')})
            OR similarity(p1.full_name_norm, p2.full_name_norm) >= 0.55)
  ), scored AS (
    SELECT id1, id2, name_sim, addr_sim, code_sim, same_muni,
           (phone1 <> '' AND length(phone1) >= 7 AND phone1 = phone2) AS phone_match,
           LEAST(100, GREATEST(0, round(
             (CASE WHEN phone1 <> '' AND length(phone1) >= 7 AND phone1 = phone2 THEN 45 ELSE 0 END)
             + name_sim * 30
             + (CASE WHEN addr_sim >= 0.5 THEN addr_sim * 15 ELSE 0 END)
             + (CASE WHEN code_sim >= 0.7 THEN 10 ELSE 0 END)
           )))::int AS score
      FROM candidates
  ), filtered AS (
    SELECT * FROM scored WHERE score >= ${DUPLICATE_MIN_SCORE}
  )`;

type PairRow = PersonRow & { match_id: string };
type ScoredPair = {
  id1: string; id2: string; score: number;
  phone_match: boolean; name_sim: number; addr_sim: number; code_sim: number; same_muni: boolean;
};

const pairReasons = (r: ScoredPair): string[] => {
  const reasons: string[] = [];
  if (r.phone_match) reasons.push('same-phone');
  if (r.name_sim >= 0.55) reasons.push('similar-name');
  if (r.addr_sim >= 0.5) reasons.push('similar-address');
  if (r.code_sim >= 0.7) reasons.push('similar-code');
  if (r.same_muni) reasons.push('same-municipality');
  return reasons;
};

const KindQuery = PaginationQuery.extend({
  kind: z.enum(['missing-phone', 'missing-address', 'missing-photo', 'no-location']),
});

const KIND_CONDITIONS: Record<z.infer<typeof KindQuery>['kind'], string> = {
  'missing-phone': `(p.phone IS NULL OR btrim(p.phone) = '')`,
  'missing-address': `(l.person_id IS NOT NULL AND (l.address_text IS NULL OR btrim(l.address_text) = ''))`,
  'missing-photo': `pp.person_id IS NULL`,
  'no-location': `l.person_id IS NULL`,
};

export async function qualityRoutes(app: FastifyInstance): Promise<void> {
  const { ctx } = app;
  // El resumen y los filtros revelan si existe teléfono o dirección; además,
  // la puntuación de duplicados se calcula con esos datos. No basta con
  // ocultar los valores en el DTO: también hay que proteger las inferencias.
  const read = { preHandler: guard('persons.read', 'locations.exact.read') };
  await duplicateReviewRoutes(app);

  app.get('/quality/summary', read, async (req) => {
    const v = visibilityFor(ctx, req);
    const user = requireUser(req);
    const params = [v.groupIds, v.restricted];
    const activeVisible = `p.is_active AND ${visibleFor('p')}`;

    const { rows: [totals] } = await ctx.db.query<{
      total: number; with_location: number; validated: number; pending: number; rejected: number;
      missing_phone: number; missing_address: number; missing_photo: number; no_location: number;
    }>(
      `SELECT count(*)::int AS total,
         count(*) FILTER (WHERE l.person_id IS NOT NULL)::int AS with_location,
         count(*) FILTER (WHERE l.validation_status = 'validated')::int AS validated,
         count(*) FILTER (WHERE l.validation_status = 'pending')::int AS pending,
         count(*) FILTER (WHERE l.validation_status = 'rejected')::int AS rejected,
         count(*) FILTER (WHERE p.phone IS NULL OR btrim(p.phone) = '')::int AS missing_phone,
         count(*) FILTER (WHERE l.person_id IS NOT NULL AND (l.address_text IS NULL OR btrim(l.address_text) = ''))::int AS missing_address,
         count(*) FILTER (WHERE pp.person_id IS NULL)::int AS missing_photo,
         count(*) FILTER (WHERE l.person_id IS NULL)::int AS no_location
       FROM directory.persons p
       LEFT JOIN geo.person_locations l ON l.person_id = p.id
       LEFT JOIN directory.person_photos pp ON pp.person_id = p.id
       WHERE ${activeVisible}`,
      params,
    );

    const { rows: byMunicipality } = await ctx.db.query<{
      municipalityId: number | null; name: string; n: number;
    }>(
      `SELECT l.municipality_id AS "municipalityId",
              COALESCE(mu.name, 'Sin municipio') AS name, count(*)::int AS n
         FROM geo.person_locations l
         JOIN directory.persons p ON p.id = l.person_id
         LEFT JOIN geo.municipalities mu ON mu.id = l.municipality_id
        WHERE l.validation_status = 'pending' AND p.is_active AND ${visibleFor('p')}
        GROUP BY l.municipality_id, mu.name ORDER BY n DESC LIMIT 10`,
      params,
    );
    const { rows: bySource } = await ctx.db.query<{ coordSource: string; n: number }>(
      `SELECT l.coord_source AS "coordSource", count(*)::int AS n
         FROM geo.person_locations l
         JOIN directory.persons p ON p.id = l.person_id
        WHERE l.validation_status = 'pending' AND p.is_active AND ${visibleFor('p')}
        GROUP BY l.coord_source ORDER BY n DESC`,
      params,
    );
    const { rows: byAge } = await ctx.db.query<{ bucket: string; n: number }>(
      `SELECT CASE WHEN l.updated_at < now() - interval '30 days' THEN 'gt30'
                   WHEN l.updated_at < now() - interval '8 days' THEN '8to30'
                   ELSE 'lt8' END AS bucket, count(*)::int AS n
         FROM geo.person_locations l
         JOIN directory.persons p ON p.id = l.person_id
        WHERE l.validation_status = 'pending' AND p.is_active AND ${visibleFor('p')}
        GROUP BY 1`,
      params,
    );
    // Las importaciones son globales, no filtrables por visibilidad de grupos.
    // Su listado exige imports.run; sin ese permiso no se consulta ni expone.
    let imports: { failed_jobs: number; error_rows: number } | undefined;
    if (user.permissions.has('imports.run')) {
      const result = await ctx.db.query<{ failed_jobs: number; error_rows: number }>(
        `SELECT count(*)::int AS failed_jobs, COALESCE(sum(error_rows), 0)::int AS error_rows
           FROM directory.import_jobs
          WHERE created_at >= now() - interval '30 days'
            AND status IN ('failed', 'completed_with_errors')`,
      );
      imports = result.rows[0];
    }
    const { rows: [dupCount] } = await ctx.db.query<{ n: number }>(
      `${DUPLICATES_CTE} SELECT count(*)::int AS n FROM filtered`,
      params,
    );

    const age = { lt8: 0, '8to30': 0, gt30: 0 } as Record<string, number>;
    for (const r of byAge) age[r.bucket] = r.n;

    return {
      total: totals!.total,
      withLocation: totals!.with_location,
      validated: totals!.validated,
      pending: totals!.pending,
      rejected: totals!.rejected,
      missingPhone: totals!.missing_phone,
      missingAddress: totals!.missing_address,
      missingPhoto: totals!.missing_photo,
      noLocation: totals!.no_location,
      duplicatePairs: dupCount!.n,
      pendingByMunicipality: byMunicipality,
      pendingBySource: bySource,
      pendingByAge: age,
      failedImportJobs30d: imports?.failed_jobs ?? null,
      importErrorRows30d: imports?.error_rows ?? null,
    };
  });

  app.get('/quality/duplicates', read, async (req) => {
    const q = PaginationQuery.parse(req.query);
    const v = visibilityFor(ctx, req);
    const user = requireUser(req);
    const params: unknown[] = [v.groupIds, v.restricted];

    const { rows: [countRow] } = await ctx.db.query<{ n: number }>(
      `${DUPLICATES_CTE} SELECT count(*)::int AS n FROM filtered`, params);
    const total = countRow!.n;

    const { rows: pairs } = await ctx.db.query<ScoredPair>(
      `${DUPLICATES_CTE}
       SELECT id1, id2, score, phone_match, name_sim, addr_sim, code_sim, same_muni
         FROM filtered ORDER BY score DESC, id1, id2 LIMIT $3 OFFSET $4`,
      [...params, q.pageSize, offsetOf(q)],
    );
    if (pairs.length === 0) return buildPage([], q, total, COUNT_CAP);

    const ids = [...new Set(pairs.flatMap((p) => [p.id1, p.id2]))];
    // PERSON_SELECT usa $1::smallint[] (grupos) y PERSON_VISIBLE $1/$2, así
    // que los ids van en $3: PG no puede inferir el tipo de un parámetro
    // que la consulta no referencia.
    const { rows: people } = await ctx.db.query<PairRow>(
      `${PERSON_SELECT}, p.id AS match_id ${PERSON_JOINS}
        WHERE ${PERSON_VISIBLE} AND p.id = ANY($3::uuid[])`,
      [...params, ids],
    );
    const byId = new Map(people.map((r) => [r.match_id, toPersonDto(r, user)]));
    const items = pairs.map((p) => ({
      score: p.score,
      reasons: pairReasons(p),
      a: byId.get(p.id1) ?? null,
      b: byId.get(p.id2) ?? null,
    })).filter((i) => i.a && i.b);
    return buildPage(items, q, total, COUNT_CAP);
  });

  app.get('/quality/persons', read, async (req) => {
    const q = KindQuery.parse(req.query);
    const v = visibilityFor(ctx, req);
    const user = requireUser(req);
    const whereSql = `p.is_active AND ${PERSON_VISIBLE} AND ${KIND_CONDITIONS[q.kind]}`;
    const countParams: unknown[] = [v.groupIds, v.restricted];
    const params: unknown[] = [v.groupIds, v.restricted, q.pageSize, offsetOf(q)];
    const { rows } = await ctx.db.query<PersonRow>(
      `${PERSON_SELECT} ${PERSON_JOINS} WHERE ${whereSql}
        ORDER BY p.family_names, p.given_names, p.id LIMIT $3 OFFSET $4`,
      params,
    );
    let total = offsetOf(q) + rows.length;
    if (rows.length === q.pageSize || (rows.length === 0 && q.page > 1)) {
      const c = await ctx.db.query<{ total: number }>(
        `SELECT count(*)::int AS total FROM (SELECT 1 ${PERSON_JOINS} WHERE ${whereSql} LIMIT ${COUNT_CAP}) t`,
        countParams,
      );
      total = c.rows[0]?.total ?? total;
    }
    return buildPage(rows.map((r) => toPersonDto(r, user)), q, total, COUNT_CAP);
  });
}
