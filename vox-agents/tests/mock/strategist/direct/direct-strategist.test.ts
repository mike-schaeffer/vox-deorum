/**
 * Tests for the direct strategist (src/strategist/direct): how it combines its modules, its turn
 * budgets, and the failed calls it carries to the next turn.
 */

import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import type { ModelMessage } from 'ai';
import { decide, directContext, parametersAt, playTurn, step, strategist, supplement } from './direct-fixtures.js';
import { turnBudgets } from '../../../../src/strategist/direct/direct-strategist.js';
import type { FakeVoxContext } from '../../../helpers/fake-vox-context.js';
import { enableFileMode, openTempRecords } from '../../knowledge/directions-fixtures.js';

let fake: FakeVoxContext;

beforeEach(() => { fake = directContext(); });

afterEach(() => { vi.useRealTimers(); });

/** Let a tool call of the turn fail, without ending the turn. */
function failCall(turn: number, reason: string): void {
  const last = step({ type: 'tool-error', toolName: 'get-front', input: { Civilization: 'Egypt' }, error: new Error(reason) });
  strategist.stopCheck(parametersAt(turn), undefined, last, [last], fake.asContext());
}

describe('failed calls', () => {
  it('appear on the next turn with their reasons, once', async () => {
    await playTurn(fake, parametersAt(49));
    const parameters = parametersAt(50);
    await supplement(fake, parameters);
    const last = step(
      { type: 'tool-error', toolName: 'get-front', input: { Civilization: 'Mali' }, error: new Error('not met yet') },
      { type: 'tool-result', toolName: 'get-map-area', input: {}, output: { Success: false, error: 'not explored yet' } },
      { type: 'tool-result', toolName: 'compare-strength', input: {}, output: { Success: true, Result: 'fine' } },
    );
    strategist.stopCheck(parameters, undefined, last, [last], fake.asContext());
    decide(fake, parameters);

    const next = await playTurn(fake, parametersAt(51));
    expect(next).toContain('not met yet');
    expect(next).toContain('not explored yet');
    expect(next).not.toContain('fine');
    expect(await supplement(fake, parametersAt(52))).not.toContain('not met yet');
  });

  it('appear again to a run that starts over before a decision', async () => {
    failCall(49, 'not met yet');
    const first = await supplement(fake, parametersAt(50));
    expect(first).toContain('not met yet');
    expect(await supplement(fake, parametersAt(50))).toBe(first);
  });

  it('of a turn that a reload has undone are forgotten', async () => {
    failCall(60, 'not met yet');
    expect(await supplement(fake, parametersAt(50))).not.toContain('not met yet');
  });
});

describe('turn budgets', () => {
  it('give a turn after a failed call more steps', async () => {
    await playTurn(fake, parametersAt(50));
    await supplement(fake, parametersAt(51));
    expect(strategist.stepLimit(fake.asContext())).toBe(turnBudgets.quiet.steps);
    failCall(51, 'not met yet');
    await supplement(fake, parametersAt(52));
    expect(strategist.stepLimit(fake.asContext())).toBe(turnBudgets.eventful.steps);
  });

  /** The tools a step may run, after the given number of finished steps. */
  async function toolsAfter(steps: number): Promise<string[] | undefined> {
    const all = Array.from({ length: steps }, () => step());
    const messages: ModelMessage[] = [{ role: 'user', content: 'x' }];
    return (await strategist.prepareStep(parametersAt(51), undefined, all.at(-1) ?? null, all, messages, fake.asContext())).activeTools;
  }

  it('close the view tools on the last step and keep the decisions open', async () => {
    await playTurn(fake, parametersAt(50));
    await supplement(fake, parametersAt(51));
    expect(await toolsAfter(1)).toBeUndefined();
    const last = await toolsAfter(turnBudgets.quiet.steps - 1);
    expect(last).toContain('keep-status-quo');
    expect(last).toContain('set-city-production');
    expect(last).toContain('declare-war');
    expect(last).not.toContain('get-map-area');
  });

  it('do not report a call to a closed view tool on the next turn', async () => {
    await playTurn(fake, parametersAt(50));
    await supplement(fake, parametersAt(51));
    failCall(51, 'not met yet');
    await toolsAfter(turnBudgets.quiet.steps - 1);
    failCall(51, 'tool is closed');
    const next = await supplement(fake, parametersAt(52));
    expect(next).toContain('not met yet');
    expect(next).not.toContain('tool is closed');
  });

  it('close the view tools once the time of the turn is up', async () => {
    vi.useFakeTimers({ toFake: ['Date'] });
    await playTurn(fake, parametersAt(50));
    await supplement(fake, parametersAt(51));
    vi.setSystemTime(Date.now() + turnBudgets.quiet.seconds * 1000);
    expect(await toolsAfter(1)).not.toContain('get-front');
  });
});

describe('upkeep', () => {
  it('runs every turn', async () => {
    await supplement(fake, parametersAt(50));
    expect(fake.calls('renew-mod-lock').map(({ args }) => args)).toEqual([
      { Lock: 'Production' },
      { Lock: 'Diplomacy' },
    ]);
    expect(fake.calls('advance-research-goal')).toHaveLength(1);
  });

  it('that fails does not stop the turn', async () => {
    fake.failWith('renew-mod-lock', 'no game');
    fake.failWith('advance-research-goal', 'no game');
    await expect(supplement(fake, parametersAt(50))).resolves.toBeDefined();
  });
});

describe('modules that need notes', () => {
  const noteTools = ['update-plan', 'plan-tasks', 'call-study-researcher'];

  it('are left out for a seat without writable notes', async () => {
    const parameters = parametersAt(50);
    const tools = await strategist.getRunTools(parameters, undefined, fake.asContext());
    const prompt = await strategist.getSystem(parameters, undefined, fake.asContext());
    for (const name of noteTools) {
      expect(tools).not.toContain(name);
      expect(prompt).not.toContain(name);
    }
    expect(strategist.getExtraTools(fake.asContext())).toEqual({});
  });

  it('work for a seat with writable notes', async () => {
    const temp = openTempRecords();
    try {
      enableFileMode(fake, temp.store, undefined, { game: 'write', shared: {} });
      const parameters = parametersAt(50);
      const tools = await strategist.getRunTools(parameters, undefined, fake.asContext());
      const prompt = await strategist.getSystem(parameters, undefined, fake.asContext());
      for (const name of noteTools) {
        expect(tools).toContain(name);
        expect(prompt).toContain(name);
      }
    } finally {
      temp.dispose();
    }
  });
});
