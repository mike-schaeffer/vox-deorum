/**
 * Tests for the direct-control tools. The Lua boundary is stubbed, so these cover what the server
 * adds: arguments in script order, the game's refusals as errors, history records, and script targets.
 */

import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { LuaFunction } from '../../../src/bridge/lua-function.js';
import { bridgeManager } from '../../../src/server.js';
import { enumMappings } from '../../../src/knowledge/helpers/enum.js';
import type { KnowledgeStore } from '../../../src/knowledge/store.js';
import type { ToolBase } from '../../../src/tools/base.js';
import { getTool } from '../../../src/tools/index.js';
import { actionPushes, setupStore } from '../helpers.js';
import { callToolOnce } from '../tool-client.js';

let store: KnowledgeStore;

beforeEach(async () => {
  store = await setupStore(10);
});

afterEach(async () => {
  vi.restoreAllMocks();
  vi.useRealTimers();
  await store.close();
});

/** Stub the script result and return the spy. */
function mockScript(...results: unknown[]) {
  const spy = vi.spyOn(LuaFunction.prototype, 'execute');
  for (const result of results) spy.mockResolvedValueOnce({ success: true, result });
  return spy;
}

describe('read tools', () => {
  it.each([
    ['getMapArea', { Center: 'Moscow' }, ['Moscow', 5]],
    ['measureDistance', { To: '3,4' }, ['', '3,4']],
    ['getFront', { Civilization: 'Rome' }, ['Rome']],
    ['compareStrength', {}, []],
    ['getBuildOptions', { City: 'Moscow' }, ['Moscow']],
    ['getNukes', {}, []],
    ['explainItem', { Name: 'Settler' }, ['Settler']],
    ['advanceResearchGoal', {}, []],
    ['checkPlanTriggers', { Triggers: '1\tturn\t\t20\t' }, ['1\tturn\t\t20\t']],
  ] as const)('%s passes its arguments in script order and returns the text', async (key, args, scriptArgs) => {
    const script = mockScript({ Text: 'report' });
    const result = await callToolOnce(getTool(key)! as ToolBase, { PlayerID: 1, ...args });
    expect(result).toEqual({ Success: true, Result: 'report' });
    expect(script).toHaveBeenCalledExactlyOnceWith(1, ...scriptArgs);
    expect(actionPushes()).toHaveLength(0);
  });

  it('reports a refusal by the script and a failed call as errors', async () => {
    const script = mockScript({ Error: 'You have not met Rome yet.' });
    await expect(callToolOnce(getTool('getFront')!, { PlayerID: 1, Civilization: 'Rome' })).rejects.toThrow('You have not met Rome yet.');
    script.mockResolvedValueOnce({ success: false, error: { code: 'DLL_DISCONNECTED', message: 'gone' } });
    await expect(callToolOnce(getTool('getFront')!, { PlayerID: 1, Civilization: 'Rome' })).rejects.toThrow('DLL_DISCONNECTED');
  });
});

describe('action tools', () => {
  it.each([
    ['setCityProduction', { City: 'Moscow', Item: 'Settler' }, ['Moscow', 'Settler', 'replace'], 'production'],
    ['buyInCity', { City: 'Moscow', Item: 'Archer', Currency: 'faith' }, ['Moscow', 'Archer', 'faith'], 'purchase'],
    ['focusArmy', { Target: 'Rome' }, ['Rome'], 'army-focus'],
    ['declareWar', { Target: 'Rome' }, ['Rome'], 'war'],
    ['proposePeace', { Target: 'Rome' }, ['Rome'], 'peace'],
  ] as const)('%s records the action without a replay message', async (key, args, scriptArgs, actionType) => {
    const script = mockScript({ Text: 'long text', Summary: 'short' });
    const result = await callToolOnce(getTool(key)! as ToolBase, { PlayerID: 1, ...args, Rationale: 'because', Turn: 9 });
    expect(result).toEqual({ Success: true, Result: 'long text' });
    expect(script.mock.calls[0]).toEqual([1, ...scriptArgs]);
    const pushes = actionPushes();
    expect(pushes).toHaveLength(1);
    expect(pushes[0]).toMatchObject({ playerID: 1, actionType, summary: 'short', rationale: 'because', turn: 9 });
    // Opponents can read the replay, so no direct action may write to it.
    expect(pushes[0].replayPrefix).toBeUndefined();
  });

  it('records nothing when the game refuses', async () => {
    mockScript({ Error: 'not now' });
    await expect(callToolOnce(getTool('declareWar')!, { PlayerID: 1, Target: 'Rome', Rationale: 'r' })).rejects.toThrow('not now');
    expect(actionPushes()).toHaveLength(0);
  });
});

