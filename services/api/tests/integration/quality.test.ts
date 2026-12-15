import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { auth, integrationEnabled, ORIGIN, setupHarness, teardown, type Harness } from './helpers.js';

const base = (code: string, extra: Record<string, unknown> = {}) => ({
  code, groups: ['B'], dataSource: 'pruebas automáticas', consentStatus: 'not_required', ...extra,
});

describe.skipIf(!integrationEnabled)('calidad de datos y duplicados probables', () => {
  let h: Harness;
  beforeAll(async () => { h = await setupHarness(); });
  afterAll(async () => teardown(h));

  const post = (payload: Record<string, unknown>) =>
    h.app.inject({ method: 'POST', url: '/api/v1/persons', headers: auth(h.tokens.admin!), payload });

  it('el resumen cuenta faltas y pendientes sobre las personas visibles', async () => {
    const dup1 = await post(base('TST-D1', {
      givenNames: 'María', familyNames: 'Pérez Gato', phone: '555-1234',
      location: { ...ORIGIN, coordSource: 'map_pick', precisionLevel: 'high',
        addressGranularity: 'dwelling', addressText: 'Calle Una 1' } }));
    expect(dup1.statusCode).toBe(201);
    const dup2 = await post(base('TST-D2', {
      givenNames: 'Maria', familyNames: 'Perez Gato', phone: '5551234',
      location: { ...ORIGIN, coordSource: 'geocoded_address', precisionLevel: 'approximate',
        addressGranularity: 'street', addressText: 'Calle Una 1' } }));
    expect(dup2.statusCode).toBe(201);
    const bare = await post(base('TST-D3', { givenNames: 'Carlos', familyNames: 'Ruiz Díaz' }));
    expect(bare.statusCode).toBe(201);

    const denied = await h.app.inject({ method: 'GET', url: '/api/v1/quality/summary' });
    expect(denied.statusCode).toBe(401);

    const res = await h.app.inject({ method: 'GET', url: '/api/v1/quality/summary',
      headers: auth(h.tokens.admin!) });
    expect(res.statusCode).toBe(200);
    const s = res.json();
    expect(s.total).toBeGreaterThanOrEqual(3);
    expect(s.missingPhone).toBeGreaterThanOrEqual(1);
    expect(s.noLocation).toBeGreaterThanOrEqual(1);
    expect(s.missingPhoto).toBeGreaterThanOrEqual(3);
    expect(s.pending).toBeGreaterThanOrEqual(2);
    expect(s.duplicatePairs).toBeGreaterThanOrEqual(1);
    expect(s.pendingByAge.lt8 + s.pendingByAge['8to30'] + s.pendingByAge.gt30).toBeGreaterThanOrEqual(2);

    const noPhone = await h.app.inject({ method: 'GET', url: '/api/v1/quality/persons?kind=missing-phone',
      headers: auth(h.tokens.admin!) });
    const noPhoneCodes = (noPhone.json().items as Array<{ code: string }>).map((p) => p.code);
    expect(noPhoneCodes).toContain('TST-D3');
    expect(noPhoneCodes).not.toContain('TST-D1');

    const noLoc = await h.app.inject({ method: 'GET', url: '/api/v1/quality/persons?kind=no-location',
      headers: auth(h.tokens.admin!) });
    expect((noLoc.json().items as Array<{ code: string }>).map((p) => p.code)).toContain('TST-D3');
  });

  it('no revela inferencias de teléfono o dirección sin permiso de datos exactos', async () => {
    // Consultor y solo lectura pueden ver personas, pero no teléfono ni dirección exacta.
    for (const role of ['consultant', 'readonly']) {
      for (const url of [
        '/api/v1/quality/summary',
        '/api/v1/quality/duplicates',
        '/api/v1/quality/persons?kind=missing-phone',
        '/api/v1/quality/persons?kind=missing-address',
      ]) {
        const res = await h.app.inject({ method: 'GET', url, headers: auth(h.tokens[role]!) });
        expect(res.statusCode, `${role} ${url}`).toBe(403);
      }
    }
    // Un operador con datos exactos puede consultar calidad, pero no la
    // estadística global de importaciones (que requiere imports.run).
    const operator = await h.app.inject({ method: 'GET', url: '/api/v1/quality/summary',
      headers: auth(h.tokens.operator!) });
    expect(operator.statusCode).toBe(200);
    expect(operator.json().failedImportJobs30d).toBeNull();
    expect(operator.json().importErrorRows30d).toBeNull();
    const admin = await h.app.inject({ method: 'GET', url: '/api/v1/quality/summary',
      headers: auth(h.tokens.admin!) });
    expect(admin.statusCode).toBe(200);
    expect(admin.json().failedImportJobs30d).toEqual(expect.any(Number));
  });

  it('diagnóstico preliminar de servidor: inventario sin modificar las fichas', async () => {
    const people = await h.db.query<{ id: string; code: string; updated_at: Date }>(
      "SELECT id, code, updated_at FROM directory.persons WHERE code IN ('TST-D1','TST-D2')");
    const a = people.rows.find((r) => r.code === 'TST-D1')!;
    const b = people.rows.find((r) => r.code === 'TST-D2')!;
    await h.db.query(
      `INSERT INTO directory.person_photos (person_id, mime, bytes, sha256)
       VALUES ($1, 'image/png', $3, $4), ($2, 'image/png', $3, $4)`,
      [a.id, b.id, Buffer.alloc(64, 1), '0'.repeat(64)]);
    await h.db.query("INSERT INTO directory.inmates (person_id, data_source) VALUES ($1, 'pruebas'), ($2, 'pruebas')",
      [a.id, b.id]);
    await h.db.query(`INSERT INTO directory.person_memberships (person_id, group_id)
      SELECT $1, id FROM directory.person_groups WHERE code = 'A'`, [a.id]);
    // Relación cruzada: el pase referencia A como persona y B como interno.
    await h.db.query(`INSERT INTO directory.passes (person_id, intern_id, starts_at, ends_at, data_source)
      VALUES ($1, $2, now(), now() + interval '1 day', 'pruebas')`, [a.id, b.id]);
    const url = `/api/v1/quality/duplicates/review?a=${a.id}&b=${b.id}`;
    expect((await h.app.inject({ method: 'GET', url, headers: auth(h.tokens.operator!) })).statusCode).toBe(403);
    expect((await h.app.inject({ method: 'GET', url, headers: auth(h.tokens.admin!) })).statusCode).toBe(403);
    const res = await h.app.inject({ method: 'GET', url, headers: auth(h.tokens.superadmin!) });
    expect(res.statusCode).toBe(200);
    const body = res.json();
    expect(body.canMerge).toBe(false);
    expect(body.complete).toBe(false);
    expect(body.a.hasPhoto).toBe(true);
    expect(body.a.hasLocation).toBe(true);
    expect(body.b.hasInmate).toBe(true);
    expect(body.a.relatedPassCount).toBe(1);
    expect(body.b.relatedPassCount).toBe(1);
    expect(body.reviewFlags).toEqual(expect.arrayContaining([
      'both-photos', 'both-locations', 'both-inmates', 'related-passes', 'different-groups',
    ]));
    expect(body.fields.find((f: { field: string }) => f.field === 'code').different).toBe(true);
    expect(body.fields.find((f: { field: string }) => f.field === 'phone').a).toBe('555-1234');
    expect(body.plan).toBeNull();
    for (const survivor of [a.id, b.id]) {
      const sim = await h.app.inject({ method: 'GET', url: `${url}&survivor=${survivor}`,
        headers: auth(h.tokens.superadmin!) });
      expect(sim.statusCode).toBe(200);
      expect(sim.json().plan).toMatchObject({ survivorId: survivor, hypothetical: true, canExecute: false,
        groupsToReview: ['A', 'B'], photo: 'both', location: 'both', inmate: 'both',
        relatedPasses: { survivor: 1, other: 1 } });
      expect(sim.json().canMerge).toBe(false);
    }
    const otherPerson = await h.db.query<{ id: string }>("SELECT id FROM directory.persons WHERE code = 'TST-D3'");
    expect((await h.app.inject({ method: 'GET', url: `${url}&survivor=${otherPerson.rows[0]!.id}`,
      headers: auth(h.tokens.superadmin!) })).statusCode).toBe(400);
    expect((await h.app.inject({ method: 'GET',
      url: `/api/v1/quality/duplicates/review?a=${a.id}&b=${a.id}`,
      headers: auth(h.tokens.superadmin!) })).statusCode).toBe(400);
    const after = await h.db.query<{ id: string; updated_at: Date; is_active: boolean }>(
      'SELECT id, updated_at, is_active FROM directory.persons WHERE id = ANY($1::uuid[])', [[a.id, b.id]]);
    expect(after.rows.every((r) => r.is_active)).toBe(true);
    for (const p of people.rows) {
      expect(after.rows.find((r) => r.id === p.id)!.updated_at.getTime()).toBe(p.updated_at.getTime());
    }
  });

  it('el detector señala la pareja duplicada con puntuación y motivos', async () => {
    const res = await h.app.inject({ method: 'GET', url: '/api/v1/quality/duplicates',
      headers: auth(h.tokens.admin!) });
    expect(res.statusCode).toBe(200);
    const items = res.json().items as Array<{
      score: number; reasons: string[]; a: { code: string }; b: { code: string };
    }>;
    const pair = items.find((i) => [i.a.code, i.b.code].sort().join() === 'TST-D1,TST-D2');
    expect(pair).toBeTruthy();
    expect(pair!.score).toBeGreaterThanOrEqual(75);
    expect(pair!.reasons).toContain('same-phone');
    expect(pair!.reasons).toContain('similar-name');
    // Una persona sin relación no aparece emparejada con ellas.
    expect(items.some((i) => i.a.code === 'TST-D3' || i.b.code === 'TST-D3')).toBe(false);
  });
});
