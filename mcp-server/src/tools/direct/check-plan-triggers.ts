/** The check-plan-triggers tool: whether the conditions of planned tasks are met. */

import * as z from "zod";
import { DirectTextTool, directScript, playerIDField } from "./direct-tool.js";

/** Checks plan conditions for the strategist host. */
class CheckPlanTriggersTool extends DirectTextTool {
  readonly name = "check-plan-triggers";
  readonly description = "Check whether the conditions of a player's planned tasks are met. The strategist host calls it each turn.";
  readonly inputSchema = z.object({
    PlayerID: playerIDField,
    Triggers: z.string().describe("One task per line, fields separated by tabs: id, type, item, count, city"),
  });
  protected readonly arguments = ["playerID", "triggers"];
  protected readonly scriptFile = directScript("catalog.lua", "technologies.lua", "check-plan-triggers.lua");

  /** Run the script for the player. */
  async execute(args: z.infer<typeof this.inputSchema>) {
    return this.read(args.PlayerID, args.Triggers);
  }
}

/** Create the check-plan-triggers tool. */
export default function createCheckPlanTriggersTool() {
  return new CheckPlanTriggersTool();
}
