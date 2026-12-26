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

/** Decide war and peace, point the army, and keep the in-game AI from doing it by itself. */
const warModule: DirectModule = {
  orderTools: ["focus-army", "declare-war", "propose-peace"],
  startTurn: (context, parameters) => upkeep(context, parameters, "renew-mod-lock", { Lock: "Diplomacy" }),
};

/** Launch nuclear strikes. */
const nukesModule: DirectModule = {
  viewTools: ["get-nukes"],
  orderTools: ["nuke-strike"],
};

/** Work toward a technology several steps away. */
const researchModule: DirectModule = {
  orderTools: ["set-research-goal"],
  startTurn: (context, parameters) => upkeep(context, parameters, "advance-research-goal"),
};

/** Every module. */
export const directModules: DirectModule[] = [
  viewModule,
  citiesModule,
  warModule,
  nukesModule,
  researchModule,
];
