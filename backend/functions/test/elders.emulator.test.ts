import { strict as assert } from 'node:assert';
import { test } from 'node:test';

process.env.GCLOUD_PROJECT ??= 'demo-bethel';
// eslint-disable-next-line @typescript-eslint/no-require-imports
const fns = require('../src/index');
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';

import { isQuiet } from '../src/notify';

async function user(uid: string, email: string, displayName: string, claims: Record<string, unknown> = {}) {
  await getAuth().deleteUser(uid).catch(() => undefined);
  await getAuth().createUser({ uid, email, displayName });
  await getAuth().setCustomUserClaims(uid, claims);
}

test('setElder: admins only, elders must be admins, names kept for the prayer form', async () => {
  await user('el-pastor', 'pastor@example.com', 'Pastor John', { admin: true });
  await user('el-sam', 'sam@example.com', 'Samuel Raju', { admin: true });
  await user('el-member', 'member@example.com', 'Ruth', {});
  const asAdmin = (data: object) => fns.setElder.run({ data, auth: { uid: 'el-pastor', token: { admin: true } } });

  await assert.rejects(() => fns.setElder.run({ data: { uid: 'el-sam', elder: true }, auth: { uid: 'el-member', token: {} } }), /Only church admins/);
  await assert.rejects(() => asAdmin({ uid: 'el-member', elder: true }), /Only admins can be elders/);

  await asAdmin({ uid: 'el-pastor', elder: true }); // your own switch is fine
  await asAdmin({ who: 'sam@example.com', elder: true });
  assert.equal((await getAuth().getUser('el-sam')).customClaims?.elder, true);
  assert.equal((await getAuth().getUser('el-sam')).customClaims?.admin, true, 'admin claim kept');
  assert.deepEqual((await getFirestore().doc('prayerTeam/elders').get()).get('names'), ['Pastor John', 'Samuel Raju']);
  const log = await getFirestore().collection('adminLog').where('action', '==', 'elder').get();
  assert.ok(log.docs.some((d) => d.get('summary') === 'Made Samuel Raju an elder'));

  // Removed as admin → no longer an elder either.
  await fns.setAdmin.run({ data: { who: 'sam@example.com', admin: false }, auth: { uid: 'el-pastor', token: { admin: true } } });
  assert.equal((await getAuth().getUser('el-sam')).customClaims?.elder, false);
  assert.deepEqual((await getFirestore().doc('prayerTeam/elders').get()).get('names'), ['Pastor John']);

  // The last elder can go.
  await asAdmin({ uid: 'el-pastor', elder: false });
  assert.deepEqual((await getFirestore().doc('prayerTeam/elders').get()).get('names'), []);

  // listAdmins says who is an elder.
  await asAdmin({ uid: 'el-pastor', elder: true });
  const r = await fns.listAdmins.run({ data: {}, auth: { uid: 'el-pastor', token: { admin: true } } });
  assert.equal(r.admins.find((a: { uid: string }) => a.uid === 'el-pastor')?.elder, true);
});

test('a private request is pushed to elders only, never to other admins', async () => {
  await user('pp-elder', 'elder@example.com', 'Pastor John', { admin: true, elder: true });
  await user('pp-admin', 'admin@example.com', 'Admin Ann', { admin: true });
  const db = getFirestore();
  for (const uid of ['pp-elder', 'pp-admin']) await db.doc(`pushTokens/${uid}`).delete();
  await db.doc('privatePrayers/pp1').set({ uid: 'pp-author', name: 'Ruth K', request: 'Private', category: 'Family', audience: 'elders', createdAt: new Date() });
  const before = (await db.collection('pendingPushes').get()).size;
  await fns.onPrivatePrayerCreated.run({ params: { id: 'pp1' }, data: await db.doc('privatePrayers/pp1').get() });
  const pending = (await db.collection('pendingPushes').get()).docs.map((d) => d.data());
  assert.ok(!pending.some((p) => p.uid === 'pp-admin'), 'other admins get nothing');
  if (isQuiet(new Date())) {
    // Quiet hours: held for the morning, for the elder only.
    const mine = pending.filter((p) => p.uid === 'pp-elder');
    assert.equal(mine.length, 1);
    assert.equal(mine[0].title, 'New private prayer request');
    assert.equal(mine[0].body, 'Ruth K · only elders get this');
  } else {
    assert.equal(pending.length, before); // sent straight away (no phones saved here, so nothing to send)
  }
});
