import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import { legacyXlsToCsv } from '../../src/modules/imports/legacy-xls.js';
import { validateCsv } from '../../src/modules/imports/csv-validation.js';

const fixture = (name: string) => readFileSync(new URL(`../fixtures/${name}.xls`, import.meta.url));

describe('conversión XLS binario', () => {
  it('convierte filas ficticias a CSV sin perder texto', async () => {
    const r = await legacyXlsToCsv(fixture('personas-ficticias'));
    expect(r.total).toBe(2);
    expect(r.allRows).toHaveLength(3);
    expect(r.allRows[1]).toEqual(r.sample[1]);
    expect(r.sample[1]).toEqual(['XLS-001', 'Ana', 'Ejemplo', 'Prueba ficticia', 'Nota, ejemplo']);
    const outcome = validateCsv(r.csv, new Map(), { south: 21, north: 24, west: -81, east: -78 });
    expect(outcome.errors).toHaveLength(0);
  });
  it('rechaza códigos numéricos, celdas combinadas, varias hojas y archivos inválidos', async () => {
    await expect(legacyXlsToCsv(fixture('codigo-numerico'))).rejects.toThrow(/texto/i);
    await expect(legacyXlsToCsv(fixture('varias-hojas'))).rejects.toThrow(/una hoja/i);
    await expect(legacyXlsToCsv(fixture('combinadas-ficticias'))).rejects.toThrow(/combinadas/i);
    await expect(legacyXlsToCsv(Buffer.from('no es XLS'))).rejects.toThrow();
  });
});
