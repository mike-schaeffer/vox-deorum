# mcp-server: Direct Control

Direct-control tools show an agent what a human player sees on screen, and give it orders that a human player gives with a click. They are for developers who add such a tool or who want to know what keeps the in-game AI from undoing an order.

They are an optional layer over the [steering tools](influence.md). The in-game AI still moves units, places citizens, and handles everything no order covers. The [direct strategist](../vox-agents/agents/strategists/direct-strategist.md) is the only built-in agent that uses them.

The tools live in `mcp-server/src/tools/direct/`, with their scripts in `mcp-server/lua/direct/`. Every tool takes a `PlayerID`, which the agent layer fills in, and returns `Success` with a text `Result`. A refusal is a tool error that names the game's reason.

Order tools also take a `Rationale` and the optional source `Turn`. The tools marked "host" are called by the strategist's code at the start of a turn and not by the model.

## Map and rivals

| Tool | Does | Key inputs |
| --- | --- | --- |
| `get-map-area` | Shows a text map around a place with terrain, owners, cities, and visible units | `Center`, `Radius?` |
| `measure-distance` | Counts the tiles between two places and says whether explored land joins them | `To`, `From?` |
| `get-front` | Lists a civilization's known cities, nearest first, with defense, nearby forces, and warmonger penalty | `Civilization` |
| `compare-strength` | Compares every met civilization with the player | None |

## Cities

| Tool | Does | Key inputs |
| --- | --- | --- |
| `get-build-options` | Lists what a city can build or buy now, with turns and prices | `City` |
| `explain-item` | Says what a named item does and needs, and why a city cannot build it | `Name` |
| `set-city-production` | Queues a unit, building, wonder, or project | `City`, `Item`, `Mode?`: `replace` (default), `first`, or `append` |
| `buy-in-city` | Buys an item at once | `City`, `Item`, `Currency?`: `gold` or `faith` |
| `renew-mod-lock` (host) | Keeps the in-game AI from replacing the queues, see [the locks](#why-the-mod-needs-locks) | `Lock`: `Production` |

## War and peace

| Tool | Does | Key inputs |
| --- | --- | --- |
| `focus-army` | Makes an area a priority zone of the tactical AI for about 5 turns | `Target` |
| `declare-war` | Declares war | `Target` |
| `propose-peace` | Offers peace without other terms to an AI civilization, which decides for itself | `Target` |
| `renew-mod-lock` (host) | Keeps the in-game AI from starting wars and ending friendships, see [the locks](#why-the-mod-needs-locks) | `Lock`: `Diplomacy` |

## Nuclear strikes

| Tool | Does | Key inputs |
| --- | --- | --- |
| `get-nukes` | Lists nuclear units, their legal targets, and past strikes | None |
| `nuke-strike` | Checks a strike and launches it when the player's turn is active | `Target`, `Unit?`, `AllowNewWar?`, `AllowOwnLosses?` |

`nuke-strike` is the only tool that can wait, because units strike only during their player's turn. It gives up after 9 minutes. It checks the blast again before the launch, because other players may have moved. Its log of past strikes is kept in the save data.

## Research goal

| Tool | Does | Key inputs |
| --- | --- | --- |
| `set-research-goal` | Keeps a technology as the goal and queues the first step toward it | `Technology` |
| `advance-research-goal` (host) | Queues the next step when nothing else is queued | None |

The goal is kept in the save data, so it survives a reload.

## Turn brief

| Tool | Does | Key inputs |
| --- | --- | --- |
| `get-turn-brief` | Reports alerts on what needs a decision, the empire's numbers, every city, and the status of named items | `Watch?`: names separated by a vertical bar |

The script is joined from five `brief-*.lua` files, because one file would be too long to read. It keeps the known friendships in the save data, so the next brief can say when and how one ended.

## Plan conditions

| Tool | Does | Key inputs |
| --- | --- | --- |
| `check-plan-triggers` (host) | Says which conditions of planned tasks are met | `Triggers`: one per line |

## Rules for a tool

- **Visible facts only.** A tool shows explored tiles, visible units, and met civilizations. A name the player has not met gets the same answer as a name that does not exist. A player can see the land and units of a civilization it has not met. `Direct.knownName` then names it "an unmet civilization".
- **Legal moves only.** Each script asks the game first, through checks such as `CanTrain` or `CanDeclareWar`. A tool never sets a result the game would refuse to a human player.
- **One history record.** Every order is recorded with its rationale and raised as a `VoxDeorumAction` event. It gets no replay message, because opponents can read the replay log.

`DirectTextTool` and `DirectActionTool` in `direct-tool.ts` implement these rules on top of `LuaFunctionTool` and `ActionTool`. To add a tool, write its script, extend one of the two classes, and register the factory in `src/tools/index.ts`.

A script is the list of files that `directScript` joins, with `helpers.lua` in front. Name only the shared files the script uses:

| File | Holds |
| --- | --- |
| `helpers.lua` | Text, players, cities, places, and what a player may see |
| `catalog.lua`, `technologies.lua`, `resources.lua` | Names and state of game items |
| `items.lua`, `status.lua` | What an item needs, and one line on anything the player can name |
| `save-data.lua` | Values that must survive a reload |
| `research-goal.lua` | The research goal |
| `permits.lua` | Permits of the mod's locks |
| `purchase.lua` | Why the game will not sell an item now |
| `nuke.lua` | The blast check and the launch |

Save data is available only to the engine's Lua, so a script that uses `save-data.lua` needs the [`client` target](bridge.md#choosing-a-target).

## Why the mod needs locks

An AI-controlled seat keeps its in-game AI, which acts at the start of each of the player's turns, after the strategist gave its orders. Without protection it undoes them:

- Cities choose their production again when a war starts or ends, when a strategy changes, and when their specialization changes. The new choice clears the queue.
- The diplomacy AI starts wars, ends friendships, and denounces by its own opinion.

Two addins in the mod stop that for directly controlled players.
[The mod guide](../civ5-mod/lua-hooks.md#the-direct-control-locks) describes how.

A lock is a lease. Each renewal lasts three turns of the player, and the lock lapses without one. A save that is continued without the strategist, or a seat whose [pacing](../vox-agents/agents/strategists/player-loop.md) skips more than three turns, therefore returns to the in-game AI. There is nothing to switch off.

A lock can be on while the strategist works, because it decides between the player's turns. A script therefore needs a permit from `permits.lua`, which works only in the `client` target:

- `Direct.withProductionPermit` for a check or a change of what a city builds.
- `Direct.withWarPermit` for a check or an action that may start a war.

`mcp-server/src/utils/lua/mod-locks.ts` calls the locks. A player's turn goes on when the mod does not answer.
`withDealPermit` in the same file lets `inspect-deal` and deal enactment include a war that a locked player agreed to.
