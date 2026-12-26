/** The set-research-goal tool: a technology several steps away that the player works toward. */

import * as z from "zod";
import { retrieveEnumValue } from "../../knowledge/helpers/enum.js";
import { sourceTurnField } from "../abstract/action.js";
import { DirectActionTool, directScript, playerIDField, rationaleField } from "./direct-tool.js";

/** Keeps a research goal in the save and queues its first step. */
class SetResearchGoalTool extends DirectActionTool {
  readonly name = "set-research-goal";
  readonly description = "Set a technology several steps away as your research goal. Its first missing prerequisite is queued now, and at the start of each of your turns the next one is queued when nothing else is. Use set-research for a single technology that is open now; it does not change the goal.";
  readonly inputSchema = z.object({
    PlayerID: playerIDField,
    Technology: z.string().describe("Technology name to work toward (None to clear the goal)"),
    Rationale: rationaleField,
  }).extend(sourceTurnField);
  protected readonly actionType = "research-goal";
  protected readonly arguments = ["playerID", "techID"];
  protected readonly scriptFile = directScript("save-data.lua", "research-goal.lua", "catalog.lua", "technologies.lua", "set-research-goal.lua");
  /** The goal is kept in the save data. */
  protected readonly target = "client";

  /** Resolve the technology and store the goal. */
  async execute(args: z.infer<typeof this.inputSchema>) {
    const clear = args.Technology.toLowerCase() === "none";
    const techID = clear ? -1 : retrieveEnumValue("TechID", args.Technology);
    if (techID === -1 && !clear) throw new Error(`Technology "${args.Technology}" not found.`);
    return this.act(args, techID);
  }
}

/** Create the set-research-goal tool. */
export default function createSetResearchGoalTool() {
  return new SetResearchGoalTool();
}
