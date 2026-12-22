import { describe, expect, it } from 'vitest';
import { loadConfig } from '../../src/config.js';

const env = { DATABASE_URL: 'postgres://test@127.0.0.1/test', JWT_SECRET: 'x'.repeat(48) };

describe('host de la API', () => {
  it('limita por defecto la escucha al equipo local', () => {
    expect(loadConfig(env).host).toBe('127.0.0.1');
  });
  it('acepta configuración explícita de un proxy o servidor de red', () => {
    expect(loadConfig({ ...env, HOST: '0.0.0.0' }).host).toBe('0.0.0.0');
  });
});
