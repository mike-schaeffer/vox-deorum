/**
 * Calls to the production lock of the Vox Deorum mod (`civ5-mod/Lua/VoxDeorumProductionLock.lua`).
 *
 * The lock keeps the in-game AI of a directly controlled player from replacing the production queues
 * its strategist chose. It lapses when it is not renewed for a few turns.
 */

import { bridgeManager } from "../../server.js";
import { createLogger } from "../logger.js";

const logger = createLogger("ModLocks");

/** The locks the mod has. */
export const lockKinds = ["Production"] as const;
export type LockKind = typeof lockKinds[number];

/** The state of one lock for one player. */
export interface LockState {
  Active: boolean;
}

/**
 * Script that has a lock register its functions. A headless game loads no mod addins and its LuaEvents
 * do nothing, so there the script first gives the lock working events and includes its file, once.
 */
function registerScript(kind: LockKind): string {
  const lock = `VoxDeorum${kind}Lock`;
  return `if VoxDeorumHost and LuaEvents.${lock}Register.Count() == 0 then
  LuaEvents.${lock}Register, LuaEvents.${lock}Permit = GameEvents.${lock}Register, GameEvents.${lock}Permit
  include("${lock}")
end
LuaEvents.${lock}Register()
return true`;
}

/**
 * Call a function of a lock and return its result, or undefined when the mod does not answer, since
 * the player's turn must go on without the lock. The mod registers its functions on request, so an
 * unknown function is registered and called once more.
 */
async function callMod(kind: LockKind, name: string, args: unknown[]): Promise<unknown> {
  let response = await bridgeManager.callLuaFunction(name, args);
  if (!response.success && response.error?.code === "INVALID_FUNCTION") {
    const registered = await bridgeManager.executeLuaScript(registerScript(kind), "client");
    if (registered.success) response = await bridgeManager.callLuaFunction(name, args);
  }
  if (response.success) return response.result;
  logger.warn(`${name} failed: ${response.error?.message ?? response.error?.code ?? "unknown error"}`);
  return undefined;
}

/** Call a lock's function and return the state it reports. */
async function callLock(kind: LockKind, args: unknown[]): Promise<LockState> {
  const state = await callMod(kind, `VoxDeorum${kind}Lock`, args) as { Active?: boolean } | undefined;
  return { Active: state?.Active === true };
}

/** Renew a lock for a player. */
export async function renewLock(kind: LockKind, playerID: number): Promise<LockState> {
  return callLock(kind, [playerID, true]);
}
