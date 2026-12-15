import { createCipheriv, createDecipheriv, randomBytes } from 'node:crypto';
import { z } from 'zod';
import { MERGE_SNAPSHOT_MAX_BYTES } from './merge-snapshot.js';

/**
 * Primitiva interna experimental; no persiste datos ni gestiona claves.
 * La clave debe ser independiente, aleatoria, protegida y recuperable por
 * mecanismos externos aún no implementados. El llamador debe autorizar el
 * acceso y evitar registrar la captura o la clave. Cifrar no borra el texto
 * claro que ya existe en memoria y no proporciona una restauración de BD.
 */
const Id = z.uuid().transform((v) => v.toLowerCase());
const Context = z.object({
  evidenceId: Id,
  actorId: Id,
  keyId: Id,
  survivorId: Id,
  otherId: Id,
}).strict().refine((v) => v.survivorId !== v.otherId, { message: 'Las fichas deben ser distintas' });

export type EvidenceContext = z.input<typeof Context>;
export type EncryptedEvidence = {
  version: 2;
  algorithm: 'AES-256-GCM';
  nonce: string;
  tag: string;
  ciphertext: string;
};

export function normalizeEvidenceContext(context: EvidenceContext): EvidenceContext {
  return Context.parse(context);
}

function aad(context: EvidenceContext): Buffer {
  const c = normalizeEvidenceContext(context);
  // Orden explícito, versión y dominio separados de otros usos criptográficos.
  return Buffer.from(JSON.stringify({ domain: 'vigia-merge-evidence', version: 2,
    evidenceId: c.evidenceId, actorId: c.actorId, keyId: c.keyId,
    survivorId: c.survivorId, otherId: c.otherId }), 'utf8');
}

function assertKey(key: Buffer): void {
  if (!Buffer.isBuffer(key) || key.length !== 32) throw new Error('Clave de evidencia inválida');
}

function decodeBase64Url(value: unknown, max: number, exact?: number): Buffer {
  if (typeof value !== 'string' || value.length === 0 || value.length > Math.ceil(max * 4 / 3) ||
      !/^[A-Za-z0-9_-]+$/.test(value)) throw new Error('Formato de evidencia inválido');
  const bytes = Buffer.from(value, 'base64url');
  if (bytes.length > max || (exact !== undefined && bytes.length !== exact) ||
      bytes.toString('base64url') !== value) throw new Error('Formato de evidencia inválido');
  return bytes;
}

/** Cifra una instantánea sin generar ni almacenar la clave. */
export function encryptMergeEvidence(json: string, key: Buffer, context: EvidenceContext): EncryptedEvidence {
  assertKey(key);
  const additionalData = aad(context);
  const size = Buffer.byteLength(json, 'utf8');
  if (size < 1 || size > MERGE_SNAPSHOT_MAX_BYTES) throw new Error('Tamaño de evidencia inválido');
  const nonce = randomBytes(12);
  const cipher = createCipheriv('aes-256-gcm', key, nonce);
  cipher.setAAD(additionalData);
  const ciphertext = Buffer.concat([cipher.update(json, 'utf8'), cipher.final()]);
  return { version: 2, algorithm: 'AES-256-GCM', nonce: nonce.toString('base64url'),
    tag: cipher.getAuthTag().toString('base64url'), ciphertext: ciphertext.toString('base64url') };
}

/** Verifica y descifra; nunca devuelve texto parcial ante alteración. */
export function decryptMergeEvidence(box: EncryptedEvidence, key: Buffer, context: EvidenceContext): string {
  assertKey(key);
  const additionalData = aad(context);
  if (!box || box.version !== 2 || box.algorithm !== 'AES-256-GCM') {
    throw new Error('Formato de evidencia inválido');
  }
  const nonce = decodeBase64Url(box.nonce, 12, 12);
  const tag = decodeBase64Url(box.tag, 16, 16);
  const ciphertext = decodeBase64Url(box.ciphertext, MERGE_SNAPSHOT_MAX_BYTES);
  try {
    const decipher = createDecipheriv('aes-256-gcm', key, nonce);
    decipher.setAAD(additionalData);
    decipher.setAuthTag(tag);
    const plain = Buffer.concat([decipher.update(ciphertext), decipher.final()]);
    return plain.toString('utf8');
  } catch {
    throw new Error('No se pudo verificar la integridad de la evidencia');
  }
}
