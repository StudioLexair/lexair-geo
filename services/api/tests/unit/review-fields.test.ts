import { describe, expect, it } from 'vitest';
import { compareReviewField } from '../../src/modules/quality/review-fields.js';

describe('clasificación descriptiva de campos en revisión de duplicados', () => {
  it('distingue ausencias de valores presentes, incluidos booleanos falsos', () => {
    expect(compareReviewField(null, null)).toBe('both-missing');
    expect(compareReviewField('', '  ')).toBe('both-missing');
    expect(compareReviewField('  ', 'dato')).toBe('only-b');
    expect(compareReviewField('dato', null)).toBe('only-a');
    expect(compareReviewField(false, null)).toBe('only-a');
    expect(compareReviewField(null, false)).toBe('only-b');
    expect(compareReviewField(false, false)).toBe('same');
    expect(compareReviewField(false, true)).toBe('different');
  });

  it('compara exactamente, sin inferir identidad ni normalizar datos sensibles', () => {
    expect(compareReviewField('Ana Pérez', 'Ana Pérez')).toBe('same');
    expect(compareReviewField('Ana Pérez', 'ANA PÉREZ')).toBe('different');
    expect(compareReviewField('555 12', '55512')).toBe('different');
    expect(compareReviewField('dato', ' dato ')).toBe('different');
  });
});
