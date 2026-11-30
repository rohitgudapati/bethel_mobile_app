import { strict as assert } from 'node:assert';
import { test } from 'node:test';

import { DraftQuestion, checkBatch, checkQuestion, containsWords, finalVerdict, parseRef, passage } from '../src/questions';
import { REPORTS_TO_FLAG, questionId, shouldFlagLowScore } from '../src/quiz';
import { choiceOrder, loadBible, reorder } from '../src/tools/checkQuestions';

const { bible, books } = loadBible();

const good: DraftQuestion = {
  q: 'With what did Jael fasten Sisera’s head to the ground?',
  choices: ['A sword', 'A nail of the tent', 'A spear', 'A millstone'],
  answer: 1,
  ref: 'Judges 4:21',
  quote: 'took a nail of the tent',
};

test('references are read against the bundled KJV', () => {
  assert.deepEqual(parseRef('1 John 4:8', books), { book: 61, chapter: 4, from: 8, to: 8 });
  assert.deepEqual(parseRef('Psalm 23:1-3', books), { book: 18, chapter: 23, from: 1, to: 3 });
  assert.equal(parseRef('Hezekiah 1:1', books), null);
  assert.match(passage(bible, books, 'John 11:35') ?? '', /Jesus wept/);
  assert.equal(passage(bible, books, 'Jude 1:99'), null);
});

test('words must match whole words, ignoring case and punctuation', () => {
  assert.ok(containsWords('Then Jael Heber’s wife took a nail of the tent,', 'a nail of the tent'));
  assert.ok(!containsWords('a nail of the tent', 'nail of the tents'));
  assert.ok(!containsWords('Sisera', 'Sis'));
});

test('a well-grounded question passes', () => {
  assert.deepEqual(checkQuestion(good, bible, books, []), []);
});

test('the quote must be copied word for word from the passage', () => {
  const why = checkQuestion({ ...good, quote: 'took a tent peg' }, bible, books, []);
  assert.ok(why.includes('quote is not word for word from the passage'));
});

test('the right answer must be in the quote', () => {
  const why = checkQuestion({ ...good, answer: 0 }, bible, books, []);
  assert.ok(why.includes('right answer is not in the quote'));
});

test('a wrong choice that is also in the quote is rejected', () => {
  const why = checkQuestion({ ...good, quote: 'took a nail of the tent, and took an hammer', choices: ['An hammer', 'A nail of the tent', 'A spear', 'A millstone'] }, bible, books, []);
  assert.ok(why.some((w) => w.startsWith('wrong choice “An hammer”')));
});

test('a reference that is not in the KJV is rejected', () => {
  const why = checkQuestion({ ...good, ref: 'Judges 40:21' }, bible, books, []);
  assert.ok(why.some((w) => w.startsWith('not in the KJV')));
});

test('choices: four, different, no “all of the above”', () => {
  assert.ok(checkQuestion({ ...good, choices: ['A sword', 'A nail of the tent', 'a sword', 'A spear'] }, bible, books, []).includes('two choices are the same'));
  assert.ok(checkQuestion({ ...good, choices: ['A sword', 'A nail of the tent', 'All of the above', 'A spear'] }, bible, books, []).includes('“all/none of the above” choice'));
  assert.ok(checkQuestion({ ...good, answer: 4 }, bible, books, []).includes('answer must be 0–3'));
  assert.ok(checkQuestion({ ...good, q: 'Jael and Sisera' }, bible, books, []).includes('not a question'));
});

test('duplicates and near copies are rejected, inside a batch too', () => {
  assert.ok(checkQuestion(good, bible, books, [{ id: questionId(good.q), q: good.q }]).includes('same question already in the bank'));
  const near = { ...good, q: 'With what did Jael fasten Sisera’s head to the ground, in Judges?' };
  const reworded = { ...good, q: 'What did the wife of Heber use to kill the captain of Jabin’s host?' };
  const results = checkBatch([good, near, reworded], bible, books, []);
  assert.equal(results[0].ok, true);
  assert.equal(results[1].ok, false, 'near copy');
  assert.ok(results[2].why.some((w) => w.startsWith('same verse and same answer')), 'reworded copy: same verse, same answer');
});

test('final verdict: the independent check must agree, be sure, and see only one answer', () => {
  const ok = { ok: true, why: [] };
  assert.equal(finalVerdict(good, ok, { index: 0, pick: 1, sure: true, ambiguous: false }).keep, true);
  assert.equal(finalVerdict(good, ok, { index: 0, pick: 2, sure: true, ambiguous: false }).keep, false);
  assert.equal(finalVerdict(good, ok, { index: 0, pick: 1, sure: false, ambiguous: false }).keep, false);
  assert.equal(finalVerdict(good, ok, { index: 0, pick: 1, sure: true, ambiguous: true }).keep, false);
  assert.equal(finalVerdict(good, ok, undefined).keep, false);
  assert.equal(finalVerdict(good, { ok: false, why: ['x'] }, { index: 0, pick: 1, sure: true, ambiguous: false }).keep, false);
});

test('safety net: 3 reports, or under 5% right after 50 answers', () => {
  assert.equal(REPORTS_TO_FLAG, 3);
  assert.equal(shouldFlagLowScore(49, 0), false);
  assert.equal(shouldFlagLowScore(50, 2), true);
  assert.equal(shouldFlagLowScore(50, 3), false);
  assert.equal(shouldFlagLowScore(200, 30), false);
});

test('choices are shuffled repeatably, and the answer moves with them', () => {
  const a = choiceOrder(good.q, 'blind');
  assert.deepEqual([...a].sort(), [0, 1, 2, 3]);
  assert.deepEqual(choiceOrder(good.q, 'blind'), a, 'same order every run');
  const moved = reorder(good, choiceOrder(good.q, 'store'));
  assert.equal(moved.choices[moved.answer], good.choices[good.answer]);
  // Across many questions, every position gets used (no pattern left).
  const positions = new Set(Array.from({ length: 40 }, (_, i) => reorder({ ...good, q: `Question ${i}?` }, choiceOrder(`Question ${i}?`, 'store')).answer));
  assert.equal(positions.size, 4);
});
