/**
 * Trivia questions uploaded by the church (Church admin › Uploads › Trivia questions).
 *
 * The web admin reads the file (Word, PDF, text, JSON or XML) into questions and checks each
 * Bible reference against the Bible in the app; this checks everything again on the server,
 * plus repeats against the bank and inside the file. A question with any problem is left out
 * and listed with its line; nothing is half-saved. Uploaded questions use these checks only
 * (no blind check): the church is responsible for what it uploads.
 */
import { maskOf } from './questions';
import { Level, normalize, questionId, similarity } from './quiz';

export interface UploadedQuestion {
  level?: unknown;
  type?: unknown;
  q?: unknown;
  choices?: unknown;
  /** Indexes of the right choices. */
  right?: unknown;
  ref?: unknown;
  /** Where it starts in the file, for the report. */
  line?: unknown;
}

export interface CheckedUpload {
  index: number;
  line: number | null;
  q: string;
  ok: boolean;
  duplicate: boolean;
  why: string[];
  /** The bank document, when ok. */
  doc?: { q: string; type: 'one' | 'truefalse' | 'pickall'; level: Level; choices: string[]; answer: number; ref: string };
}

const LEVELS = ['easy', 'medium', 'hard'];
const TYPES = ['one', 'truefalse', 'pickall'];
/** As close as this to a question already in the bank (or earlier in the file) counts as the same. */
export const NEAR_SAME = 0.8;

export function checkUploads(items: UploadedQuestion[], bank: { id: string; q: string }[]): CheckedUpload[] {
  const seen = [...bank];
  return items.map((u, index) => {
    const why: string[] = [];
    const level = typeof u.level === 'string' ? u.level.trim().toLowerCase() : '';
    const type = typeof u.type === 'string' ? u.type.trim().toLowerCase() : 'one';
    const q = typeof u.q === 'string' ? u.q.trim().replace(/\s+/g, ' ') : '';
    const ref = typeof u.ref === 'string' ? u.ref.trim() : '';
    let choices = Array.isArray(u.choices) ? u.choices.map((c) => (typeof c === 'string' ? c.trim() : '')) : [];
    const right = Array.isArray(u.right) ? [...new Set(u.right.filter((i): i is number => Number.isInteger(i)))] : [];
    const line = Number.isInteger(u.line) ? (u.line as number) : null;

    if (!LEVELS.includes(level)) why.push('Level must be Easy, Medium or Hard');
    if (!TYPES.includes(type)) why.push('Type must be One, True or false, or Pick all');
    if (!q) why.push('No question');
    else if (q.length > 220) why.push('Question is too long (220 letters at most)');
    if (!ref) why.push('Add a Bible reference');

    if (type === 'truefalse') {
      if (choices.length === 0) choices = ['True', 'False'];
      if (choices.length !== 2 || !/^true$/i.test(choices[0]) || !/^false$/i.test(choices[1])) why.push('True or false needs the two answers True and False');
      else choices = ['True', 'False'];
      if (right.length !== 1) why.push(right.length ? 'Mark only one answer right' : 'Mark the right answer');
    } else if (type === 'pickall') {
      if (choices.length < 4 || choices.length > 5) why.push('Pick all needs 4 or 5 answers');
      else if (right.length < 2 || right.length > 3) why.push('Pick all needs 2–3 right of 4–5');
    } else if (TYPES.includes(type)) {
      if (choices.length < 3 || choices.length > 5) why.push('One answer needs 3 to 5 answers');
      else if (right.length !== 1) why.push(right.length ? `${right.length} answers marked right` : 'Mark the right answer');
    }
    if (choices.some((c) => !c)) why.push('An answer is empty');
    if (choices.some((c) => c.length > 70)) why.push('An answer is too long (70 letters at most)');
    if (new Set(choices.map(normalize)).size !== choices.length) why.push('Two answers are the same');
    if (right.some((i) => i < 0 || i >= choices.length)) why.push('A right answer is not one of the answers');

    let duplicate = false;
    if (q) {
      const id = questionId(q);
      const same = seen.find((e) => e.id === id || similarity(e.q, q) >= NEAR_SAME);
      if (same) {
        duplicate = true;
        why.push(`Already in the questions: “${same.q}”`);
      }
    }
    const ok = why.length === 0;
    if (ok) seen.push({ id: questionId(q), q });
    return {
      index,
      line,
      q,
      ok,
      duplicate,
      why,
      ...(ok
        ? {
            doc: {
              q,
              type: type as 'one' | 'truefalse' | 'pickall',
              level: level as Level,
              choices,
              answer: type === 'pickall' ? maskOf(right) : right[0],
              ref,
            },
          }
        : {}),
    };
  });
}
