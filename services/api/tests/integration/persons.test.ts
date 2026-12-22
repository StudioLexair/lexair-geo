import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { auth, integrationEnabled, ORIGIN, setupHarness, teardown, type Harness } from './helpers.js';

const base = (code: string, groups: string[], extra: Record<string, unknown> = {}) => ({
  code, givenNames: 'Ficticio', familyNames: `Prueba ${code}`, groups, dataSource: 'pruebas automáticas',
  consentStatus: 'not_required', ...extra,
});

describe.skipIf(!integrationEnabled)('personas y grupos', () => {
  let h: Harness;
  const post = (token: string, payload: Record<string, unknown>) =>
    h.app.inject({ method: 'POST', url: '/api/v1/persons', headers: auth(token), payload });
  beforeAll(async () => { h = await setupHarness(); });
  afterAll(async () => teardown(h));

  it('sugiere nombres similares sin revelar fichas de otros grupos o restringidas', async () => {
    for (const [code, groups, visibility] of [
      ['DUP-A01', ['A'], 'normal'], ['DUP-B01', ['B'], 'normal'], ['DUP-R01', ['A'], 'restricted'],
    ] as const) {
      const result = await post(h.tokens.superadmin!, { ...base(code, [...groups]),
        givenNames: 'Amanda', familyNames: 'Prueba Unica', visibility });
      expect(result.statusCode).toBe(201);
    }
    const suggest = (token: string, givenNames = 'Amanda') => h.app.inject({ method: 'POST',
      url: '/api/v1/persons/duplicate-suggestions', headers: auth(token),
      payload: { givenNames, familyNames: 'Prueba Unica' } });
    const visible = await suggest(h.tokens.readonly!);
    expect(visible.statusCode).toBe(200);
    const items = visible.json().items as Array<Record<string, unknown>>;
    expect(items.map((x) => x.code)).toEqual(['DUP-A01']);
    expect(Object.keys(items[0]!).sort()).toEqual(['code', 'familyNames', 'givenNames', 'id', 'isActive']);
    const all = await suggest(h.tokens.superadmin!);
    expect(all.json().items.map((x: {code: string}) => x.code)).toEqual(
      expect.arrayContaining(['DUP-A01', 'DUP-B01', 'DUP-R01']));
    const before = await h.db.query("SELECT count(*)::int AS n FROM directory.persons WHERE code LIKE 'DUP-%'");
    expect(before.rows[0].n).toBe(3);
    expect((await h.app.inject({ method: 'POST', url: '/api/v1/persons/duplicate-suggestions',
      payload: { givenNames: 'Amanda', familyNames: 'Prueba Unica' } })).statusCode).toBe(401);
  });

  it('renombra un grupo sin cambiar código ni permisos y audita la operación', async () => {
    const denied = await h.app.inject({ method: 'PATCH', url: '/api/v1/groups/A',
      headers: auth(h.tokens.readonly!), payload: { name: 'Origen ficticio' } });
    expect(denied.statusCode).toBe(403);
    const before = await h.db.query("SELECT id, name, read_permission FROM directory.person_groups WHERE code = 'A'");
    const ok = await h.app.inject({ method: 'PATCH', url: '/api/v1/groups/A',
      headers: auth(h.tokens.superadmin!), payload: { name: 'Origen ficticio' } });
    expect(ok.statusCode).toBe(200);
    expect(ok.json()).toMatchObject({ code: 'A', name: 'Origen ficticio' });
    const after = await h.db.query("SELECT id, name, read_permission FROM directory.person_groups WHERE code = 'A'");
    expect(after.rows[0].id).toBe(before.rows[0].id);
    expect(after.rows[0].read_permission).toBe(before.rows[0].read_permission);
    const list = await h.app.inject({ method: 'GET', url: '/api/v1/groups', headers: auth(h.tokens.superadmin!) });
    expect(list.json().items).toEqual(expect.arrayContaining([expect.objectContaining({code: 'A', name: 'Origen ficticio'})]));
    const audit = await h.db.query("SELECT count(*)::int AS n FROM audit.audit_logs WHERE action = 'group.rename' AND entity_id = 'A'");
    expect(audit.rows[0].n).toBe(1);
    // Mantener las demás pruebas independientes.
    const restore = await h.app.inject({ method: 'PATCH', url: '/api/v1/groups/A',
      headers: auth(h.tokens.superadmin!), payload: { name: before.rows[0].name } });
    expect(restore.statusCode).toBe(200);
  });

  it('crea una persona con ubicación y la devuelve completa al operador', async () => {
    const res = await post(h.tokens.operator!, base('TST-001', ['A'], {
      location: { ...ORIGIN, coordSource: 'map_pick', precisionLevel: 'high', addressGranularity: 'dwelling',
        addressText: 'Dirección sintética 1' } }));
    expect(res.statusCode).toBe(201);
    const p = res.json();
    expect(p.groups).toEqual(['A']);
    expect(p.location.lat).toBeCloseTo(ORIGIN.lat, 6);
    expect(p.location.validationStatus).toBe('pending');
    expect(p.location).toHaveProperty('localityId');
  });

  it('acepta la granularidad «poi» que devuelve el geocodificador', async () => {
    const res = await post(h.tokens.operator!, base('TST-POI', ['B'], {
      location: { ...ORIGIN, coordSource: 'geocoded_address', precisionLevel: 'approximate', addressGranularity: 'poi',
        addressText: 'Punto de interés sintético' } }));
    expect(res.statusCode).toBe(201);
    expect(res.json().location.addressGranularity).toBe('poi');
  });

  it('una persona en ambos grupos mantiene una única identidad', async () => {
    const res = await post(h.tokens.admin!, base('TST-002', ['A', 'B']));
    expect(res.statusCode).toBe(201);
    const { rows } = await h.db.query("SELECT count(*)::int AS n FROM directory.persons WHERE code = 'TST-002'");
    expect(rows[0].n).toBe(1);
    const m = await h.db.query(`SELECT count(*)::int AS n FROM directory.person_memberships m
      JOIN directory.persons p ON p.id = m.person_id WHERE p.code = 'TST-002'`);
    expect(m.rows[0].n).toBe(2);
  });

  it('busca por prefijo de código (mín. 4 caracteres) usando solo letras, dígitos y guiones', async () => {
    const res = await h.app.inject({ method: 'GET', url: '/api/v1/persons?q=tst-00', headers: auth(h.tokens.operator!) });
    expect(res.statusCode).toBe(200);
    const codes = (res.json().items as Array<{ code: string }>).map((p) => p.code);
    expect(codes).toContain('TST-001');
    const pct = await h.app.inject({ method: 'GET', url: '/api/v1/persons?q=%25', headers: auth(h.tokens.operator!) });
    expect(pct.json().items ?? []).toHaveLength(0);
  });

  it('rechaza códigos duplicados con 409', async () => {
    const res = await post(h.tokens.operator!, base('TST-001', ['A']));
    expect(res.statusCode).toBe(409);
  });

  it('rechaza coordenadas intercambiadas o fuera de territorio', async () => {
    const swapped = await post(h.tokens.operator!, base('TST-003', ['A'], {
      location: { lat: ORIGIN.lon, lon: ORIGIN.lat, coordSource: 'manual_coordinates' } }));
    expect(swapped.statusCode).toBe(400);
    expect(swapped.json().message).toMatch(/intercambiadas/);
    const madrid = await post(h.tokens.operator!, base('TST-004', ['A'], {
      location: { lat: 40.4, lon: -3.7, coordSource: 'manual_coordinates' } }));
    expect(madrid.statusCode).toBe(400);
  });

  it('solo lectura no ve el Grupo B ni puede crear', async () => {
    await post(h.tokens.admin!, base('TST-B01', ['B']));
    const list = await h.app.inject({ method: 'GET', url: '/api/v1/persons?q=TST-B01', headers: auth(h.tokens.readonly!) });
    expect(list.statusCode).toBe(200);
    expect(list.json().items).toHaveLength(0);
    const forced = await h.app.inject({ method: 'GET', url: '/api/v1/persons?groups=B', headers: auth(h.tokens.readonly!) });
    expect(forced.statusCode).toBe(403);
    const create = await post(h.tokens.readonly!, base('TST-005', ['A']));
    expect(create.statusCode).toBe(403);
  });

  it('el consultor no recibe coordenadas exactas ni dirección', async () => {
    const res = await h.app.inject({ method: 'GET', url: '/api/v1/persons?q=TST-001', headers: auth(h.tokens.consultant!) });
    const p = res.json().items[0];
    expect(p.location.precisionLevel).toBe('high');
    expect(p.location.lat).toBeNull();
    expect(p.location.addressText).toBeNull();
  });

  it('filtra por grupo e identifica la procedencia', async () => {
    const a = await h.app.inject({ method: 'GET', url: '/api/v1/persons?groups=A&q=TST', headers: auth(h.tokens.admin!) });
    const codes = a.json().items.map((p: { code: string }) => p.code);
    expect(codes).toContain('TST-001');
    expect(codes).toContain('TST-002');
    expect(codes).not.toContain('TST-B01');
  });

  it('busca por nombre normalizado (sin tildes) y pagina', async () => {
    const res = await h.app.inject({ method: 'GET', url: '/api/v1/persons?q=FICTÍCIO&pageSize=1&page=1',
      headers: auth(h.tokens.admin!) });
    expect(res.statusCode).toBe(200);
    expect(res.json().items).toHaveLength(1);
    expect(res.json().total).toBeGreaterThanOrEqual(2);
    const bad = await h.app.inject({ method: 'GET', url: '/api/v1/persons?pageSize=5000', headers: auth(h.tokens.admin!) });
    expect(bad.statusCode).toBe(400);
  });

  it('edita, desactiva y reactiva con auditoría', async () => {
    const found = await h.app.inject({ method: 'GET', url: '/api/v1/persons?q=TST-002', headers: auth(h.tokens.admin!) });
    const id = found.json().items[0].id;
    const patch = await h.app.inject({ method: 'PATCH', url: `/api/v1/persons/${id}`, headers: auth(h.tokens.admin!),
      payload: { familyNames: 'Prueba Editada' } });
    expect(patch.json().familyNames).toBe('Prueba Editada');
    const off = await h.app.inject({ method: 'POST', url: `/api/v1/persons/${id}/deactivate`, headers: auth(h.tokens.admin!) });
    expect(off.json().isActive).toBe(false);
    const on = await h.app.inject({ method: 'POST', url: `/api/v1/persons/${id}/reactivate`, headers: auth(h.tokens.admin!) });
    expect(on.json().isActive).toBe(true);
    const audit = await h.db.query("SELECT action FROM audit.audit_logs WHERE entity_id = $1 ORDER BY id", [id]);
    expect(audit.rows.map((r) => r.action)).toEqual(['person.create', 'person.update', 'person.deactivate', 'person.reactivate']);
  });

  it('verifica una ubicación y exige permiso de verificación', async () => {
    const found = await h.app.inject({ method: 'GET', url: '/api/v1/persons?q=TST-001', headers: auth(h.tokens.admin!) });
    const id = found.json().items[0].id;
    const denied = await h.app.inject({ method: 'POST', url: `/api/v1/persons/${id}/location/verify`,
      headers: auth(h.tokens.operator!), payload: {} });
    expect(denied.statusCode).toBe(403);
    const ok = await h.app.inject({ method: 'POST', url: `/api/v1/persons/${id}/location/verify`,
      headers: auth(h.tokens.admin!), payload: { precisionLevel: 'exact_verified' } });
    expect(ok.statusCode).toBe(200);
    expect(ok.json().location.precisionLevel).toBe('exact_verified');
    expect(ok.json().location.validationStatus).toBe('validated');
  });

  it('la cola de verificación lista pendientes y exige el permiso', async () => {
    for (const code of ['TST-Q1', 'TST-Q2']) {
      const res = await post(h.tokens.admin!, base(code, ['B'], {
        location: { ...ORIGIN, coordSource: 'map_pick', precisionLevel: 'high',
          addressGranularity: 'dwelling', addressText: `Dirección ${code}` } }));
      expect(res.statusCode).toBe(201);
    }
    const denied = await h.app.inject({ method: 'GET', url: '/api/v1/locations/verification-queue',
      headers: auth(h.tokens.operator!) });
    expect(denied.statusCode).toBe(403);
    const res = await h.app.inject({ method: 'GET', url: '/api/v1/locations/verification-queue?status=pending',
      headers: auth(h.tokens.admin!) });
    expect(res.statusCode).toBe(200);
    const codes = (res.json().items as Array<{ code: string }>).map((p) => p.code);
    expect(codes).toContain('TST-Q1');
    expect(codes).toContain('TST-Q2');
    expect(res.json().pending).toBeGreaterThanOrEqual(2);
    expect(typeof res.json().rejected).toBe('number');
  });

  it('el lote verifica, omite ids desconocidos, audita y el rechazo en lote exige motivo', async () => {
    const queue = await h.app.inject({ method: 'GET',
      url: '/api/v1/locations/verification-queue?status=pending', headers: auth(h.tokens.admin!) });
    const items = queue.json().items as Array<{ id: string; code: string }>;
    const id1 = items.find((p) => p.code === 'TST-Q1')!.id;
    const id2 = items.find((p) => p.code === 'TST-Q2')!.id;

    const noReason = await h.app.inject({ method: 'POST', url: '/api/v1/locations/verify-batch',
      headers: auth(h.tokens.admin!), payload: { ids: [id1], status: 'rejected' } });
    expect(noReason.statusCode).toBe(400);

    const res = await h.app.inject({ method: 'POST', url: '/api/v1/locations/verify-batch',
      headers: auth(h.tokens.admin!), payload: {
        ids: [id1, id2, '00000000-0000-4000-8000-000000000099'],
        status: 'validated', reason: 'Revisada en campo' } });
    expect(res.statusCode).toBe(200);
    expect(res.json()).toMatchObject({ updated: 2, skipped: 1 });

    const person = await h.app.inject({ method: 'GET', url: `/api/v1/persons/${id1}`,
      headers: auth(h.tokens.admin!) });
    expect(person.json().location.validationStatus).toBe('validated');
    expect(person.json().location.verifiedBy).toBe('Prueba admin');
    expect(person.json().location.verificationReason).toBe('Revisada en campo');
    expect(person.json().location.verifiedAt).toBeTruthy();

    const audit = await h.db.query(
      "SELECT count(*)::int AS n FROM audit.audit_logs WHERE action = 'location.verify' AND entity_id = ANY($1::text[])",
      [[id1, id2]]);
    expect(audit.rows[0].n).toBe(2);

    // Rechazo individual con motivo: aparece en la cola de rechazadas.
    const created = await post(h.tokens.admin!, base('TST-Q3', ['B'], {
      location: { ...ORIGIN, coordSource: 'geocoded_address', precisionLevel: 'approximate',
        addressGranularity: 'street', addressText: 'Calle sintética de TST-Q3' } }));
    expect(created.statusCode).toBe(201);
    const rejected = await h.app.inject({ method: 'POST',
      url: `/api/v1/persons/${created.json().id}/location/verify`, headers: auth(h.tokens.admin!),
      payload: { status: 'rejected', reason: 'Pin en otra manzana' } });
    expect(rejected.statusCode).toBe(200);
    expect(rejected.json().location.verificationReason).toBe('Pin en otra manzana');
    const queueRejected = await h.app.inject({ method: 'GET',
      url: '/api/v1/locations/verification-queue?status=rejected', headers: auth(h.tokens.admin!) });
    const codes = (queueRejected.json().items as Array<{ code: string }>).map((p) => p.code);
    expect(codes).toContain('TST-Q3');
    expect(queueRejected.json().rejected).toBeGreaterThanOrEqual(1);
  });

  it('exporta CSV autorizado y lo audita', async () => {
    const denied = await h.app.inject({ method: 'GET', url: '/api/v1/exports/persons.csv', headers: auth(h.tokens.operator!) });
    expect(denied.statusCode).toBe(403);
    const res = await h.app.inject({ method: 'GET', url: '/api/v1/exports/persons.csv', headers: auth(h.tokens.admin!) });
    expect(res.statusCode).toBe(200);
    expect(res.headers['content-type']).toContain('text/csv');
    expect(res.body).toContain('TST-001');
  });

  it('crea un grupo con nombre («Estudiantes») y asigna personas a él', async () => {
    // Sin `groups.manage` no se pueden crear grupos.
    const denied = await h.app.inject({ method: 'POST', url: '/api/v1/groups',
      headers: auth(h.tokens.operator!), payload: { name: 'Estudiantes' } });
    expect(denied.statusCode).toBe(403);

    const created = await h.app.inject({ method: 'POST', url: '/api/v1/groups',
      headers: auth(h.tokens.superadmin!), payload: { name: 'Estudiantes' } });
    expect(created.statusCode).toBe(201);
    expect(created.json().code).toBe('ESTUDIANTES');
    expect(created.json().created).toBe(true);

    // Repetir el mismo nombre devuelve el mismo grupo (idempotente).
    const again = await h.app.inject({ method: 'POST', url: '/api/v1/groups',
      headers: auth(h.tokens.superadmin!), payload: { name: 'estudiantes' } });
    expect(again.statusCode).toBe(200);
    expect(again.json().id).toBe(created.json().id);
    expect(again.json().created).toBe(false);

    // Una persona con grupo de origen B + el grupo con nombre.
    const p = await post(h.tokens.admin!, base('TST-GRP', ['B', 'ESTUDIANTES'], {
      location: { ...ORIGIN, coordSource: 'map_pick', precisionLevel: 'high',
        addressGranularity: 'dwelling', addressText: 'Dirección sintética del grupo' } }));
    expect(p.statusCode).toBe(201);
    expect(p.json().groups).toEqual(['B', 'ESTUDIANTES']);

    const listed = await h.app.inject({ method: 'GET',
      url: '/api/v1/persons?groups=ESTUDIANTES&q=TST-GRP', headers: auth(h.tokens.admin!) });
    expect(listed.statusCode).toBe(200);
    expect(listed.json().items.map((x: { code: string }) => x.code)).toContain('TST-GRP');

    // El grupo con nombre no sustituye al origen A/B.
    const soloNombre = await post(h.tokens.admin!, base('TST-GR2', ['ESTUDIANTES']));
    expect(soloNombre.statusCode).toBe(400);

    // Quien solo puede leer el Grupo A no puede consultar el grupo nuevo
    // (hereda groups.b.read).
    const ro = await h.app.inject({ method: 'GET',
      url: '/api/v1/persons?groups=ESTUDIANTES&q=TST-GRP', headers: auth(h.tokens.readonly!) });
    expect(ro.statusCode).toBe(403);

    // El mapa, filtrando por el grupo con nombre, agrega en vivo y lo ve.
    const map = await h.app.inject({ method: 'GET',
      url: '/api/v1/maps/points?bbox=-80,22.3,-79.8,22.5&zoom=12&groups=ESTUDIANTES',
      headers: auth(h.tokens.admin!) });
    expect(map.statusCode).toBe(200);
    const items = map.json().items as Array<{ count: number }>;
    expect(items.length).toBeGreaterThanOrEqual(1);
    expect(items.reduce((a, i) => a + i.count, 0)).toBeGreaterThanOrEqual(1);
  });
});
