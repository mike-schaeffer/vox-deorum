/** Tests for the direct strategist's turn brief (src/strategist/direct/brief.ts). */

import { beforeEach, expect, it } from 'vitest';
import { decide, directContext, parametersAt, playTurn, strategist, supplement } from './direct-fixtures.js';
import { turnBudgets } from '../../../../src/strategist/direct/direct-strategist.js';
import type { FakeVoxContext } from '../../../helpers/fake-vox-context.js';
import { enableFileMode, openTempRecords } from '../../knowledge/directions-fixtures.js';

let fake: FakeVoxContext;
let brief: string;

beforeEach(() => {
  brief = '# Turn brief\n## Alerts\n- None.';
  fake = directContext();
  fake.onTool('get-turn-brief', () => ({ Success: true, Result: brief }));
});

it('is read after the upkeep and shown with the reports', async () => {
  expect(await supplement(fake, parametersAt(50))).toContain(brief);
  expect(fake.calls().length).toBeGreaterThan(1);
  expect(fake.calls().at(-1)!.name).toBe('get-turn-brief');
});

it('says so when the game gives none', async () => {
  fake.failWith('get-turn-brief', 'no game');
  expect(await supplement(fake, parametersAt(50))).toContain('not available this turn');
});

it('gives a turn with an urgent alert more steps', async () => {
  await playTurn(fake, parametersAt(50));
  brief = '# Turn brief\n## Alerts\n- Urgent: Roma is under attack.';
  await supplement(fake, parametersAt(51));
  expect(strategist.stepLimit(fake.asContext())).toBe(turnBudgets.eventful.steps);
});

it('stays the same for a run that starts over on the same reports', async () => {
  const parameters = parametersAt(50);
  const first = await supplement(fake, parameters);
  brief = '# Turn brief\nAnother brief.';
  expect(await supplement(fake, parameters)).toBe(first);
  decide(fake, parameters);
  expect(await supplement(fake, parametersAt(51))).toContain('Another brief.');
});

it('reports on the names linked in the notes, except in the journal', async () => {
  const temp = openTempRecords();
  try {
    enableFileMode(fake, temp.store, undefined, { game: 'write', shared: {} });
    temp.store.commit({ kind: 'notes', turn: 49, author: 'test', changes: [
      { path: 'game/war.md', type: 'file', content: 'Take [[Thebes]] with [[Catapult]], then [[thebes]] again.' },
      { path: 'game/journal.md', type: 'file', content: 'Built [[Library]].' },
    ] });
    await supplement(fake, parametersAt(50));
    expect(fake.calls('get-turn-brief')[0].args).toEqual({ Watch: 'Thebes|Catapult' });
  } finally {
    temp.dispose();
  }
});
