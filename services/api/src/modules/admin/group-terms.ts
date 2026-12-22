import { z } from 'zod';

// Texto de interfaz, no modifica códigos ni permisos de los grupos.
const label = z.string().trim().min(1).max(30)
  .regex(/^[\p{L}\p{M}][\p{L}\p{M} .'-]*$/u, 'Use letras y espacios, hasta 30 caracteres');
export const GroupTermsSchema = z.object({ singular: label, plural: label }).strict();
export const DEFAULT_GROUP_TERMS = { singular: 'Grupo', plural: 'Grupos' } as const;
