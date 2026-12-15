import type { ReviewSide } from './review-flags.js';

/** Estados descriptivos, no operaciones que puedan ejecutarse. */
export type Presence = 'none' | 'survivor-only' | 'other-only' | 'both';

export function presence(survivor: boolean, other: boolean): Presence {
  if (survivor && other) return 'both';
  if (survivor) return 'survivor-only';
  if (other) return 'other-only';
  return 'none';
}

/**
 * Inventario orientado a una posible ficha principal. Es solo una simulación:
 * no propone descartar valores ni decide cómo trasladar relaciones.
 */
export function reviewPlan(
  survivorId: string,
  otherId: string,
  survivor: ReviewSide,
  other: ReviewSide,
) {
  return {
    survivorId,
    otherId,
    hypothetical: true,
    canExecute: false,
    groupsToReview: [...new Set([...survivor.groups, ...other.groups])].sort(),
    photo: presence(survivor.hasPhoto, other.hasPhoto),
    location: presence(survivor.hasLocation, other.hasLocation),
    inmate: presence(survivor.hasInmate, other.hasInmate),
    zones: { survivor: survivor.zoneCount, other: other.zoneCount },
    relatedPasses: { survivor: survivor.relatedPassCount, other: other.relatedPassCount },
  };
}
