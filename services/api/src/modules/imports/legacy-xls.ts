import { createRequire } from 'node:module';
import { Worker } from 'node:worker_threads';
import { rowsToCsv, SpreadsheetError } from './spreadsheet.js';

const require = createRequire(import.meta.url);
const xlsxModule = require.resolve('xlsx');
let active = 0;

// La lectura de BIFF se aísla con límites de memoria y tiempo. No ejecuta
// macros ni fórmulas; rechaza ambigüedades antes de devolver los datos.
const workerCode = String.raw`
const { workerData, parentPort } = require('node:worker_threads');
const xlsx = require(workerData.modulePath);
function reject(message) { parentPort.postMessage({ error: message }); }
try {
  const book = xlsx.read(Buffer.from(workerData.bytes), { type: 'buffer', cellFormula: true, cellStyles: true, bookVBA: true, WTF: true });
  if (book.vbaraw || book.SheetNames.length !== 1) throw new Error('El XLS debe tener una hoja y no contener macros');
  if ((book.Workbook?.Sheets ?? []).some(s => s.Hidden)) throw new Error('No se admiten hojas ocultas');
  const name = book.SheetNames[0];
  const sheet = book.Sheets[name];
  if (!sheet || !sheet['!ref'] || sheet['!type']) throw new Error('Hoja XLS no compatible');
  if ((sheet['!merges'] ?? []).length) throw new Error('No se admiten celdas combinadas');
  if ((sheet['!rows'] ?? []).some(r => r && r.hidden) || (sheet['!cols'] ?? []).some(c => c && c.hidden)) throw new Error('No se admiten filas o columnas ocultas');
  const range = xlsx.utils.decode_range(sheet['!ref']);
  if (range.s.r !== 0 || range.s.c !== 0 || range.e.r > 5000 || range.e.c > 63) throw new Error('La tabla debe comenzar en A1 y tener hasta 5000 filas y 64 columnas');
  const rows = [];
  let size = 0;
  for (let r = 0; r <= range.e.r; r++) {
    const row = [];
    for (let c = 0; c <= range.e.c; c++) {
      const cell = sheet[xlsx.utils.encode_cell({ r, c })];
      if (!cell) { row.push(null); continue; }
      if (cell.f || cell.F || cell.t === 'e') throw new Error('No se admiten fórmulas ni errores de celda');
      if (cell.t !== 's' && cell.t !== 'n' && cell.t !== 'z') throw new Error('Tipo de celda XLS no admitido');
      const value = cell.v ?? null;
      if (typeof value === 'string') { size += value.length; if (value.length > 4000 || size > 10000000) throw new Error('Contenido XLS demasiado grande'); }
      if (value !== null && typeof value !== 'string' && typeof value !== 'number') throw new Error('Tipo de celda XLS no admitido');
      row.push(value);
    }
    rows.push(row);
  }
  parentPort.postMessage({ rows });
} catch (error) {
  const allowed = ['El XLS debe tener una hoja y no contener macros', 'No se admiten hojas ocultas', 'Hoja XLS no compatible',
    'No se admiten celdas combinadas', 'No se admiten filas o columnas ocultas',
    'La tabla debe comenzar en A1 y tener hasta 5000 filas y 64 columnas', 'No se admiten fórmulas ni errores de celda',
    'Tipo de celda XLS no admitido', 'Contenido XLS demasiado grande'];
  reject(allowed.includes(error.message) ? error.message : 'XLS inválido o no admitido');
}
`;

export async function legacyXlsToCsv(buffer: Buffer): Promise<{ sheet: string; csv: string; sample: string[][]; total: number }> {
  const magic = Buffer.from([0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1]);
  if (buffer.length < 8 || buffer.length > 5 * 1024 * 1024 || !buffer.subarray(0, 8).equals(magic)) {
    throw new SpreadsheetError('El archivo debe ser XLS binario y ocupar hasta 5 MB');
  }
  if (active >= 2) throw new SpreadsheetError('Hay otras conversiones en curso; vuelva a intentarlo');
  active++;
  try {
    const rows = await new Promise<(string | number | null)[][]>((resolve, reject) => {
      const worker = new Worker(workerCode, { eval: true, workerData: { modulePath: xlsxModule, bytes: buffer },
        resourceLimits: { maxOldGenerationSizeMb: 128, maxYoungGenerationSizeMb: 16, stackSizeMb: 4 } });
      const timer = setTimeout(() => { void worker.terminate(); reject(new SpreadsheetError('El XLS excedió el tiempo de análisis')); }, 15_000);
      worker.once('message', (message: { error?: string; rows?: (string | number | null)[][] }) => {
        clearTimeout(timer);
        if (message.error || !message.rows) reject(new SpreadsheetError(message.error ?? 'XLS no válido'));
        else resolve(message.rows);
      });
      worker.once('error', () => { clearTimeout(timer); reject(new SpreadsheetError('No se pudo analizar el XLS')); });
      worker.once('exit', (code) => {
        if (code !== 0) { clearTimeout(timer); reject(new SpreadsheetError('El análisis del XLS se interrumpió')); }
      });
    });
    return rowsToCsv(rows, 'Hoja XLS');
  } finally { active--; }
}
