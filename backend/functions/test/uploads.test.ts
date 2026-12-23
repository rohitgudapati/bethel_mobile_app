import { strict as assert } from 'node:assert';
import { test } from 'node:test';

import { checkUploads } from '../src/questionUpload';
import { questionId } from '../src/quiz';
import { stockAlertStep, stockMessage } from '../src/stock';

const one = { level: 'Easy', type: 'one', q: 'Who built the ark?', choices: ['Moses', 'Noah', 'Abraham', 'Jonah'], right: [1], ref: 'Genesis 6:14', line: 1 };

test('a good one-answer question becomes a bank document', () => {
  const [r] = checkUploads([one], []);
  assert.ok(r.ok, r.why.join());
  assert.deepEqual(r.doc, { q: 'Who built the ark?', type: 'one', level: 'easy', choices: ['Moses', 'Noah', 'Abraham', 'Jonah'], answer: 1, ref: 'Genesis 6:14' });
});

test('true or false and pick all', () => {
  const [tf, pa] = checkUploads(
    [
      { level: 'medium', type: 'truefalse', q: 'Noah had three sons.', choices: ['true', 'FALSE'], right: [0], ref: 'Genesis 6:10' },
      { level: 'hard', type: 'pickall', q: 'Which were sons of Noah?', choices: ['Shem', 'Ham', 'Japheth', 'Abel'], right: [0, 1, 2], ref: 'Genesis 6:10' },
    ],
    [],
  );
  assert.ok(tf.ok, tf.why.join());
  assert.deepEqual(tf.doc!.choices, ['True', 'False']);
  assert.ok(pa.ok, pa.why.join());
  assert.equal(pa.doc!.answer, 0b0111);
});

test('problems are listed and nothing about them is saved', () => {
  const rs = checkUploads(
    [
      { ...one, q: 'Q 7?', right: [0, 1] },
      { ...one, q: 'Q 31?', type: 'pickall', right: [0] },
      { ...one, q: 'Q 46?', level: 'super' },
      { ...one, q: 'Q 50?', ref: '' },
      { ...one, q: 'Q 51?', choices: ['A', 'a', 'B', 'C'] },
    ],
    [],
  );
  assert.deepEqual(rs.map((r) => r.ok), [false, false, false, false, false]);
  assert.match(rs[0].why[0], /2 answers marked right/);
  assert.match(rs[1].why[0], /2–3 right of 4–5/);
  assert.match(rs[2].why[0], /Level/);
  assert.match(rs[3].why[0], /reference/);
  assert.match(rs[4].why[0], /same/);
  assert.ok(rs.every((r) => !r.doc));
});

test('repeats: against the bank and earlier in the file', () => {
  const rs = checkUploads([one, { ...one, q: 'Who built the ark' }, { ...one, q: 'Who led Israel out of Egypt?' }], [
    { id: questionId('Who built the temple?'), q: 'Who built the temple?' },
  ]);
  assert.deepEqual(rs.map((r) => r.duplicate), [false, true, false]);
  const bank = checkUploads([one], [{ id: questionId('Who built the ark?'), q: 'Who built the ark?' }]);
  assert.ok(bank[0].duplicate);
});

test('stock alerts: one push at 30 days, one more at 14, cleared above 30', () => {
  assert.deepEqual(stockAlertStep(45, undefined), { step: null, notify: false });
  assert.deepEqual(stockAlertStep(30, undefined), { step: 30, notify: true });
  assert.deepEqual(stockAlertStep(25, 30), { step: 30, notify: false });
  assert.deepEqual(stockAlertStep(14, 30), { step: 14, notify: true });
  assert.deepEqual(stockAlertStep(3, 14), { step: 14, notify: false });
  assert.match(stockMessage('trivia', 14).body, /About 14 days of trivia questions left/);
  assert.match(stockMessage('verses', 0).body, /repeat/);
});
