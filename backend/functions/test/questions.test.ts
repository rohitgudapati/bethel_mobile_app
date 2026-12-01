import { strict as assert } from 'node:assert';
import { test } from 'node:test';

import { DraftQuestion, checkBatch, checkQuestion, containsWords, finalVerdict, parseRef, passage, rightIndexes } from '../src/questions';
import { REPORTS_TO_FLAG, pickDaily, questionId, shouldFlagLowScore } from '../src/quiz';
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
  assert.ok(why.some((w) => w.startsWith('right answer “A sword” is not in the quote')));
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
  assert.equal(moved.choices[moved.answer as number], good.choices[good.answer as number]);
  // Across many questions, every position gets used (no pattern left).
  const positions = new Set(Array.from({ length: 40 }, (_, i) => reorder({ ...good, q: `Question ${i}?` }, choiceOrder(`Question ${i}?`, 'store')).answer));
  assert.equal(positions.size, 4);
});

const tf: DraftQuestion = {
  type: 'truefalse',
  q: 'Ruth was one of the women of Moab.',
  choices: ['True', 'False'],
  answer: 0,
  detail: 'Moab',
  ref: 'Ruth 1:4',
  quote: 'they took them wives of the women of Moab',
};

test('true or false: the tested detail must be in the verse when true, and replaced when false', () => {
  assert.deepEqual(checkQuestion(tf, bible, books, []), []);
  const falseOne: DraftQuestion = { ...tf, q: 'Ruth was one of the women of Edom.', answer: 1, detail: 'Edom', real: 'Moab' };
  assert.deepEqual(checkQuestion(falseOne, bible, books, []), []);
  // Marked false, but the detail is really in the verse.
  assert.ok(checkQuestion({ ...tf, answer: 1, real: 'Orpah' }, bible, books, []).includes('false statement: the detail is in the passage after all'));
  // Marked true, but the detail isn't in the quote.
  assert.ok(checkQuestion({ ...falseOne, answer: 0 }, bible, books, []).includes('true statement: the detail is not in the quote'));
  assert.ok(checkQuestion({ ...tf, q: 'Was Ruth from Moab?' }, bible, books, []).includes('a true or false statement must end with “.”'));
  assert.ok(checkQuestion({ ...tf, choices: ['Yes', 'No'] }, bible, books, []).includes('choices must be ["True", "False"]'));
});

const pick: DraftQuestion = {
  type: 'pickall',
  q: 'Which of these were sons of Leah?',
  choices: ['Reuben', 'Joseph', 'Levi', 'Benjamin', 'Judah'],
  answers: [0, 2, 4],
  ref: 'Genesis 35:23',
  quote: 'The sons of Leah; Reuben, Jacob’s firstborn, and Simeon, and Levi, and Judah',
};

test('pick all: every right choice is in the quote and no wrong one is', () => {
  assert.deepEqual(checkQuestion(pick, bible, books, []), []);
  assert.ok(checkQuestion({ ...pick, answers: [0, 1] }, bible, books, []).some((w) => w.startsWith('right answer “Joseph”')));
  assert.ok(checkQuestion({ ...pick, answers: [0, 2] }, bible, books, []).some((w) => w.startsWith('wrong choice “Judah”')));
  assert.ok(checkQuestion({ ...pick, answers: [0] }, bible, books, []).includes('answers must list 2 or 3 different right choices'));
  assert.ok(checkQuestion({ ...pick, choices: pick.choices.slice(0, 3), answers: [0, 2] }, bible, books, []).includes('needs 4 or 5 choices'));
});

test('pick all: the checker must tick exactly the same set; stored as a bitmask that moves with the shuffle', () => {
  const ok = { ok: true, why: [] };
  assert.ok(finalVerdict(pick, ok, { index: 0, picks: [4, 0, 2], sure: true, ambiguous: false }).keep);
  assert.ok(!finalVerdict(pick, ok, { index: 0, picks: [0, 2], sure: true, ambiguous: false }).keep);
  const order = choiceOrder(pick.q, 'store', 5, 'pickall');
  const stored = reorder(pick, order);
  assert.equal(stored.answers, undefined);
  assert.deepEqual(rightIndexes(stored).map((i) => stored.choices[i]).sort(), ['Judah', 'Levi', 'Reuben']);
  // True or false keeps True first.
  assert.deepEqual(choiceOrder(tf.q, 'blind', 2, 'truefalse'), [0, 1]);
});

test('daily pick: one true or false and one pick all when the bank has them', () => {
  const bank = [
    ...Array.from({ length: 20 }, (_, i) => ({ id: `o${i}`, level: 'hard', type: 'one' })),
    ...Array.from({ length: 5 }, (_, i) => ({ id: `t${i}`, level: 'hard', type: 'truefalse' })),
    ...Array.from({ length: 5 }, (_, i) => ({ id: `p${i}`, level: 'hard', type: 'pickall' })),
  ];
  const ids = pickDaily(bank, '2026-12-01');
  assert.equal(ids.length, 5);
  assert.equal(ids.filter((i) => i.startsWith('t')).length, 1);
  assert.equal(ids.filter((i) => i.startsWith('p')).length, 1);
  assert.deepEqual(pickDaily(bank, '2026-12-01'), ids);
  // Old questions have no type: they count as one-answer questions.
  assert.equal(pickDaily([{ id: 'a' }, { id: 'b' }], '2026-12-01').length, 2);
});

import { methodLabel, monthlyDay, nextMonthlyDate, resumeDate, validateGift } from '../src/giving';

test('giving: amounts, funds and monthly', () => {
  assert.deepEqual(validateGift({ amountCents: 10000, fund: 'Tithe', monthly: true }), { amountCents: 10000, fund: 'Tithe', monthly: true });
  assert.equal(validateGift({ amountCents: 2500, fund: 'Missions' }).monthly, false);
  assert.throws(() => validateGift({ amountCents: 50, fund: 'Tithe' }), /smallest/);
  assert.throws(() => validateGift({ amountCents: 1_000_001, fund: 'Tithe' }), /largest/);
  assert.throws(() => validateGift({ amountCents: 10.5, fund: 'Tithe' }), /whole/);
  assert.throws(() => validateGift({ amountCents: 1000, fund: 'Coffee' }), /fund/);
});

test('giving: monthly dates repeat on the same day, the 29th–31st become the 28th', () => {
  assert.equal(monthlyDay('2026-11-30'), 28);
  assert.equal(monthlyDay('2026-11-05'), 5);
  assert.equal(nextMonthlyDate('2026-11-30', 28), '2026-12-28');
  assert.equal(nextMonthlyDate('2026-12-05', 5), '2027-01-05');
  assert.equal(resumeDate('2026-12-03', 5), '2026-12-05');
  assert.equal(resumeDate('2026-12-10', 5), '2027-01-05');
});

test('giving: how it was paid', () => {
  assert.equal(methodLabel({ type: 'card', card: { brand: 'visa', last4: '4242', wallet: null } }), 'Visa ending 4242');
  assert.equal(methodLabel({ type: 'card', card: { brand: 'visa', last4: '4242', wallet: { type: 'apple_pay' } } }), 'Apple Pay');
  assert.equal(methodLabel({ type: 'us_bank_account' }), 'Bank account');
  assert.equal(methodLabel(null), 'Card');
});
