/** The renew-mod-lock tool: keeps one of the mod's locks on for a directly controlled player. */

import * as z from "zod";
import { ToolBase } from "../base.js";
import { playerIDField } from "./direct-tool.js";
import { lockKinds, renewLock } from "../../utils/lua/mod-locks.js";

/** Renews a lock of the mod. */
class RenewModLockTool extends ToolBase {
  readonly name = "renew-mod-lock";
  readonly description = "Renew a lock that keeps the in-game AI from undoing a player's direct orders. The strategist host calls it at the start of each turn.";
  readonly inputSchema = z.object({
    PlayerID: playerIDField,
    Lock: z.enum(lockKinds).describe("Which lock"),
  });
  readonly outputSchema = z.object({ Active: z.boolean().describe("Whether the lock is on") });
  readonly annotations = { readOnlyHint: false };
  readonly metadata = { autoComplete: ["PlayerID"] };

  /** Renew the lock and say whether the mod answered. */
  async execute({ PlayerID, Lock }: z.infer<typeof this.inputSchema>): Promise<z.infer<typeof this.outputSchema>> {
    const { Active } = await renewLock(Lock, PlayerID);
    return { Active };
  }
}

/** Create the renew-mod-lock tool. */
export default function createRenewModLockTool() {
  return new RenewModLockTool();
}
