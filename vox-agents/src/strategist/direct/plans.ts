/**
 * @module strategist/direct/plans
 *
 * The direct strategist's plans, kept in the seat's game notes: `game/plan.json` holds them, and
 * `game/plan.md` is a readable copy for the seat's other agents.
 * - Long-term: the plan for the whole game.
 * - Mid-term: the next 10 to 30 turns, with the turn to review it by.
 * - Tasks: concrete steps, each with an optional condition the game checks every turn and an
 *   optional deadline.
 *
 * The plans are part of every turn's reports, with due tasks first. They change through the
 * `update-plan` and `plan-tasks` tools, and the journal records each change with its reason.
 */

import { z } from "zod";
import type { Tool } from "ai";
import type { VoxContext } from "../../agents/runtime/vox-context.js";
import { createSimpleTool } from "../../agents/tools/simple-tools.js";
import type { StrategistParameters } from "../strategy-parameters.js";
import { directResultText, type DirectModule } from "./module.js";
import { commitNotes, oneLine, readState } from "./notes.js";

const planPath = "game/plan.json";
const planViewPath = "game/plan.md";

/** Most open tasks, so the list stays a plan and not a wish list. */
const maxOpenTasks = 25;

/** Longest text of one plan level. */
const maxPlanLength = 3_000;

/** Turns before a deal that brought nothing back is checked. */
const oneSidedDealTurns = 10;

/** Name of the tool that writes the long-term and mid-term plans. */
export const updatePlanToolName = "update-plan";

/** Name of the tool that keeps the task list. */
export const planTasksToolName = "plan-tasks";

const triggerTypes = ["Turn", "Tech", "Policy", "Units", "Cities", "Population", "Building", "Gold",
  "War", "Peace", "Met", "Era", "Resource"] as const;
type TriggerType = typeof triggerTypes[number];

/** A condition the game can check. */
interface Trigger { type: TriggerType; item?: string; count?: number; city?: string }
/** One open task. */
interface PlanTask { id: number; task: string; when?: Trigger; deadline?: number; added: number }
/** The long-term or mid-term plan. */
interface PlanLevel { text: string; turn: number; reviewBy?: number }
/** The stored plan file. */
interface PlanFile { long?: PlanLevel; mid?: PlanLevel; tasks: PlanTask[]; nextId: number }

/** The state of a condition; `met` is undefined when the game cannot check it. */
interface TriggerState { met?: boolean; status: string }

/** Types whose condition needs a name in Item (or a city for Population). */
const needsItem: TriggerType[] = ["Tech", "Policy", "Units", "Building", "War", "Peace", "Met", "Era", "Resource"];
/** Types whose condition needs a number in Count. */
const needsCount: TriggerType[] = ["Turn", "Cities", "Population", "Gold"];

/** Read the seat's plans. */
function readPlan(context: VoxContext<StrategistParameters>): PlanFile {
  const stored = readState(context, planPath) as Partial<PlanFile> | undefined;
  const tasks = stored?.tasks ?? [];
  return { long: stored?.long, mid: stored?.mid, tasks, nextId: stored?.nextId ?? 1 };
}

/** Save the plans, their readable copy and the journal lines in one commit. */
function writePlan(context: VoxContext<StrategistParameters>, turn: number, plan: PlanFile, journal: string[]): void {
  commitNotes(context, turn, { [planPath]: JSON.stringify(plan, null, 1), [planViewPath]: renderPlanFile(plan) }, journal);
}

/** Describe a condition in words. */
function describeTrigger(when: Trigger): string {
  const count = when.count ?? 1;
  const item = when.item ?? "";
  switch (when.type) {
    case "Turn": return `on turn ${count}`;
    case "Tech": return `when ${item} is researched`;
    case "Policy": return `when ${item} is adopted`;
    case "Units": return `when you have ${count} ${item}`;
    case "Cities": return `when you have ${count} cities`;
    case "Population": return `when ${when.city || item} reaches population ${count}`;
    case "Building": return `when ${item} is built${when.city ? ` in ${when.city}` : ""}`;
    case "Gold": return `when you have ${count} gold`;
    case "War": return `when you are at war with ${item}`;
    case "Peace": return `when you are at peace with ${item}`;
    case "Met": return `when you meet ${item}`;
    case "Era": return `when you reach the ${item}`;
    case "Resource": return `when you have ${count} ${item} available`;
  }
}

