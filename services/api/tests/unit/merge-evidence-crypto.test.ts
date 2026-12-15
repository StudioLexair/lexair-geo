import { randomBytes } from 'node:crypto';
import { describe, expect, it } from 'vitest';
import { decryptMergeEvidence, encryptMergeEvidence, type EncryptedEvidence } from '../../src/modules/quality/merge-evidence-crypto.js';

const context = {
  evidenceId: '00000000-0000-4000-8000-000000000001',
  actorId: '00000000-0000-4000-8000-000000000002',
  keyId: '00000000-0000-4000-8000-000000000005',
  survivorId: '00000000-0000-4000-8000-000000000003',
  otherId: '00000000-0000-4000-8000-000000000004',
};
const flip = (encoded: string): string => {
  const bytes = Buffer.from(encoded, 'base64url');
  bytes[0] = bytes[0]! ^ 1;
  return bytes.toString('base64url');
};

describe('cifrado interno experimental de evidencias de fusión', () => {
  it('cifra y descifra sin exponer el texto claro y usa nonce nuevo', () => {
    const key = randomBytes(32);
    const json = JSON.stringify({ code: 'FICTICIO', coords: [-79.95, 22.4], photo: 'foto-prueba' });
    const a = encryptMergeEvidence(json, key, context);
    const b = encryptMergeEvidence(json, key, context);
    expect(a.nonce).not.toBe(b.nonce);
    expect(JSON.stringify(a)).not.toContain('FICTICIO');
    expect(JSON.stringify(a)).not.toContain('foto-prueba');
    expect(decryptMergeEvidence(a, key, context)).toBe(json);
    expect(decryptMergeEvidence(b, key, context)).toBe(json);
  });

  it('rechaza modificaciones de datos, etiqueta, nonce, clave o contexto', () => {
    const key = randomBytes(32);
    const box = encryptMergeEvidence('{"datos":"ficticios"}', key, context);
    for (const field of ['nonce', 'tag', 'ciphertext'] as const) {
      expect(() => decryptMergeEvidence({ ...box, [field]: flip(box[field]) }, key, context))
        .toThrow('integridad');
    }
    expect(() => decryptMergeEvidence(box, randomBytes(32), context)).toThrow('integridad');
    expect(() => decryptMergeEvidence(box, key, { ...context, actorId: context.evidenceId })).toThrow('integridad');
    expect(() => decryptMergeEvidence(box, key, { ...context, evidenceId: context.actorId })).toThrow('integridad');
    expect(() => decryptMergeEvidence(box, key, { ...context, keyId: context.actorId })).toThrow('integridad');
    expect(() => decryptMergeEvidence(box, key, { ...context, survivorId: context.otherId,
      otherId: context.survivorId })).toThrow('integridad');
  });

  it('rechaza formatos no canónicos, metadatos y claves inválidas', () => {
    const key = randomBytes(32);
    const box = encryptMergeEvidence('{}', key, context);
    expect(() => encryptMergeEvidence('{}', Buffer.alloc(16), context)).toThrow('Clave');
    expect(() => encryptMergeEvidence('', key, context)).toThrow('Tamaño');
    expect(() => encryptMergeEvidence('{}', key, { ...context, otherId: context.survivorId })).toThrow();
    expect(() => decryptMergeEvidence({ ...box, version: 1 } as unknown as EncryptedEvidence, key, context))
      .toThrow('Formato');
    expect(() => decryptMergeEvidence({ ...box, tag: box.tag + '=' }, key, context)).toThrow('Formato');
    expect(() => decryptMergeEvidence({ ...box, nonce: 'a' }, key, context)).toThrow('Formato');
    expect(() => decryptMergeEvidence({ ...box, ciphertext: '' }, key, context)).toThrow('Formato');
    expect(() => decryptMergeEvidence(box, Buffer.alloc(1), context)).toThrow('Clave');
  });
});
