/**
 * @module strategist/direct/review
 *
 * Asks for a review of the whole position when something important changed, or when the last review
 * is old. A review turn has the largest budget.
 */

import type { VoxContext } from "../../agents/runtime/vox-context.js";
import { renderSystemPrompt } from "../../agents/prompts/prompt-files.js";
import { getRecentGameState, type StrategistParameters } from "../strategy-parameters.js";
import type { DirectModule } from "./module.js";
import { keepsNotes } from "./notes.js";

/** Turns between scheduled reviews. */
const reviewInterval = 10;

/** Fewest turns between reviews that a change other than a new era starts. */
const minReviewGap = 3;

/** The facts whose change makes a review due. */
interface ReviewState {
  turn: number;
  era?: string;
  cities?: number;
  /** Civilizations at war with the seat. */
  wars: string[];
  /** Major civilizations the seat has met. */
  known: string[];
}

/** What the last review of each seat saw. */
const lastReviews = new WeakMap<VoxContext<StrategistParameters>, ReviewState>();

/** Read the facts that decide whether a review is due from the seat's recorded reports. */
function reviewState(parameters: StrategistParameters): ReviewState {
  const players = getRecentGameState(parameters)?.players ?? {};
  const own = players[String(parameters.playerID)];
  const me = typeof own === "object" ? own : undefined;
  const wars = Object.entries(me?.Relationships ?? {})
    .filter(([, status]) => [status].flat().some((text) => /^(Permanent )?War\b/.test(text)))
    .map(([name]) => name);
  const known = Object.values(players).flatMap((player) =>
    typeof player === "object" && player !== me && player.IsMajor ? [player.Civilization] : []);
  return { turn: parameters.turn, era: me?.Era, cities: me?.Cities, wars: wars.sort(), known: known.sort() };
}

/** Why a review is due now, or an empty list. */
function reviewReasons(previous: ReviewState | undefined, now: ReviewState): string[] {
  // A state from a later turn belongs to a timeline that a reload has replaced.
  if (!previous || previous.turn > now.turn) return ["this is your first turn in this session, so set or confirm your plans"];
  const gap = now.turn - previous.turn;
  const reasons: string[] = [];
  if (now.era !== previous.era) reasons.push(`you entered the ${now.era}`);
  if (gap >= minReviewGap) {
    if (now.cities !== previous.cities) reasons.push(`your number of cities changed from ${previous.cities ?? 0} to ${now.cities ?? 0}`);
    if (now.wars.join() !== previous.wars.join()) {
      reasons.push(now.wars.length > 0 ? `your wars changed, and you are now at war with ${now.wars.join(", ")}` : "you are at peace with everyone now");
    }
    if (now.known.join() !== previous.known.join()) reasons.push(`the civilizations you know changed: ${now.known.join(", ")}`);
  }
  if (gap >= reviewInterval) reasons.push(`${gap} turns passed since your last review`);
  return reasons;
}

/** Asks for the review of a review turn. */
export const reviewModule: DirectModule = {
  async report(context, parameters) {
    const now = reviewState(parameters);
    const reasons = reviewReasons(lastReviews.get(context), now);
    if (reasons.length === 0) return undefined;
    return {
      text: renderSystemPrompt(context, "direct/review-request", {
        reasons: reasons.join("; "), notes: keepsNotes(context), flavor: parameters.mode === "Flavor",
      }),
      kind: "review",
      // Only a review updates the state, so a change too soon after one still starts the next.
      settle: () => { lastReviews.set(context, now); },
    };
  },
};
