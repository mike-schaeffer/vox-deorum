/** The propose-peace tool: offer a white peace to an AI civilization. */

import * as z from "zod";
import { sourceTurnField } from "../abstract/action.js";
import { DirectActionTool, directScript, playerIDField, rationaleField } from "./direct-tool.js";

/** Offers a white peace to an AI civilization. */
class ProposePeaceTool extends DirectActionTool {
  readonly name = "propose-peace";
  readonly description = "Offer a white peace (peace and nothing else) to a major AI civilization you are at war with. Their in-game AI answers as it answers a human player: it accepts only when it wants to end the war (never in the first 5 turns) and does not demand more than a white peace. Accepted, the war ends at once and a peace treaty forbids a new war for some turns. Refused, the war goes on. Either way the offer and the answer are recorded in your actions. The answer does not change within a turn. Peace with a human player goes through your conversation with them.";
  readonly inputSchema = z.object({
    PlayerID: playerIDField,
    Target: z.string().describe("Civilization or leader name of the AI civilization you are at war with"),
    Rationale: rationaleField,
  }).extend(sourceTurnField);
  protected readonly actionType = "peace";
  protected readonly arguments = ["playerID", "target"];
  protected readonly scriptFile = directScript("propose-peace.lua");

  /** Run the script for the player. */
  async execute(args: z.infer<typeof this.inputSchema>) {
    return this.act(args, args.Target);
  }
}

/** Create the propose-peace tool. */
export default function createProposePeaceTool() {
  return new ProposePeaceTool();
}