/** A problem with a condition, or undefined when it is complete. */
function triggerProblem(when: Trigger): string | undefined {
  if (needsItem.includes(when.type) && !oneLine(when.item)) return `a ${when.type} condition needs Item`;
  if (when.type === "Population" && !oneLine(when.city) && !oneLine(when.item)) return "a Population condition needs City";
  if (needsCount.includes(when.type) && when.count === undefined) return `a ${when.type} condition needs Count`;
  return undefined;
}

/** Ask the game whether the conditions of these tasks are met. A failed check leaves them unknown. */
async function checkTriggers(
  context: VoxContext<StrategistParameters>,
  parameters: StrategistParameters,
  tasks: PlanTask[]
): Promise<Map<number, TriggerState>> {
  const states = new Map<number, TriggerState>();
  const lines = tasks.flatMap(({ id, when }) => when
    ? [[id, when.type.toLowerCase(), oneLine(when.item), when.count ?? "", oneLine(when.city)].join("\t")]
    : []);
  if (lines.length === 0) return states;
  const text = directResultText(await context.callTool("check-plan-triggers", { Triggers: lines.join("\n") }, parameters));
  for (const line of text?.split("\n") ?? []) {
    const [id, flag, status] = line.split("\t");
    if (id) states.set(Number(id), { met: flag === "1" ? true : flag === "0" ? false : undefined, status: status ?? "" });
  }
  return states;
}

/** One line for a task, with the state of its condition. */
function taskLine(task: PlanTask, state: TriggerState | undefined, turn: number): string {
  const parts = [`- [${task.id}] ${task.task}`];
  if (task.when) {
    const status = state ? ` (now: ${state.status || "unknown"})` : "";
    parts.push(`Condition: ${describeTrigger(task.when)}${status}.`);
  }
  if (task.deadline !== undefined) {
    parts.push(task.deadline < turn ? `Deadline turn ${task.deadline} has passed.` : `Deadline: turn ${task.deadline}.`);
  }
  return parts.join(" ");
}

/** The plans for the turn's reports, with the state of each condition and the number of due tasks. */
export async function planSection(
  context: VoxContext<StrategistParameters>,
  parameters: StrategistParameters
): Promise<{ text: string; due: number }> {
  const plan = readPlan(context);
  const turn = parameters.turn;
  const lines: string[] = ["# Your plans",
    `You keep these with \`${updatePlanToolName}\` and \`${planTasksToolName}\`. They are yours: follow them, or change them and say why.`];

  if (!plan.long && !plan.mid && plan.tasks.length === 0) {
    lines.push("You have no written plans yet. Write a long-term plan, a mid-term plan and your next tasks this turn.");
    return { text: lines.join("\n"), due: 0 };
  }
  lines.push(plan.long
    ? `## Long-term (whole game, written on turn ${plan.long.turn})\n${plan.long.text}`
    : "## Long-term\nNot written yet. Write it with `update-plan`.");
  if (plan.mid) {
    const reviewBy = plan.mid.reviewBy;
    const reviewNote = reviewBy === undefined ? "" : reviewBy <= turn
      ? `, review was due by turn ${reviewBy}: review it now`
      : `, review by turn ${reviewBy}`;
    lines.push(`## Mid-term (written on turn ${plan.mid.turn}${reviewNote})\n${plan.mid.text}`);
  } else {
    lines.push("## Mid-term\nNot written yet. Write it with `update-plan`.");
  }

  const states = await checkTriggers(context, parameters, plan.tasks);
  const due: string[] = [];
  const waiting: string[] = [];
  const open: string[] = [];
  for (const task of plan.tasks) {
    const state = states.get(task.id);
    const line = taskLine(task, state, turn);
    if (state?.met === true || (task.deadline !== undefined && task.deadline <= turn)) due.push(line);
    else if (task.when) waiting.push(line);
    else open.push(line);
  }
  lines.push("## Tasks");
  if (plan.tasks.length === 0) lines.push("No tasks. Break your mid-term plan into tasks with `plan-tasks`.");
  if (due.length > 0) {
    lines.push("Due now: the condition is met or the deadline has come. Handle each one this turn: do it and mark it Done, Revise it, or Drop it with a reason.");
    lines.push(...due);
  }
  if (waiting.length > 0) lines.push("Waiting for their condition:", ...waiting);
  if (open.length > 0) lines.push("Without a condition (check them yourself):", ...open);
  return { text: lines.join("\n"), due: due.length };
}

