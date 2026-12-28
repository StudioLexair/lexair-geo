import { XMLParser, XMLValidator } from 'fast-xml-parser';
import { inspectZip, rowsToCsv, SpreadsheetError } from './spreadsheet.js';

type Node = Record<string, unknown>;
function invalid(message: string): never { throw new SpreadsheetError(message); }
function children(node: Node, key: string): Node[] {
  const value = node[key];
  if (!Array.isArray(value)) return [];
  return value as Node[];
}
function named(node: Node): string { return Object.keys(node).find((k) => k !== ':@') ?? ''; }

function extractTables(nodes: Node[]): Node[] {
  const stack = [...nodes];
  const tables: Node[] = [];
  let visited = 0;
  while (stack.length) {
    if (++visited > 400_000) invalid('Documento demasiado complejo');
    const current = stack.pop()!;
    const name = named(current);
    if (name === 'w:tbl') tables.push(current);
    for (const n of children(current, name)) stack.push(n);
  }
  return tables;
}

function cellText(cell: Node): string {
  const parts = children(cell, 'w:tc');
  if (parts.some((p) => !['w:tcPr', 'w:p'].includes(named(p)))) invalid('La celda contiene contenido no admitido');
  const properties = parts.find((p) => named(p) === 'w:tcPr');
  if (properties && children(properties, 'w:tcPr').some((p) => ['w:gridSpan', 'w:vMerge', 'w:hMerge'].includes(named(p)))) {
    invalid('No se admiten celdas combinadas');
  }
  const paragraphs = parts.filter((p) => named(p) === 'w:p');
  if (paragraphs.length !== 1) invalid('Cada celda debe contener un solo párrafo');
  const paragraph = children(paragraphs[0]!, 'w:p');
  let text = '';
  for (const item of paragraph) {
    const kind = named(item);
    if (['w:pPr', 'w:proofErr', 'w:bookmarkStart', 'w:bookmarkEnd'].includes(kind)) continue;
    if (kind !== 'w:r') invalid('La tabla contiene enlaces, cambios u otro contenido no admitido');
    for (const part of children(item, 'w:r')) {
      const type = named(part);
      if (type === 'w:rPr') {
        if (children(part, 'w:rPr').some((p) => ['w:vanish', 'w:webHidden'].includes(named(p)))) invalid('La tabla contiene texto oculto');
        continue;
      }
      if (type !== 'w:t') invalid('La tabla contiene contenido no textual o campos');
      const values = children(part, 'w:t');
      for (const value of values) {
        if (named(value) !== '#text' || typeof value['#text'] !== 'string') invalid('Texto de celda no admitido');
        text += value['#text'];
      }
    }
  }
  if (text.length > 4000) invalid('Una celda excede el tamaño permitido');
  return text;
}

/** Solo tablas simples: no interpreta texto libre ni combina datos ambiguos. */
export async function wordTableToCsv(buffer: Buffer): Promise<{ sheet: string; csv: string; sample: string[][]; total: number }> {
  if (!buffer.length || buffer.length > 10 * 1024 * 1024) invalid('El documento debe ocupar hasta 10 MB');
  const content = await inspectZip(buffer, 'word/document.xml');
  if (!content) invalid('El archivo no contiene un documento Word compatible');
  const xml = new TextDecoder('utf-8', { fatal: true }).decode(content);
  if (/<!\s*(?:DOCTYPE|ENTITY)/i.test(xml) || XMLValidator.validate(xml) !== true) invalid('El documento XML no es válido');
  if (/<w:(?:vanish|webHidden)\b/i.test(xml)) invalid('El documento contiene texto oculto');
  const parser = new XMLParser({ preserveOrder: true, ignoreAttributes: false, parseTagValue: false, trimValues: false });
  const root = parser.parse(xml) as Node[];
  const tables = extractTables(root);
  if (tables.length !== 1) invalid('El documento debe contener una sola tabla, sin tablas anidadas');
  const nodes = children(tables[0]!, 'w:tbl');
  if (nodes.some((n) => !['w:tblPr', 'w:tblGrid', 'w:tr'].includes(named(n)))) invalid('La tabla contiene estructuras no admitidas');
  const rows = nodes.filter((n) => named(n) === 'w:tr');
  if (rows.length > 5001) invalid('Máximo 5000 filas de datos');
  let width = -1;
  const data = rows.map((row) => {
    const parts = children(row, 'w:tr');
    if (parts.some((n) => !['w:trPr', 'w:tc'].includes(named(n)))) invalid('Una fila contiene estructuras no admitidas');
    const cells = parts.filter((n) => named(n) === 'w:tc');
    if (cells.length > 64) invalid('Máximo 64 columnas');
    const values = cells.map(cellText);
    if (width === -1) width = cells.length;
    if (cells.length !== width || width === 0) invalid('Las filas deben tener el mismo número de columnas');
    return values;
  });
  return rowsToCsv(data, 'Tabla de Word');
}
