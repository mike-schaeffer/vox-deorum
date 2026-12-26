/**
 * @module strategist/direct/module
 *
 * What a module of the direct strategist provides. A module is one ability, such as looking at
 * the map: its tools, and what it adds to the turn before and after the reports. Its instructions
 * are the partial `prompts/direct/<module>.md`. The strategist only combines the modules, so adding
 * or removing one changes no other.
 */

import type { Tool } from "ai";
import type { VoxContext } from "../../agents/runtime/vox-context.js";
import { isFailedToolResult } from "../../agents/tools/mcp-tools.js";
import { createLogger } from "../../utils/logger.js";
import { extractErrorText, type StrategistParameters } from "../strategy-parameters.js";
import type { TurnKind } from "./seat-state.js";

const logger = createLogger("DirectModule");

/** What a module adds after the turn's reports. */
export interface ModuleReport {
  text: string;
  /** The kind of turn this report calls for. The highest one sets the turn's budget. */
  kind?: TurnKind;
  /**
   * Drop what the report showed, called once the strategist decided. Until then a run that starts
   * over, for example after the reports did not fit, shows it again.
   */
  settle?: () => void;
}

/** One ability of the direct strategist. */
export interface DirectModule {
  /** Tools that only show the game. They close when a turn must end. */
  viewTools?: string[];
  /** Tools that give orders or write notes. */
  orderTools?: string[];
  /** Agents the tools call. */
  agents?: string[];
  /** Whether the module works only for a seat with writable notes. */
  needsNotes?: boolean;
  /** Create the tools that are not MCP tools. */
  createTools?(context: VoxContext<StrategistParameters>): Record<string, Tool>;
  /** Do the module's upkeep in the game before the reports are built. */
  startTurn?(context: VoxContext<StrategistParameters>, parameters: StrategistParameters): Promise<void>;
  /** Build what the module adds to the reports, or return undefined for nothing. */
  report?(context: VoxContext<StrategistParameters>, parameters: StrategistParameters): Promise<ModuleReport | undefined>;
}

/** Call an upkeep tool. A failure is logged and the turn goes on, because each turn repeats the upkeep. */
export async function upkeep(
  context: VoxContext<StrategistParameters>, parameters: StrategistParameters, tool: string, args: Record<string, unknown> = {}
): Promise<void> {
  const result = await context.callTool(tool, args, parameters);
  if (isFailedToolResult(result)) logger.warn(`${tool} failed on turn ${parameters.turn}: ${extractErrorText(result)}`);
}

/** The text of a direct-control tool's result, or undefined when the call failed. */
export function directResultText(result: unknown): string | undefined {
  if (isFailedToolResult(result)) return undefined;
  const value = (result as { Result?: unknown })?.Result;
  return typeof value === "string" ? value : undefined;
}
