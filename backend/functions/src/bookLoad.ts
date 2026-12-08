/**
 * What loading a song book file would change, worked out before anything is written
 * (tools/loadBook.ts). Songs are matched by their id, `<bookId>-<number>`, so a song keeps its id,
 * and members keep it in their favourites, when the book is loaded again.
 */
export type SongDoc = Record<string, unknown> & { number: number; title: string };

/** The fields a book file sets; everything else on a song (picture, chords, audio, trend) is kept. */
export const FILE_FIELDS = ['title', 'altTitle', 'reference', 'referenceTelugu', 'lyricist', 'lyrics'] as const;

export interface BookPlan {
  create: [string, SongDoc][];
  update: [string, Partial<SongDoc>][];
  same: string[];
  /** Songs in the database that the file doesn't have (kept unless asked to remove them). */
  missing: [string, string][];
}

export function planBook(bookId: string, existing: Map<string, Record<string, unknown>>, docs: SongDoc[]): BookPlan {
  const plan: BookPlan = { create: [], update: [], same: [], missing: [] };
  const seen = new Set<string>();
  for (const d of docs) {
    const id = `${bookId}-${d.number}`;
    seen.add(id);
    const cur = existing.get(id);
    if (!cur) {
      plan.create.push([id, d]);
      continue;
    }
    const changed: Partial<SongDoc> = {};
    for (const f of FILE_FIELDS) {
      if (JSON.stringify(cur[f] ?? null) !== JSON.stringify(d[f] ?? null)) (changed as Record<string, unknown>)[f] = d[f];
    }
    if (Object.keys(changed).length) plan.update.push([id, changed]);
    else plan.same.push(id);
  }
  for (const [id, cur] of existing) {
    if (!seen.has(id)) plan.missing.push([id, String(cur.title ?? '')]);
  }
  return plan;
}
