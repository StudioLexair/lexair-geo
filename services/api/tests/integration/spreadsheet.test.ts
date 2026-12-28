import { readFileSync } from 'node:fs';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { auth, integrationEnabled, setupHarness, teardown, type Harness } from './helpers.js';

const file = readFileSync(new URL('../fixtures/personas-ficticias.xlsx', import.meta.url));
const contentType = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

describe.skipIf(!integrationEnabled)('XLSX revisable', () => {
  let h: Harness;
  beforeAll(async () => { h = await setupHarness(); });
  afterAll(async () => teardown(h));
  it('requiere permisos y convierte sin escribir; validar no importa y confirmar sí', async () => {
    const preview = (token: string) => h.app.inject({ method: 'POST', url: '/api/v1/imports/spreadsheet-preview',
      headers: { ...auth(token), 'content-type': contentType }, payload: file });
    expect((await preview(h.tokens.operator!)).statusCode).toBe(403);
    const r = await preview(h.tokens.admin!);
    expect(r.statusCode).toBe(200);
    expect(r.json().total).toBe(2);
    expect(r.json().allRows).toHaveLength(3);
    expect(r.json().allRows[1]).toEqual(r.json().sample[1]);
    const count = async () => (await h.db.query("SELECT count(*)::int AS n FROM directory.persons WHERE code LIKE 'FICT-%'")).rows[0].n;
    expect(await count()).toBe(0);
    const send = (dryRun: boolean) => h.app.inject({ method: 'POST',
      url: `/api/v1/imports/persons?group=A&dryRun=${dryRun}&filename=ficticio.xlsx`,
      headers: { ...auth(h.tokens.admin!), 'content-type': 'text/csv' }, payload: r.json().csv });
    const validation = await send(true);
    expect(validation.statusCode).toBe(200);
    expect(validation.json().okRows).toBe(2);
    expect(await count()).toBe(0);
    const imported = await send(false);
    expect(imported.statusCode).toBe(201);
    expect(imported.json().okRows).toBe(2);
    expect(await count()).toBe(2);
  });
});
