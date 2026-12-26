/** The get-nukes tool: nuclear units and their legal targets. */

import * as z from "zod";
import { DirectTextTool, directScript, playerIDField } from "./direct-tool.js";

/** Lists nuclear units, targets and recent strikes. */
class GetNukesTool extends DirectTextTool {
  readonly name = "get-nukes";
  readonly description = "Your nuclear units and, for each, the known foreign cities it can legally strike now, with warnings when a strike would start a new war or hit your own cities. Also shows which nuclear units you can build and where, and the results of recent strikes.";
  readonly inputSchema = z.object({
    PlayerID: playerIDField,
  });
  protected readonly arguments = ["playerID"];
  protected readonly scriptFile = directScript("save-data.lua", "permits.lua", "nuke.lua", "get-nukes.lua");
  /** The strike log is kept in the save data. */
  protected readonly target = "client";

  /** Run the script for the player. */
  async execute(args: z.infer<typeof this.inputSchema>) {
    return this.read(args.PlayerID);
  }
}

/** Create the get-nukes tool. */
export default function createGetNukesTool() {
  return new GetNukesTool();
}
