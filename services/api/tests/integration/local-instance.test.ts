import { createHmac } from 'node:crypto';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { integrationEnabled, setupHarness, teardown, type Harness } from './helpers.js';

describe.skipIf(!integrationEnabled)('identidad efímera del servicio local', () => {
  let h: Harness;
  beforeAll(async () => { h = await setupHarness(); });
  afterAll(async () => teardown(h));

  it('solo responde al desafío con clave configurada y no revela el secreto', async () => {
    const previous = process.env['LEXAIR_INSTANCE_SECRET'];
    const secret = '0123456789abcdef'.repeat(4);
    const nonce = '0123456789abcdef'.repeat(2);
    const get = (value: string) => h.app.inject({ method: 'GET', url: `/api/v1/health/instance?nonce=${value}` });
    try {
      delete process.env['LEXAIR_INSTANCE_SECRET'];
      expect((await get(nonce)).statusCode).toBe(404);
      process.env['LEXAIR_INSTANCE_SECRET'] = secret;
      expect((await get('incorrecto')).statusCode).toBe(400);
      const r = await get(nonce);
      expect(r.statusCode).toBe(200);
      expect(r.headers['cache-control']).toBe('no-store');
      expect(r.json().proof).toBe(createHmac('sha256', secret).update(`vigia-local:${nonce}`).digest('hex'));
      expect(r.body).not.toContain(secret);
    } finally {
      if (previous === undefined) delete process.env['LEXAIR_INSTANCE_SECRET'];
      else process.env['LEXAIR_INSTANCE_SECRET'] = previous;
    }
  });
});
