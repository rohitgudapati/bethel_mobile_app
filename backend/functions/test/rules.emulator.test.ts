import { strict as assert } from 'node:assert';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { after, before, beforeEach, test } from 'node:test';

import { assertFails, assertSucceeds, initializeTestEnvironment, RulesTestEnvironment } from '@firebase/rules-unit-testing';
import {
  addDoc, collection, collectionGroup, deleteDoc, doc, getDoc, getDocs, query, serverTimestamp, setDoc, updateDoc, where,
} from 'firebase/firestore';

let env: RulesTestEnvironment;

before(async () => {
  const [host, port] = process.env.FIRESTORE_EMULATOR_HOST!.split(':');
  env = await initializeTestEnvironment({
    projectId: 'demo-bethel-rules',
    firestore: { host, port: Number(port), rules: readFileSync(join(__dirname, '..', '..', '..', 'firestore.rules'), 'utf8') },
  });
});
after(() => env.cleanup());
beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'songs/songs-of-zion-1'), { title: 'Aadhaaram Naaku Aadhaaram' });
    await setDoc(doc(db, 'videos/vid1'), { title: 'Sermon', kind: 'sermon', hidden: false });
    await setDoc(doc(db, 'prayerRequests/private1'), { uid: 'alice', request: 'Private request', public: false });
    await setDoc(doc(db, 'prayerRequests/public1'), { uid: 'alice', request: 'Shared request', public: true, prayedCount: 0 });
    await setDoc(doc(db, 'prayerContacts/private1'), { uid: 'alice', email: 'alice@example.com', phone: '555' });
  });
});

const guest = (uid = 'guest1') => env.authenticatedContext(uid, { firebase: { sign_in_provider: 'anonymous' } }).firestore();
const member = (uid = 'alice') => env.authenticatedContext(uid, { firebase: { sign_in_provider: 'password' } }).firestore();
const admin = () => env.authenticatedContext('pastor', { admin: true, firebase: { sign_in_provider: 'password' } }).firestore();
const anyone = () => env.unauthenticatedContext().firestore();

test('church content is public to read and admin-only to write', async () => {
  await assertSucceeds(getDoc(doc(anyone(), 'songs/songs-of-zion-1')));
  await assertFails(setDoc(doc(member(), 'songs/x'), { title: 'Mine' }));
  await assertSucceeds(setDoc(doc(admin(), 'songs/x'), { title: 'New hymn' }));
});

test('prayer requests: only members can post, private ones stay private, contacts are admin-only', async () => {
  const req = (uid: string, extra = {}) => ({
    uid, name: 'Sam', request: 'Please pray for my exams', category: 'Family', public: true,
    createdAt: serverTimestamp(), prayedCount: 0, ...extra,
  });
  await assertFails(addDoc(collection(guest(), 'prayerRequests'), req('guest1')));
  await assertFails(addDoc(collection(anyone(), 'prayerRequests'), req('nobody')));
  await assertSucceeds(addDoc(collection(member('bob'), 'prayerRequests'), req('bob')));
  await assertFails(addDoc(collection(member('bob'), 'prayerRequests'), req('bob', { prayedCount: 500 })));
  await assertFails(addDoc(collection(member('bob'), 'prayerRequests'), req('someoneElse')));
  await assertFails(addDoc(collection(member('bob'), 'prayerRequests'), req('bob', { approved: true })));
  // The wall is for members.
  await assertFails(getDoc(doc(anyone(), 'prayerRequests/public1')));
  await assertFails(getDoc(doc(guest('bob'), 'prayerRequests/public1')));
  await assertSucceeds(getDoc(doc(member('bob'), 'prayerRequests/public1')));
  await assertFails(getDoc(doc(member('bob'), 'prayerRequests/private1')));
  await assertSucceeds(getDoc(doc(member('alice'), 'prayerRequests/private1')));
  await assertFails(getDoc(doc(member('alice'), 'prayerContacts/private1')));
  await assertSucceeds(getDoc(doc(admin(), 'prayerContacts/private1')));
  await assertFails(addDoc(collection(guest(), 'prayerContacts'), { uid: 'guest1', email: 'a@b.c', phone: '1', createdAt: serverTimestamp() }));
  await assertFails(updateDoc(doc(member('alice'), 'prayerRequests/public1'), { prayedCount: 99 }));
  await assertFails(updateDoc(doc(member('alice'), 'prayerRequests/private1'), { public: true }));
});

