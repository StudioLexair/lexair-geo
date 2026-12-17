import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';
import { parseBetweenStreets } from '../../src/modules/geocoding/between-streets.js';
import { parseReclusosXml } from '../../src/modules/imports/reclusos-xml-parser.js';

describe('lectura conservadora de direcciones entre calles', () => {
  it.each([
    ['Calle 4 entre Calle 6 y Calle 8', 'calle 4', 'calle 6', 'calle 8', null],
    ['Calle 4 No. 12 entre Calle 6 y Calle 8', 'calle 4', 'calle 6', 'calle 8', '12'],
    ['Calle Colón 2 entre Serrano y Díaz', 'calle colon', 'serrano', 'diaz', '2'],
    ['Carretera de Santa Clara a Camajuaní 40 entre Toledo y Díaz', 'carretera de santa clara a camajuani', 'toledo', 'diaz', '40'],
  ])('separa %s sin geocodificar', (raw, street, a, b, houseNumber) => {
    expect(parseBetweenStreets(raw)).toEqual({ street, crossStreet1: a, crossStreet2: b, houseNumber });
  });
  it.each([
    'Calle 4', 'Calle 4 entre Calle 6', 'Calle 4 entre Calle 6 y Calle 6',
    'Calle 4 entre Calle 6 y Calle 8 y Calle 10', 'Calle 4 entre Calle 6 y Calle 8, Santa Clara',
    'Calle 4 entre Calle 6 entre Calle 8 y Calle 10',
  ])('rechaza una entrada incompleta o ambigua: %s', (raw) => {
    expect(parseBetweenStreets(raw)).toBeNull();
  });
  it('examina los cinco XML sintéticos sin modificar ningún registro', () => {
    const rows = Array.from({ length: 5 }, (_, i) => {
      const path = fileURLToPath(new URL(`../../../../datos/ejemplo/DATOS_EJEMPLO_0${i + 1}.xml`, import.meta.url));
      return parseReclusosXml(readFileSync(path, 'utf8')).rows;
    }).flat();
    expect(rows).toHaveLength(121);
    // El rechazo de entrecalles idénticas es intencional, no inventar un tramo.
    expect(rows.filter((r) => parseBetweenStreets(r.direccion)).length).toBeGreaterThan(100);
  });
});
