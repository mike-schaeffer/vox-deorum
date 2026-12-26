/** The focus-army tool: give the tactical AI a priority area. */

import * as z from "zod";
import { sourceTurnField } from "../abstract/action.js";
import { DirectActionTool, directScript, placeHint, playerIDField, rationaleField } from "./direct-tool.js";

/** Sets a priority area for the tactical AI. */
class FocusArmyTool extends DirectActionTool {
  readonly name = "focus-army";
  readonly description = "Point the in-game tactical AI at an area: it treats the area within 2 tiles of the target as a priority zone for about 5 turns and sends units there to attack or defend. Use it on the enemy city you want taken first, or on your own city under threat. Call it again to keep the focus. It does not declare war.";
  readonly inputSchema = z.object({
    PlayerID: playerIDField,
    Target: z.string().describe(placeHint),
    Rationale: rationaleField,
  }).extend(sourceTurnField);
  protected readonly actionType = "army-focus";
  protected readonly arguments = ["playerID", "target"];
  protected readonly scriptFile = directScript("focus-army.lua");

  /** Run the script for the player. */
  async execute(args: z.infer<typeof this.inputSchema>) {
    return this.act(args, args.Target);
  }
}

/** Create the focus-army tool. */
export default function createFocusArmyTool() {
  return new FocusArmyTool();
}
