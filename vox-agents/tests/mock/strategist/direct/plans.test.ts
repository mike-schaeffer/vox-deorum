/**
 * Tests for the direct strategist's plans (src/strategist/direct/plans.ts): the plan tools, the plan
 * section of a turn, and the task a one-sided deal leaves. The store is a real temporary one.
 */

import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import '../../../../src/agents/runtime/agent-registry.js';
import {
  createPlanTools, planSection, planTasksToolName, trackOneSidedDeal, updatePlanToolName,
} from '../../../../src/strategist/direct/plans.js';
import type { StrategistParameters } from '../../../../src/strategist/strategy-parameters.js';
import { createFakeVoxContext, makeStrategistParameters, type FakeVoxContext } from '../../../helpers/fake-vox-context.js';
import { enableFileMode, openTempRecords, type TempRecords } from '../../knowledge/directions-fixtures.js';

let temp: TempRecords;
let fake: FakeVoxContext;

beforeEach(() => {
  temp = openTempRecords();
  fake = enableFileMode(createFakeVoxContext(), temp.store, undefined, { game: 'write', shared: {} });
});

afterEach(() => temp.dispose());

/** Seat parameters at a turn. */
function at(turn: number): StrategistParameters {
  return makeStrategistParameters({ turn });
}

/** Call a plan tool on a turn. */
async function call(name: string, input: object, turn = 10): Promise<string> {
  fake.setBaseParameters(at(turn));
  return createPlanTools(fake.asContext())[name].execute!(input, { toolCallId: '1', messages: [] } as any) as Promise<string>;
}

/** Read a stored note. */
function note(path: string): string {
  return Buffer.from(temp.store.readFile(path) ?? new Uint8Array()).toString('utf8');
}

describe('plan tools', () => {
  it('keep a plan with its reason and show it on the next turn', async () => {
    await call(updatePlanToolName, { Horizon: 'Mid', Plan: 'Settle two cities.', ReviewBy: 20, Reason: 'Room in the east' });
    expect((await planSection(fake.asContext(), at(11))).text).toContain('Settle two cities.');
    expect((await planSection(fake.asContext(), at(20))).text).toContain('review it now');
    expect(note('game/journal.md')).toContain('Room in the east');
    expect(note('game/plan.md')).toContain('Settle two cities.');
  });

  it('list a task as due when the game reports its condition as met', async () => {
    fake.onTool('check-plan-triggers', ({ Triggers }) => {
      const [id, type, item] = String(Triggers).split('\t');
      return { Success: true, Result: `${id}\t${type === 'tech' && item === 'Mathematics' ? 1 : 0}\tresearched` };
    });
    await call(planTasksToolName, { Add: [
      { Task: 'Build Catapults', When: { Type: 'Tech', Item: 'Mathematics' } },
    ] });
    const { text, due } = await planSection(fake.asContext(), at(11));
    expect(due).toBe(1);
    expect(text).toContain('Build Catapults');
  });

  it('list a task as due on its deadline, and not before', async () => {
    await call(planTasksToolName, { Add: [{ Task: 'Pay Egypt', Deadline: 15 }] });
    expect((await planSection(fake.asContext(), at(14))).due).toBe(0);
    expect((await planSection(fake.asContext(), at(15))).due).toBe(1);
  });

  it('keep a task open when its condition cannot be checked', async () => {
    await call(planTasksToolName, { Add: [{ Task: 'Build Catapults', When: { Type: 'Tech', Item: 'Mathematics' } }] });
    const { text, due } = await planSection(fake.asContext(), at(11));
    expect(due).toBe(0);
    expect(text).toContain('Build Catapults');
  });

  it('move finished and dropped tasks from the list to the journal', async () => {
    await call(planTasksToolName, { Add: [{ Task: 'Scout the east' }, { Task: 'Buy a Worker' }] });
    await call(planTasksToolName, { Done: [{ Id: 1, Result: 'Found Thebes' }], Drop: [{ Id: 2, Reason: 'Captured one' }] });
    const { text } = await planSection(fake.asContext(), at(11));
    expect(text).not.toContain('Scout the east');
    expect(note('game/journal.md')).toContain('Found Thebes');
    expect(note('game/journal.md')).toContain('Captured one');
  });

  it('change nothing when one part of the request is wrong', async () => {
    await call(planTasksToolName, { Add: [{ Task: 'Scout the east' }] });
    await expect(call(planTasksToolName, { Done: [{ Id: 1 }], Drop: [{ Id: 7, Reason: 'x' }] })).rejects.toThrow('7');
    await expect(call(planTasksToolName, { Add: [{ Task: 'Wait', When: { Type: 'Tech' } }] })).rejects.toThrow('Item');
    expect((await planSection(fake.asContext(), at(11))).text).toContain('Scout the east');
  });

  it('forget a plan from a turn that a reload has undone', async () => {
    temp.store.commit({ kind: 'turn', turn: 5, author: 'host', changes: [] });
    await call(updatePlanToolName, { Horizon: 'Long', Plan: 'Win by science.', Reason: 'x' }, 5);
    temp.store.commit({ kind: 'turn', turn: 10, author: 'host', changes: [] });
    await call(updatePlanToolName, { Horizon: 'Long', Plan: 'Win by conquest.', Reason: 'x' }, 10);
    temp.store.rewind(10);
    expect((await planSection(fake.asContext(), at(10))).text).toContain('Win by science.');
  });
});

describe('one-sided deals', () => {
  it('leave a task with a deadline for a seat that keeps plans', async () => {
    await call(updatePlanToolName, { Horizon: 'Long', Plan: 'Win by science.', Reason: 'x' });
    trackOneSidedDeal(fake.asContext(), at(12), 77, 'Rome', 'Gold: 30');
    expect((await planSection(fake.asContext(), at(13))).text).toContain('#77');
    expect((await planSection(fake.asContext(), at(30))).due).toBe(1);
  });

  it('leave nothing for a seat without plans', () => {
    trackOneSidedDeal(fake.asContext(), at(12), 77, 'Rome', 'Gold: 30');
    expect(note('game/plan.json')).toBe('');
  });
});