/** The readable copy in game/plan.md, without the live state of conditions. */
function renderPlanFile(plan: PlanFile): string {
  const lines = ["# Plans", "", "This file is written by the plan tools. Change plans with update-plan and plan-tasks, not here.", ""];
  lines.push("## Long-term", plan.long ? `Written on turn ${plan.long.turn}.\n\n${plan.long.text}` : "Not written.", "");
  lines.push("## Mid-term", plan.mid
    ? `Written on turn ${plan.mid.turn}${plan.mid.reviewBy !== undefined ? `, review by turn ${plan.mid.reviewBy}` : ""}.\n\n${plan.mid.text}`
    : "Not written.", "");
  lines.push("## Tasks");
  if (plan.tasks.length === 0) lines.push("None.");
  for (const task of plan.tasks) {
    const when = task.when ? ` Condition: ${describeTrigger(task.when)}.` : "";
    const deadline = task.deadline !== undefined ? ` Deadline: turn ${task.deadline}.` : "";
    lines.push(`- [${task.id}] ${task.task}${when}${deadline} (added on turn ${task.added})`);
  }
  return lines.join("\n") + "\n";
}

/** Model-facing schema of a condition. */
const triggerSchema = z.object({
  Type: z.enum(triggerTypes).describe("Turn: on or after turn Count. Tech: Item is researched. Policy: policy or branch Item is adopted. Units: you have Count (default 1) units like Item, for example Worker, Settler, Catapult. Cities: you have Count cities. Population: City reaches population Count. Building: Item is built in City (or in any city). Gold: your treasury reaches Count. War / Peace: you are at war / at peace with civilization Item. Met: you have met civilization Item. Era: you reach era Item. Resource: you have Count (default 1) of resource Item available."),
  Item: z.string().optional().describe("The game name the condition is about: a technology, policy, unit, building, civilization, era or resource"),
  Count: z.number().int().optional().describe("The number for Turn, Units, Cities, Population, Gold and Resource"),
  City: z.string().optional().describe("Your city, for Population and Building"),
});
type TriggerInput = z.infer<typeof triggerSchema>;

/** Turn the model's condition into the stored form. */
function toTrigger(input: TriggerInput): Trigger {
  return {
    type: input.Type,
    ...(oneLine(input.Item) && { item: oneLine(input.Item) }),
    ...(input.Count !== undefined && { count: input.Count }),
    ...(oneLine(input.City) && { city: oneLine(input.City) }),
  };
}

/** Model-facing schema of the task list tool. */
const planTasksSchema = z.object({
  Add: z.array(z.object({
    Task: z.string().describe("What you will do, concretely: the action, the place, the purpose"),
    When: triggerSchema.optional().describe("The condition that makes the task due; the game checks it every turn. Leave it out for a task you will check yourself"),
    Deadline: z.number().int().optional().describe("The turn by which it must be done; it becomes due then even if the condition is not met"),
  })).optional().describe("New tasks"),
  Done: z.array(z.object({
    Id: z.number().int().describe("The task number in brackets"),
    Result: z.string().optional().describe("What came of it, in a few words"),
  })).optional().describe("Tasks you have carried out; they leave the list"),
  Revise: z.array(z.object({
    Id: z.number().int().describe("The task number in brackets"),
    Task: z.string().optional().describe("The new wording; leave it out to keep the old one"),
    When: triggerSchema.optional().describe("The new condition; leave it out to keep the old one"),
    RemoveCondition: z.boolean().optional().describe("True to remove the condition"),
    Deadline: z.number().int().optional().describe("The new deadline; 0 removes it"),
    Reason: z.string().describe("Why you change it"),
  })).optional().describe("Tasks you change because the situation changed"),
  Drop: z.array(z.object({
    Id: z.number().int().describe("The task number in brackets"),
    Reason: z.string().describe("Why it is no longer worth doing"),
  })).optional().describe("Tasks you give up; they leave the list"),
});
type PlanTasksInput = z.infer<typeof planTasksSchema>;

