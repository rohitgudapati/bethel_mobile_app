import { strict as assert } from 'node:assert';
import { test } from 'node:test';

process.env.GCLOUD_PROJECT ??= 'demo-bethel';
// eslint-disable-next-line @typescript-eslint/no-require-imports
const fns = require('../src/index');
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';

test('"I prayed" and verse likes keep their counters', async () => {
  const db = getFirestore();
  await db.doc('prayerRequests/t1').set({ request: 'test', prayedCount: 0, public: true });
  await db.doc('verses/t1').set({ likes: 3 });

  await fns.onPrayed.run({ params: { id: 't1', uid: 'a' } });
  await fns.onPrayed.run({ params: { id: 't1', uid: 'b' } });
  await fns.onVerseLiked.run({ params: { id: 't1', uid: 'a' } });
  await fns.onVerseUnliked.run({ params: { id: 't1', uid: 'b' } });
  await fns.onVerseLiked.run({ params: { id: 't1', uid: 'c' } });

  assert.equal((await db.doc('prayerRequests/t1').get()).get('prayedCount'), 2);
  assert.equal((await db.doc('verses/t1').get()).get('likes'), 4);

  // The built-in daily verse has no document until someone likes it.
  await fns.onVerseLiked.run({ params: { id: 'day-2026-11-25', uid: 'a' } });
  assert.equal((await db.doc('verses/day-2026-11-25').get()).get('likes'), 1);
});

test('a reported comment waits for a look, and hides at two reports', async () => {
  const db = getFirestore();
  await db.doc('videos/rv1').set({ title: 'Sunday service' });
  await db.doc('videos/rv1/comments/c1').set({ uid: 'alice', name: 'Alice', text: 'Spam', createdAt: new Date() });
  const c = db.doc('videos/rv1/comments/c1');

  await c.collection('reports').doc('bob').set({ at: new Date() });
  await fns.onCommentReported.run({ params: { videoId: 'rv1', id: 'c1', uid: 'bob' } });
  let snap = await c.get();
  assert.equal(snap.get('needsReview'), true);
  assert.equal(snap.get('reportCount'), 1);
  assert.equal(snap.get('videoTitle'), 'Sunday service');
  assert.notEqual(snap.get('hidden'), true);

  await c.collection('reports').doc('carol').set({ at: new Date() });
  await fns.onCommentReported.run({ params: { videoId: 'rv1', id: 'c1', uid: 'carol' } });
  snap = await c.get();
  assert.equal(snap.get('hidden'), true);
  assert.equal(snap.get('hiddenReason'), 'Hidden after 2 reports');

  // A comment deleted before the trigger runs is left alone.
  await fns.onCommentReported.run({ params: { videoId: 'rv1', id: 'gone', uid: 'bob' } });
  assert.equal((await db.doc('videos/rv1/comments/gone').get()).exists, false);
});

test('the family list links only a verified email; anyone can type an address', async () => {
  const db = getFirestore();
  await db.doc('birthdays/v1').set({ name: 'Vera Paul', month: 5, day: 1, email: 'vera@example.com' });
  await getAuth().createUser({ uid: 'fake-vera', email: 'vera@example.com', password: 'secret123', emailVerified: false });
  const signedIn = (uid: string) => fns.onUserNamed.run({ params: { uid }, data: { before: { data: () => undefined }, after: { data: () => ({ name: 'Someone Else' }) } } });
  await signedIn('fake-vera');
  assert.equal((await db.doc('birthdays/v1').get()).get('uid'), undefined);

  await getAuth().updateUser('fake-vera', { emailVerified: true });
  await signedIn('fake-vera');
  assert.equal((await db.doc('birthdays/v1').get()).get('uid'), 'fake-vera');
});

test('off the leaderboard, or account deleted: gone from the week, the months, all time and Home', async () => {
  const db = getFirestore();
  const rows = ['monthBoards/2026-12/scores/lb1', 'monthBoards/all/scores/lb1'];
  const fill = async () => {
    for (const m of ['2026-12', 'all']) await db.doc(`monthBoards/${m}/scores/lb1`).set({ name: 'Lee', points: 10 });
    await db.doc('church/champion').set({ uid: 'lb1', name: 'Lee' });
  };
  const gone = async () => {
    for (const r of [...rows, 'church/champion']) assert.equal((await db.doc(r).get()).exists, false, r);
  };
  const write = (before: object, after: object) => fns.onUserProfileWritten.run({ params: { uid: 'lb1' }, data: { before: { data: () => before }, after: { data: () => after } } });
  await fill();
  await write({ name: 'Lee' }, { name: 'Lee Ann' });
  assert.equal((await db.doc(rows[1]).get()).get('name'), 'Lee Ann');
  await write({ name: 'Lee Ann' }, { name: 'Lee Ann', showOnLeaderboard: false });
  await gone();

  await fill();
  await db.doc('polls/pd').set({ question: 'Lunch?' });
  await db.doc('polls/pd/votes/lb1').set({ choice: 0 });
  await fns.onUserDeleted.run({ uid: 'lb1' }, {});
  await gone();
  assert.equal((await db.doc('polls/pd/votes/lb1').get()).exists, false);
});

test('only admins can run a YouTube sync from the app', async () => {
  await assert.rejects(() => fns.syncYouTubeNow.run({ data: {}, auth: { uid: 'x', token: {} } }), /Only church admins/);
});
