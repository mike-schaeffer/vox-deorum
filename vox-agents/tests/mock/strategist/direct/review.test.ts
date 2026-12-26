/** Tests for the direct strategist's review turns (src/strategist/direct/review.ts). */

import { beforeEach, expect, it } from 'vitest';
import { decide, directContext, parametersAt, playTurn, strategist, supplement } from './direct-fixtures.js';
import { turnBudgets } from '../../../../src/strategist/direct/direct-strategist.js';
import type { FakeVoxContext } from '../../../helpers/fake-vox-context.js';

let fake: FakeVoxContext;

beforeEach(() => { fake = directContext(); });

it('come on the first turn, then again after ten turns, with the largest budget', async () => {
  expect(await supplement(fake, parametersAt(50))).toContain('# Review turn');
  expect(strategist.stepLimit(fake.asContext())).toBe(turnBudgets.review.steps);
  decide(fake, parametersAt(50));
  expect(await playTurn(fake, parametersAt(51))).not.toContain('# Review turn');
  expect(await playTurn(fake, parametersAt(60))).toContain('# Review turn');
});

it('come at once after a new era, and after a short gap for a new war', async () => {
  await playTurn(fake, parametersAt(50));
  const atWar = { Relationships: { Egypt: ['War (Our Score: 5%; Our War Weariness: 1%)'] } };
  expect(await playTurn(fake, parametersAt(51, atWar))).not.toContain('# Review turn');
  expect(await playTurn(fake, parametersAt(53, atWar))).toContain('at war with Egypt');
  expect(await playTurn(fake, parametersAt(54, { ...atWar, Era: 'Modern Era' }))).toContain('Modern Era');
});

it('come again after a reload to an earlier turn', async () => {
  await playTurn(fake, parametersAt(50));
  expect(await playTurn(fake, parametersAt(40))).toContain('# Review turn');
});
