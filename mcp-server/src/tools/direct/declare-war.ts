/** The declare-war tool: declare war after the game's own check. */

import * as z from "zod";
import { sourceTurnField } from "../abstract/action.js";
import { DirectActionTool, directScript, playerIDField, rationaleField } from "./direct-tool.js";

/** Declares war on a civilization or city-state. */
class DeclareWarTool extends DirectActionTool {
  readonly name = "declare-war";
  readonly description = "Declare war on a civilization or city-state you have met, if the game allows it now (no running peace treaty). Allies and defensive pacts may join the war; the result lists them. After the declaration the in-game AI fights the war: also call focus-army on your first target and set-relationship with a negative value so the AI does not make peace too early. A surprise war gives a large warmonger penalty with everyone.";
  readonly inputSchema = z.object({
    PlayerID: playerIDField,
    Target: z.string().describe("Civilization name, leader name or city-state name"),
    Rationale: rationaleField,
  }).extend(sourceTurnField);
  protected readonly actionType = "war";
  protected readonly arguments = ["playerID", "target"];
  protected readonly scriptFile = directScript("permits.lua", "declare-war.lua");
  /** The war permit of the diplomacy lock is a LuaEvent. */
  protected readonly target = "client";

  /** Run the script for the player. */
  async execute(args: z.infer<typeof this.inputSchema>) {
    return this.act(args, args.Target);
  }
}

/** Create the declare-war tool. */
export default function createDeclareWarTool() {
  return new DeclareWarTool();
}
