/** The nuke-strike tool: order a nuclear strike and launch it when the player's turn is active. */

import { setTimeout as sleep } from "node:timers/promises";
import * as z from "zod";
import { LuaFunction } from "../../bridge/lua-function.js";
import { sourceTurnField } from "../abstract/action.js";
import {
  DirectActionTool, directScript, placeHint, playerIDField, rationaleField, unpackDirectResult,
  type DirectScriptResult,
} from "./direct-tool.js";

/** How long a strike waits for the player's turn. It stays under the strategist's eleven-minute tool timeout. */
const launchWaitMs = 540_000;

/** Pause between two launch attempts. */
const launchPollMs = 1_000;

/** Orders a nuclear strike after the game's own check. */
class NukeStrikeTool extends DirectActionTool {
  readonly name = "nuke-strike";
  readonly description = "Order a nuclear strike on a city or tile with one of your nuclear units, after the game's own check of range and war rules. The blast hits everything within 2 tiles. Units can strike only during your own turn: a strike ordered between turns waits until your next turn begins and launches before any of your units move, so this call can take a few minutes while other players move. The answer says whether it launched. By default it refuses a strike that would hit a civilization you are not at war with (the game would declare war on them) or your own cities and units; set AllowNewWar or AllowOwnLosses to accept that. Get legal targets from get-nukes.";
  readonly inputSchema = z.object({
    PlayerID: playerIDField,
    Target: z.string().describe(placeHint),
    Unit: z.string().optional().describe('Coordinates "X,Y" of the nuclear unit to use. Empty means the nearest unit that can reach the target'),
    AllowNewWar: z.boolean().default(false).describe("Accept that the strike starts a war with everyone it hits"),
    AllowOwnLosses: z.boolean().default(false).describe("Accept damage to your own cities and units in the blast"),
    Rationale: rationaleField,
  }).extend(sourceTurnField);
  protected readonly actionType = "nuke";
  protected readonly arguments = ["playerID", "target", "unitAt", "allowNewWar", "allowOwnLosses"];
  protected readonly scriptFile = directScript("save-data.lua", "permits.lua", "nuke.lua", "nuke-strike.lua");
  /** The strike log is kept in the save data. */
  protected readonly target = "client";

  private launchStep?: LuaFunction;

  /** Check the strike, launch it now or at the player's next turn, and record it. */
  async execute(args: z.infer<typeof this.inputSchema>) {
    const turn = this.resolveSourceTurn(args);
    const order = unpackDirectResult(this.name, await this.call(
      args.PlayerID, args.Target, args.Unit ?? "", args.AllowNewWar, args.AllowOwnLosses
    ));
    let text = order.Text ?? "";
    if (order.Pending) {
      text = `${text} ${await this.launch(args, Number(order.Unit), Number(order.X), Number(order.Y))}`;
    }
    await this.record(args.PlayerID, order.Summary ?? text, args.Rationale, turn);
    return { Success: true, Result: text };
  }

  /** Try the launch until the player's turn is active. A failed call counts as not yet, because the game may be reloading. */
  private async launch(args: z.infer<typeof this.inputSchema>, unitID: number, x: number, y: number): Promise<string> {
    this.launchStep ??= LuaFunction.fromFile(
      directScript("save-data.lua", "permits.lua", "nuke.lua", "nuke-launch.lua"),
      "launchNuke", ["playerID", "unitID", "x", "y", "allowNewWar", "allowOwnLosses"], undefined, "client"
    );
    const deadline = Date.now() + launchWaitMs;
    while (Date.now() < deadline) {
      const response = await this.launchStep.execute(args.PlayerID, unitID, x, y, args.AllowNewWar, args.AllowOwnLosses);
      const result = response.success ? response.result as DirectScriptResult & { Waiting?: boolean } : undefined;
      if (result?.Error) throw new Error(result.Error);
      if (result && !result.Waiting) return result.Text ?? "LAUNCHED.";
      await sleep(launchPollMs);
    }
    throw new Error(`Not launched: your next turn did not start within ${launchWaitMs / 60_000} minutes. Order the strike again next turn.`);
  }
}

/** Create the nuke-strike tool. */
export default function createNukeStrikeTool() {
  return new NukeStrikeTool();
}
