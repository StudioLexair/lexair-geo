import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { withTransaction } from '../../db/pool.js';
import { badRequest, forbidden, notFound } from '../../lib/errors.js';
import { normalizeText } from '../../lib/text.js';
import { allowedGroups, guard, requireUser } from '../../plugins/auth.js';
import { writeAudit } from '../audit/audit-writer.js';
import { visibilityFor } from '../persons/visibility.js';
import { importRows } from './import-service.js';
import { importReclusos } from './reclusos-service.js';
import { parseReclusosXml } from './reclusos-xml-parser.js';
import { validateCsv } from './csv-validation.js';
import { SpreadsheetError, spreadsheetToCsv } from './spreadsheet.js';
import { wordTableToCsv } from './word-document.js';
import { legacyXlsToCsv } from './legacy-xls.js';
import { pdfTableToCsv } from './pdf-table.js';

const Classification = z.string().trim().toUpperCase().regex(/^[A-Z0-9][A-Z0-9_-]{0,30}$/).optional();

const ImportQuery = z.object({
  classification: Classification,
  group: z.enum(['A', 'B']),
  dryRun: z.enum(['true', 'false']).default('true'),
  filename: z.string().trim().min(1).max(255).default('import.csv'),
});
const IdParams = z.object({ id: z.uuid() });

