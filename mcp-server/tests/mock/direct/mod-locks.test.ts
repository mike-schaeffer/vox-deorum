/** Tests for the calls to the mod's locks, with the bridge stubbed. */

import { afterEach, describe, expect, it, vi } from 'vitest';
import { LuaFunction } from '../../../src/bridge/lua-function.js';
import { bridgeManager } from '../../../src/server.js';
import { getTool } from '../../../src/tools/index.js';
import { withDealPermit } from '../../../src/utils/lua/mod-locks.js';
import { callToolOnce } from '../tool-client.js';

afterEach(() => { vi.restoreAllMocks(); });

/** Answer the mod's functions by name; an unlisted function is unknown until its register event ran. */
function mockMod(answers: Record<string, unknown>, registered = true) {
  let known = registered;
  const script = vi.spyOn(bridgeManager, 'executeLuaScript').mockImplementation(async () => {
    known = true;
    return { success: true, result: true };
  });
  const call = vi.spyOn(bridgeManager, 'callLuaFunction').mockImplementation(async (name) =>
    known && name in answers
      ? { success: true, result: answers[name] }
      : { success: false, error: { code: 'INVALID_FUNCTION', message: `${name} is unknown` } });
  return { call, script };
}

const report = [{ Level: 2, Text: 'Moscow: the queue was put back.' }];
const locksOn = {
  VoxDeorumProductionLock: { Active: true, Lines: report },
  VoxDeorumDiplomacyLock: { Active: true },
  VoxDeorumDiplomacyLockDealPermit: true,
};

/** Renew one lock of a player through the host's tool. */
function renew(playerID: number, lock: string) {
  return callToolOnce(getTool('renewModLock')!, { PlayerID: playerID, Lock: lock });
}

describe('renew-mod-lock', () => {
  it.each(['Production', 'Diplomacy'])('renews the %s lock', async (lock) => {
    const { call } = mockMod(locksOn);
    expect(await renew(3, lock)).toEqual({ Active: true });
    expect(call).toHaveBeenCalledExactlyOnceWith(`VoxDeorum${lock}Lock`, [3, true]);
  });

  it('asks the mod to register an unknown function in the client context and calls again', async () => {
    const { script } = mockMod(locksOn, false);
    expect(await renew(3, 'Production')).toEqual({ Active: true });
    expect(script).toHaveBeenCalledWith(expect.stringContaining('VoxDeorumProductionLockRegister'), 'client');
  });

  it('includes the lock file in a headless game only while nothing listens to its events', async () => {
    const { script } = mockMod(locksOn, false);
    await renew(3, 'Production');
    expect(script.mock.calls[0][0]).toMatch(/if VoxDeorumHost and LuaEvents\.VoxDeorumProductionLockRegister\.Count\(\) == 0 then[\s\S]*include\("VoxDeorumProductionLock"\)\nend/);
  });

  it('reports the lock as off when the mod does not answer', async () => {
    mockMod({});
    expect(await renew(3, 'Production')).toEqual({ Active: false });
  });
});

it('get-turn-brief only reads the locks and passes their state to the script', async () => {
  const { call } = mockMod(locksOn);
  const script = vi.spyOn(LuaFunction.prototype, 'execute').mockResolvedValue({ success: true, result: { Text: 'brief' } });
  await callToolOnce(getTool('getTurnBrief')!, { PlayerID: 3, Watch: 'Iron|Rome' });
  expect(call.mock.calls.map(([, args]) => args)).toEqual([[3], [3]]);
  expect(script).toHaveBeenCalledExactlyOnceWith(3, 'Iron|Rome', report, true);
});
describe('withDealPermit', () => {
  it('opens the permit for the locked party only and closes it after a failure', async () => {
    const { call } = mockMod(locksOn);
    await renew(5, 'Diplomacy');
    call.mockClear();
    await expect(withDealPermit([0, 5], async () => { throw new Error('deal failed'); })).rejects.toThrow('deal failed');
    expect(call.mock.calls).toEqual([
      ['VoxDeorumDiplomacyLockDealPermit', [[5], true]],
      ['VoxDeorumDiplomacyLockDealPermit', [[5], false]],
    ]);
  });

  it('runs a deal between other players without calling the mod', async () => {
    const { call } = mockMod(locksOn);
    expect(await withDealPermit([0, 1], async () => 'done')).toBe('done');
    expect(call).not.toHaveBeenCalled();
  });
});
