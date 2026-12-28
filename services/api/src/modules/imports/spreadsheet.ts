import { fromBuffer, type Entry, type ZipFile } from 'yauzl';
import readXlsxFile from 'read-excel-file/node';
import { OPTIONAL_COLUMNS, REQUIRED_COLUMNS } from './csv-validation.js';

const MAX_BYTES = 25 * 1024 * 1024;
const MAX_ROWS = 5001;
const MAX_COLUMNS = 64;
const MAX_ENTRIES = 256;

export type ConvertedTable = { sheet: string; csv: string; sample: string[][]; total: number; allRows: string[][] };

export class SpreadsheetError extends Error {}
function fail(message: string): never { throw new SpreadsheetError(message); }
const empty = (v: unknown): v is null | undefined => v === null || v === undefined;

// El parser XLSX construye estructuras en memoria: primero se descomprime con
// límites reales, sin extraer archivos, y se rechazan celdas fuera de rango.
export async function inspectZip(buffer: Buffer, target?: string): Promise<Buffer | null> {
  const zip = await new Promise<ZipFile>((resolve, reject) => {
    fromBuffer(buffer, { lazyEntries: true, validateEntrySizes: true, decodeStrings: true },
      (err, value) => err || !value ? reject(err ?? new Error('ZIP inválido')) : resolve(value));
  });
  return await new Promise<Buffer | null>((resolve, reject) => {
    let targetContent: Buffer | null = null;
    let total = 0;
    let entries = 0;
    const names = new Set<string>();
    let finished = false;
    const stop = (error: unknown) => {
      if (finished) return;
      finished = true;
      zip.close();
      reject(error);
    };
    zip.on('error', stop);
    zip.on('end', () => { if (!finished) { finished = true; resolve(targetContent); } });
    zip.on('entry', (entry: Entry) => {
      const name = entry.fileName;
      entries++;
      if (entries > MAX_ENTRIES || names.has(name.toLowerCase()) || name.includes('\\') ||
          name.startsWith('/') || name.split('/').includes('..') || (entry.generalPurposeBitFlag & 1) !== 0 ||
          entry.uncompressedSize > MAX_BYTES || total + entry.uncompressedSize > MAX_BYTES) {
        stop(new Error('Libro demasiado grande o con contenido ZIP no admitido')); return;
      }
      names.add(name.toLowerCase());
      const inspect = /^xl\/(?:worksheets\/[^/]+|workbook)\.xml$/i.test(name);
      const collect = inspect || name === target;
      zip.openReadStream(entry, (err, stream) => {
        if (err || !stream) { stop(err ?? new Error('No se pudo leer el libro')); return; }
        const chunks: Buffer[] = [];
        stream.on('data', (chunk: Buffer) => {
          total += chunk.length;
          if (total > MAX_BYTES) { stream.destroy(); stop(new Error('Libro descomprimido demasiado grande')); return; }
          if (collect) chunks.push(chunk);
        });
        stream.on('error', stop);
        stream.on('end', () => {
          try {
            if (inspect) inspectXml(new TextDecoder('utf-8', { fatal: true }).decode(Buffer.concat(chunks)), name);
            if (name === target) targetContent = Buffer.concat(chunks);
            if (!finished) zip.readEntry();
          } catch (error) { stop(error); }
        });
      });
    });
    zip.readEntry();
  });
}