export async function importRoutes(app: FastifyInstance): Promise<void> {
  const { ctx } = app;

  // El origen A/B determina acceso. Un grupo con nombre es una clasificación
  // adicional: nunca sustituye al origen ni autoriza a ver fichas ajenas.
  function classificationId(user: ReturnType<typeof requireUser>, code?: string): number | undefined {
    if (!code) return undefined;
    if (code === 'A' || code === 'B') throw badRequest('El grupo adicional debe ser distinto del origen A/B');
    if (!user.permissions.has('groups.manage')) throw forbidden('Asignar un grupo adicional requiere groups.manage');
    return allowedGroups(ctx, user, [code])[0];
  }

  // Conversión sin escritura; el CSV vuelve a pasar por permisos y validación.
  app.post('/imports/spreadsheet-preview', {
    preHandler: guard('imports.run', 'persons.write'),
    bodyLimit: 10 * 1024 * 1024,
  }, async (req) => {
    if (!Buffer.isBuffer(req.body)) throw badRequest('Envíe un archivo XLSX');
    try { return await spreadsheetToCsv(req.body); }
    catch (err) {
      throw badRequest(err instanceof SpreadsheetError ? err.message : 'Libro XLSX inválido o no admitido');
    }
  });

  app.post('/imports/word-preview', {
    preHandler: guard('imports.run', 'persons.write'),
    bodyLimit: 10 * 1024 * 1024,
  }, async (req) => {
    if (!Buffer.isBuffer(req.body)) throw badRequest('Envíe un archivo DOCX');
    try { return await wordTableToCsv(req.body); }
    catch (err) {
      throw badRequest(err instanceof SpreadsheetError ? err.message : 'Documento DOCX inválido o no admitido');
    }
  });

  app.post('/imports/xls-preview', {
    preHandler: guard('imports.run', 'persons.write'),
    bodyLimit: 5 * 1024 * 1024,
  }, async (req) => {
    if (!Buffer.isBuffer(req.body)) throw badRequest('Envíe un archivo XLS');
    try { return await legacyXlsToCsv(req.body); }
    catch (err) {
      throw badRequest(err instanceof SpreadsheetError ? err.message : 'Libro XLS inválido o no admitido');
    }
  });

  app.post('/imports/pdf-preview', {
    preHandler: guard('imports.run', 'persons.write'),
    bodyLimit: 5 * 1024 * 1024,
  }, async (req) => {
    if (!Buffer.isBuffer(req.body)) throw badRequest('Envíe un archivo PDF');
    try { return await pdfTableToCsv(req.body); }
    catch (err) {
      throw badRequest(err instanceof SpreadsheetError ? err.message : 'PDF inválido o no admitido');
    }
  });

  app.post('/imports/persons', {
    preHandler: guard('imports.run', 'persons.write'),
    bodyLimit: 20 * 1024 * 1024,
  }, async (req, reply) => {
    const user = requireUser(req);
    const q = ImportQuery.parse(req.query);
    if (typeof req.body !== 'string') throw badRequest('Envíe el CSV con Content-Type text/csv');
    const [groupId] = allowedGroups(ctx, user, [q.group]);
    const extraGroupId = classificationId(user, q.classification);
    const dryRun = q.dryRun === 'true';
    const munis = await ctx.db.query<{ id: number; name: string }>('SELECT id, name FROM geo.municipalities');
    const muniMap = new Map(munis.rows.map((m) => [normalizeText(m.name), m.id]));
    const outcome = validateCsv(req.body, muniMap, await ctx.settings.allowedBBox());
    const hasCoords = outcome.rows.some((r) => r.lat !== null);
    if (hasCoords && !user.permissions.has('locations.write')) {
      throw forbidden('El fichero contiene coordenadas y requiere permiso locations.write');
    }
    const { job, status, okRows } = await withTransaction(ctx.db, async (c) => {
      let okRows = outcome.rows.length;
      if (!dryRun && outcome.rows.length > 0) {
        okRows = await importRows(c, outcome.rows, groupId!, user.id, visibilityFor(ctx, req), user.username, req.ip, extraGroupId);
      }
      const status = outcome.errors.length === 0 ? 'completed'
        : okRows > 0 ? 'completed_with_errors' : 'failed';
      const { rows } = await c.query<{ id: string }>(
        `INSERT INTO directory.import_jobs (kind, filename, target_group, status, dry_run, total_rows,
           ok_rows, error_rows, errors, created_by, finished_at)
         VALUES ('persons_csv', $1, $2, $3, $4, $5, $6, $7, $8::jsonb, $9, now()) RETURNING id`,
        [q.filename, q.group, status, dryRun, outcome.total, okRows, outcome.errors.length,
          JSON.stringify(outcome.errors.slice(0, 500)), user.id],
      );
      await writeAudit(c, req, { action: dryRun ? 'import.validate' : 'import.run', entityType: 'import_job',
        entityId: rows[0]!.id, details: { group: q.group, classification: q.classification ?? null, total: outcome.total, ok: okRows,
          errors: outcome.errors.length, filename: q.filename } });
      return { job: rows[0]!.id, status, okRows };
    });
    reply.code(dryRun ? 200 : 201);
    return { jobId: job, dryRun, status, targetGroup: q.group, classification: q.classification ?? null, totalRows: outcome.total, okRows,
      errorRows: outcome.errors.length, errors: outcome.errors.slice(0, 100) };
  });

  /**
   * Libro de reclusos en pase (SpreadsheetML 2003 exportado por el registro
   * penitenciario). Crea/actualiza personas por NIDENTIDAD, las registra como
   * internos (unidad y fecha de ingreso) y deja la dirección compuesta; la
   * ubicación aproximada sale del centroide del municipio (luego se precisa
   * con el kardex arrastrando al mapa).
   */
  app.post('/imports/reclusos-xml', {
    preHandler: guard('imports.run', 'persons.write', 'passes.write'),
    bodyLimit: 30 * 1024 * 1024,
  }, async (req, reply) => {
    const user = requireUser(req);
    const q = z.object({
      group: z.enum(['A', 'B']),
      classification: Classification,
      dryRun: z.enum(['true', 'false']).default('true'),
      filename: z.string().trim().min(1).max(255).default('reclusos.xml'),
      geocodeStreets: z.enum(['true', 'false']).default('false'),
    }).parse(req.query);
    if (typeof req.body !== 'string' || req.body.length < 20) {
      throw badRequest('Envíe el libro XML con Content-Type application/xml');
    }
    const [groupId] = allowedGroups(ctx, user, [q.group]);
    const extraGroupId = classificationId(user, q.classification);
    const dryRun = q.dryRun === 'true';
    const rowCap = await ctx.settings.number('xml.row_cap', 50_000);
    let parsed;
    try {
      parsed = parseReclusosXml(req.body);
    } catch (e) {
      throw badRequest(`XML no válido: ${e instanceof Error ? e.message : String(e)}`);
    }
    const geocodeStreets = q.geocodeStreets === 'true';
    if ((geocodeStreets || !dryRun) && !user.permissions.has('locations.write')) {
      throw forbidden('La importación de ubicaciones requiere permiso locations.write');
    }
    if (geocodeStreets && parsed.rows.length > 200) {
      throw badRequest('La ubicación por calles admite hasta 200 filas por libro; divida el archivo para validar e importar.');
    }
    const munis = await ctx.db.query<{ id: number; name: string }>(
      `SELECT id, name FROM geo.municipalities WHERE boundary IS NOT NULL`);
    const muniMap = new Map(munis.rows.map((m) => [normalizeText(m.name), m.id]));
    const { outcome, status, job } = await withTransaction(ctx.db, async (c) => {
      const outcome = await importReclusos({ db: c, settings: ctx.settings }, parsed.rows, muniMap, {
        groupId: groupId!, classificationId: extraGroupId, userId: user.id, visibility: visibilityFor(ctx, req),
        username: user.username, ip: req.ip, dryRun, rowCap, geocodeStreets,
      });
      // Las filas descartadas se informan; no se ocultan errores del parser.
      outcome.total += parsed.skipped.length;
      for (const sk of parsed.skipped) outcome.errors.push({ row: sk.row, message: sk.reason });
      const status = outcome.errors.length === 0 ? 'completed'
        : outcome.ok > 0 ? 'completed_with_errors' : 'failed';
      const { rows } = await c.query<{ id: string }>(
        `INSERT INTO directory.import_jobs (kind, filename, target_group, status, dry_run, total_rows,
           ok_rows, error_rows, errors, created_by, finished_at)
         VALUES ('reclusos_xml', $1, $2, $3, $4, $5, $6, $7, $8::jsonb, $9, now()) RETURNING id`,
        [q.filename, q.group, status, dryRun, outcome.total, outcome.ok,
          outcome.errors.length, JSON.stringify(outcome.errors.slice(0, 500)), user.id],
      );
      await writeAudit(c, req, { action: dryRun ? 'import.validate' : 'import.run',
        entityType: 'import_job', entityId: rows[0]!.id,
        details: { kind: 'reclusos_xml', group: q.group, classification: q.classification ?? null, sheet: parsed.sheetUsed, total: outcome.total, ok: outcome.ok,
          inmates: outcome.inmates, located: outcome.located, errors: outcome.errors.length,
          filename: q.filename } });
      return { outcome, status, job: rows[0]!.id };
    });
    reply.code(dryRun ? 200 : 201);
    return { jobId: job, dryRun, status, targetGroup: q.group, classification: q.classification ?? null, sheet: parsed.sheetUsed, sheets: parsed.sheets,
      totalRows: outcome.total, okRows: outcome.ok, inmates: outcome.inmates,
      located: outcome.located, geocodeStreets, streetCandidates: outcome.streetCandidates,
      streetApplied: outcome.streetApplied, streetUnresolved: outcome.streetUnresolved, errorRows: outcome.errors.length,
      errors: outcome.errors.slice(0, 100) };
  });

  // Los ficheros y errores pueden contener datos personales. Cada usuario
  // consulta únicamente sus propios trabajos en grupos que aún puede ver.
  // Si pierde acceso a un grupo, tampoco puede recuperar trabajos anteriores.
  app.get('/imports', { preHandler: guard('imports.run') }, async (req) => {
    const user = requireUser(req);
    const groupIds = allowedGroups(ctx, user);
    const codes = ctx.groups.filter((g) => groupIds.includes(g.id)).map((g) => g.code);
    const { rows } = await ctx.db.query(
      `SELECT j.id, j.kind, j.filename, j.target_group AS "targetGroup", j.status, j.dry_run AS "dryRun",
              j.total_rows AS "totalRows", j.ok_rows AS "okRows", j.error_rows AS "errorRows",
              j.created_at AS "createdAt", j.finished_at AS "finishedAt", u.username AS "createdBy"
         FROM directory.import_jobs j LEFT JOIN identity.users u ON u.id = j.created_by
        WHERE j.created_by = $1 AND j.target_group = ANY($2::text[])
        ORDER BY j.created_at DESC LIMIT 200`, [user.id, codes],
    );
    return { items: rows };
  });

  app.get('/imports/:id', { preHandler: guard('imports.run') }, async (req) => {
    const user = requireUser(req);
    const groupIds = allowedGroups(ctx, user);
    const codes = ctx.groups.filter((g) => groupIds.includes(g.id)).map((g) => g.code);
    const { id } = IdParams.parse(req.params);
    const { rows } = await ctx.db.query(
      `SELECT id, kind, filename, target_group AS "targetGroup", status, dry_run AS "dryRun",
              total_rows AS "totalRows", ok_rows AS "okRows", error_rows AS "errorRows", errors,
              created_at AS "createdAt"
         FROM directory.import_jobs WHERE id = $1 AND created_by = $2 AND target_group = ANY($3::text[])`,
      [id, user.id, codes],
    );
    if (!rows[0]) throw notFound('Importación no encontrada');
    return rows[0];
  });
}