test('"I prayed" is one document per member', async () => {
  await assertSucceeds(setDoc(doc(member('m1'), 'prayerRequests/public1/prayedBy/m1'), {}));
  await assertFails(setDoc(doc(member('m1'), 'prayerRequests/public1/prayedBy/m2'), {}));
  await assertFails(setDoc(doc(guest('g1'), 'prayerRequests/public1/prayedBy/g1'), {}));
  await assertFails(setDoc(doc(member('m1'), 'prayerRequests/private1/prayedBy/m1'), {}));
});

test('sermon comments need a real account and the right author', async () => {
  const ok = { uid: 'alice', name: 'Alice', text: 'Great message', createdAt: serverTimestamp() };
  await assertFails(addDoc(collection(guest('alice'), 'videos/vid1/comments'), ok));
  await assertFails(addDoc(collection(member('bob'), 'videos/vid1/comments'), ok));
  await assertSucceeds(addDoc(collection(member('alice'), 'videos/vid1/comments'), ok));
  await assertFails(addDoc(collection(member('alice'), 'videos/vid1/comments'), { ...ok, text: 'x'.repeat(1001) }));
});

test("video comments: members report other people's comments once, only admins hide or delete", async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'videos/vid1/comments/c1'), { uid: 'alice', name: 'Alice', text: 'Hello', createdAt: new Date() });
  });
  const report = { at: serverTimestamp() };
  // Reports: a member, under their own id, never on their own comment, only the time.
  await assertSucceeds(setDoc(doc(member('bob'), 'videos/vid1/comments/c1/reports/bob'), report));
  await assertFails(setDoc(doc(member('bob'), 'videos/vid1/comments/c1/reports/carol'), report));
  await assertFails(setDoc(doc(member('alice'), 'videos/vid1/comments/c1/reports/alice'), report));
  await assertFails(setDoc(doc(guest('g1'), 'videos/vid1/comments/c1/reports/g1'), report));
  await assertFails(setDoc(doc(member('carol'), 'videos/vid1/comments/c1/reports/carol'), { ...report, reason: 'spam' }));
  // Only admins read reports.
  await assertFails(getDoc(doc(member('bob'), 'videos/vid1/comments/c1/reports/bob')));
  await assertSucceeds(getDoc(doc(admin(), 'videos/vid1/comments/c1/reports/bob')));
  // Hiding: admins only, and only the moderation fields.
  await assertFails(updateDoc(doc(member('bob'), 'videos/vid1/comments/c1'), { hidden: true }));
  await assertFails(updateDoc(doc(member('alice'), 'videos/vid1/comments/c1'), { hidden: false, needsReview: false }));
  await assertFails(updateDoc(doc(admin(), 'videos/vid1/comments/c1'), { text: 'Changed' }));
  await assertSucceeds(updateDoc(doc(admin(), 'videos/vid1/comments/c1'), { hidden: true, hiddenReason: 'Hidden by an admin', needsReview: false }));
  // Admins list reported comments across videos; members can't run that query.
  await assertSucceeds(getDocs(query(collectionGroup(admin(), 'comments'), where('needsReview', '==', true))));
  await assertFails(getDocs(query(collectionGroup(member('bob'), 'comments'), where('needsReview', '==', true))));
  // Deleting: someone else's comment only as an admin.
  await assertFails(deleteDoc(doc(member('bob'), 'videos/vid1/comments/c1')));
  await assertSucceeds(deleteDoc(doc(admin(), 'videos/vid1/comments/c1')));
});

