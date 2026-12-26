/** The get-turn-brief tool: the state of the player's empire with alerts on what needs a decision. */

import * as z from "zod";
import { catalogFiles, DirectTextTool, directScript, playerIDField } from "./direct-tool.js";
import { readLock } from "../../utils/lua/mod-locks.js";

/** Builds the turn brief. */
class GetTurnBriefTool extends DirectTextTool {
  readonly name = "get-turn-brief";
  readonly description = "The state of your empire at the start of your turn, with alerts on what needs a decision: idle or slow production, starving or stagnant cities, unhappiness and its causes, gold, supply, threats near your cities, research and policy queues, resources. Also the current status of names your plans mention. Your turn already starts with it; call it again only after big changes.";
  readonly inputSchema = z.object({
    PlayerID: playerIDField,
    Watch: z.string().optional().describe("Names to report on (technologies, units, buildings, policies, resources, cities, civilizations), separated by |"),
  });
  protected readonly arguments = ["playerID", "watch", "lockReport", "diplomacyLock"];
  protected readonly scriptFile = directScript(
    "save-data.lua", "research-goal.lua", ...catalogFiles,
    "brief-empire.lua", "brief-units.lua", "brief-diplomacy.lua", "brief-cities.lua", "brief-output.lua"
  );
  /** The research goal and the known friendships are kept in the save data. */
  protected readonly target = "client";

  /** Read what the locks did and build the brief. */
  async execute(args: z.infer<typeof this.inputSchema>) {
    const production = await readLock("Production", args.PlayerID);
    const diplomacy = await readLock("Diplomacy", args.PlayerID);
    return this.read(args.PlayerID, args.Watch ?? "", production.Report, diplomacy.Active);
  }
}

/** Create the get-turn-brief tool. */
export default function createGetTurnBriefTool() {
  return new GetTurnBriefTool();
}