/**
 * Apply a task request to a copy of the plan.
 *
 * @returns The new plan, its journal lines and the IDs of added or revised tasks
 * @throws with every problem found, leaving the plan unchanged
 */
function applyTasks(plan: PlanFile, input: PlanTasksInput, turn: number): { plan: PlanFile; journal: string[]; changed: number[] } {
  const problems: string[] = [];
  const tasks = plan.tasks.map((task) => ({ ...task }));
  const byId = new Map(tasks.map((task) => [task.id, task]));
  const journal: string[] = [];
  const changed: number[] = [];
  const removed = new Set<number>();
  let nextId = plan.nextId;

  for (const done of input.Done ?? []) {
    const task = byId.get(done.Id);
    if (!task) { problems.push(`Done: there is no task ${done.Id}`); continue; }
    removed.add(task.id);
    journal.push(`- Task [${task.id}] done: ${task.task}${done.Result ? ` Result: ${oneLine(done.Result)}` : ""}`);
  }
  for (const drop of input.Drop ?? []) {
    const task = byId.get(drop.Id);
    if (!task) { problems.push(`Drop: there is no task ${drop.Id}`); continue; }
    if (!oneLine(drop.Reason)) { problems.push(`Drop ${drop.Id}: give a Reason`); continue; }
    removed.add(task.id);
    journal.push(`- Task [${task.id}] dropped: ${task.task} Reason: ${oneLine(drop.Reason)}`);
  }
  for (const revise of input.Revise ?? []) {
    const task = byId.get(revise.Id);
    if (!task) { problems.push(`Revise: there is no task ${revise.Id}`); continue; }
    if (removed.has(task.id)) { problems.push(`Revise ${revise.Id}: the same call also removes it`); continue; }
    if (!oneLine(revise.Reason)) { problems.push(`Revise ${revise.Id}: give a Reason`); continue; }
    const before = taskLine(task, undefined, turn).replace(/^- /, "");
    if (revise.Task !== undefined && oneLine(revise.Task)) task.task = oneLine(revise.Task);
    if (revise.RemoveCondition) delete task.when;
    if (revise.When) {
      const when = toTrigger(revise.When);
      const problem = triggerProblem(when);
      if (problem) { problems.push(`Revise ${revise.Id}: ${problem}`); continue; }
      task.when = when;
    }
    if (revise.Deadline !== undefined) {
      if (revise.Deadline === 0) delete task.deadline; else task.deadline = revise.Deadline;
    }
    changed.push(task.id);
    journal.push(`- Task revised: ${before} Now: ${taskLine(task, undefined, turn).replace(/^- /, "")} Reason: ${oneLine(revise.Reason)}`);
  }
  const kept = tasks.filter((task) => !removed.has(task.id));
  for (const add of input.Add ?? []) {
    const text = oneLine(add.Task);
    if (!text) { problems.push("Add: a task needs Task text"); continue; }
    const when = add.When ? toTrigger(add.When) : undefined;
    const problem = when && triggerProblem(when);
    if (problem) { problems.push(`Add "${text}": ${problem}`); continue; }
    const task: PlanTask = { id: nextId++, task: text, added: turn, ...(when && { when }), ...(add.Deadline !== undefined && { deadline: add.Deadline }) };
    kept.push(task);
    changed.push(task.id);
    journal.push(`- Task [${task.id}] added: ${taskLine(task, undefined, turn).replace(/^- \[\d+\] /, "")}`);
  }
  if (kept.length > maxOpenTasks) {
    problems.push(`That would leave ${kept.length} open tasks; the limit is ${maxOpenTasks}. Finish, merge or drop old tasks first.`);
  }
  if (problems.length > 0) throw new Error(`Nothing was changed. ${problems.join(". ")}.`);
  return { plan: { ...plan, tasks: kept, nextId }, journal, changed };
}

/**
 * Add a task to check on a deal in which the seat gave something and got nothing back, since such a
 * deal usually rests on a spoken promise the game does not enforce. A seat that keeps no plans gets none.
 *
 * @param gave - What the seat gave, in words
 */
