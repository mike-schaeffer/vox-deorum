/**
 * @module strategist/direct/turn-supplement
 *
 * What the direct strategist reads after its reports: its failed tool calls and what each module
 * adds. Building it also decides the kind of the turn, which sets the turn's budget.
 */

import type { VoxContext } from "../../agents/runtime/vox-context.js";
import type { StrategistParameters } from "../strategy-parameters.js";
import { failedCallsReport } from "./failed-calls.js";
import type { ModuleReport } from "./module.js";
import { seatModules } from "./modules.js";
import { seatState, turnKinds } from "./seat-state.js";

/** Do the upkeep of a turn, build its supplement and set its kind. The text is empty when there is nothing to add. */
export async function buildTurnSupplement(context: VoxContext<StrategistParameters>, parameters: StrategistParameters): Promise<string> {
  const modules = seatModules(context);
  await Promise.all(modules.map((module) => module.startTurn?.(context, parameters)));

  const reports = [failedCallsReport(context, parameters.turn)];
  for (const module of modules) reports.push(await module.report?.(context, parameters));
  const shown = reports.filter((report): report is ModuleReport => report !== undefined);

  const seat = seatState(context);
  seat.kind = turnKinds[Math.max(0, ...shown.map(({ kind }) => turnKinds.indexOf(kind ?? "quiet")))];
  seat.settle = shown.flatMap(({ settle }) => settle ?? []);
  return shown.map(({ text }) => text).join("\n\n");
}

/** Drop what the supplement showed, once the strategist decided. */
export function settleTurnSupplement(context: VoxContext<StrategistParameters>): void {
  const seat = seatState(context);
  const settle = seat.settle;
  seat.settle = [];
  for (const step of settle) step();
}
