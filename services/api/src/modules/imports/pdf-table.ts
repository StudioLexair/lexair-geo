import { createRequire } from 'node:module';
import { pathToFileURL } from 'node:url';
import { Worker } from 'node:worker_threads';
import { rowsToCsv, SpreadsheetError } from './spreadsheet.js';

const require = createRequire(import.meta.url);
const pdfModule = pathToFileURL(require.resolve('pdfjs-dist/legacy/build/pdf.mjs')).href;
let active = 0;

// Solo se admiten tablas textuales simples, de una página, sin imágenes ni
// datos visualmente ambiguos. El análisis se limita en tiempo y memoria.
const workerCode = String.raw`
const { parentPort, workerData } = require('node:worker_threads');
(async () => {
  let doc;
  try {
    const pdfjs = await import(workerData.modulePath);
    const task = pdfjs.getDocument({ data: new Uint8Array(workerData.bytes), isEvalSupported: false,
      disableFontFace: true, useSystemFonts: false, disableAutoFetch: true, stopAtErrors: true });
    doc = await task.promise;
    if (doc.numPages !== 1) throw new Error('El PDF debe tener una sola página');
    const page = await doc.getPage(1);
    if (page.rotate !== 0) throw new Error('No se admiten páginas giradas');
    const layers = await doc.getOptionalContentConfig();
    if (layers && Array.from(layers).length) throw new Error('No se admiten capas opcionales');
    if ((await page.getAnnotations()).length) throw new Error('No se admiten anotaciones en el PDF');
    const ops = await page.getOperatorList();
    const imageOps = new Set([pdfjs.OPS.paintImageXObject, pdfjs.OPS.paintInlineImageXObject,
      pdfjs.OPS.paintImageMaskXObject, pdfjs.OPS.paintImageXObjectRepeat, pdfjs.OPS.paintImageMaskXObjectRepeat]);
    for (let i = 0; i < ops.fnArray.length; i++) {
      const op = ops.fnArray[i], args = ops.argsArray[i];
      if (imageOps.has(op)) throw new Error('No se admiten imágenes ni PDF escaneados');
      if (op === pdfjs.OPS.setTextRenderingMode && Number(args?.[0]) > 2) throw new Error('No se admite texto oculto o con recorte');
      if (op === pdfjs.OPS.setGState && Array.isArray(args?.[0])) {
        for (const [key, value] of args[0]) if ((key === 'ca' || key === 'CA') && Number(value) < 1) throw new Error('No se admite transparencia');
      }
    }
    const text = await page.getTextContent();
    if (text.items.length > 320064) throw new Error('Demasiados elementos de texto');
    const items = [];
    let textSize = 0;
    for (const item of text.items) {
      if (typeof item.str !== 'string' || !item.str.trim()) continue;
      if (item.str.length > 4000 || !Array.isArray(item.transform) || item.transform.length !== 6 ||
          !item.transform.every(Number.isFinite) || Math.abs(item.transform[1]) > .01 || Math.abs(item.transform[2]) > .01 ||
          !Number.isFinite(item.width) || item.width < 0) throw new Error('Texto PDF con posición o formato no admitido');
      textSize += item.str.length;
      if (textSize > 10000000) throw new Error('Contenido PDF demasiado grande');
      items.push({ text: item.str, x: item.transform[4], y: item.transform[5], width: item.width });
    }
    if (!items.length) throw new Error('El PDF no contiene una tabla de texto seleccionable');
    items.sort((a,b) => b.y - a.y || a.x - b.x);
    const lines = [];
    for (const item of items) {
      const last = lines[lines.length - 1];
      if (!last || Math.abs(last.y - item.y) > 1.5) lines.push({ y: item.y, items: [item] });
      else last.items.push(item);
    }
    if (lines.length < 2 || lines.length > 5001) throw new Error('La tabla debe tener entre 1 y 5000 filas de datos');
    for (const line of lines) line.items.sort((a,b) => a.x - b.x);
    const header = lines[0].items;
    if (header.length < 4 || header.length > 64) throw new Error('Encabezados PDF no admitidos');
    const known = new Set(['code','given_names','family_names','data_source','phone','notes','cdr','defense_zone','lat','lon','address_text','municipality','precision_level','consent_status']);
    if (header.some(h => !known.has(h.text.trim().toLowerCase()))) throw new Error('Use los encabezados de importación indicados');
    const anchors = header.map(h => h.x);
    if (anchors.some((x,i) => i && x - anchors[i-1] < 10)) throw new Error('Columnas PDF demasiado próximas');
    const data = [header.map(h => h.text.trim())];
    for (const line of lines.slice(1)) {
      const row = Array(header.length).fill('');
      const used = new Set();
      for (const item of line.items) {
        const matches = anchors.map((x,i) => ({ i, distance: Math.abs(x - item.x) })).filter(v => v.distance <= 3);
        if (matches.length !== 1 || used.has(matches[0].i)) throw new Error('Tabla PDF ambigua o desalineada; no se importó');
        const column = matches[0].i;
        if (column + 1 < anchors.length && item.x + item.width > anchors[column + 1] - 1) throw new Error('El texto invade otra columna');
        row[column] = item.text;
        used.add(column);
      }
      data.push(row);
    }
    parentPort.postMessage({ rows: data });
  } catch (error) {
    const allowed = ['El PDF debe tener una sola página', 'No se admiten páginas giradas', 'No se admiten capas opcionales',
      'No se admiten anotaciones en el PDF', 'No se admiten imágenes ni PDF escaneados', 'No se admite texto oculto o con recorte',
      'No se admite transparencia', 'Demasiados elementos de texto', 'Contenido PDF demasiado grande', 'Texto PDF con posición o formato no admitido',
      'El PDF no contiene una tabla de texto seleccionable', 'La tabla debe tener entre 1 y 5000 filas de datos',
      'Encabezados PDF no admitidos', 'Use los encabezados de importación indicados', 'Columnas PDF demasiado próximas',
      'Tabla PDF ambigua o desalineada; no se importó', 'El texto invade otra columna'];
    parentPort.postMessage({ error: allowed.includes(error.message) ? error.message : 'PDF inválido, cifrado o no admitido' });
  } finally { if (doc) await doc.destroy(); }
})();
`;

