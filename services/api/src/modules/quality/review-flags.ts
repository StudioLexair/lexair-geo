/** Señales conservadoras para una revisión humana, no reglas de fusión. */
export type ReviewSide = {
  groups: string[];
  hasPhoto: boolean;
  hasLocation: boolean;
  hasInmate: boolean;
  zoneCount: number;
  relatedPassCount: number;
};

export type ReviewFlag = 'both-photos' | 'both-locations' | 'both-inmates' |
  'related-passes' | 'related-zones' | 'different-groups' | 'different-consent' |
  'different-visibility' | 'different-retention';

/** No concluye que dos datos sean distintos o iguales: indica qué investigar. */
export function reviewFlags(
  a: ReviewSide,
  b: ReviewSide,
  differences: ReadonlySet<string>,
): ReviewFlag[] {
  const flags: ReviewFlag[] = [];
  if (a.hasPhoto && b.hasPhoto) flags.push('both-photos');
  if (a.hasLocation && b.hasLocation) flags.push('both-locations');
  if (a.hasInmate && b.hasInmate) flags.push('both-inmates');
  if (a.relatedPassCount > 0 || b.relatedPassCount > 0) flags.push('related-passes');
  if (a.zoneCount > 0 || b.zoneCount > 0) flags.push('related-zones');
  const ag = [...a.groups].sort();
  const bg = [...b.groups].sort();
  if (ag.length !== bg.length || ag.some((group, i) => group !== bg[i])) flags.push('different-groups');
  if (differences.has('consent_status') || differences.has('consent_recorded_at')) flags.push('different-consent');
  if (differences.has('visibility')) flags.push('different-visibility');
  if (differences.has('retention_until')) flags.push('different-retention');
  return flags;
}
