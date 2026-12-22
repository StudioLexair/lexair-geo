import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { auth, integrationEnabled, setupHarness, teardown, type Harness } from './helpers.js';

const base = (code: string, groups: string[]) => ({
  code, givenNames: 'Ficticio', familyNames: 'Prueba', groups,
  dataSource: 'pruebas automáticas', consentStatus: 'not_required',
});

describe.skipIf(!integrationEnabled)('sugerencias de fichas', () => {
  let h: Harness;
  const post = (token: string, payload: Record<string, unknown>) =>
    h.app.inject({ method: 'POST', url: '/api/v1/persons', headers: auth(token), payload });
  beforeAll(async () => { h = await setupHarness(); });
  afterAll(async () => teardown(h));

  it('sugiere nombres similares sin revelar fichas de otros grupos o restringidas', async () => {
    for (const [code, groups, visibility] of [
      ['DUP-A01', ['A'], 'normal'], ['DUP-B01', ['B'], 'normal'], ['DUP-R01', ['A'], 'restricted'],
    ] as const) {
      const result = await post(h.tokens.superadmin!, { ...base(code, [...groups]),
        givenNames: 'Amanda', familyNames: 'Prueba Unica', visibility });
      expect(result.statusCode).toBe(201);
    }
    const suggest = (token: string, givenNames = 'Amanda') => h.app.inject({ method: 'POST',
      url: '/api/v1/persons/duplicate-suggestions', headers: auth(token),
      payload: { givenNames, familyNames: 'Prueba Unica' } });
    const visible = await suggest(h.tokens.readonly!);
    expect(visible.statusCode).toBe(200);
    const items = visible.json().items as Array<Record<string, unknown>>;
    expect(items.map((x) => x.code)).toEqual(['DUP-A01']);
    expect(Object.keys(items[0]!).sort()).toEqual(['code', 'familyNames', 'givenNames', 'id', 'isActive']);
    const all = await suggest(h.tokens.superadmin!);
    expect(all.json().items.map((x: {code: string}) => x.code)).toEqual(
      expect.arrayContaining(['DUP-A01', 'DUP-B01', 'DUP-R01']));
    const before = await h.db.query("SELECT count(*)::int AS n FROM directory.persons WHERE code LIKE 'DUP-%'");
    expect(before.rows[0].n).toBe(3);
    expect((await h.app.inject({ method: 'POST', url: '/api/v1/persons/duplicate-suggestions',
      payload: { givenNames: 'Amanda', familyNames: 'Prueba Unica' } })).statusCode).toBe(401);
  });

});
