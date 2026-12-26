/**
 * @module strategist/direct/modules
 *
 * The modules of the direct strategist.
 */

import { upkeep, type DirectModule } from "./module.js";

/** Look at the map and at other civilizations. */
const viewModule: DirectModule = {
  viewTools: ["get-map-area", "measure-distance", "get-front", "compare-strength"],
};

/** Choose production and purchases, and keep the in-game AI from replacing the queues. */
const citiesModule: DirectModule = {
  viewTools: ["get-build-options", "explain-item"],
  orderTools: ["set-city-production", "buy-in-city"],
  startTurn: (context, parameters) => upkeep(context, parameters, "renew-mod-lock", { Lock: "Production" }),
};

/** Every module. */
export const directModules: DirectModule[] = [
  viewModule,
  citiesModule,
];
