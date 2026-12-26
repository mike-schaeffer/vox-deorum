/**
 * @module strategist/direct/modules
 *
 * The modules of the direct strategist, in the order their reports appear. The ones that only name
 * tools and upkeep are defined here; the others have their own files.
 */

import type { VoxContext } from "../../agents/runtime/vox-context.js";
import type { StrategistParameters } from "../strategy-parameters.js";
import { briefModule } from "./brief.js";
import { upkeep, type DirectModule } from "./module.js";
import { keepsNotes } from "./notes.js";
import { plansModule } from "./plans.js";
import { reviewModule } from "./review.js";
import { studyModule } from "./study.js";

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

/** Every module, in the order of their reports. */
export const directModules: DirectModule[] = [
  viewModule,
  citiesModule,
  warModule,
  nukesModule,
  researchModule,
  briefModule,
  plansModule,
  studyModule,
  reviewModule,
];

/** The modules that work for a seat. */
export function seatModules(context: VoxContext<StrategistParameters>): DirectModule[] {
  return directModules.filter((module) => !module.needsNotes || keepsNotes(context));
}
