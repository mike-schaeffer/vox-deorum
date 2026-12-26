/** Tests for the calls to the mod's locks, with the bridge stubbed. */

import { afterEach, describe, expect, it, vi } from 'vitest';
import { bridgeManager } from '../../../src/server.js';
import { getTool } from '../../../src/tools/index.js';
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

const locksOn = {
  VoxDeorumProductionLock: { Active: true },
};

/** Renew one lock of a player through the host's tool. */
function renew(playerID: number, lock: string) {
  return callToolOnce(getTool('renewModLock')!, { PlayerID: playerID, Lock: lock });
}

describe('renew-mod-lock', () => {
  it.each(['Production'])('renews the %s lock', async (lock) => {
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
