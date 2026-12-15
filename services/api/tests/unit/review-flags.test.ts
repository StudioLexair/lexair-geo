import { describe, expect, it } from 'vitest';
import { reviewFlags, type ReviewSide } from '../../src/modules/quality/review-flags.js';

const empty = (): ReviewSide => ({ groups: ['B'], hasPhoto: false, hasLocation: false,
  hasInmate: false, zoneCount: 0, relatedPassCount: 0 });

describe('señales conservadoras del diagnóstico de duplicados', () => {
  it('no inventa conflictos si no hay relaciones ni diferencias detectadas', () => {
    expect(reviewFlags(empty(), empty(), new Set())).toEqual([]);
    // Una lista vacía no significa que sea seguro fusionar ni que la revisión sea completa.
  });

  it('señala datos presentes en ambas fichas y relaciones en cualquiera', () => {
    const a = { ...empty(), hasPhoto: true, hasLocation: true, hasInmate: true,
      relatedPassCount: 1, zoneCount: 2 };
    const b = { ...empty(), hasPhoto: true, hasLocation: true, hasInmate: true };
    const expected = ['both-photos', 'both-locations', 'both-inmates', 'related-passes', 'related-zones'];
    expect(reviewFlags(a, b, new Set())).toEqual(expected);
    expect(reviewFlags(b, a, new Set())).toEqual(expected);
  });

  it('compara grupos sin depender del orden y detecta consentimiento, visibilidad y retención', () => {
    const a = { ...empty(), groups: ['A', 'B'] };
    const b = { ...empty(), groups: ['B', 'A'] };
    expect(reviewFlags(a, b, new Set())).toEqual([]);
    expect(reviewFlags(a, empty(), new Set(['consent_recorded_at', 'visibility', 'retention_until'])))
      .toEqual(['different-groups', 'different-consent', 'different-visibility', 'different-retention']);
    expect(reviewFlags(a, b, new Set(['consent_status', 'consent_recorded_at'])))
      .toEqual(['different-consent']);
  });
});
