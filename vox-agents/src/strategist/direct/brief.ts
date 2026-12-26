/**
 * @module strategist/direct/brief
 *
 * The turn brief: the state of the seat's empire with alerts, computed by the game. An urgent alert
 * makes the turn eventful.
 */

import type { VoxContext } from "../../agents/runtime/vox-context.js";
import { getRecentGameState, type GameState, type StrategistParameters } from "../strategy-parameters.js";
import { directResultText, type DirectModule } from "./module.js";
import { noteLinks } from "./notes.js";

/**
 * The brief shown with each set of reports. A run that starts over on the same reports reuses it,
 * because the game reports an ended friendship only once.
 */
const briefs = new WeakMap<GameState, string>();

/** Read the brief of the turn, or return undefined when the game gave none. */
async function turnBrief(context: VoxContext<StrategistParameters>, parameters: StrategistParameters): Promise<string | undefined> {
  const state = getRecentGameState(parameters);
  const known = state && briefs.get(state);
  if (known) return known;
  const brief = directResultText(await context.callTool("get-turn-brief", { Watch: noteLinks(context).join("|") }, parameters));
  if (brief && state) briefs.set(state, brief);
  return brief;
}

/** Shows the turn brief with the reports. */
export const briefModule: DirectModule = {
  viewTools: ["get-turn-brief"],
  async report(context, parameters) {
    const brief = await turnBrief(context, parameters);
    if (!brief) return { text: "# Turn brief\nThe turn brief is not available this turn. Read the reports with extra care." };
    return { text: brief, kind: brief.includes("\n- Urgent: ") ? "eventful" : "quiet" };
  },
};
