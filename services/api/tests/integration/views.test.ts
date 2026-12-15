import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { auth, integrationEnabled, setupHarness, teardown, type Harness } from './helpers.js';

const payload = {
  groupFilter: 'B', styleId: 'standard', tab: 'persons',
  center: { lat: 22.42, lon: -79.95 }, zoom: 14,
  showPersons: true, showZones: false, showPasses: false, showPersonnel: false,
  panelCollapsed: false,
};

describe.skipIf(!integrationEnabled)('vistas guardadas por usuario', () => {
  let h: Harness;
  beforeAll(async () => { h = await setupHarness(); });
  afterAll(async () => teardown(h));

  const list = (token: string) =>
    h.app.inject({ method: 'GET', url: '/api/v1/views', headers: auth(token) });

  it('sin sesión no hay vistas', async () => {
    const res = await h.app.inject({ method: 'GET', url: '/api/v1/views' });
    expect(res.statusCode).toBe(401);
  });

  it('crea, lista solo las propias, actualiza y borra', async () => {
    const created = await h.app.inject({ method: 'POST', url: '/api/v1/views',
      headers: auth(h.tokens.admin!), payload: { name: 'Guardia norte', payload } });
    expect(created.statusCode).toBe(201);
    const view = created.json();
    expect(view.payload.zoom).toBe(14);
    expect(view.payload.center.lat).toBeCloseTo(22.42, 6);

    // El operador tiene su propia lista, sin la vista del admin.
    const own = await list(h.tokens.operator!);
    expect(own.json().items).toHaveLength(0);

    const mine = await list(h.tokens.admin!);
    expect(mine.json().items.map((v: { name: string }) => v.name)).toContain('Guardia norte');

    // Otro usuario no puede tocar la vista ajena (404, no 403: no existe para él).
    const foreign = await h.app.inject({ method: 'PUT', url: `/api/v1/views/${view.id}`,
      headers: auth(h.tokens.operator!), payload: { name: 'Robada' } });
    expect(foreign.statusCode).toBe(404);
    const foreignDelete = await h.app.inject({ method: 'DELETE', url: `/api/v1/views/${view.id}`,
      headers: auth(h.tokens.operator!) });
    expect(foreignDelete.statusCode).toBe(404);

    const updated = await h.app.inject({ method: 'PUT', url: `/api/v1/views/${view.id}`,
      headers: auth(h.tokens.admin!), payload: { payload: { ...payload, zoom: 16 } } });
    expect(updated.statusCode).toBe(200);
    expect(updated.json().payload.zoom).toBe(16);

    const audit = await h.db.query(
      "SELECT action FROM audit.audit_logs WHERE entity_type = 'saved_view' ORDER BY id");
    expect(audit.rows.map((r: { action: string }) => r.action)).toEqual(['view.create', 'view.update']);

    const deleted = await h.app.inject({ method: 'DELETE', url: `/api/v1/views/${view.id}`,
      headers: auth(h.tokens.admin!) });
    expect(deleted.statusCode).toBe(200);
    expect((await list(h.tokens.admin!)).json().items).toHaveLength(0);
  });

  it('rechaza nombre duplicado del mismo usuario y payload fuera de rango', async () => {
    const first = await h.app.inject({ method: 'POST', url: '/api/v1/views',
      headers: auth(h.tokens.admin!), payload: { name: 'Verificar Santa Clara', payload } });
    expect(first.statusCode).toBe(201);
    const dup = await h.app.inject({ method: 'POST', url: '/api/v1/views',
      headers: auth(h.tokens.admin!), payload: { name: 'verificar santa clara', payload } });
    expect(dup.statusCode).toBe(409);

    // El mismo nombre en otra cuenta no choca.
    const otherUser = await h.app.inject({ method: 'POST', url: '/api/v1/views',
      headers: auth(h.tokens.operator!), payload: { name: 'Verificar Santa Clara', payload } });
    expect(otherUser.statusCode).toBe(201);

    const badZoom = await h.app.inject({ method: 'POST', url: '/api/v1/views',
      headers: auth(h.tokens.admin!), payload: { name: 'Zoom imposible', payload: { zoom: 99 } } });
    expect(badZoom.statusCode).toBe(400);
    const badTab = await h.app.inject({ method: 'POST', url: '/api/v1/views',
      headers: auth(h.tokens.admin!), payload: { name: 'Pestaña imposible', payload: { tab: 'nope' } } });
    expect(badTab.statusCode).toBe(400);
  });
});
