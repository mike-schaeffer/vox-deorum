/**
 * Calls to the locks of the Vox Deorum mod (`civ5-mod/Lua/VoxDeorumProductionLock.lua` and
 * `VoxDeorumDiplomacyLock.lua`).
 *
 * The locks keep the in-game AI of a directly controlled player from undoing its strategist's
 * production queues, wars and friendships. A lock lapses when it is not renewed for a few turns.
 */

import { bridgeManager } from "../../server.js";
import { createLogger } from "../logger.js";

const logger = createLogger("ModLocks");

/** The locks the mod has. */
export const lockKinds = ["Production", "Diplomacy"] as const;
export type LockKind = typeof lockKinds[number];

/** Players whose strategist renewed the diplomacy lock since this server started. */
const diplomacyLocked = new Set<number>();

/** One line of a lock's report. */
export interface LockReportLine {
  /** 2 asks the player to check something, 3 is a note. */
  Level: number;
  Text: string;
}

/** The state of one lock for one player. */
export interface LockState {
  Active: boolean;
  /** What the lock did before the player's latest turn. */
  Report: LockReportLine[];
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
  const state = await callMod(kind, `VoxDeorum${kind}Lock`, args) as { Active?: boolean; Lines?: unknown } | undefined;
  // An empty Lua table may arrive as an object.
  return { Active: state?.Active === true, Report: Array.isArray(state?.Lines) ? state.Lines as LockReportLine[] : [] };
}

/** Renew a lock for a player. */
export async function renewLock(kind: LockKind, playerID: number): Promise<LockState> {
  const state = await callLock(kind, [playerID, true]);
  if (kind === "Diplomacy") {
    if (state.Active) diplomacyLocked.add(playerID);
    else diplomacyLocked.delete(playerID);
  }
  return state;
}

/** Read a lock without changing it. */
export async function readLock(kind: LockKind, playerID: number): Promise<LockState> {
  return callLock(kind, [playerID]);
}

/**
 * Run the check or signing of a deal while its locked parties may go to war, so a war the strategist
 * agreed to in the deal is legal. Without a locked party the step runs directly.
 */
export async function withDealPermit<T>(playerIDs: number[], step: () => Promise<T>): Promise<T> {
  const locked = playerIDs.filter(playerID => diplomacyLocked.has(playerID));
  if (locked.length === 0) return step();
  const permit = (on: boolean) => callMod("Diplomacy", "VoxDeorumDiplomacyLockDealPermit", [locked, on]);
  await permit(true);
  try {
    return await step();
  } finally {
    await permit(false);
  }
}
