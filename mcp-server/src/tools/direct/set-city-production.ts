/** The set-city-production tool: change the production queue of one city. */

import * as z from "zod";
import { sourceTurnField } from "../abstract/action.js";
import { DirectActionTool, directScript, playerIDField, rationaleField } from "./direct-tool.js";

/** Queues production in one city. */
class SetCityProductionTool extends DirectActionTool {
  readonly name = "set-city-production";
  readonly description = "Put a unit, building, wonder or project into one of your cities' production queue, after the game checks that the city can build it. Mode \"replace\" clears the queue and builds this now; \"first\" puts it at the front and keeps the rest; \"append\" adds it at the end. Progress on items you replace is kept by the game. The in-game AI picks production again when the queue is empty. Get exact names from get-build-options.";
  readonly inputSchema = z.object({
    PlayerID: playerIDField,
    City: z.string().describe("Name of one of your cities"),
    Item: z.string().describe("Exact name of the unit, building, wonder or project"),
    Mode: z.enum(["replace", "first", "append"]).default("replace").describe("Where the item goes in the queue"),
    Rationale: rationaleField,
  }).extend(sourceTurnField);
  protected readonly actionType = "production";
  protected readonly arguments = ["playerID", "cityName", "itemName", "mode"];
  protected readonly scriptFile = directScript("permits.lua", "set-city-production.lua");
  /** The permit of the production lock is a LuaEvent. */
  protected readonly target = "client";

  /** Run the script for the player. */
  async execute(args: z.infer<typeof this.inputSchema>) {
    return this.act(args, args.City, args.Item, args.Mode);
  }
}

/** Create the set-city-production tool. */
export default function createSetCityProductionTool() {
  return new SetCityProductionTool();
}
