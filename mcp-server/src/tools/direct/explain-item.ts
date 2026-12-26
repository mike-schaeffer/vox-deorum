/** The explain-item tool: what a game item does, what it needs, and its status for the player. */

import * as z from "zod";
import { catalogFiles, DirectTextTool, directScript, playerIDField } from "./direct-tool.js";

/** Explains one game item for the player. */
class ExplainItemTool extends DirectTextTool {
  readonly name = "explain-item";
  readonly description = "Look up anything in the game by name: a unit, building, wonder, project, technology, policy, resource, improvement, promotion or belief, and also a known city or civilization. Shows what it does (Civilopedia text), what it needs, and your status: which of your cities can build it now and in how many turns, and for the others the game's own reason why not; for a technology, how many steps and turns away it is. Use it when an action fails or before you plan around something.";
  readonly inputSchema = z.object({
    PlayerID: playerIDField,
    Name: z.string().describe("The name as the game shows it, for example Settler, Barracks, Military Science, Iron, Tribute"),
  });
  protected readonly arguments = ["playerID", "itemName"];
  protected readonly scriptFile = directScript(...catalogFiles, "permits.lua", "explain-item.lua");
  /** The permit of the production lock is a LuaEvent. */
  protected readonly target = "client";

  /** Run the script for the player. */
  async execute(args: z.infer<typeof this.inputSchema>) {
    return this.read(args.PlayerID, args.Name);
  }
}

/** Create the explain-item tool. */
export default function createExplainItemTool() {
  return new ExplainItemTool();
}