test('admins can hide or relabel a video but not rewrite YouTube fields', async () => {
  await assertSucceeds(updateDoc(doc(admin(), 'videos/vid1'), { hidden: true, typeOverride: 'testimony' }));
  await assertFails(updateDoc(doc(admin(), 'videos/vid1'), { title: 'Changed' }));
  await assertSucceeds(updateDoc(doc(admin(), 'videos/vid1'), { typeOverride: 'song', kind: 'song', updatedBy: 'Pastor' }));
  await assertFails(updateDoc(doc(admin(), 'videos/vid1'), { typeOverride: 'admin' }));
  await assertFails(updateDoc(doc(admin(), 'videos/vid1'), { kind: 'testimony' }));
  await assertFails(updateDoc(doc(member(), 'videos/vid1'), { hidden: true }));
});

test('people can only see and change their own profile, and never make themselves admin', async () => {
  await assertSucceeds(setDoc(doc(member('alice'), 'users/alice'), { name: 'Alice', email: 'a@example.com', showOnLeaderboard: true }));
  await assertFails(getDoc(doc(member('bob'), 'users/alice')));
  await assertFails(setDoc(doc(member('bob'), 'users/alice'), { name: 'Hacker' }));
  for (const bad of [{ admin: true }, { isAdmin: true }, { role: 'admin' }, { points: 9999 }]) {
    await assertFails(setDoc(doc(member('alice'), 'users/alice'), bad, { merge: true }));
  }
  await assertFails(setDoc(doc(member('alice'), 'users/alice'), { name: 'x'.repeat(81) }, { merge: true }));
  await assertFails(setDoc(doc(member('alice'), 'users/alice'), { birthday: 'tomorrow' }, { merge: true }));
  await assertSucceeds(setDoc(doc(member('alice'), 'users/alice'), { birthday: '1990-04-12' }, { merge: true }));
  await assertFails(setDoc(doc(guest('g1'), 'users/g1'), { name: 'Guest' }));
  await assertSucceeds(deleteDoc(doc(member('alice'), 'users/alice')));
});

test('notes and the library follow the member, and nobody else can read them', async () => {
  const note = { id: 'n1', title: 'Day 1', body: 'Called by name', date: '2026-11-20T00:00:00.000', speaker: '', passage: 'Isaiah 43:1', sermonId: null, group: 'g1', updated: '2026-11-20T10:00:00.000' };
  await assertSucceeds(setDoc(doc(member('alice'), 'users/alice/notes/n1'), note));
  await assertSucceeds(getDoc(doc(member('alice'), 'users/alice/notes/n1')));
  await assertFails(getDoc(doc(member('bob'), 'users/alice/notes/n1')));
  await assertFails(setDoc(doc(member('bob'), 'users/alice/notes/n2'), { ...note, id: 'n2' }));
  await assertFails(setDoc(doc(member('alice'), 'users/alice/notes/n3'), { ...note, id: 'other' }), 'id must match');
  await assertFails(setDoc(doc(member('alice'), 'users/alice/notes/n4'), { ...note, id: 'n4', isAdmin: true }), 'unknown field');
  await assertSucceeds(setDoc(doc(member('alice'), 'users/alice/notes/n1'), { id: 'n1', deleted: true, updated: '2026-11-21T10:00:00.000' }));
  await assertFails(setDoc(doc(guest('g1'), 'users/g1/notes/n1'), { ...note }));

  const lib = { saved: [1, 2], liked: [], savedVerses: { '42:3:16': 1765000000000 }, highlights: ['42:3:16'], rsvps: [], prayedFor: [], recent: [], noteGroups: [{ id: 'g1', name: 'Youth Retreat 2026' }], stamp: 1765000000000 };
  await assertSucceeds(setDoc(doc(member('alice'), 'users/alice/private/library'), lib));
  await assertSucceeds(getDoc(doc(member('alice'), 'users/alice/private/library')));
  await assertFails(getDoc(doc(member('bob'), 'users/alice/private/library')));
  await assertFails(setDoc(doc(member('alice'), 'users/alice/private/other'), lib), 'only the library document');
  await assertFails(setDoc(doc(member('alice'), 'users/alice/private/library'), { ...lib, admin: true }));
});

