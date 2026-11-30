/**
 * Checks a batch of new trivia questions in two steps. Nothing goes into the bank unless it
 * passes both.
 *
 * Step 1, the code checks (see src/questions.ts):
 *   npm run check-questions -- ../questions/batch-001.json
 *   → ../questions/checks/batch-001.code.json   every question with pass/fail and why
 *   → ../questions/checks/batch-001.blind.json  the passing ones WITHOUT the answer: the
 *     question, the 4 choices and the passage text, for the independent checker
 *
 * Step 2, after the independent checker has answered the blind file into
 * ../questions/checks/batch-001.reanswer.json ([{index, pick, sure, ambiguous, note}]):
 *   npm run check-questions -- ../questions/batch-001.json --final
 *   → ../questions/accepted/batch-001.json  only the questions that passed everything
 *   → ../questions/checks/batch-001.report.md  counts and every rejection with its reason
 *
 * Later batches are compared with every accepted batch and the questions the app ships with.
 */
import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { basename, dirname, join, resolve } from 'node:path';
import { gunzipSync } from 'node:zlib';

import { Bible, DraftQuestion, Known, Reanswer, checkBatch, finalVerdict, passage } from '../questions';
import { questionId, seedQuestions } from '../quiz';

/** The app's folder (where pubspec.yaml is), found by walking up from here. */
function findRepo(): string {
  let dir = __dirname;
  while (!existsSync(join(dir, 'pubspec.yaml'))) {
    const up = dirname(dir);
    if (up === dir) throw new Error('Could not find the app folder (pubspec.yaml)');
    dir = up;
  }
  return dir;
}
const repo = findRepo();

export function loadBible(): { bible: Bible; books: string[] } {
  const bible = JSON.parse(gunzipSync(readFileSync(join(repo, 'assets/bible/kjv.json.gz'))).toString('utf8')) as Bible;
  const books = [...readFileSync(join(repo, 'lib/bible/books.dart'), 'utf8').matchAll(/BibleBook\(\d+, '([^']*)'/g)].map((m) => m[1]);
  if (books.length !== 66 || bible.length !== 66) throw new Error('Could not read the bundled KJV');
  return { bible, books };
}

/**
 * A repeatable shuffle of the 4 choices: the order a question's choices are shown in, as
 * indexes into the written order. Seeded by the question text and a purpose, so the blind
 * checker and the stored question get different orders, and reruns give the same result.
 * Writers tend to put right answers in a pattern (0,1,2,3,…); shuffling means neither the
 * blind checker nor a player can learn anything from the position.
 */
export function choiceOrder(q: string, purpose: 'blind' | 'store'): number[] {
  const order = [0, 1, 2, 3];
  const h = createHash('sha256').update(`${purpose}:${q}`).digest();
  for (let i = 3; i > 0; i--) {
    const j = h[i] % (i + 1);
    [order[i], order[j]] = [order[j], order[i]];
  }
  return order;
}

/** The question with its choices in [order], and the answer moved with them. */
export function reorder(d: DraftQuestion, order: number[]): DraftQuestion {
  return {
    ...d,
    choices: order.map((i) => d.choices[i]) as DraftQuestion['choices'],
    answer: order.indexOf(d.answer),
  };
}

/** Questions already accepted (other batches) plus the ones the app ships with. */
export function knownQuestions(acceptedDir: string, except: string): Known[] {
  const out: Known[] = seedQuestions().map((q) => ({ id: q.id, q: q.q }));
  if (existsSync(acceptedDir)) {
    for (const f of readdirSync(acceptedDir).filter((f) => f.endsWith('.json') && f !== except)) {
      for (const q of JSON.parse(readFileSync(join(acceptedDir, f), 'utf8')) as DraftQuestion[]) out.push({ id: questionId(q.q), q: q.q, ref: q.ref, answerText: q.choices[q.answer] });
    }
  }
  return out;
}

function main() {
  const file = resolve(process.argv[2] ?? '');
  if (!file.endsWith('.json') || !existsSync(file)) throw new Error('Usage: check-questions <batch.json> [--final]');
  const final = process.argv.includes('--final');
  const name = basename(file, '.json');
  const root = dirname(file);
  const checks = join(root, 'checks');
  const accepted = join(root, 'accepted');
  mkdirSync(checks, { recursive: true });
  mkdirSync(accepted, { recursive: true });

  const drafts = JSON.parse(readFileSync(file, 'utf8')) as DraftQuestion[];
  const { bible, books } = loadBible();
  const code = checkBatch(drafts, bible, books, knownQuestions(accepted, `${name}.json`));
  writeFileSync(join(checks, `${name}.code.json`), JSON.stringify(code, null, 1));
  const passed = code.filter((c) => c.ok);

  if (!final) {
    // The blind checker sees the choices shuffled (see choiceOrder); --final maps its pick back.
    const blind = passed.map((c) => ({
      index: c.index,
      q: drafts[c.index].q,
      choices: choiceOrder(drafts[c.index].q, 'blind').map((i) => drafts[c.index].choices[i]),
      ref: drafts[c.index].ref,
      passage: passage(bible, books, drafts[c.index].ref),
    }));
    writeFileSync(join(checks, `${name}.blind.json`), JSON.stringify(blind, null, 1));
    console.log(`${name}: ${drafts.length} written, ${passed.length} passed the code checks, ${drafts.length - passed.length} thrown away.`);
    for (const c of code.filter((c) => !c.ok)) console.log(`  #${c.index}: ${c.why.join('; ')}`);
    console.log(`Next: the independent checker answers checks/${name}.blind.json into checks/${name}.reanswer.json, then run with --final.`);
    return;
  }

  const reFile = join(checks, `${name}.reanswer.json`);
  if (!existsSync(reFile)) throw new Error(`Missing ${reFile}`);
  // The checker picked from the shuffled order it was shown: map each pick back to the written order.
  const re = new Map(
    (JSON.parse(readFileSync(reFile, 'utf8')) as Reanswer[]).map((r) => [
      r.index,
      { ...r, pick: choiceOrder(drafts[r.index].q, 'blind')[r.pick] ?? -1 },
    ]),
  );
  const verdicts = drafts.map((d, i) => ({ i, ...finalVerdict(d, code[i], code[i].ok ? re.get(i) : { index: i, pick: d.answer, sure: true, ambiguous: false }) }));
  // Stored with the choices shuffled once more, so players can't learn a position pattern.
  const keep = verdicts
    .filter((v) => v.keep)
    .map((v) => reorder({ ...drafts[v.i], level: drafts[v.i].level ?? 'hard' }, choiceOrder(drafts[v.i].q, 'store')));
  writeFileSync(join(accepted, `${name}.json`), JSON.stringify(keep, null, 1));
  const failedCode = code.filter((c) => !c.ok).length;
  const failedRe = verdicts.filter((v) => !v.keep).length - failedCode;
  const lines = [
    `# ${name}`,
    '',
    `- Written: ${drafts.length}`,
    `- Thrown away by the code checks: ${failedCode}`,
    `- Thrown away by the independent check: ${failedRe}`,
    `- **Accepted: ${keep.length}**`,
    '',
    '## Thrown away',
    '',
    ...verdicts.filter((v) => !v.keep).map((v) => `- #${v.i} “${drafts[v.i].q}” (${drafts[v.i].ref}): ${v.why.join('; ')}`),
  ];
  writeFileSync(join(checks, `${name}.report.md`), lines.join('\n') + '\n');
  console.log(lines.slice(2, 6).join('\n'));
}

if (require.main === module) main();
