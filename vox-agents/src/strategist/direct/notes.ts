/**
 * @module strategist/direct/notes
 *
 * Reads the seat's game notes.
 */

import type { VoxContext } from "../../agents/runtime/vox-context.js";
import { journalStorePath } from "../../agents/workspace/journal.js";
import type { StrategistParameters } from "../strategy-parameters.js";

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
