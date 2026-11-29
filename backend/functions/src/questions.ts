/**
 * Automatic checks for new trivia questions. Nobody reviews the questions by hand, so every
 * question must prove itself against the KJV text before it can go into the bank:
 *
 *   1. The reference exists in the KJV bundled with the app.
 *   2. `quote` is copied word for word from that passage.
 *   3. The right answer appears, word for word, inside the quote.
 *   4. No wrong choice appears inside the quote (so the verse can't support two answers).
 *   5. Four different, sensible choices; no "all of the above"; a real question.
 *   6. Not the same as (or a near copy of) a question already in the bank or the batch, and
 *      not a second question on the same verse with the same answer (a reworded copy).
 *
 * A question that fails any check is thrown away, never fixed. Two more checks run after
 * these, by a separate checker that never sees the answer (see tools/checkQuestions.ts).
 */
import { normalize, questionId, similarity } from './quiz';

/** A question as written in a batch file (backend/questions/batch-NNN.json). */
export interface DraftQuestion {
  q: string;
  choices: [string, string, string, string];
  /** Index of the right choice (0–3). */
  answer: number;
  /** One passage, e.g. "Judges 4:21" or "Acts 9:36-37" (at most 3 verses). */
  ref: string;
  /** Words copied exactly from the passage that contain the right answer. */
  quote: string;
  level?: 'hard' | 'medium';
}

/** The KJV as bundled in the app: books → chapters → verses. */
export type Bible = string[][][];

/** Parses "1 John 4:8" or "Acts 9:36-37" against the 66 book names; null if it doesn't fit. */
export function parseRef(ref: string, books: string[]): { book: number; chapter: number; from: number; to: number } | null {
  const m = /^\s*((?:[1-3]\s)?[A-Za-z][A-Za-z ]*?)\s+(\d+):(\d+)(?:\s*[-–]\s*(\d+))?\s*$/.exec(ref);
  if (!m) return null;
  const name = m[1] === 'Psalm' ? 'Psalms' : m[1];
  const book = books.indexOf(name);
  if (book < 0) return null;
  const from = Number(m[3]);
  const to = Number(m[4] ?? m[3]);
  return { book, chapter: Number(m[2]), from, to };
}

/** The words of a passage, or null if it isn't in the Bible. */
export function passage(bible: Bible, books: string[], ref: string): string | null {
  const r = parseRef(ref, books);
  if (!r) return null;
  const ch = bible[r.book]?.[r.chapter - 1];
  if (!ch || r.from < 1 || r.to < r.from || r.to > ch.length) return null;
  return ch.slice(r.from - 1, r.to).join(' ');
}

/** True when [part] appears in [whole] as whole words (after normalising both). */
export function containsWords(whole: string, part: string): boolean {
  const w = ` ${normalize(whole)} `;
  const p = normalize(part);
  return p.length > 0 && w.includes(` ${p} `);
}

const VAGUE = /\b(all|none|both|neither) of (the )?(above|these|them)\b/i;

/** A question already known, for the duplicate checks. */
export interface Known {
  id: string;
  q: string;
  /** Its passage and right answer, when known: the same pair again is a reworded copy. */
  ref?: string;
  answerText?: string;
}

/** "Judges 4:21" and "Judges 4:21" → same verse key; ranges count by their first verse. */
function verseKey(ref: string | undefined, books: string[]): string | null {
  const r = parseRef(ref ?? '', books);
  return r ? `${r.book}:${r.chapter}:${r.from}` : null;
}

/** Every reason a draft question fails the automatic checks (empty: it passes). */
export function checkQuestion(
  d: DraftQuestion,
  bible: Bible,
  books: string[],
  existing: Known[],
): string[] {
  const why: string[] = [];
  if (typeof d.q !== 'string' || !d.q.trim().endsWith('?')) why.push('not a question');
  else if (d.q.length > 220) why.push('question too long');
  if (!Array.isArray(d.choices) || d.choices.length !== 4) {
    why.push('needs exactly 4 choices');
    return why;
  }
  if (d.choices.some((c) => typeof c !== 'string' || !c.trim())) why.push('empty choice');
  if (d.choices.some((c) => c.length > 70)) why.push('choice too long');
  if (new Set(d.choices.map((c) => normalize(c))).size !== 4) why.push('two choices are the same');
  if (d.choices.some((c) => VAGUE.test(c))) why.push('“all/none of the above” choice');
  if (!Number.isInteger(d.answer) || d.answer < 0 || d.answer > 3) {
    why.push('answer must be 0–3');
    return why;
  }
  const r = parseRef(d.ref ?? '', books);
  if (!r) why.push(`reference not understood: ${d.ref}`);
  else if (r.to - r.from > 2) why.push('more than 3 verses');
  const text = passage(bible, books, d.ref ?? '');
  if (r && text == null) why.push(`not in the KJV: ${d.ref}`);
  if (text != null) {
    if (!d.quote || !containsWords(text, d.quote)) why.push('quote is not word for word from the passage');
    else {
      if (!containsWords(d.quote, d.choices[d.answer])) why.push('right answer is not in the quote');
      d.choices.forEach((c, i) => {
        if (i !== d.answer && containsWords(d.quote, c)) why.push(`wrong choice “${c}” is also in the quote`);
      });
    }
  }
  const id = questionId(d.q ?? '');
  const key = verseKey(d.ref, books);
  const answer = normalize(d.choices[d.answer] ?? '');
  for (const e of existing) {
    if (e.id === id) {
      why.push('same question already in the bank');
      break;
    }
    if (similarity(e.q, d.q ?? '') >= 0.6) {
      why.push(`too close to an existing question: “${e.q}”`);
      break;
    }
    if (key && e.answerText && verseKey(e.ref, books) === key && normalize(e.answerText) === answer) {
      why.push(`same verse and same answer as: “${e.q}”`);
      break;
    }
  }
  return why;
}

/** Checks a whole batch in order; each passing question is added to what later ones are compared with. */
export function checkBatch(
  drafts: DraftQuestion[],
  bible: Bible,
  books: string[],
  bank: Known[],
): { index: number; id: string; ok: boolean; why: string[] }[] {
  const seen = [...bank];
  return drafts.map((d, index) => {
    const why = checkQuestion(d, bible, books, seen);
    const id = questionId(d.q ?? '');
    if (!why.length) seen.push({ id, q: d.q, ref: d.ref, answerText: d.choices[d.answer] });
    return { index, id, ok: why.length === 0, why };
  });
}

/** The independent checker's verdict on one question (it never saw the answer). */
export interface Reanswer {
  index: number;
  /** The choice it picked from the question, the 4 choices and the passage alone. */
  pick: number;
  /** It is sure, from the passage, that its pick is right. */
  sure: boolean;
  /** Another choice could also be right somewhere in the Bible (e.g. two people with the same name). */
  ambiguous: boolean;
  note?: string;
}

/** Final decision: passes the code checks AND the independent checker agreed, was sure, and saw no second answer. */
export function finalVerdict(
  draft: DraftQuestion,
  code: { ok: boolean; why: string[] },
  re: Reanswer | undefined,
): { keep: boolean; why: string[] } {
  const why = [...code.why];
  if (!re) why.push('independent check missing');
  else {
    if (re.pick !== draft.answer) why.push(`independent check picked “${draft.choices[re.pick] ?? re.pick}”`);
    if (!re.sure) why.push('independent check was not sure');
    if (re.ambiguous) why.push(`independent check: could have two answers${re.note ? ` (${re.note})` : ''}`);
  }
  return { keep: why.length === 0, why };
}
