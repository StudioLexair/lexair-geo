import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import { rowsToCsv, spreadsheetToCsv } from '../../src/modules/imports/spreadsheet.js';
import { validateCsv } from '../../src/modules/imports/csv-validation.js';

const fixture = (name: string) => readFileSync(new URL(`../fixtures/${name}.xlsx`, import.meta.url));

describe('conversión XLSX conservadora', () => {
  it('convierte una hoja ficticia a CSV compatible y conserva comas', async () => {
    const r = await spreadsheetToCsv(fixture('personas-ficticias'));
    expect(r.sheet).toBe('Personas');
    expect(r.total).toBe(2);
    expect(r.allRows).toHaveLength(3);
    expect(r.allRows[1]).toEqual(r.sample[1]);
    expect(r.sample[1]).toEqual(['FICT-001', 'Ana', 'Ejemplo', 'Prueba ficticia', 'Nota, ejemplo']);
    const result = validateCsv(r.csv, new Map(), { south: 21, north: 24, west: -81, east: -78 });
    expect(result.errors).toHaveLength(0);
    expect(result.rows[0]?.notes).toBe('Nota, ejemplo');
  });
  it('permite revisar todas las filas normalizadas, no solo la muestra', () => {
    const data = [['code', 'given_names', 'family_names', 'data_source', 'notes'],
      ...Array.from({ length: 45 }, (_, i) => [`F-${i}`, 'Nombre', 'Ejemplo', 'Ficticio', i === 42 ? 'Una, "nota"' : ''])];
    const result = rowsToCsv(data, 'Prueba');
    expect(result.total).toBe(45);
    expect(result.sample).toHaveLength(6);
    expect(result.allRows).toHaveLength(46);
    expect(result.allRows[43]).toEqual(data[43]);
    expect(result.csv).toContain('"Una, ""nota"""');
  });
  it('rechaza fórmulas, varias hojas y códigos numéricos', async () => {
    await expect(spreadsheetToCsv(fixture('formula-ficticia'))).rejects.toThrow(/fórmulas/i);
    await expect(spreadsheetToCsv(fixture('varias-hojas'))).rejects.toThrow(/una sola hoja/i);
    await expect(spreadsheetToCsv(fixture('codigo-numerico'))).rejects.toThrow(/texto/i);
  });
  it('rechaza archivos inválidos y exceso de tamaño', async () => {
    await expect(spreadsheetToCsv(Buffer.from('no es xlsx'))).rejects.toThrow();
    await expect(spreadsheetToCsv(Buffer.alloc(10 * 1024 * 1024 + 1))).rejects.toThrow(/10 MB/);
  });
});
