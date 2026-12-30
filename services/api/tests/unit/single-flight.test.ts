import { describe, expect, it } from 'vitest';
import { singleFlight } from '../../src/lib/single-flight.js';

describe('consulta de estado compartida', () => {
  it('comparte solo solicitudes simultáneas y no guarda resultados', async () => {
    let complete!: (value: number) => void;
    let calls = 0;
    const load = singleFlight(() => {
      calls++;
      return new Promise<number>((resolve) => { complete = resolve; });
    });
    const first = load();
    const second = load();
    await Promise.resolve();
    expect(calls).toBe(1);
    complete(7);
    expect(await Promise.all([first, second])).toEqual([7, 7]);
    const next = load();
    await Promise.resolve();
    expect(calls).toBe(2);
    complete(9);
    expect(await next).toBe(9);
  });

  it('permite reintentar después de un error', async () => {
    let calls = 0;
    const load = singleFlight(async () => {
      calls++;
      if (calls === 1) throw new Error('fallo ficticio');
      return 3;
    });
    await expect(load()).rejects.toThrow('fallo ficticio');
    await expect(load()).resolves.toBe(3);
    expect(calls).toBe(2);
  });
});
