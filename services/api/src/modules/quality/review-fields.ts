/** Comparación descriptiva de valores visibles; no decide si son la misma persona. */
export type ReviewFieldValue = string | boolean | null;
export type FieldComparison = 'same' | 'both-missing' | 'only-a' | 'only-b' | 'different';

/**
 * Cadenas vacías o con solo espacios cuentan como ausentes; false es un valor.
 * Los valores presentes se comparan exactamente, sin normalización de nombres,
 * teléfonos o fechas. No modifica ni propone cómo resolver un conflicto.
 */
export function compareReviewField(a: ReviewFieldValue, b: ReviewFieldValue): FieldComparison {
  const missing = (v: ReviewFieldValue) => v === null || (typeof v === 'string' && v.trim() === '');
  const absentA = missing(a);
  const absentB = missing(b);
  if (absentA && absentB) return 'both-missing';
  if (absentA) return 'only-b';
  if (absentB) return 'only-a';
  return a === b ? 'same' : 'different';
}
