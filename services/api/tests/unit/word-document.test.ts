import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import { wordTableToCsv } from '../../src/modules/imports/word-document.js';
import { validateCsv } from '../../src/modules/imports/csv-validation.js';

const fixture = (name: string) => readFileSync(new URL(`../fixtures/${name}.docx`, import.meta.url));

describe('tablas Word revisables', () => {
  it('convierte una tabla ficticia sin modificar el contenido', async () => {
    const r = await wordTableToCsv(fixture('personas-ficticias'));
    expect(r.sheet).toBe('Tabla de Word');
    expect(r.total).toBe(2);
    expect(r.allRows).toHaveLength(3);
    expect(r.allRows[1]).toEqual(r.sample[1]);
    expect(r.sample[1]).toEqual(['DOC-001', 'Ana', 'Ejemplo', 'Prueba ficticia', 'Nota, ejemplo']);
    const outcome = validateCsv(r.csv, new Map(), { south: 21, north: 24, west: -81, east: -78 });
    expect(outcome.errors).toHaveLength(0);
    expect(outcome.rows[0]?.notes).toBe('Nota, ejemplo');
  });
  it('rechaza tablas combinadas o múltiples y documentos inválidos', async () => {
    await expect(wordTableToCsv(fixture('combinadas-ficticias'))).rejects.toThrow(/combinadas/i);
    await expect(wordTableToCsv(fixture('varias-tablas'))).rejects.toThrow(/una sola tabla/i);
    await expect(wordTableToCsv(Buffer.from('no es Word'))).rejects.toThrow();
    await expect(wordTableToCsv(Buffer.alloc(10 * 1024 * 1024 + 1))).rejects.toThrow(/10 MB/);
  });
});