export async function pdfTableToCsv(buffer: Buffer): Promise<{ sheet: string; csv: string; sample: string[][]; total: number; allRows: string[][] }> {
  if (buffer.length < 5 || buffer.length > 5 * 1024 * 1024 || buffer.subarray(0, 5).toString() !== '%PDF-') {
    throw new SpreadsheetError('El archivo debe ser PDF y ocupar hasta 5 MB');
  }
  if (active >= 2) throw new SpreadsheetError('Hay otras conversiones en curso; vuelva a intentarlo');
  active++;
  try {
    const rows = await new Promise<string[][]>((resolve, reject) => {
      const worker = new Worker(workerCode, { eval: true, workerData: { modulePath: pdfModule, bytes: buffer },
        resourceLimits: { maxOldGenerationSizeMb: 192, maxYoungGenerationSizeMb: 16, stackSizeMb: 4 } });
      const timer = setTimeout(() => { void worker.terminate(); reject(new SpreadsheetError('El PDF excedió el tiempo de análisis')); }, 15_000);
      worker.once('message', (message: { error?: string; rows?: string[][] }) => {
        clearTimeout(timer);
        if (message.error || !message.rows) reject(new SpreadsheetError(message.error ?? 'PDF no válido'));
        else resolve(message.rows);
      });
      worker.once('error', () => { clearTimeout(timer); reject(new SpreadsheetError('No se pudo analizar el PDF')); });
      worker.once('exit', (code) => {
        if (code !== 0) { clearTimeout(timer); reject(new SpreadsheetError('El análisis del PDF se interrumpió')); }
      });
    });
    const converted = rowsToCsv(rows, 'Tabla de PDF');
    return { ...converted, allRows: [converted.sample[0]!, ...rows.slice(1)] };
  } finally { active--; }
}