export function trackOneSidedDeal(
  context: VoxContext<StrategistParameters>,
  parameters: StrategistParameters,
  dealID: number,
  counterpart: string,
  gave: string
): void {
  const stored = context.store?.readFile(planPath);
  if (!stored) return;
  const turn = parameters.liveTurn ?? parameters.turn;
  const task = `In deal #${dealID} on turn ${turn} we gave ${counterpart} ${gave} and got nothing back. Check what ${counterpart} promised for it in the conversation, and whether they kept it.`;
  const { plan, journal } = applyTasks(readPlan(context), { Add: [{ Task: task, Deadline: turn + oneSidedDealTurns }] }, turn);
  writePlan(context, turn, plan, journal);
}

/** Create the tools that change the plans. */
export function createPlanTools(context: VoxContext<StrategistParameters>): Record<string, Tool> {
  return {
    [updatePlanToolName]: createSimpleTool<StrategistParameters, { Horizon: "Long" | "Mid"; Plan: string; ReviewBy?: number; Reason: string }, string>({
      name: updatePlanToolName,
      description: "Write or rewrite your long-term or mid-term plan. The new text replaces the old one, so keep what still holds. Your plans are part of every turn's reports, and the journal records each change with its reason.",
      inputSchema: z.object({
        Horizon: z.enum(["Long", "Mid"]).describe("Long: the plan for the whole game, such as the victory you aim for, whom you fight and in what order, and the shape of your empire. Mid: the plan for the next 10 to 30 turns, with goals you can check and the turn you expect to reach them"),
        Plan: z.string().min(1).max(maxPlanLength).describe("The whole plan, in a few short paragraphs or a list. Use the game's names, and write [[Name]] for things the turn brief should track"),
        ReviewBy: z.number().int().optional().describe("Mid only: the turn by which you will review this plan"),
        Reason: z.string().min(1).describe("Why you write or change it: what you learned or what changed"),
      }),
      execute: (input, parameters) => {
        const plan = readPlan(context);
        const key = input.Horizon === "Long" ? "long" : "mid";
        const verb = plan[key] ? "rewritten" : "written";
        const reviewBy = key === "mid" ? input.ReviewBy : undefined;
        plan[key] = { text: input.Plan.trim(), turn: parameters.turn, ...(reviewBy !== undefined && { reviewBy }) };
        writePlan(context, parameters.turn, plan, [`- Plan (${key}-term) ${verb}. Reason: ${oneLine(input.Reason)}`]);
        return `Your ${key}-term plan is saved${reviewBy !== undefined ? `, to be reviewed by turn ${reviewBy}` : ""}.`;
      },
      toModelText: (output) => output,
    }, context),
    [planTasksToolName]: createSimpleTool<StrategistParameters, PlanTasksInput, string>({
      name: planTasksToolName,
      description: "Keep your short-term task list: add tasks, mark them done, revise them or drop them, all in one call. A task can wait for a condition the game checks every turn (a technology, units, a city size, a building, gold, a war or peace) and can have a deadline; when either comes, the task is listed as due at the start of your turn. Use it whenever you think \"once X, I will do Y\". Done and dropped tasks leave the list; the journal keeps them.",
      inputSchema: planTasksSchema,
      execute: async (input, parameters) => {
        const { plan, journal, changed } = applyTasks(readPlan(context), input, parameters.turn);
        writePlan(context, parameters.turn, plan, journal);
        const states = await checkTriggers(context, parameters, plan.tasks.filter((task) => changed.includes(task.id)));
        const lines = [`Saved. Your tasks now (${plan.tasks.length}):`,
          ...plan.tasks.map((task) => taskLine(task, states.get(task.id), parameters.turn))];
        const unknown = [...states].filter(([, state]) => state.met === undefined).map(([id]) => id);
        if (unknown.length > 0) lines.push(`The game cannot check the condition of task ${unknown.join(", ")}; fix it with Revise.`);
        return lines.join("\n");
      },
      toModelText: (output) => output,
    }, context),
  };
}

/** Keeps the seat's plans. A due task makes the turn eventful. */
export const plansModule: DirectModule = {
  orderTools: [updatePlanToolName, planTasksToolName],
  needsNotes: true,
  createTools: createPlanTools,
  async report(context, parameters) {
    const { text, due } = await planSection(context, parameters);
    return { text, kind: due > 0 ? "eventful" : "quiet" };
  },
};
