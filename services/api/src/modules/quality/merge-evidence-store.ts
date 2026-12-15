import { randomUUID } from 'node:crypto';
import type pg from 'pg';
import type { DbClient } from '../../db/pool.js';
import { captureMergeSnapshot } from './merge-snapshot.js';
import {
  decryptMergeEvidence, encryptMergeEvidence, normalizeEvidenceContext,
  type EvidenceContext, type EncryptedEvidence,
} from './merge-evidence-crypto.js';

/**
 * Infraestructura interna experimental, SIN rutas ni gestión de claves.
 * El llamador debe verificar autorización completa y auditar el acceso.
 * Solo pasar una transacción ya iniciada: el tipo PoolClient no garantiza
 * que exista BEGIN. Si se hace rollback, revierte también la inserción.
 * Esto NO bloquea dependencias ni implementa una fusión,
 * recuperación, política de retención, respaldo o custodia de claves.
 */
export async function storeMergeEvidence(
  client: pg.PoolClient,
  key: Buffer,
  input: Omit<EvidenceContext, 'evidenceId'>,
): Promise<{ evidenceId: string; sizeBytes: number }> {
  const context = normalizeEvidenceContext({ ...input, evidenceId: randomUUID() });
  const snapshot = await captureMergeSnapshot(client, context.survivorId, context.otherId);
  const box = encryptMergeEvidence(snapshot.json, key, context);
  await client.query(
    `INSERT INTO audit.person_merge_evidence
       (id, actor_id, survivor_id, other_id, key_id, format_version, nonce, auth_tag, ciphertext)
     VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9)`,
    [context.evidenceId, context.actorId, context.survivorId, context.otherId, context.keyId,
      box.version, Buffer.from(box.nonce, 'base64url'), Buffer.from(box.tag, 'base64url'),
      Buffer.from(box.ciphertext, 'base64url')],
  );
  return { evidenceId: context.evidenceId, sizeBytes: snapshot.sizeBytes };
}

type EvidenceRow = {
  id: string; actor_id: string; survivor_id: string; other_id: string; key_id: string;
  format_version: number; nonce: Buffer; auth_tag: Buffer; ciphertext: Buffer;
};

/** Descifra evidencia ya autorizada; NO restaura ni modifica datos. */
export async function loadMergeEvidence(db: DbClient, evidenceId: string, key: Buffer): Promise<string> {
  const { rows } = await db.query<EvidenceRow>(
    `SELECT id, actor_id, survivor_id, other_id, key_id, format_version, nonce, auth_tag, ciphertext
       FROM audit.person_merge_evidence WHERE id = $1::uuid`, [evidenceId],
  );
  const row = rows[0];
  if (!row) throw new Error('Evidencia no encontrada');
  if (row.format_version !== 2) throw new Error('Formato de evidencia inválido');
  const context: EvidenceContext = { evidenceId: row.id, actorId: row.actor_id, keyId: row.key_id,
    survivorId: row.survivor_id, otherId: row.other_id };
  const box: EncryptedEvidence = { version: 2, algorithm: 'AES-256-GCM', nonce: row.nonce.toString('base64url'),
    tag: row.auth_tag.toString('base64url'), ciphertext: row.ciphertext.toString('base64url') };
  return decryptMergeEvidence(box, key, context);
}
