import { strict as assert } from 'node:assert';
import { test } from 'node:test';

process.env.GCLOUD_PROJECT ??= 'demo-bethel';
// eslint-disable-next-line @typescript-eslint/no-require-imports
const fns = require('../src/index');
import { Timestamp, getFirestore } from 'firebase-admin/firestore';

const member = (uid: string, name = 'Ann') => ({ uid, token: { name, firebase: { sign_in_provider: 'password' } } });
const answer = (uid: string, date: string, index: number, choice: number) => fns.answerQuiz.run({ data: { date, index, choice }, auth: member(uid), rawRequest: { headers: {} } });

/** A day of three questions, open now: one answer, true/false, pick all (choices 0 and 2: 0b0101). */
async function openDay(date: string) {
  const db = getFirestore();
  const now = Date.now();
  await db.doc(`quiz/${date}`).set({
    date,
    count: 3,
    opensAt: Timestamp.fromMillis(now - 3_600_000),
    closesAt: Timestamp.fromMillis(now + 3_600_000),
  });
  await db.doc(`quizKeys/${date}`).set({ ids: ['qa', 'qb', 'qc'], answers: [2, 1, 0b0101], refs: ['Genesis 1:1', 'John 11:35', 'Acts 2:1'] });
}

test('answerQuiz checks, scores and replies in one go; the trigger leaves its answers alone', async () => {
  const db = getFirestore();
  const date = '2031-03-04'; // a Tuesday
  await openDay(date);
  await db.doc('quizStreaks/ann').set({ last: '2031-03-03', streak: 6 }); // played yesterday
  await db.doc(`quizStats/${date}`).set({ answered: { 0: 3 }, right: { 0: 1 } });

  const r0 = await answer('ann', date, 0, 2);
  assert.equal(r0.correct, true);
  assert.equal(r0.answer, 2);
  assert.equal(r0.ref, 'Genesis 1:1');
  assert.equal(r0.points, 10);
  assert.deepEqual(r0.stats, { answered: 4, right: 2, rightPercent: 50 });

  // A second answer to the same question is refused, and carries the first result.
  await assert.rejects(answer('ann', date, 0, 1), (e: { code: string; details: { correct: boolean; points: number } }) => {
    assert.equal(e.code, 'already-exists');
    assert.equal(e.details.correct, true);
    assert.equal(e.details.points, 10);
    return true;
  });

  const r1 = await answer('ann', date, 1, 0); // wrong
  assert.equal(r1.correct, false);
  assert.equal(r1.answer, 1);
  assert.equal(r1.points, 0);

  // Pick all: only the exact set is right. The last question adds the streak bonus (7 days → +10, the cap).
  const r2 = await answer('ann', date, 2, 0b0101);
  assert.equal(r2.correct, true);
  assert.equal(r2.answer, 0b0101);
  assert.equal(r2.points, 20);

  const score = (await db.doc(`leaderboards/2031-03-03/scores/ann`).get()).data()!;
  assert.equal(score.points, 30);
  assert.equal(score.correct, 2);
  assert.equal(score.played, 3);
  assert.equal(score.streak, 7);
  assert.equal(score.name, 'Ann');
  // The same scores on the month's board and the all-time board, with one day played.
  for (const board of ['2031-03', 'all']) {
    const m = (await db.doc(`monthBoards/${board}/scores/ann`).get()).data()!;
    assert.deepEqual([m.points, m.correct, m.days], [30, 2, 1], board);
  }
  assert.deepEqual((await db.doc('quizStreaks/ann').get()).data(), { last: date, streak: 7 });
  const progress = (await db.doc(`quizProgress/${date}_ann`).get()).data()!;
  assert.equal(progress.done, 3);
  assert.equal(progress.right, 2);
  assert.equal(progress.points, 30);
  const stats = (await db.doc(`quizStats/${date}`).get()).data()!;
  assert.deepEqual(stats.answered, { 0: 4, 1: 1, 2: 1 });
  assert.deepEqual(stats.right, { 0: 2, 1: 0, 2: 1 });

  // The trigger still fires for these documents: it must not score them again.
  for (const i of [0, 1, 2]) {
    const snap = await db.doc(`quizAnswers/${date}_ann_${i}`).get();
    assert.equal(snap.get('via'), 'answerQuiz');
    await fns.onQuizAnswer.run({ data: snap, params: { id: snap.id } });
  }
  assert.equal((await db.doc(`leaderboards/2031-03-03/scores/ann`).get()).get('points'), 30);
  assert.deepEqual((await db.doc(`quizStats/${date}`).get()).get('answered'), { 0: 4, 1: 1, 2: 1 });
});

test('answerQuiz: a wrong pick-all, members only, closed days and bad input are refused', async () => {
  const db = getFirestore();
  const date = '2031-04-08';
  await openDay(date);
  const r = await answer('ben', date, 2, 0b0001); // one of the two right ones: not right
  assert.equal(r.correct, false);
  assert.equal(r.answer, 0b0101);
  assert.equal(r.points, 0);

  await assert.rejects(fns.answerQuiz.run({ data: { date, index: 0, choice: 2 }, auth: { uid: 'g', token: { firebase: { sign_in_provider: 'anonymous' } } }, rawRequest: { headers: {} } }), /Sign in/);
  await assert.rejects(answer('ben', date, 9, 0), /could not be found/);
  await assert.rejects(answer('ben', date, 0, 99), /could not be read/);

  await db.doc(`quiz/${date}`).update({ closesAt: Timestamp.fromMillis(Date.now() - 1000) });
  await assert.rejects(answer('ben', date, 0, 2), /closed/);
  assert.equal((await db.doc(`quizAnswers/${date}_ben_0`).get()).exists, false);
});

test('onQuizAnswer still scores answers from older app builds, and only once', async () => {
  const db = getFirestore();
  const date = '2031-05-06';
  await openDay(date);
  const ref = db.doc(`quizAnswers/${date}_cara_0`);
  await ref.set({ uid: 'cara', date, index: 0, choice: 2 });
  const snap = await ref.get();
  await fns.onQuizAnswer.run({ data: snap, params: { id: snap.id } });
  await fns.onQuizAnswer.run({ data: snap, params: { id: snap.id } }); // the same event again
  const checked = (await ref.get()).data()!;
  assert.equal(checked.correct, true);
  assert.equal(checked.points, 10);
  assert.equal((await db.doc(`quizStats/${date}`).get()).get('answered')['0'], 1);
  assert.equal((await db.doc(`quizProgress/${date}_cara`).get()).get('done'), 1);

  // And the new call refuses a second answer to it.
  await assert.rejects(answer('cara', date, 0, 1), /already answered/);
});

test('champion of the month: most points, then more right answers', async () => {
  const { championOf } = await import('../src/championFunctions');
  const db = getFirestore();
  const at = (ms: number) => Timestamp.fromMillis(ms);
  await db.doc('monthBoards/2030-12/scores/x').set({ name: 'Esther', points: 412, correct: 30, days: 28, updatedAt: at(1) });
  await db.doc('monthBoards/2030-12/scores/y').set({ name: 'Anil Kumar', points: 455, correct: 33, days: 29, updatedAt: at(2) });
  await db.doc('monthBoards/2030-12/scores/z').set({ name: 'Grace', points: 455, correct: 31, days: 30, updatedAt: at(0) });
  const c = await championOf('2030-12');
  assert.deepEqual([c?.name, c?.points, c?.days, c?.monthName], ['Anil Kumar', 455, 29, 'December']);
  assert.equal(await championOf('2030-11'), null, 'nobody played');
});