describe('set-research-goal', () => {
  beforeEach(() => { enumMappings.TechID = { 7: 'Philosophy' }; });
  afterEach(() => { delete (enumMappings as Record<string, unknown>).TechID; });

  it.each([['Philosophy', 7], ['None', -1]])('sends %s as %i', async (Technology, id) => {
    const script = mockScript({ Text: 'done' });
    await callToolOnce(getTool('setResearchGoal')!, { PlayerID: 1, Technology, Rationale: 'r' });
    expect(script.mock.calls[0]).toEqual([1, id]);
  });

  it('refuses an unknown technology before reaching the game', async () => {
    const script = mockScript();
    await expect(callToolOnce(getTool('setResearchGoal')!, { PlayerID: 1, Technology: 'Magic', Rationale: 'r' })).rejects.toThrow('not found');
    expect(script).not.toHaveBeenCalled();
  });
});

describe('nuke-strike', () => {
  const args = { PlayerID: 1, Target: 'Rome', Rationale: 'r' };
  const pending = { Pending: true, Unit: 4, X: 5, Y: 6, Text: 'Strike on Rome.', Summary: 'Nuclear strike on Rome' };

  it('keeps trying until the player can act, through a failed call, and records one action', async () => {
    vi.useFakeTimers({ toFake: ['Date'] });
    const script = mockScript(pending, { Waiting: true });
    script.mockResolvedValueOnce({ success: false, error: { code: 'DLL_DISCONNECTED', message: 'reloading' } });
    script.mockResolvedValueOnce({ success: true, result: { Text: 'LAUNCHED.' } });
    const result = await callToolOnce(getTool('nukeStrike')!, { ...args, AllowNewWar: true });
    expect(result.Result).toBe('Strike on Rome. LAUNCHED.');
    expect(script.mock.calls[1]).toEqual([1, 4, 5, 6, true, false]);
    expect(actionPushes()).toHaveLength(1);
  });

  it('reports a strike that is no longer legal and records nothing', async () => {
    mockScript(pending, { Error: 'Not launched: target no longer legal.' });
    await expect(callToolOnce(getTool('nukeStrike')!, args)).rejects.toThrow('no longer legal');
    expect(actionPushes()).toHaveLength(0);
  });
});

describe('script targets', () => {
  it.each([
    ['declareWar', { Target: 'Rome', Rationale: 'r' }, 'client'],
    ['getNukes', {}, 'client'],
    ['buyInCity', { City: 'Rome', Item: 'Worker', Rationale: 'r' }, 'client'],
    ['getFront', { Civilization: 'Rome' }, 'gameplay'],
    ['proposePeace', { Target: 'Rome', Rationale: 'r' }, 'gameplay'],
  ] as const)('%s registers its script in the context it needs', async (key, args, target) => {
    const run = vi.spyOn(bridgeManager, 'executeLuaScript').mockResolvedValue({ success: true, result: true });
    vi.spyOn(bridgeManager, 'callLuaFunction').mockResolvedValue({ success: true, result: { Text: 'ok' } });
    const tool = getTool(key)! as ToolBase & { function?: LuaFunction };
    tool.function = undefined;
    await callToolOnce(tool, { PlayerID: 1, ...args });
    const registration = run.mock.calls.find(([script]) => script.includes(`default-func-${tool.name}`));
    expect(registration?.[1]).toBe(target);
  });
});
