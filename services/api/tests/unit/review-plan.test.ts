import { describe, expect, it } from 'vitest';
import { presence, reviewPlan } from '../../src/modules/quality/review-plan.js';
import type { ReviewSide } from '../../src/modules/quality/review-flags.js';

const a: ReviewSide = { groups: ['B'], hasPhoto: true, hasLocation: false,
  hasInmate: true, zoneCount: 2, relatedPassCount: 1 };
const b: ReviewSide = { groups: ['B', 'A'], hasPhoto: true, hasLocation: true,
  hasInmate: false, zoneCount: 0, relatedPassCount: 1 };

describe('simulación de ficha principal', () => {
  it('distingue los cuatro casos de presencia sin ejecutar cambios', () => {
    expect(presence(false, false)).toBe('none');
    expect(presence(true, false)).toBe('survivor-only');
    expect(presence(false, true)).toBe('other-only');
    expect(presence(true, true)).toBe('both');
  });

  it('reorienta el inventario para la ficha elegida sin descartar ni sumar pases', () => {
    const pa = reviewPlan('a', 'b', a, b);
    expect(pa).toEqual({ survivorId: 'a', otherId: 'b', hypothetical: true, canExecute: false,
      groupsToReview: ['A', 'B'], photo: 'both', location: 'other-only', inmate: 'survivor-only',
      zones: { survivor: 2, other: 0 }, relatedPasses: { survivor: 1, other: 1 } });
    const pb = reviewPlan('b', 'a', b, a);
    expect(pb.location).toBe('survivor-only');
    expect(pb.inmate).toBe('other-only');
    expect(pb.zones).toEqual({ survivor: 0, other: 2 });
    expect(pb.relatedPasses).toEqual({ survivor: 1, other: 1 });
    expect(b.groups).toEqual(['B', 'A']); // no muta los datos de entrada
  });
});
