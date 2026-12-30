import type { PoolClient } from 'pg';
import { normalizeText } from '../../lib/text.js';
import { locateBetweenStreets, type BetweenResult } from '../geocoding/between-streets-repo.js';
import { composeAddress, type ReclusoRow } from './reclusos-xml-parser.js';
import type { Visibility } from '../persons/repo.js';
import { auditImported, importConflict, lockImportAccess } from './import-access.js';

const BATCH = 500;

export type ReclusosOutcome = {
  total: number;
  ok: number;
  inmates: number;
  located: number;
  streetCandidates: number;
  streetApplied: number;
  streetUnresolved: number;
  errors: { row: number; message: string }[];
};

/**
 * Carga del libro de reclusos: personas por NIDENTIDAD (upsert), membresía al
 * grupo destino, ficha de interno (unidad + ingreso real) y ubicación
 * aproximada por municipio. La precisión exacta llega después con el kardex.
 */
type ReclusosDeps = {
  db: PoolClient;
  settings: { number(key: string, fallback: number): Promise<number> };
};

export async function importReclusos(
  ctx: ReclusosDeps,
  rows: ReclusoRow[],
  muniMap: Map<string, number>,
  opts: { groupId: number; classificationId?: number; userId: string; dryRun: boolean; rowCap: number; visibility: Visibility; username: string; ip: string; geocodeStreets?: boolean },
): Promise<ReclusosOutcome> {
  const errors: { row: number; message: string }[] = [];
  const capped = rows.slice(0, opts.rowCap);
  rows.slice(opts.rowCap).forEach((_, i) =>
    errors.push({ row: opts.rowCap + i + 1, message: 'supera el límite de filas por importación (xml.row_cap)' }));

  const usedInternCodes = new Set<string>();
  const batchRows = capped.map((r, i) => {
    const rowNo = i + 1;
    const address = composeAddress(r);
    const muniId = r.municipio ? (muniMap.get(normalizeText(r.municipio)) ?? null) : null;
    if (!r.municipio) {
      errors.push({ row: rowNo, message: 'falta municipio: no se guardará la dirección ni se creará un punto en el mapa' });
    } else if (muniId === null) {
      errors.push({ row: rowNo, message: `municipio sin coincidencia: ${r.municipio}; no se guardará la dirección ni se creará un punto en el mapa` });
    }
    let internCode: string | null = null;
    const exped = r.expediente.trim().toUpperCase();
    if (exped) {
      if (exped.match(/^[A-Z0-9][A-Z0-9/-]{2,31}$/) && !usedInternCodes.has(exped)) {
        internCode = exped;
        usedInternCodes.add(exped);
      } else {
        errors.push({ row: rowNo, message: 'expediente duplicado o con formato no válido (se ignora)' });
      }
    }
    return {
      row: rowNo,
      code: r.nidentidad,
      given: [r.nombre1, r.nombre2].filter(Boolean).join(' ').trim(),
      family: [r.apellido1, r.apellido2].filter(Boolean).join(' ').trim(),
      address,
      rawAddress: r.direccion,
      muniId,
      internCode,
      cdr: (r.cdr || '').trim() || null,
      facility: r.unidad || null,
      ingreso: r.fecIngresoReal ? `Ingreso real: ${r.fecIngresoReal}` : null,
      municipio: r.municipio || null,
    };
  }).filter((r) => r.given.length > 0 && r.family.length > 0);

  const matches = new Map<string, BetweenResult>();
  const keyFor = (r: { muniId: number | null; rawAddress: string }) => `${r.muniId}|${normalizeText(r.rawAddress)}`;
  if (opts.geocodeStreets) {
    const unique = new Map(batchRows.filter((r) => r.muniId !== null).map((r) => [keyFor(r), r]));
    const requests = [...unique.entries()];
    // Limita el paralelismo; nunca crea ni modifica fichas durante el cálculo.
    for (let i = 0; i < requests.length; i += 4) {
      await Promise.all(requests.slice(i, i + 4).map(async ([key, row]) => {
        matches.set(key, await locateBetweenStreets(ctx.db, row.rawAddress, row.muniId!));
      }));
    }
    for (const row of batchRows) {
      if (row.muniId !== null && matches.get(keyFor(row))?.status !== 'found') {
        errors.push({ row: row.row, message: 'no se pudo identificar un tramo único entre calles; solo se usará una ubicación municipal aproximada' });
      }
    }
  }
  const streetCandidates = batchRows.filter((r) => matches.get(keyFor(r))?.status === 'found').length;
  const streetUnresolved = opts.geocodeStreets
    ? batchRows.filter((r) => r.muniId !== null && matches.get(keyFor(r))?.status !== 'found').length : 0;
  if (opts.dryRun) {
    return { total: rows.length, ok: batchRows.length, inmates: batchRows.filter((r) => r.facility).length,
      located: batchRows.filter((r) => r.muniId !== null).length, streetCandidates, streetApplied: 0, streetUnresolved, errors };
  }

  let ok = 0;
  let located = 0;
  let streetApplied = 0;
  for (let i = 0; i < batchRows.length; i += BATCH) {
    const batch = batchRows.slice(i, i + BATCH);
    const data = JSON.stringify(batch.map((r) => ({
      code: r.code, given: r.given, family: r.family, address: r.address,
      muniId: r.muniId, internCode: r.internCode, facility: r.facility, ingreso: r.ingreso,
      cdr: r.cdr, ...(() => { const m = matches.get(keyFor(r));
        return m?.status === 'found' ? { streetLon: m.lon, streetLat: m.lat } : { streetLon: null, streetLat: null }; })(),
    })));
    const inserted = await (async () => {
      const c = ctx.db;
      await lockImportAccess(c, batch.map((r) => r.code), opts.visibility);
      const up = await c.query<{ n: number }>(
        `WITH src AS (
           SELECT * FROM jsonb_to_recordset($1::jsonb) AS x(code text, given text, family text, cdr text)
         ), up AS (
           INSERT INTO directory.persons AS target (code, given_names, family_names, data_source, cdr,
             consent_status, consent_recorded_at, created_by)
           SELECT code, given, family, 'reclusos_xml', cdr, 'not_required', now(), $2
             FROM src
           ON CONFLICT (code) DO UPDATE SET given_names = EXCLUDED.given_names,
             family_names = EXCLUDED.family_names, data_source = EXCLUDED.data_source,
             cdr = coalesce(EXCLUDED.cdr, target.cdr),
             is_active = true
           WHERE (target.visibility='normal' OR $5::boolean) AND EXISTS (
             SELECT 1 FROM directory.person_memberships m
              WHERE m.person_id=target.id AND m.group_id=ANY($4::smallint[]) AND m.group_id IN (SELECT id FROM directory.person_groups WHERE code IN ('A','B')))
           RETURNING id, code
         ), mem AS (
           INSERT INTO directory.person_memberships (person_id, group_id, source, added_by)
           SELECT up.id, membership.group_id, 'import', $2 FROM up
           CROSS JOIN unnest($3::smallint[]) AS membership(group_id)
           ON CONFLICT (person_id, group_id) DO NOTHING
         ), res AS (
           SELECT count(*)::int AS n FROM up
         )
         SELECT n FROM res`,
        [data, opts.userId, opts.classificationId === undefined ? [opts.groupId] : [opts.groupId, opts.classificationId], opts.visibility.groupIds, opts.visibility.restricted],
      );
      if (up.rows[0]?.n !== batch.length) throw importConflict();
      const inmates = await c.query(
        `INSERT INTO directory.inmates AS im (person_id, intern_code, facility, status, notes, data_source, created_by)
         SELECT p.id, x."internCode", nullif(x."facility", ''), 'Internado', x.ingreso, 'reclusos_xml', $2
           FROM jsonb_to_recordset($1::jsonb) AS x(code text, "internCode" text, "facility" text, ingreso text)
           JOIN directory.persons p ON p.code = x.code
         ON CONFLICT (person_id) DO UPDATE SET intern_code = coalesce(EXCLUDED.intern_code, im.intern_code),
           facility = coalesce(EXCLUDED.facility, im.facility), status = 'Internado',
           notes = EXCLUDED.notes, is_active = true,
           updated_at = now()`,
        [data, opts.userId],
      );
      const locs = await c.query<{ n: number; street: number }>(
        `WITH saved AS (
         INSERT INTO geo.person_locations AS pl (person_id, geom, address_text, municipality_id,
           coord_source, precision_level, address_granularity, validation_status, updated_by)
         SELECT p.id, CASE WHEN x."streetLon" IS NOT NULL AND x."streetLat" IS NOT NULL
                         THEN ST_SetSRID(ST_MakePoint(x."streetLon",x."streetLat"),4326)
                         ELSE ST_PointOnSurface(mm.boundary) END,
                x.address, mm.id, 'geocoded_address',
                CASE WHEN x."streetLon" IS NOT NULL THEN 'approximate' ELSE 'general_area' END,
                CASE WHEN x."streetLon" IS NOT NULL THEN 'street' ELSE 'municipality' END, 'pending', $2
           FROM jsonb_to_recordset($1::jsonb) AS x(code text, address text, "muniId" int, "streetLon" float8, "streetLat" float8)
           JOIN directory.persons p ON p.code = x.code
           JOIN geo.municipalities mm ON mm.id = x."muniId" AND mm.boundary IS NOT NULL
         ON CONFLICT (person_id) DO UPDATE SET geom = EXCLUDED.geom, address_text = EXCLUDED.address_text,
           municipality_id = EXCLUDED.municipality_id, coord_source = 'geocoded_address',
           precision_level = EXCLUDED.precision_level, address_granularity = EXCLUDED.address_granularity,
           validation_status = 'pending', verified_at = NULL, verified_by = NULL,
           updated_at = now(), updated_by = EXCLUDED.updated_by
         WHERE pl.precision_level IN ('general_area','unverified') AND pl.validation_status='pending'
           AND pl.coord_source='geocoded_address'
         RETURNING address_granularity)
         SELECT count(*)::int AS n, count(*) FILTER (WHERE address_granularity='street')::int AS street FROM saved`,
        [data, opts.userId],
      );
      await auditImported(c, batch.map((r) => r.code), opts.userId, opts.username, opts.ip, 'reclusos_xml');
      return { up: Number((up.rows[0] as { n?: number } | undefined)?.n ?? 0),
        inmates: inmates.rowCount ?? 0, locs: locs.rows[0]?.n ?? 0, street: locs.rows[0]?.street ?? 0 };
    })();
    ok += inserted.up;
    located += inserted.locs;
    streetApplied += inserted.street;
    if (inserted.inmates < batch.length) {
      errors.push({ row: i + 1, message: 'algunas filas del lote quedaron sin ficha de interno' });
    }
  }
  return { total: rows.length, ok, inmates: batchRows.filter((r) => r.facility).length, located,
    streetCandidates, streetApplied, streetUnresolved, errors };
}
