import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { PASSWORD, auth, integrationEnabled, setupHarness, teardown, type Harness } from './helpers.js';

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

  it('sin auditoría no confirma un acceso ni un cambio de contraseña', async () => {
    const before = await h.db.query<{ password_hash: string; n: number }>(
      `SELECT u.password_hash, (SELECT count(*)::int FROM security.sessions s WHERE s.user_id=u.id) AS n
         FROM identity.users u WHERE u.username=$1`, ['t_admin']);
    await h.db.query(`CREATE OR REPLACE FUNCTION audit.fail_auth_atomic_test() RETURNS trigger
      LANGUAGE plpgsql AS $$ BEGIN
        IF NEW.action IN ('auth.login','auth.password_changed') THEN RAISE EXCEPTION 'fallo sintético'; END IF;
        RETURN NEW;
      END $$`);
    await h.db.query(`CREATE TRIGGER fail_auth_atomic_test BEFORE INSERT ON audit.audit_logs
      FOR EACH ROW EXECUTE FUNCTION audit.fail_auth_atomic_test()`);
    try {
      const login = await h.app.inject({ method: 'POST', url: '/api/v1/auth/login',
        payload: { username: 't_admin', password: PASSWORD, clientKind: 'api' } });
      expect(login.statusCode).toBe(500);
      const change = await h.app.inject({ method: 'POST', url: '/api/v1/auth/change-password',
        headers: auth(h.tokens.admin!), payload: { currentPassword: PASSWORD, newPassword: 'Otra-Clave-Ficticia-99' } });
      expect(change.statusCode).toBe(500);
      const after = await h.db.query<{ password_hash: string; n: number }>(
        `SELECT u.password_hash, (SELECT count(*)::int FROM security.sessions s WHERE s.user_id=u.id) AS n
           FROM identity.users u WHERE u.username=$1`, ['t_admin']);
      expect(after.rows[0]).toEqual(before.rows[0]);
      const me = await h.app.inject({ method: 'GET', url: '/api/v1/auth/me', headers: auth(h.tokens.admin!) });
      expect(me.statusCode).toBe(200);
    } finally {
      await h.db.query('DROP TRIGGER fail_auth_atomic_test ON audit.audit_logs');
      await h.db.query('DROP FUNCTION audit.fail_auth_atomic_test()');
    }
  });


  it('registra intentos de escritura fallidos autenticados sin incluir sus datos', async () => {
    const bad = await h.app.inject({ method: 'POST', url: '/api/v1/users', headers: auth(h.tokens.admin!),
      payload: { username: 'dato_privado_prueba_456', password: 'NoGuardar-EsteDato-123!', role: 'x', displayName: '' } });
    expect(bad.statusCode).toBe(400);
    const denied = await h.app.inject({ method: 'PUT', url: '/api/v1/admin/settings/map.default_zoom',
      headers: auth(h.tokens.operator!), payload: { value: 12 } });
    expect(denied.statusCode).toBe(403);
    const { rows } = await h.db.query<{ actor_username: string; success: boolean; details: Record<string, unknown> }>(
      `SELECT actor_username, success, details FROM audit.audit_logs WHERE action='request.failed' ORDER BY id DESC LIMIT 2`);
    expect(rows).toHaveLength(2);
    expect(rows.map((r) => r.actor_username)).toEqual(['t_operator', 't_admin']);
    expect(rows.every((r) => r.success === false)).toBe(true);
    expect(rows[0]!.details).toMatchObject({ method: 'PUT', status: 403 });
    expect(rows[1]!.details).toMatchObject({ method: 'POST', status: 400 });
    expect(JSON.stringify(rows)).not.toContain('dato_privado_prueba_456');
    expect(JSON.stringify(rows)).not.toContain('NoGuardar-EsteDato-123!');
    expect(JSON.stringify(rows)).not.toContain('map.default_zoom');
  });


  it('una falla del log de intentos no transforma la respuesta original', async () => {
    await h.db.query(`CREATE OR REPLACE FUNCTION audit.fail_request_log_test() RETURNS trigger
      LANGUAGE plpgsql AS $$ BEGIN
        IF NEW.action='request.failed' THEN RAISE EXCEPTION 'fallo sintético'; END IF;
        RETURN NEW;
      END $$`);
    await h.db.query(`CREATE TRIGGER fail_request_log_test BEFORE INSERT ON audit.audit_logs
      FOR EACH ROW EXECUTE FUNCTION audit.fail_request_log_test()`);
    try {
      const invalid = await h.app.inject({ method: 'POST', url: '/api/v1/users', headers: auth(h.tokens.admin!),
        payload: { username: 'x' } });
      expect(invalid.statusCode).toBe(400);
      const denied = await h.app.inject({ method: 'PUT', url: '/api/v1/admin/settings/map.default_zoom',
        headers: auth(h.tokens.operator!), payload: { value: 12 } });
      expect(denied.statusCode).toBe(403);
      const me = await h.app.inject({ method: 'GET', url: '/api/v1/auth/me', headers: auth(h.tokens.admin!) });
      expect(me.statusCode).toBe(200);
    } finally {
      await h.db.query('DROP TRIGGER fail_request_log_test ON audit.audit_logs');
      await h.db.query('DROP FUNCTION audit.fail_request_log_test()');
    }
  });

});
