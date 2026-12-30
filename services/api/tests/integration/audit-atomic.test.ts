import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { auth, integrationEnabled, setupHarness, teardown, type Harness } from './helpers.js';

describe.skipIf(!integrationEnabled)('auditoría transaccional de vistas y catálogos', () => {
  let h: Harness;
  beforeAll(async () => { h = await setupHarness(); });
  afterAll(async () => teardown(h));

  it('si la auditoría falla no guarda, cambia ni borra datos', async () => {
    const headers = auth(h.tokens.admin!);
    const view = await h.app.inject({ method: 'POST', url: '/api/v1/views', headers,
      payload: { name: 'Vista ficticia original', payload: {} } });
    expect(view.statusCode).toBe(201);
    const viewId = view.json().id as string;
    const pass = await h.app.inject({ method: 'POST', url: '/api/v1/passes/types', headers,
      payload: { code: 'audit_atomic_original', name: 'Tipo ficticio original' } });
    expect(pass.statusCode).toBe(201);
    const typeId = pass.json().id as number;
    const category = await h.app.inject({ method: 'POST', url: '/api/v1/zones/categories', headers,
      payload: { name: 'Categoría ficticia original' } });
    expect(category.statusCode).toBe(201);
    const categoryId = category.json().id as number;
    await h.db.query(`CREATE OR REPLACE FUNCTION audit.fail_atomic_test() RETURNS trigger
      LANGUAGE plpgsql AS $$ BEGIN
        IF NEW.action IN ('view.create','view.update','view.delete','pass_type.create','pass_type.update',
          'zone_category.create','zone_category.update')
          THEN RAISE EXCEPTION 'fallo sintético de auditoría'; END IF;
        RETURN NEW;
      END $$`);
    await h.db.query(`CREATE TRIGGER fail_atomic_test BEFORE INSERT ON audit.audit_logs
      FOR EACH ROW EXECUTE FUNCTION audit.fail_atomic_test()`);
    try {
      const createView = await h.app.inject({ method: 'POST', url: '/api/v1/views', headers,
        payload: { name: 'Vista ficticia rechazada', payload: {} } });
      expect(createView.statusCode).toBe(500);
      const updateView = await h.app.inject({ method: 'PUT', url: `/api/v1/views/${viewId}`, headers,
        payload: { name: 'Nombre rechazado' } });
      expect(updateView.statusCode).toBe(500);
      const deleteView = await h.app.inject({ method: 'DELETE', url: `/api/v1/views/${viewId}`, headers });
      expect(deleteView.statusCode).toBe(500);
      const views = await h.db.query<{ name: string }>(
        `SELECT name FROM identity.user_saved_views WHERE id=$1 OR name=$2`, [viewId, 'Vista ficticia rechazada']);
      expect(views.rows.map((r) => r.name)).toEqual(['Vista ficticia original']);

      const createType = await h.app.inject({ method: 'POST', url: '/api/v1/passes/types', headers,
        payload: { code: 'audit_atomic_rechazado', name: 'Tipo rechazado' } });
      expect(createType.statusCode).toBe(500);
      const updateType = await h.app.inject({ method: 'PATCH', url: `/api/v1/passes/types/${typeId}`, headers,
        payload: { name: 'Nombre rechazado' } });
      expect(updateType.statusCode).toBe(500);
      const types = await h.db.query<{ name: string }>(
        `SELECT name FROM directory.pass_types WHERE id=$1 OR code=$2`, [typeId, 'audit_atomic_rechazado']);
      expect(types.rows.map((r) => r.name)).toEqual(['Tipo ficticio original']);

      const createCategory = await h.app.inject({ method: 'POST', url: '/api/v1/zones/categories', headers,
        payload: { name: 'Categoría ficticia rechazada' } });
      expect(createCategory.statusCode).toBe(500);
      const updateCategory = await h.app.inject({ method: 'PATCH', url: `/api/v1/zones/categories/${categoryId}`, headers,
        payload: { name: 'Categoría cambiada' } });
      expect(updateCategory.statusCode).toBe(500);
      const categories = await h.db.query<{ name: string }>(
        `SELECT name FROM geo.zone_categories WHERE id=$1 OR name=$2`, [categoryId, 'Categoría ficticia rechazada']);
      expect(categories.rows.map((r) => r.name)).toEqual(['Categoría ficticia original']);
    } finally {
      await h.db.query('DROP TRIGGER fail_atomic_test ON audit.audit_logs');
      await h.db.query('DROP FUNCTION audit.fail_atomic_test()');
    }
  });
});
