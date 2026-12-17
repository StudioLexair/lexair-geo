import { normalizeText, parseAddressQuery } from '../../lib/text.js';

/**
 * Solo identifica el texto. No busca ni confirma calles y no calcula coordenadas.
 * Se rechazan entradas ambiguas en vez de inferir una ubicación.
 */
export type BetweenStreets = {
  street: string;
  crossStreet1: string;
  crossStreet2: string;
  houseNumber: string | null;
};

export function parseBetweenStreets(raw: string): BetweenStreets | null {
  const text = normalizeText(raw);
  if (text.length < 7 || text.length > 300) return null;
  // Composición de la ficha añade CP/CDR/municipio. El análisis debe recibir
  // únicamente la columna DIRECCION, nunca el texto de contexto concatenado.
  if (/[;,\n\r]/.test(raw)) return null;
  const pieces = text.split(/\s+entre\s+/);
  if (pieces.length !== 2 || !pieces[0] || !pieces[1]) return null;
  const crosses = pieces[1].split(/\s+y\s+/);
  if (crosses.length !== 2 || !crosses[0] || !crosses[1]) return null;
  const street = parseAddressQuery(pieces[0]);
  const a = crosses[0].trim();
  const b = crosses[1].trim();
  if (!street.street || !a || !b || a === b || street.street === a || street.street === b) return null;
  return { street: street.street, crossStreet1: a, crossStreet2: b, houseNumber: street.houseNumber };
}

/** Variantes estrictas para nomenclatura OSM, nunca similitud difusa. */
export function roadNameVariants(input: string): string[] {
  const normalized = normalizeText(input);
  if (!normalized) return [];
  const unprefixed = normalized.replace(/^(calle|avenida|ave|av)\s+/, '');
  return [...new Set([normalized, unprefixed, `calle ${unprefixed}`, `avenida ${unprefixed}`])];
}
