/**
 * Shared base of the direct-control tools.
 *
 * Every tool runs one script from `lua/direct/`, with `helpers.lua` in front. A script returns
 * `{ Text }` on success or `{ Error }` when the request is not legal or not possible. The text goes to
 * the model, and an error is thrown, so the model sees a failed call with the game's reason.
 *
 * All scripts report only what the player could see on screen, and act only after the game's own check.
 */

import * as z from "zod";
import { ToolAnnotations } from "@modelcontextprotocol/sdk/types.js";
import { LuaFunctionTool } from "../abstract/lua-function.js";
import { ActionTool } from "../abstract/action.js";
import { MaxMajorCivs } from "../../knowledge/schema/base.js";

/** What a direct-control script returns. */
export interface DirectScriptResult {
  Text?: string;
  /** Short wording for the action history; defaults to the text. */
  Summary?: string;
  Error?: string;
}

/** What a direct-control tool returns to its caller. */
export interface DirectToolResult {
  Success: boolean;
  Result: string;
}

/** The acting player, filled in from the agent's context. */
export const playerIDField = z.number().int().min(0).max(MaxMajorCivs - 1).describe("ID of the player");

/** Why the player acts, kept in its action history. */
export const rationaleField = z.string().describe("Briefly explain why. You will read this later in your action history");

/** How a place can be written, for field descriptions. */
export const placeHint = 'A city name (yours or a known foreign city) or coordinates as "X,Y"';

/** The files that look up any item of the game and say how the player stands with it. */
export const catalogFiles = ["catalog.lua", "technologies.lua", "items.lua", "resources.lua", "status.lua"];

/** The files of a direct-control script: `helpers.lua` and the given scripts from `lua/direct/`. */
export function directScript(...files: string[]): string[] {
  return ["helpers.lua", ...files].map(file => `direct/${file}`);
}

/** Return the script's result, or throw the game's reason. */
export function unpackDirectResult(
  toolName: string,
  response: { Success: boolean; Result?: unknown; Error?: { Code: string; Message: string } }
): DirectScriptResult & Record<string, unknown> {
  if (!response.Success) {
    throw new Error(`${toolName}: the game could not run the request (${response.Error?.Code ?? "UNKNOWN"}: ${response.Error?.Message ?? "no details"}).`);
  }
  const result = (response.Result ?? {}) as DirectScriptResult & Record<string, unknown>;
  if (result.Error) throw new Error(result.Error);
  return result;
}

/** Base class for direct-control tools that return the script's text and leave no history record. They only read, unless a tool says otherwise. */
export abstract class DirectTextTool extends LuaFunctionTool<string> {
  readonly annotations: ToolAnnotations = { readOnlyHint: true };
  readonly metadata = { autoComplete: ["PlayerID"] };
  protected resultSchema = z.string();

  /** Run the script and return its text. */
  protected async read(...args: unknown[]): Promise<DirectToolResult> {
    const result = unpackDirectResult(this.name, await this.call(...args));
    return { Success: true, Result: result.Text ?? "" };
  }
}

/** Base class for direct-control tools that change the game. */
export abstract class DirectActionTool extends ActionTool<string> {
  protected resultSchema = z.string();

  /** The action type written to the player's action history. */
  protected abstract readonly actionType: string;

  /** Record a finished action in the history. It gets no replay message, because opponents can read the replay. */
  protected async record(playerID: number, summary: string, rationale: string, turn: number): Promise<void> {
    await this.pushAction(playerID, this.actionType, summary, this.trimRationale(rationale), undefined, turn);
  }

  /** Run the script with the player and the given arguments, record the action, and return its text. */
  protected async act(
    args: { PlayerID: number; Rationale: string; Turn?: number },
    ...scriptArgs: unknown[]
  ): Promise<DirectToolResult> {
    const turn = this.resolveSourceTurn(args);
    const result = unpackDirectResult(this.name, await this.call(args.PlayerID, ...scriptArgs));
    const summary = result.Summary ?? result.Text ?? this.name;
    await this.record(args.PlayerID, summary, args.Rationale, turn);
    return { Success: true, Result: result.Text ?? summary };
  }
}
