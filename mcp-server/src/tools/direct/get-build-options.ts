/** The get-build-options tool: what one city can build or buy now. */

import * as z from "zod";
import { DirectTextTool, directScript, playerIDField } from "./direct-tool.js";

/** Lists what one city can build and buy. */
class GetBuildOptionsTool extends DirectTextTool {
  readonly name = "get-build-options";
  readonly description = "What one of your cities can build right now: units (with strength and range), buildings, wonders and projects, each with turns to complete and the gold or faith price to buy it now. Shows the current production and your gold and faith. Names here are the exact names for set-city-production and buy-in-city.";
  readonly inputSchema = z.object({
    PlayerID: playerIDField,
    City: z.string().describe("Name of one of your cities"),
  });
  protected readonly arguments = ["playerID", "cityName"];
  protected readonly scriptFile = directScript("permits.lua", "purchase.lua", "get-build-options.lua");
  /** The permit of the production lock is a LuaEvent. */
  protected readonly target = "client";

  /** Run the script for the player. */
  async execute(args: z.infer<typeof this.inputSchema>) {
    return this.read(args.PlayerID, args.City);
  }
}

/** Create the get-build-options tool. */
export default function createGetBuildOptionsTool() {
  return new GetBuildOptionsTool();
}
