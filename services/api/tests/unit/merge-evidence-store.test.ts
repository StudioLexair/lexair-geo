import { randomBytes } from 'node:crypto';
import type pg from 'pg';
import { describe, expect, it, vi } from 'vitest';
import type { DbClient } from '../../src/db/pool.js';
import { loadMergeEvidence, storeMergeEvidence } from '../../src/modules/quality/merge-evidence-store.js';

const input = {
  actorId: '00000000-0000-4000-8000-000000000001',
  keyId: '00000000-0000-4000-8000-000000000002',
  survivorId: '00000000-0000-4000-8000-000000000003',
  otherId: '00000000-0000-4000-8000-000000000004',
};

describe('almacenamiento interno experimental de evidencia', () => {
  it('parametriza la inserción y solo envía ciphertext, no la captura ni la clave', async () => {
    const payload = '{"persons":[{"code":"SINTETICO-SECRETO"},{}]}';
    const key = randomBytes(32);
    const query = vi.fn(async (sql: string, _params: unknown[]) => {
      if (sql.startsWith('WITH snapshot')) {
        return { rows: [{ person_count: 2, size_bytes: Buffer.byteLength(payload), payload }] };
      }
      return { rows: [] };
    });
    const result = await storeMergeEvidence({ query } as unknown as pg.PoolClient, key, input);
    expect(result.sizeBytes).toBe(Buffer.byteLength(payload));
    expect(query).toHaveBeenCalledTimes(2);
    const [sql, params] = query.mock.calls[1]!;
    expect(sql).toContain('INSERT INTO audit.person_merge_evidence');
    expect(params[0]).toBe(result.evidenceId);
    expect(params[5]).toBe(2);
    expect(params[6]).toHaveLength(12);
    expect(params[7]).toHaveLength(16);
    expect(Buffer.isBuffer(params[8])).toBe(true);
    expect((params[8] as Buffer).includes(Buffer.from('SINTETICO-SECRETO'))).toBe(false);
    expect(params).not.toContain(payload);
    expect(params).not.toContain(key);
    const row = { id: params[0], actor_id: params[1], survivor_id: params[2], other_id: params[3],
      key_id: params[4], format_version: params[5], nonce: params[6], auth_tag: params[7], ciphertext: params[8] };
    const read = vi.fn(async () => ({ rows: [row] }));
    const db = { query: read } as unknown as DbClient;
    expect(await loadMergeEvidence(db, result.evidenceId, key)).toBe(payload);
    await expect(loadMergeEvidence(db, result.evidenceId, randomBytes(32))).rejects.toThrow('integridad');
    row.key_id = input.actorId;
    await expect(loadMergeEvidence(db, result.evidenceId, key)).rejects.toThrow('integridad');
  });

  it('rechaza contexto inválido antes de consultar y evidencia ausente o versión incorrecta', async () => {
    const query = vi.fn(async (_sql: string, _params: unknown[]) => ({ rows: [] }));
    await expect(storeMergeEvidence({ query } as unknown as pg.PoolClient, randomBytes(32),
      { ...input, otherId: input.survivorId })).rejects.toThrow();
    expect(query).not.toHaveBeenCalled();
    await expect(loadMergeEvidence({ query } as unknown as DbClient, input.actorId, randomBytes(32)))
      .rejects.toThrow('no encontrada');
    const wrongVersion = { query: vi.fn(async () => ({ rows: [{ format_version: 1 }] })) } as unknown as DbClient;
    await expect(loadMergeEvidence(wrongVersion, input.actorId, randomBytes(32))).rejects.toThrow('Formato');
  });
});
