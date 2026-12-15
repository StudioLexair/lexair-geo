import { z } from 'zod';
import type { DbClient } from '../../db/pool.js';

/**
 * Captura interna experimental; nunca se expone por HTTP ni se registra.
 * El JSON contiene datos personales, fotos y coordenadas SIN cifrar. El
 * llamador es responsable de autorización y de protegerlo en memoria.
 * No es respaldo, no tiene persistencia ni mecanismo de restauración y no
 * autoriza una fusión. Una sola consulta proporciona una instantánea MVCC,
 * pero no bloquea cambios ni detecta modificaciones posteriores.
 */
export const MERGE_SNAPSHOT_MAX_BYTES = 24 * 1024 * 1024;
const Id = z.uuid().transform((value) => value.toLowerCase());

type SnapshotRow = { person_count: number; size_bytes: number; payload: string | null };

export async function captureMergeSnapshot(
  db: DbClient,
  first: string,
  second: string,
  limitBytes = MERGE_SNAPSHOT_MAX_BYTES,
): Promise<{ json: string; sizeBytes: number }> {
  const ids = [Id.parse(first), Id.parse(second)];
  if (ids[0] === ids[1]) throw new Error('Las fichas deben ser distintas');
  if (!Number.isSafeInteger(limitBytes) || limitBytes < 1 || limitBytes > MERGE_SNAPSHOT_MAX_BYTES) {
    throw new Error('Límite de captura inválido');
  }
  const { rows } = await db.query<SnapshotRow>(
    `WITH snapshot AS MATERIALIZED (
      SELECT jsonb_build_object(
        'schemaVersion', 1,
        'persons', COALESCE((SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id)
          FROM directory.persons p WHERE p.id = ANY($1::uuid[])), '[]'::jsonb),
        'memberships', COALESCE((SELECT jsonb_agg(to_jsonb(m) ORDER BY m.person_id, m.group_id)
          FROM directory.person_memberships m WHERE m.person_id = ANY($1::uuid[])), '[]'::jsonb),
        'locations', COALESCE((SELECT jsonb_agg(
          (to_jsonb(l) - 'geom') || jsonb_build_object('geomEwkbHex', encode(ST_AsEWKB(l.geom::geometry), 'hex'))
          ORDER BY l.person_id) FROM geo.person_locations l WHERE l.person_id = ANY($1::uuid[])), '[]'::jsonb),
        'photos', COALESCE((SELECT jsonb_agg(
          (to_jsonb(ph) - 'bytes') || jsonb_build_object('bytesBase64', encode(ph.bytes, 'base64'))
          ORDER BY ph.person_id) FROM directory.person_photos ph WHERE ph.person_id = ANY($1::uuid[])), '[]'::jsonb),
        'zoneMembers', COALESCE((SELECT jsonb_agg(to_jsonb(z) ORDER BY z.person_id, z.zone_id)
          FROM geo.zone_members z WHERE z.person_id = ANY($1::uuid[])), '[]'::jsonb),
        'inmates', COALESCE((SELECT jsonb_agg(to_jsonb(i) ORDER BY i.person_id)
          FROM directory.inmates i WHERE i.person_id = ANY($1::uuid[])), '[]'::jsonb),
        'passes', COALESCE((SELECT jsonb_agg(to_jsonb(pa) ORDER BY pa.id)
          FROM directory.passes pa WHERE pa.person_id = ANY($1::uuid[]) OR pa.intern_id = ANY($1::uuid[])), '[]'::jsonb)
      ) AS data
    ), serialized AS MATERIALIZED (
      SELECT data, data::text AS json FROM snapshot
    )
    SELECT jsonb_array_length(data->'persons') AS person_count,
           octet_length(json) AS size_bytes,
           CASE WHEN octet_length(json) <= $2::int THEN json ELSE NULL END AS payload
      FROM serialized`,
    [ids, limitBytes],
  );
  const row = rows[0];
  if (!row || row.person_count !== 2) throw new Error('No se encontraron ambas fichas');
  if (row.payload === null) throw new Error('La captura supera el límite permitido');
  return { json: row.payload, sizeBytes: row.size_bytes };
}
