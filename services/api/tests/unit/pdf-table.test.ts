import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import { pdfTableToCsv } from '../../src/modules/imports/pdf-table.js';
import { validateCsv } from '../../src/modules/imports/csv-validation.js';

const fixture = (name: string) => readFileSync(new URL(`../fixtures/${name}.pdf`, import.meta.url));

describe('conversión PDF textual', () => {
  it('convierte tabla ficticia para validación sin importar datos', async () => {
    const result = await pdfTableToCsv(fixture('personas-ficticias'));
    expect(result.total).toBe(2);
    expect(result.allRows).toHaveLength(3);
    expect(result.allRows[2]?.[0]).toBe('PDF-002');
    expect(result.sample[1]).toEqual(['PDF-001', 'Ana', 'Ejemplo', 'Prueba ficticia', 'Nota, ejemplo']);
    expect(validateCsv(result.csv, new Map(), { south: 21, north: 24, west: -81, east: -78 }).errors).toHaveLength(0);
  });
  it('rechaza tablas desalineadas, texto oculto, PDF sin texto y archivos incorrectos', async () => {
    await expect(pdfTableToCsv(fixture('desalineado-ficticio'))).rejects.toThrow(/desalineada/);
    await expect(pdfTableToCsv(fixture('texto-oculto-ficticio'))).rejects.toThrow(/oculto/);
    await expect(pdfTableToCsv(fixture('sin-texto-ficticio'))).rejects.toThrow(/no contiene/);
    await expect(pdfTableToCsv(Buffer.from('no es PDF'))).rejects.toThrow();
  });
});
