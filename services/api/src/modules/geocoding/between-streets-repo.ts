import type { Db } from '../../db/pool.js';
import { parseBetweenStreets, roadNameVariants } from './between-streets.js';

export type BetweenResult =
  | { status: 'found'; lat: number; lon: number; distanceM: number }
  | { status: 'not_found' | 'ambiguous' | 'invalid' };

/**
 * Localización conservadora en geometría OSM local. Si hay múltiples tramos
 * posibles no elige uno por puntuación: exige revisión. Nunca encuentra una
 * vivienda ni comprueba el número. Solo calles explícitas, municipio obligatorio.
 */
export async function locateBetweenStreets(db: Db, raw: string, municipalityId: number): Promise<BetweenResult> {
  const address = parseBetweenStreets(raw);
  if (!address) return { status: 'invalid' };
  const { rows } = await db.query<{ n: number; lon: number | null; lat: number | null; distance: number | null }>(
    `WITH main_parts AS (
       SELECT coalesce(r.layer,0) AS layer, ST_LineMerge(ST_UnaryUnion(ST_Collect(r.geom))) AS g
         FROM geo.road_segments r WHERE r.municipality_id=$1 AND r.name_norm=ANY($2::text[])
         GROUP BY coalesce(r.layer,0)
     ), lines AS (
       SELECT layer, (ST_Dump(ST_CollectionExtract(g,2))).geom AS g FROM main_parts
     ), one AS (
       SELECT l.layer, l.g AS line, (ST_Dump(ST_CollectionExtract(ST_Intersection(l.g, r.geom),1))).geom AS p
         FROM lines l JOIN geo.road_segments r ON r.municipality_id=$1 AND coalesce(r.layer,0)=l.layer
          AND r.name_norm=ANY($3::text[]) AND ST_Intersects(l.g,r.geom)
     ), two AS (
       SELECT l.layer, l.g AS line, (ST_Dump(ST_CollectionExtract(ST_Intersection(l.g, r.geom),1))).geom AS p
         FROM lines l JOIN geo.road_segments r ON r.municipality_id=$1 AND coalesce(r.layer,0)=l.layer
          AND r.name_norm=ANY($4::text[]) AND ST_Intersects(l.g,r.geom)
     ), candidates AS (
       SELECT DISTINCT ST_AsEWKB(ST_SnapToGrid(a.line,0.0000001)) AS linekey,
              ST_AsEWKB(ST_SnapToGrid(a.p,0.0000001)) AS akey,
              ST_AsEWKB(ST_SnapToGrid(b.p,0.0000001)) AS bkey,
              ST_LineInterpolatePoint(a.line, (ST_LineLocatePoint(a.line,a.p)+ST_LineLocatePoint(a.line,b.p))/2) AS mid,
              ST_Length(ST_LineSubstring(a.line, LEAST(ST_LineLocatePoint(a.line,a.p),ST_LineLocatePoint(a.line,b.p)),
                GREATEST(ST_LineLocatePoint(a.line,a.p),ST_LineLocatePoint(a.line,b.p)))::geography) AS distance
         FROM one a JOIN two b ON a.layer=b.layer AND ST_Equals(a.line,b.line)
        WHERE NOT ST_Equals(a.p,b.p)
     ), plausible AS (SELECT * FROM candidates WHERE distance BETWEEN 5 AND 1500)
     SELECT count(*)::int AS n, CASE WHEN count(*)=1 THEN min(ST_X(mid)) END AS lon,
            CASE WHEN count(*)=1 THEN min(ST_Y(mid)) END AS lat,
            CASE WHEN count(*)=1 THEN min(distance) END AS distance FROM plausible`,
    [municipalityId, roadNameVariants(address.street), roadNameVariants(address.crossStreet1), roadNameVariants(address.crossStreet2)],
  );
  const r = rows[0];
  if (!r || r.n === 0) return { status: 'not_found' };
  if (r.n !== 1 || r.lat === null || r.lon === null || r.distance === null) return { status: 'ambiguous' };
  return { status: 'found', lat: r.lat, lon: r.lon, distanceM: r.distance };
}