function inspectXml(xml: string, name: string): void {
  if (/<!\s*(?:DOCTYPE|ENTITY)/i.test(xml)) fail('No se admiten entidades XML');
  if (/\b(?:hidden\s*=\s*["'](?:1|true)|state\s*=\s*["'](?:hidden|veryHidden))/i.test(xml)) {
    fail('El libro contiene filas, columnas u hojas ocultas; muéstrelas antes de importar');
  }
  if (!/\/worksheets\//i.test(name)) return;
  if (/<(?:[\w.-]+:)?f(?:\s|\/|>)/i.test(xml)) fail('No se admiten fórmulas; conviértalas a valores');
  const cells = xml.match(/<(?:[\w.-]+:)?c(?:\s[^>]*?)?\s*\/?>/g) ?? [];
  if (cells.length > MAX_ROWS * MAX_COLUMNS) fail('Demasiadas celdas');
  for (const cell of cells) {
    if (cell.includes('&')) fail('Referencia de celda no admitida');
    const match = /\br\s*=\s*["']([A-Z]+)([1-9][0-9]*)["']/.exec(cell);
    if (!match) fail('Referencia de celda inválida');
    let col = 0;
    for (const letter of match[1]!) col = col * 26 + letter.charCodeAt(0) - 64;
    if (col > MAX_COLUMNS || Number(match[2]) > MAX_ROWS) fail('Máximo 5000 filas y 64 columnas');
  }
}

const csvCell = (value: string) => `"${value.replace(/"/g, '""')}"`;

/** Conversión estricta a CSV para reutilizar la validación y permisos existentes. */
export async function spreadsheetToCsv(buffer: Buffer): Promise<ConvertedTable> {
  if (!buffer.length || buffer.length > 10 * 1024 * 1024) fail('El libro debe ocupar hasta 10 MB');
  await inspectZip(buffer);
  const sheets = await readXlsxFile(buffer, { detailed: true });
  if (sheets.length !== 1) fail('El libro debe contener una sola hoja; guarde la hoja deseada en otro archivo');
  const sheet = sheets[0]!;
  if (sheet.mergedCells.length) fail('No se admiten celdas combinadas; sepárelas antes de importar');
  if (sheet.cells.length > MAX_ROWS) fail('Máximo 5000 filas de datos');
  const data = sheet.cells.map((row, ri) => row.map((cell, ci) => {
    if (cell?.formula) fail(`Fórmula en fila ${ri + 1}; conviértala a valor`);
    const v = cell?.value ?? null;
    if (typeof v === 'string' && v.length > 4000) fail(`Celda demasiado larga en fila ${ri + 1}, columna ${ci + 1}`);
    if (v instanceof Date || typeof v === 'boolean') fail(`Tipo de celda no admitido en fila ${ri + 1}, columna ${ci + 1}`);
    return v;
  }));
  return rowsToCsv(data, sheet.sheet);
}

export function rowsToCsv(data: (string | number | null)[][], sheet: string): ConvertedTable {
  const header = (data[0] ?? []).map((v) => typeof v === 'string' ? v.trim().toLowerCase() : '');
  while (header.at(-1) === '') header.pop();
  const known = new Set<string>([...REQUIRED_COLUMNS, ...OPTIONAL_COLUMNS]);
  if (!header.length || header.length > MAX_COLUMNS || header.some((v) => !known.has(v)) || new Set(header).size !== header.length) {
    fail('Los encabezados deben ser únicos y corresponder a las columnas admitidas');
  }
  const missing = REQUIRED_COLUMNS.filter((c) => !header.includes(c));
  if (missing.length) fail(`Faltan columnas: ${missing.join(', ')}`);
  const codeIndex = header.indexOf('code');
  const rows: string[][] = [];
  for (const [index, row] of data.slice(1).entries()) {
    if (row.slice(header.length).some((v) => !empty(v) && `${v}`.trim() !== '')) {
      fail(`La fila ${index + 2} contiene datos fuera de las columnas declaradas`);
    }
    if (row.every((v) => empty(v) || `${v}`.trim() === '')) {
      fail(`La fila ${index + 2} está vacía; elimínela antes de importar`);
    }
    if (!empty(row[codeIndex]) && typeof row[codeIndex] !== 'string') {
      fail(`El código de la fila ${index + 2} debe guardarse como texto en Excel`);
    }
    for (const [i, column] of header.entries()) {
      if (column !== 'lat' && column !== 'lon' && typeof row[i] === 'number') {
        fail(`La columna ${column} en la fila ${index + 2} debe guardarse como texto en Excel`);
      }
    }
    rows.push(header.map((_, i) => empty(row[i]) ? '' : String(row[i])));
  }
  if (!rows.length) fail('La hoja no contiene filas de datos');
  const csv = [header, ...rows].map((row) => row.map(csvCell).join(',')).join('\n');
  if (Buffer.byteLength(csv, 'utf8') > 20 * 1024 * 1024) fail('Los datos convertidos superan 20 MB');
  const allRows = [header, ...rows];
  if (Buffer.byteLength(JSON.stringify(allRows), 'utf8') > 20 * 1024 * 1024) fail('La vista previa supera 20 MB');
  return { sheet, csv, sample: [header, ...rows.slice(0, 5)], total: rows.length, allRows };
}
