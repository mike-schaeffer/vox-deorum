/** The buy-in-city tool: buy a unit, building or project with gold or faith. */

import * as z from "zod";
import { sourceTurnField } from "../abstract/action.js";
import { DirectActionTool, directScript, playerIDField, rationaleField } from "./direct-tool.js";

/** Buys an item in one city. */
class BuyInCityTool extends DirectActionTool {
  readonly name = "buy-in-city";
  readonly description = "Buy a unit, building or project in one of your cities right now with gold or faith, after the game checks that the purchase is allowed and affordable. A unit appears in the city at once. Get prices from get-build-options.";
  readonly inputSchema = z.object({
    PlayerID: playerIDField,
    City: z.string().describe("Name of one of your cities"),
    Item: z.string().describe("Exact name of the unit, building or project"),
    Currency: z.enum(["gold", "faith"]).default("gold").describe("What to pay with"),
    Rationale: rationaleField,
  }).extend(sourceTurnField);
  protected readonly actionType = "purchase";
  protected readonly arguments = ["playerID", "cityName", "itemName", "currency"];
  protected readonly scriptFile = directScript("permits.lua", "purchase.lua", "buy-in-city.lua");
  /** The permit of the production lock is a LuaEvent. */
  protected readonly target = "client";

  /** Run the script for the player. */
  async execute(args: z.infer<typeof this.inputSchema>) {
    return this.act(args, args.City, args.Item, args.Currency);
  }
}

/** Create the buy-in-city tool. */
export default function createBuyInCityTool() {
  return new BuyInCityTool();
}
