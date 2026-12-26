# Direct strategist

`direct-strategist` plays like `simple-strategist` and also has [direct controls](../../../mcp-server/direct-control.md): it looks at the map as a human player does and gives single orders. This page is for developers who change how it spends a turn or who add an ability.

Choose it for a seat with `"strategist": "direct-strategist"`, or as "Direct Control LLM Strategist" in the game setup. Other strategists are not affected by it.

Turn the seat's game notes on (`"files": { "game": true }`, see [workspace files](../../workspace/files.md)) to give it the modules marked "needs notes" below. Without notes, their tools and instructions are left out.

## Modules

Each ability is a module. A `DirectModule` (`src/strategist/direct/module.ts`) names its tools and can add a report to the turn. Its instructions are the partial `prompts/direct/<module>.md`. The strategist only combines the modules.

| Module | Gives the strategist |
| --- | --- |
| View | The map, distances, a rival's front, and a comparison of strength |
| Cities | Build options, production, and purchases |
| War | War, peace, and the army's target |
| Nukes | Nuclear strikes |
| Research | A technology goal several steps away |
| Brief | The turn brief with its alerts |
| Review | A review of the whole position when something important changed |
| Plans (needs notes) | Written plans and tasks |
| Study (needs notes) | Answers from the game reference after the turn |

To add an ability:

1. Add its MCP tools, if it has any, as described in [direct control](../../../mcp-server/direct-control.md#rules-for-a-tool).
2. Define the module in `src/strategist/direct/modules.ts`, or in its own file when it has behavior, and add it to `directModules`.
3. Write its partial in `prompts/direct/` and include it in `prompts/direct-strategist.md`.

## A turn

```
VoxPlayer
 └── DirectStrategist
      ├── getInitialMessages: the simple strategist's reports
      │     + turn supplement: upkeep of the modules, failed calls, reports of the modules
      ├── steps: tools of the modules
      └── set-flavors, set-strategy, or keep-status-quo ends the turn
```

The turn supplement (`src/strategist/direct/turn-supplement.ts`) is the last message of the prompt. It changes every turn, so it stays out of the [cached prefix](../../framework/caching.md). It also decides the kind of the turn, which sets the budget in `turnBudgets`:

| Kind | When | Steps | Seconds |
| --- | --- | --- | --- |
| Quiet | None of the cases below | 4 | 60 |
| Eventful | The brief has an urgent alert, a planned task is due, or a call failed last turn | 6 | 120 |
| Review | First turn of a session, a new era, a change in cities, wars, or known civilizations, or 10 turns after the last review | 8 | 180 |

The game waits for the strategist, so a turn must end. On the last step, and on the first step after the time is up, the view tools are closed. All other tools stay open. The time is checked between steps, so a step that is already running finishes first.

The budget also applies with files on. The `quota` of the [files setting](../../workspace/files.md#step-budget) does not raise it.
A change other than a new era starts a review only three or more turns after the last one.

A supplement stays pending until the strategist decides. A run that starts over because its reports did not fit therefore gets the same supplement again.

Failed calls of a turn appear at the start of the next one with the game's reason, because the final step has no later step in which the model could read them. Calls to a tool that the budget had closed are left out.

## Watched names

Names written as `[[Name]]` in any of the seat's notes except the journal go to `get-turn-brief`, which reports the status of each. The newest notes come first, up to 15 names.

## Plans

`src/strategist/direct/plans.ts` keeps three levels in the seat's game notes:

| Level | Tool | Content |
| --- | --- | --- |
| Long-term | `update-plan` | The whole game |
| Mid-term | `update-plan` | The next 10 to 30 turns, with a turn to review it by |
| Tasks | `plan-tasks` | Concrete steps, each with an optional condition and an optional deadline |

The host asks `check-plan-triggers` every turn which conditions are met, such as a researched technology or a number of units. Those tasks and the ones past their deadline are listed as due. A condition that the game cannot check never makes a task due.

`game/plan.json` holds the plans and `game/plan.md` is a copy for the seat's other agents. Every change also adds a line with its reason to the journal. All of them are ordinary note commits, so [a reload rewinds them](../../workspace/store.md).

When the seat's negotiator accepts a deal in which the seat gives something and gets nothing, it adds a task to check on the deal after 10 turns.

## Study after the turn

The model does not read the game reference while the game waits. It calls `call-study-researcher` with up to three questions. The `study-researcher` agent runs [detached](../../framework/runs.md), reads the reference and the records with `bash`, and returns its answer to `game/study.json`. The next turn that starts after that shows the answer once, and `game/study.md` keeps all of them. A reload cancels a running study.