test('push tokens: own document, small list only', async () => {
  await assertSucceeds(setDoc(doc(member('alice'), 'pushTokens/alice'), { tokens: ['t1'], prayer: true, updatedAt: serverTimestamp() }));
  await assertFails(setDoc(doc(member('bob'), 'pushTokens/alice'), { tokens: ['evil'] }));
  await assertFails(getDoc(doc(member('bob'), 'pushTokens/alice')));
  await assertFails(setDoc(doc(member('alice'), 'pushTokens/alice'), { tokens: Array.from({ length: 21 }, (_, i) => `t${i}`) }));
});

test('guests can read church content but cannot like, answer trivia or see full names', async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'verses/v1'), { ref: 'John 3:16' });
    await setDoc(doc(db, 'leaderboards/2026-11-30/scores/alice'), { name: 'Alice Raju', points: 50 });
  });
  await assertSucceeds(getDoc(doc(guest(), 'verses/v1')));
  await assertFails(setDoc(doc(guest('g1'), 'verses/v1/likes/g1'), {}));
  await assertSucceeds(setDoc(doc(member('alice'), 'verses/v1/likes/alice'), {}));
  await assertFails(setDoc(doc(member('alice'), 'verses/v1/likes/bob'), {}));
  await assertFails(getDoc(doc(anyone(), 'leaderboards/2026-11-30/scores/alice')));
  await assertFails(getDoc(doc(guest(), 'leaderboards/2026-11-30/scores/alice')));
  await assertSucceeds(getDoc(doc(member('bob'), 'leaderboards/2026-11-30/scores/alice')));
  await assertFails(setDoc(doc(member('alice'), 'leaderboards/2026-11-30/scores/alice'), { points: 9999 }));
  await assertFails(setDoc(doc(guest('g1'), 'quizAnswers/2026-12-02_g1_0'), { uid: 'g1', date: '2026-12-02', index: 0, choice: 1 }));
});

test('server-only data: nobody in the app can read or write it', async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'quizKeys/2026-12-02'), { answers: [1, 2, 3] });
    await setDoc(doc(db, 'stripeCustomers/alice'), { id: 'cus_123' });
    await setDoc(doc(db, 'gifts/g1'), { uid: 'alice', amountCents: 5000 });
    await setDoc(doc(db, 'adminLog/l1'), { uid: 'pastor', summary: 'x' });
    await setDoc(doc(db, 'questionBank/q1'), { q: 'Who?', choices: ['a', 'b'], answer: 0, status: 'ready' });
  });
  for (const db of [anyone(), guest(), member('alice')]) {
    await assertFails(getDoc(doc(db, 'quizKeys/2026-12-02')));
    await assertFails(getDoc(doc(db, 'stripeCustomers/alice')));
    await assertFails(getDoc(doc(db, 'adminLog/l1')));
    await assertFails(getDoc(doc(db, 'questionBank/q1')));
    await assertFails(setDoc(doc(db, 'gifts/fake'), { uid: 'alice', amountCents: 100000, status: 'succeeded' }));
    await assertFails(setDoc(doc(db, 'monthlyGifts/fake'), { uid: 'alice', amountCents: 100 }));
    await assertFails(setDoc(doc(db, 'church/info'), { name: 'Hacked' }));
    await assertFails(setDoc(doc(db, 'events/e1'), { title: 'Fake event' }));
    await assertFails(setDoc(doc(db, 'notifications/n1'), { title: 'Fake alert' }));
  }
  await assertSucceeds(getDoc(doc(member('alice'), 'gifts/g1')));
  await assertFails(getDoc(doc(member('bob'), 'gifts/g1')));
  await assertFails(getDoc(doc(admin(), 'quizKeys/2026-12-02')));
  await assertSucceeds(getDoc(doc(admin(), 'questionBank/q1')));
  // An admin claim is what makes an admin, not a field anyone can set.
  const fakeAdmin = env.authenticatedContext('mallory', { firebase: { sign_in_provider: 'password' }, isAdmin: true, role: 'admin' }).firestore();
  await assertFails(setDoc(doc(fakeAdmin, 'songs/x'), { title: 'Mine' }));
  await assertFails(getDoc(doc(fakeAdmin, 'prayerContacts/private1')));
});
