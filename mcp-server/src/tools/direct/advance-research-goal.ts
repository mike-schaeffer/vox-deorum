/** The advance-research-goal tool: the start-of-turn upkeep of a player with a research goal. */

import * as z from "zod";
import { DirectTextTool, directScript, playerIDField } from "./direct-tool.js";

/** Queues the next step of the research goal. */
class AdvanceResearchGoalTool extends DirectTextTool {
  readonly name = "advance-research-goal";
  readonly description = "Queue the next technology on the way to a player's research goal when nothing else is queued. The strategist host calls it at the start of each turn.";
  readonly inputSchema = z.object({ PlayerID: playerIDField });
  readonly annotations = { readOnlyHint: false };
  protected readonly arguments = ["playerID"];
  protected readonly scriptFile = directScript("save-data.lua", "research-goal.lua", "catalog.lua", "technologies.lua", "advance-research-goal.lua");
  /** The goal is kept in the save data. */
  protected readonly target = "client";

  /** Run the script for the player. */
  async execute(args: z.infer<typeof this.inputSchema>) {
    return this.read(args.PlayerID);
  }
}

/** Create the advance-research-goal tool. */
export default function createAdvanceResearchGoalTool() {
  return new AdvanceResearchGoalTool();
}
