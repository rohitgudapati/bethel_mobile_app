/**
 * Automatic checks for new trivia questions. Nobody reviews the questions by hand, so every
 * question must prove itself against the KJV text before it can go into the bank:
 *
 *   1. The reference exists in the KJV bundled with the app.
 *   2. `quote` is copied word for word from that passage.
 *   3. The right answer appears, word for word, inside the quote.
 *   4. No wrong choice appears inside the quote (so the verse can't support two answers).
 *   5. Four different, sensible choices; no "all of the above"; a real question.
 *
 * Three kinds of question (`type`):
 *   - 'one' (default): 4 choices, one right (`answer` = its index).
 *   - 'truefalse': a statement ending in "."; choices exactly ["True", "False"]; `answer` 0 = true,
 *     1 = false. `detail` is the word(s) in the statement being tested. True: the detail is in
 *     the quote. False: the detail is nowhere in the passage, and `real` (the right detail) is.
 *   - 'pickall': 4 or 5 choices, 2 or 3 right (`answers` = their indexes). Every right choice is
 *     in the quote and no wrong one is. Stored with `answer` = a bitmask of the right choices.
 *   6. Not the same as (or a near copy of) a question already in the bank or the batch, and
 *      not a second question on the same verse with the same answer (a reworded copy).
 *
 * A question that fails any check is thrown away, never fixed. Two more checks run after
 * these, by a separate checker that never sees the answer (see tools/checkQuestions.ts).
 */
import { normalize, questionId, similarity } from './quiz';

/** A question as written in a batch file (backend/questions/batch-NNN.json). */
export type QuestionType = 'one' | 'truefalse' | 'pickall';

