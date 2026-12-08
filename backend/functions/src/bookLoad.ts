/**
 * What loading a song book file would change, worked out before anything is written
 * (tools/loadBook.ts and Admin › Songs › Update from a file). Songs are matched by their id,
 * `<bookId>-<number>`, so a song keeps its id, and members keep it in their favourites.
 *
 *   update   new songs are added and changed ones fixed; only details the file has change, and
 *            songs the file doesn't have stay.
 *   replace  the book becomes exactly the file: every detail comes from it, and songs it
 *            doesn't have are removed (unless kept).
 */
export type SongDoc = Record<string, unknown> & { number: number; title: string };
export type BookMode = 'update' | 'replace';

/** The fields a book file sets; everything else on a song (picture, chords, audio, trend) is kept. */
export const FILE_FIELDS = ['title', 'altTitle', 'reference', 'referenceTelugu', 'lyricist', 'lyrics'] as const;

export interface BookPlan {
  create: [string, SongDoc][];
  update: [string, Partial<SongDoc>][];
  same: string[];
  /** Songs in the database that the file doesn't have: kept in update, removed in replace. */
  missing: [string, string][];
  /** Updates whose title looks like a different song (the file may be renumbered). */
  check: [string, string][];
}

const empty = (v: unknown) =>
  v === undefined || v === null || v === '' || (typeof v === 'object' && !Array.isArray(v) && Object.keys(v as object).length === 0);

const words = (s: unknown) =>
  new Set(
    String(s ?? '')
      .toLowerCase()
      .normalize('NFKD')
      .replace(/[^\p{L}\p{N}\s]/gu, ' ')
      .split(/\s+/)
      .filter((w) => w.length > 1),
  );

/** How alike two titles are: shared words over the shorter title's words (0–1). */
export function titleLikeness(a: unknown, b: unknown): number {
  const x = words(a);
  const y = words(b);
  if (!x.size || !y.size) return 1;
  let shared = 0;
  for (const w of x) if (y.has(w)) shared++;
  return shared / Math.min(x.size, y.size);
}

const firstLine = (lyrics: unknown) =>
  Object.values((lyrics ?? {}) as Record<string, string>)
    .map((t) => String(t).split('\n')[0].trim().toLowerCase())
    .filter(Boolean);

/** A different song at the same number: neither title nor first line is alike. */
export function looksDifferent(cur: Record<string, unknown>, d: SongDoc): boolean {
  const titles = [cur.title, cur.altTitle].filter((t) => !empty(t));
  const newTitles = [d.title, d.altTitle].filter((t) => !empty(t));
  if (!titles.length || !newTitles.length) return false;
  const alike = titles.some((a) => newTitles.some((b) => titleLikeness(a, b) >= 0.5));
  if (alike) return false;
  const oldFirst = firstLine(cur.lyrics);
  const newFirst = firstLine(d.lyrics);
  return !oldFirst.some((l) => newFirst.some((m) => titleLikeness(l, m) >= 0.5));
}

export function planBook(bookId: string, existing: Map<string, Record<string, unknown>>, docs: SongDoc[], mode: BookMode = 'update'): BookPlan {
  const plan: BookPlan = { create: [], update: [], same: [], missing: [], check: [] };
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
      let next = d[f];
      if (mode === 'update') {
        if (empty(next)) continue;
        if (f === 'lyrics') next = { ...((cur.lyrics ?? {}) as object), ...(next as object) };
      }
      if (JSON.stringify(cur[f] ?? null) !== JSON.stringify(next ?? null)) (changed as Record<string, unknown>)[f] = next;
    }
    if (Object.keys(changed).length) {
      plan.update.push([id, changed]);
      if (looksDifferent(cur, d)) plan.check.push([id, String(cur.title ?? '')]);
    } else {
      plan.same.push(id);
    }
  }
  for (const [id, cur] of existing) {
    if (!seen.has(id)) plan.missing.push([id, String(cur.title ?? '')]);
  }
  return plan;
}
