import type { PoolClient } from 'pg';
import type { ImportRow } from './csv-validation.js';
import type { Visibility } from '../persons/repo.js';
import { auditImported, importConflict, lockImportAccess } from './import-access.js';

const BATCH = 500;

/**
 * Inserta o actualiza por código (una identidad por persona) y añade la
 * membresía al grupo destino sin eliminar otras. Lotes de 500 filas dentro
 * de la transacción del trabajo y su auditoría.
 */
export async function importRows(c: PoolClient, rows: ImportRow[], groupId: number, userId: string, v: Visibility,
    username: string, ip: string, classificationId?: number): Promise<number> {
  let done = 0;
  for (let i = 0; i < rows.length; i += BATCH) {
    const batch = rows.slice(i, i + BATCH);
    const data = JSON.stringify(batch);
    await lockImportAccess(c, batch.map((r) => r.code), v);
    const upsert = await c.query<{ n: number }>(
      `WITH src AS (
         SELECT * FROM jsonb_to_recordset($1::jsonb) AS x(code text, given_names text, family_names text,
           data_source text, phone text, notes text, cdr text, defense_zone text, consent_status text)
       ), up AS (
         INSERT INTO directory.persons AS target (code, given_names, family_names, data_source, phone, notes, cdr, defense_zone,
           consent_status, consent_recorded_at, created_by)
         SELECT code, given_names, family_names, data_source, phone, notes, cdr, defense_zone,
                coalesce(consent_status, 'pending'),
                CASE WHEN consent_status = 'granted' THEN now() END, $3
           FROM src
         ON CONFLICT (code) DO UPDATE SET given_names = EXCLUDED.given_names,
           family_names = EXCLUDED.family_names, data_source = EXCLUDED.data_source,
           phone = coalesce(EXCLUDED.phone, target.phone),
           notes = coalesce(EXCLUDED.notes, target.notes),
           cdr = coalesce(EXCLUDED.cdr, target.cdr),
           defense_zone = coalesce(EXCLUDED.defense_zone, target.defense_zone)
         WHERE (target.visibility='normal' OR $5::boolean) AND EXISTS (
           SELECT 1 FROM directory.person_memberships m
            WHERE m.person_id=target.id AND m.group_id=ANY($4::smallint[]) AND m.group_id IN (SELECT id FROM directory.person_groups WHERE code IN ('A','B')))
         RETURNING id
       ), mem AS (
         INSERT INTO directory.person_memberships (person_id, group_id, source, added_by)
         SELECT up.id, membership.group_id, 'import', $3 FROM up
         CROSS JOIN unnest($2::smallint[]) AS membership(group_id)
         ON CONFLICT (person_id, group_id) DO NOTHING
       ) SELECT count(*)::int AS n FROM up`,
      [data, classificationId === undefined ? [groupId] : [groupId, classificationId], userId, v.groupIds, v.restricted],
    );
    if (upsert.rows[0]?.n !== batch.length) throw importConflict();
    await c.query(
      `INSERT INTO geo.person_locations AS pl (person_id, geom, address_text, municipality_id,
         coord_source, precision_level, address_granularity, validation_status, updated_by)
       SELECT p.id, ST_SetSRID(ST_MakePoint(x.lon, x.lat), 4326)::geography, x."address_text",
              x."municipalityId", 'manual_coordinates', coalesce(x.precision_level, 'unverified'),
              'unknown', 'pending', $2
         FROM jsonb_to_recordset($1::jsonb) AS x(code text, lat float8, lon float8, address_text text,
              "municipalityId" int, precision_level text)
         JOIN directory.persons p ON p.code = x.code
        WHERE x.lat IS NOT NULL AND x.lon IS NOT NULL
       ON CONFLICT (person_id) DO UPDATE SET geom = EXCLUDED.geom, address_text = EXCLUDED.address_text,
         municipality_id = EXCLUDED.municipality_id, coord_source = EXCLUDED.coord_source,
         precision_level = EXCLUDED.precision_level, validation_status = 'pending',
         verified_at = NULL, verified_by = NULL, updated_at = now(), updated_by = EXCLUDED.updated_by`,
      [data, userId],
    );
    await auditImported(c, batch.map((r) => r.code), userId, username, ip, 'persons_csv');
    done += batch.length;
  }
  return done;
}