export interface DraftQuestion {
  /** Missing means 'one'. */
  type?: QuestionType;
  q: string;
  choices: string[];
  /** Index of the right choice ('one', 'truefalse'); a bitmask of the right choices once a 'pickall' is stored. */
  answer?: number;
  /** 'pickall' as written: indexes of the right choices. */
  answers?: number[];
  /** 'truefalse': the word(s) of the statement being tested. */
  detail?: string;
  /** 'truefalse' when false: the right detail, word for word in the quote. */
  real?: string;
  /** One passage, e.g. "Judges 4:21" or "Acts 9:36-37" (at most 3 verses). */
  ref: string;
  /** Words copied exactly from the passage that contain the right answer. */
  quote: string;
  level?: 'easy' | 'medium' | 'hard';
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

/** The kind of a question ('one' when not given). */
export function typeOf(d: { type?: string }): QuestionType {
  return d.type === 'truefalse' || d.type === 'pickall' ? d.type : 'one';
}

/** Indexes of the right choices: from `answers` as written, or from a stored bitmask. */
export function rightIndexes(d: DraftQuestion): number[] {
  if (typeOf(d) !== 'pickall') return Number.isInteger(d.answer) ? [d.answer as number] : [];
  if (Array.isArray(d.answers)) return [...d.answers].sort((a, b) => a - b);
  const out: number[] = [];
  for (let i = 0; i < d.choices.length; i++) if (((d.answer ?? 0) >> i) & 1) out.push(i);
  return out;
}

/** Bitmask of choice indexes (a pick-all answer as the app sends and the server stores it). */
export function maskOf(indexes: number[]): number {
  return indexes.reduce((m, i) => m | (1 << i), 0);
}

/** The right answer as text, for the same-verse-same-answer check. */
export function answerText(d: DraftQuestion): string {
  if (typeOf(d) === 'truefalse') return `${d.answer === 0 ? 'true' : 'false'}: ${d.detail ?? ''}`;
  return rightIndexes(d).map((i) => d.choices[i] ?? '').sort().join(' + ');
}

/** Every reason a draft question fails the automatic checks (empty: it passes). */
export function checkQuestion(
  d: DraftQuestion,
  bible: Bible,
  books: string[],
  existing: Known[],
): string[] {
  const why: string[] = [];
  const type = typeOf(d);
  if (d.type !== undefined && d.type !== type) why.push(`unknown type: ${d.type}`);
  if (typeof d.q !== 'string' || !d.q.trim()) why.push('no question');
  else if (type === 'truefalse' ? !d.q.trim().endsWith('.') : !d.q.trim().endsWith('?'))
    why.push(type === 'truefalse' ? 'a true or false statement must end with “.”' : 'not a question');
  else if (d.q.length > 220) why.push('question too long');
  const n = type === 'truefalse' ? [2] : type === 'pickall' ? [4, 5] : [4];
  if (!Array.isArray(d.choices) || !n.includes(d.choices.length)) {
    why.push(`needs ${n.join(' or ')} choices`);
    return why;
  }
  if (type === 'truefalse' && (d.choices[0] !== 'True' || d.choices[1] !== 'False')) why.push('choices must be ["True", "False"]');
  if (d.choices.some((c) => typeof c !== 'string' || !c.trim())) why.push('empty choice');
  if (d.choices.some((c) => c.length > 70)) why.push('choice too long');
  if (new Set(d.choices.map((c) => normalize(c))).size !== d.choices.length) why.push('two choices are the same');
  if (d.choices.some((c) => VAGUE.test(c))) why.push('“all/none of the above” choice');

  let right: number[];
  if (type === 'pickall') {
    const a = d.answers;
    if (!Array.isArray(a) || a.length < 2 || a.length > 3 || new Set(a).size !== a.length || a.some((i) => !Number.isInteger(i) || i < 0 || i >= d.choices.length)) {
      why.push('answers must list 2 or 3 different right choices');
      return why;
    }
    right = a;
  } else {
    if (!Number.isInteger(d.answer) || (d.answer as number) < 0 || (d.answer as number) >= d.choices.length) {
      why.push(`answer must be 0–${d.choices.length - 1}`);
      return why;
    }
    right = [d.answer as number];
  }

  const r = parseRef(d.ref ?? '', books);
  if (!r) why.push(`reference not understood: ${d.ref}`);
  else if (r.to - r.from > 2) why.push('more than 3 verses');
  const text = passage(bible, books, d.ref ?? '');
  if (r && text == null) why.push(`not in the KJV: ${d.ref}`);
  if (text != null) {
    if (!d.quote || !containsWords(text, d.quote)) why.push('quote is not word for word from the passage');
    else if (type === 'truefalse') {
      const detail = d.detail ?? '';
      if (!detail.trim() || !containsWords(d.q ?? '', detail)) why.push('detail is not in the statement');
      else if (d.answer === 0) {
        if (!containsWords(d.quote, detail)) why.push('true statement: the detail is not in the quote');
      } else {
        if (containsWords(text, detail)) why.push('false statement: the detail is in the passage after all');
        if (!d.real?.trim() || !containsWords(d.quote, d.real)) why.push('false statement: the real detail is not in the quote');
        else if (containsWords(d.q ?? '', d.real)) why.push('false statement: the real detail is also in the statement');
      }
    } else {
      for (const i of right) if (!containsWords(d.quote, d.choices[i])) why.push(`right answer “${d.choices[i]}” is not in the quote`);
      d.choices.forEach((c, i) => {
        if (!right.includes(i) && containsWords(d.quote, c)) why.push(`wrong choice “${c}” is also in the quote`);
      });
    }
  }
  const id = questionId(d.q ?? '');
  const key = verseKey(d.ref, books);
  const answer = normalize(answerText(d));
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
    if (!why.length) seen.push({ id, q: d.q, ref: d.ref, answerText: answerText(d) });
    return { index, id, ok: why.length === 0, why };
  });
}

/** The independent checker's verdict on one question (it never saw the answer). */
export interface Reanswer {
  index: number;
  /** The choice it picked from the question, the choices and the passage alone ('one', 'truefalse'). */
  pick?: number;
  /** 'pickall': every choice it ticked. */
  picks?: number[];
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
    const want = rightIndexes(draft);
    const got = typeOf(draft) === 'pickall' ? [...(re.picks ?? [])].sort((a, b) => a - b) : re.pick === undefined ? [] : [re.pick];
    if (got.join(',') !== want.join(','))
      why.push(`independent check picked ${got.map((i) => `“${draft.choices[i] ?? i}”`).join(' + ') || 'nothing'}`);
    if (!re.sure) why.push('independent check was not sure');
    if (re.ambiguous) why.push(`independent check: could have two answers${re.note ? ` (${re.note})` : ''}`);
  }
  return { keep: why.length === 0, why };
}
