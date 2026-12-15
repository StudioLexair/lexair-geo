import { describe, expect, it, vi } from 'vitest';
import type { DbClient } from '../../src/db/pool.js';
import { captureMergeSnapshot } from '../../src/modules/quality/merge-snapshot.js';

const A = '00000000-0000-4000-8000-000000000001';
const B = '00000000-0000-4000-8000-000000000002';

describe('captura interna experimental para futuras fusiones', () => {
  it('usa una consulta de lectura parametrizada y devuelve el JSON sin reprocesar', async () => {
    const payload = '{"schemaVersion":1,"persons":[{},{}]}';
    const query = vi.fn(async (_sql: string, _params: unknown[]) => ({
      rows: [{ person_count: 2, size_bytes: Buffer.byteLength(payload), payload }],
    }));
    const result = await captureMergeSnapshot({ query } as unknown as DbClient, A, B);
    expect(result.json).toBe(payload);
    expect(result.sizeBytes).toBe(Buffer.byteLength(payload));
    expect(query).toHaveBeenCalledTimes(1);
    expect(query.mock.calls[0]![0]).toMatch(/^WITH snapshot AS MATERIALIZED/);
    expect(query.mock.calls[0]![1][0]).toEqual([A, B]);
  });

  it('rechaza identificadores repetidos, malformados o límites inválidos antes de consultar', async () => {
    const query = vi.fn();
    const db = { query } as unknown as DbClient;
    await expect(captureMergeSnapshot(db, A, A)).rejects.toThrow('distintas');
    await expect(captureMergeSnapshot(db, A, 'incorrecto')).rejects.toThrow();
    await expect(captureMergeSnapshot(db, A, B, 0)).rejects.toThrow('Límite');
    await expect(captureMergeSnapshot(db, A, B, 30 * 1024 * 1024)).rejects.toThrow('Límite');
    expect(query).not.toHaveBeenCalled();
  });

  it('rechaza fichas ausentes o capturas demasiado grandes sin devolver datos parciales', async () => {
    const query = vi.fn(async (_sql: string, _params: unknown[]) => ({
      rows: [{ person_count: 1, size_bytes: 100, payload: '{}' as string | null }],
    }));
    const db = { query } as unknown as DbClient;
    await expect(captureMergeSnapshot(db, A, B)).rejects.toThrow('ambas fichas');
    query.mockResolvedValueOnce({ rows: [{ person_count: 2, size_bytes: 100, payload: null }] });
    await expect(captureMergeSnapshot(db, A, B, 10)).rejects.toThrow('supera el límite');
  });
});
