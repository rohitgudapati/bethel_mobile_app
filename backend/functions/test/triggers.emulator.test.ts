import { strict as assert } from 'node:assert';
import { test } from 'node:test';

process.env.GCLOUD_PROJECT ??= 'demo-bethel';
// eslint-disable-next-line @typescript-eslint/no-require-imports
const fns = require('../src/index');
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

test('only admins can run a YouTube sync from the app', async () => {
  await assert.rejects(() => fns.syncYouTubeNow.run({ data: {}, auth: { uid: 'x', token: {} } }), /Only church admins/);
});
