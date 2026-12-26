/**
 * @module strategist/direct/notes
 *
 * Access to the seat's game notes, where the strategist's own files are kept. Every change is a
 * `notes` commit under its turn, so a reload rewinds it with the other notes.
 */

import type { VoxContext } from "../../agents/runtime/vox-context.js";
import type { PathChange } from "../../agents/workspace/workspace-store.js";
import { journalStorePath, stampJournal } from "../../agents/workspace/journal.js";
import { createLogger } from "../../utils/logger.js";
import type { StrategistParameters } from "../strategy-parameters.js";

const logger = createLogger("DirectNotes");

/** Longest text searched for links in one note. */
const linkSearchLength = 20_000;

/** Most links passed to the turn brief. */
const maxLinks = 15;

/** Whether the strategist can write notes for this seat: its game notes are writable and stored. */
export function keepsNotes(context: VoxContext<StrategistParameters>): boolean {
  return context.files?.game === "write" && context.store !== undefined;
}

/** Read a note as text; empty when it does not exist. */
export function readNote(context: VoxContext<StrategistParameters>, storePath: string): string {
  return Buffer.from(context.store?.readFile(storePath) ?? new Uint8Array()).toString("utf8");
}

/** Read a JSON state file, or return undefined when it is missing or unreadable. */
export function readState(context: VoxContext<StrategistParameters>, storePath: string): Record<string, unknown> | undefined {
  const text = readNote(context, storePath);
  if (!text) return undefined;
  try {
    return JSON.parse(text) as Record<string, unknown>;
  } catch (error) {
    logger.warn(`${storePath} could not be read and starts empty`, error);
    return undefined;
  }
}

/**
 * Commit files to the notes, with optional journal lines under the turn's heading.
 *
 * @throws when the seat has no store or its run was cancelled, so a reload is never followed by a
 *   note from before it
 */
export function commitNotes(
  context: VoxContext<StrategistParameters>,
  turn: number,
  files: Record<string, string>,
  journal: string[] = []
): void {
  if (!context.store) throw new Error("No game notes are attached to this session.");
  const changes: PathChange[] = Object.entries(files).map(([path, content]) => ({ path, type: "file", content }));
  if (journal.length > 0) {
    const before = readNote(context, journalStorePath);
    const separator = before === "" || before.endsWith("\n") ? "" : "\n";
    const after = `${before}${separator}${journal.join("\n")}\n`;
    changes.push({ path: journalStorePath, type: "file", content: stampJournal(before, after, turn) });
  }
  context.store.commit({ kind: "notes", turn, author: context.currentAgentName ?? "host", changes, signal: context.activeRoot?.abortController.signal });
}

/**
 * The names written as `[[Name]]` in the seat's notes, newest note first, without repeats. The
 * journal is left out, because it is history while the other notes hold plans.
 */
export function noteLinks(context: VoxContext<StrategistParameters>): string[] {
  const store = context.store;
  if (!context.files?.game || !store) return [];
  const notes = [...store.manifest()]
    .filter(([path, entry]) => entry.type === "file" && path.startsWith("game/") && path.endsWith(".md") && path !== journalStorePath)
    .sort(([, a], [, b]) => b.mtime - a.mtime);
  const links = new Map<string, string>();
  for (const [path] of notes) {
    for (const [, inner] of readNote(context, path).slice(0, linkSearchLength).matchAll(/\[\[([^[\]\n|]{1,60})\]\]/g)) {
      const name = inner.trim();
      if (name && !links.has(name.toLowerCase())) links.set(name.toLowerCase(), name);
      if (links.size >= maxLinks) return [...links.values()];
    }
  }
  return [...links.values()];
}

/** Join a text into one line without tabs. */
export function oneLine(text: string | undefined): string {
  return (text ?? "").replace(/\s+/g, " ").trim();
}
