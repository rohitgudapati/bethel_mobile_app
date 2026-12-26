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

test('answered: only the person who asked, only the answered fields, a short note', async () => {
  const mark = (who: ReturnType<typeof member>, extra: Record<string, unknown> = {}) =>
    updateDoc(doc(who, 'prayerRequests/public1'), { answered: true, answeredAt: serverTimestamp(), answerNote: 'Thank you all!', ...extra });
  await assertFails(mark(member('bob')));
  await assertFails(mark(member('alice'), { prayedCount: 99 }));
  await assertFails(mark(member('alice'), { answerNote: 'x'.repeat(301) }));
  await assertFails(mark(member('alice'), { answered: false }));
  await assertSucceeds(mark(member('alice')));
});

test('polls: members answer once each, only while open, only a real option', async () => {
  await env.withSecurityRulesDisabled(async (c) => {
    const db = c.firestore();
    await setDoc(doc(db, 'polls/open1'), { question: 'Picnic?', options: ['Jan 10', 'Jan 17'], closesAt: new Date(Date.now() + 86400_000) });
    await setDoc(doc(db, 'polls/closed1'), { question: 'Old', options: ['A', 'B'], closesAt: new Date(Date.now() - 1000) });
  });
  const vote = (who: ReturnType<typeof member>, poll: string, uid: string, choice: unknown) =>
    setDoc(doc(who, `polls/${poll}/votes/${uid}`), { choice, at: serverTimestamp() });
  await assertSucceeds(getDoc(doc(member('m1'), 'polls/open1')));
  await assertFails(getDoc(doc(guest('g1'), 'polls/open1')));
  await assertSucceeds(vote(member('m1'), 'open1', 'm1', 1));
  await assertSucceeds(vote(member('m1'), 'open1', 'm1', 0));
  await assertFails(vote(member('m1'), 'open1', 'm2', 0));
  await assertFails(vote(member('m1'), 'open1', 'm1', 2));
  await assertFails(vote(member('m1'), 'closed1', 'm1', 0));
  await assertFails(vote(guest('g1'), 'open1', 'g1', 0));
  await assertFails(setDoc(doc(member('m1'), 'polls/open1'), { question: 'x', options: ['a', 'b'], closesAt: new Date() }));
  await assertFails(getDoc(doc(member('m2'), 'polls/open1/votes/m1')));
});

test('RSVP: only on events that ask, one answer each, real answers only', async () => {
  await env.withSecurityRulesDisabled(async (c) => {
    await setDoc(doc(c.firestore(), 'events/picnic'), { title: 'Picnic', rsvp: true });
    await setDoc(doc(c.firestore(), 'events/plain'), { title: 'Plain' });
  });
  const say = (who: ReturnType<typeof member>, ev: string, uid: string, extra: Record<string, unknown> = {}) =>
    setDoc(doc(who, `events/${ev}/rsvps/${uid}`), { answer: 'yes', people: 4, name: 'Sam', at: serverTimestamp(), ...extra });
  await assertSucceeds(say(member('m1'), 'picnic', 'm1'));
  await assertSucceeds(say(member('m1'), 'picnic', 'm1', { answer: 'maybe', people: 2 }));
  await assertFails(say(member('m1'), 'picnic', 'm2'));
  await assertFails(say(member('m1'), 'plain', 'm1'));
  await assertFails(say(member('m1'), 'picnic', 'm1', { answer: 'definitely' }));
  await assertFails(say(member('m1'), 'picnic', 'm1', { people: 50 }));
  await assertFails(say(guest('g1'), 'picnic', 'g1'));
  await assertFails(getDoc(doc(member('m2'), 'events/picnic/rsvps/m1')));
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
  await assertFails(setDoc(doc(member('alice'), 'users/alice/notes/n3'), { ...note, id: 'other' }));
  await assertFails(setDoc(doc(member('alice'), 'users/alice/notes/n4'), { ...note, id: 'n4', isAdmin: true }));
  await assertSucceeds(setDoc(doc(member('alice'), 'users/alice/notes/n1'), { id: 'n1', deleted: true, updated: '2026-11-21T10:00:00.000' }));
  await assertFails(setDoc(doc(guest('g1'), 'users/g1/notes/n1'), { ...note }));

  const lib = { saved: [1, 2], liked: [], savedVerses: { '42:3:16': 1765000000000 }, highlights: ['42:3:16'], rsvps: [], prayedFor: [], recent: [], noteGroups: [{ id: 'g1', name: 'Youth Retreat 2026' }], stamp: 1765000000000 };
  await assertSucceeds(setDoc(doc(member('alice'), 'users/alice/private/library'), lib));
  await assertSucceeds(getDoc(doc(member('alice'), 'users/alice/private/library')));
  await assertFails(getDoc(doc(member('bob'), 'users/alice/private/library')));
  await assertFails(setDoc(doc(member('alice'), 'users/alice/private/other'), lib));
  await assertFails(setDoc(doc(member('alice'), 'users/alice/private/library'), { ...lib, admin: true }));
  // The bell: swiped away and Clear all follow the member too, within limits.
  await assertSucceeds(setDoc(doc(member('alice'), 'users/alice/private/library'), { ...lib, notesHidden: [12, 34], notesCleared: 1765000000000 }));
  await assertFails(setDoc(doc(member('alice'), 'users/alice/private/library'), { ...lib, notesHidden: Array.from({ length: 501 }, (_, i) => i) }));
  await assertFails(setDoc(doc(member('alice'), 'users/alice/private/library'), { ...lib, notesCleared: 'yesterday' }));
  // 2.1: Your year at Bethel and the settings that follow the member.
  const year = { '2026': { days: ['2026-12-20'], chapters: ['42:3'], songs: 2, songNames: { '7': 'Aadhaaram' }, prayed: [3] } };
  const settings = { theme: 'dark', textSize: 1.15, bold: false, bibleVersion: 'kjv', lyricsScale: 1 };
  await assertSucceeds(setDoc(doc(member('alice'), 'users/alice/private/library'), { ...lib, year, settings }));
  await assertFails(setDoc(doc(member('alice'), 'users/alice/private/library'), { ...lib, year: 'lots' }));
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

test('private prayer requests: only the author and the elders (admins only when there were no elders)', async () => {
  const elder = (uid = 'john') => env.authenticatedContext(uid, { admin: true, elder: true, firebase: { sign_in_provider: 'password' } }).firestore();
  // An elder claim without admin is not enough (someone removed as admin).
  const formerAdmin = () => env.authenticatedContext('ex', { elder: true, firebase: { sign_in_provider: 'password' } }).firestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'privatePrayers/p1'), { uid: 'alice', name: 'Alice Raju', request: 'Only for the elders', category: 'Family', audience: 'elders', createdAt: new Date() });
    await setDoc(doc(db, 'privatePrayers/p2'), { uid: 'alice', name: 'Alice Raju', request: 'No elders yet', category: 'Family', audience: 'admins', createdAt: new Date() });
    await setDoc(doc(db, 'prayerTeam/elders'), { names: ['Pastor John'], count: 1 });
  });

  // Reading one request.
  await assertSucceeds(getDoc(doc(member('alice'), 'privatePrayers/p1')));
  await assertSucceeds(getDoc(doc(elder(), 'privatePrayers/p1')));
  await assertFails(getDoc(doc(admin(), 'privatePrayers/p1')));
  await assertFails(getDoc(doc(member('bob'), 'privatePrayers/p1')));
  await assertFails(getDoc(doc(guest('g1'), 'privatePrayers/p1')));
  await assertFails(getDoc(doc(anyone(), 'privatePrayers/p1')));
  await assertFails(getDoc(doc(formerAdmin(), 'privatePrayers/p1')));
  // Sent when there were no elders: admins read it (elders are admins too).
  await assertSucceeds(getDoc(doc(admin(), 'privatePrayers/p2')));
  await assertSucceeds(getDoc(doc(elder(), 'privatePrayers/p2')));
  await assertFails(getDoc(doc(member('bob'), 'privatePrayers/p2')));

  // Lists: the elders' screen asks for audience == 'elders'; other admins can't run it.
  await assertSucceeds(getDocs(query(collection(elder(), 'privatePrayers'), where('audience', '==', 'elders'))));
  await assertFails(getDocs(query(collection(admin(), 'privatePrayers'), where('audience', '==', 'elders'))));
  await assertSucceeds(getDocs(query(collection(admin(), 'privatePrayers'), where('audience', '==', 'admins'))));
  await assertFails(getDocs(collection(admin(), 'privatePrayers')));
  await assertFails(getDocs(collection(member('bob'), 'privatePrayers')));
  await assertSucceeds(getDocs(query(collection(member('alice'), 'privatePrayers'), where('uid', '==', 'alice'))));

  // Sending one.
  const req = (uid: string, extra = {}) => ({
    uid, name: 'Bob Samuel', request: 'Please pray for my job', category: 'Work', phone: '+16305550123', audience: 'elders', createdAt: serverTimestamp(), ...extra,
  });
  await assertSucceeds(addDoc(collection(member('bob'), 'privatePrayers'), req('bob')));
  await assertSucceeds(addDoc(collection(member('bob'), 'privatePrayers'), req('bob', { audience: 'admins' })));
  await assertFails(addDoc(collection(member('bob'), 'privatePrayers'), req('bob', { audience: 'everyone' })));
  await assertFails(addDoc(collection(member('bob'), 'privatePrayers'), req('alice')));
  await assertFails(addDoc(collection(member('bob'), 'privatePrayers'), req('bob', { prayedBy: ['bob'] })));
  await assertFails(addDoc(collection(guest('g1'), 'privatePrayers'), req('g1')));

  // "I prayed": an elder adds or takes away only their own id.
  await assertSucceeds(updateDoc(doc(elder('john'), 'privatePrayers/p1'), { prayedBy: ['john'] }));
  await assertSucceeds(updateDoc(doc(elder('sam'), 'privatePrayers/p1'), { prayedBy: ['john', 'sam'] }));
  await assertFails(updateDoc(doc(elder('sam'), 'privatePrayers/p1'), { prayedBy: [] })); // can’t take away another elder’s
  await assertSucceeds(updateDoc(doc(elder('sam'), 'privatePrayers/p1'), { prayedBy: ['john'] }));
  await assertFails(updateDoc(doc(elder('sam'), 'privatePrayers/p1'), { request: 'Changed' }));
  await assertFails(updateDoc(doc(admin(), 'privatePrayers/p1'), { prayedBy: ['pastor'] }));
  await assertFails(updateDoc(doc(member('alice'), 'privatePrayers/p1'), { prayedBy: ['alice'] }));

  // The elders' names: members only, nobody writes them from the app.
  await assertSucceeds(getDoc(doc(member('bob'), 'prayerTeam/elders')));
  await assertFails(getDoc(doc(guest(), 'prayerTeam/elders')));
  await assertFails(setDoc(doc(admin(), 'prayerTeam/elders'), { names: ['Mallory'] }));

  // The prayer wall is unchanged: shared requests are for members, admins still moderate it.
  await assertSucceeds(getDoc(doc(member('bob'), 'prayerRequests/public1')));
  await assertSucceeds(getDocs(query(collection(admin(), 'prayerRequests'), where('needsReview', '==', true))));
  await assertSucceeds(getDocs(query(collection(member('bob'), 'prayerRequests'), where('public', '==', true))));

  // The author can delete their own request.
  await assertFails(deleteDoc(doc(member('bob'), 'privatePrayers/p1')));
  await assertSucceeds(deleteDoc(doc(member('alice'), 'privatePrayers/p1')));
});

test('song searches: anyone signed in adds words only; only admins read them', async () => {
  const s = (q: unknown, extra: Record<string, unknown> = {}) => ({ q, found: true, at: serverTimestamp(), ...extra });
  await assertSucceeds(addDoc(collection(member('bob'), 'songSearches'), s('psalm 23')));
  await assertSucceeds(addDoc(collection(guest('g1'), 'songSearches'), s('yesu')));
  await assertFails(addDoc(collection(anyone(), 'songSearches'), s('yesu')));
  await assertFails(addDoc(collection(member('bob'), 'songSearches'), s('psalm 23', { uid: 'bob' })));
  await assertFails(addDoc(collection(member('bob'), 'songSearches'), s('x'.repeat(41))));
  await assertFails(addDoc(collection(member('bob'), 'songSearches'), s('psalm 23', { at: new Date(2020, 1, 1) })));
  await assertFails(getDocs(collection(member('bob'), 'songSearches')));
  await assertSucceeds(getDocs(collection(admin(), 'songSearches')));
});

test('Bethel members: ask to join, the list, and photos for Bethel members only', async () => {
  const bethelMember = () => env.authenticatedContext('ruth', { bethel: true, firebase: { sign_in_provider: 'password' } }).firestore();
  const ask = { name: 'Grace Paul', phone: '+15125550142', reason: 'I come on Sundays', at: serverTimestamp() };
  await assertSucceeds(setDoc(doc(member('grace'), 'joinRequests/grace'), ask));
  await assertFails(setDoc(doc(member('grace'), 'joinRequests/other'), ask));
  await assertFails(setDoc(doc(guest('g1'), 'joinRequests/g1'), ask));
  await assertFails(setDoc(doc(member('dan'), 'joinRequests/dan'), { ...ask, approved: true }));
  await assertSucceeds(getDoc(doc(member('grace'), 'joinRequests/grace')));
  await assertFails(getDoc(doc(member('bob'), 'joinRequests/grace')));
  await assertSucceeds(getDocs(collection(admin(), 'joinRequests')));
  await assertFails(setDoc(doc(member('grace'), 'bethelMembers/grace'), { name: 'Grace' }));

  await env.withSecurityRulesDisabled(async (c) => {
    await setDoc(doc(c.firestore(), 'galleryAlbums/a1'), { title: 'Christmas 2026' });
  });
  // Switch off: everyone sees the gallery, as before.
  await assertSucceeds(getDoc(doc(anyone(), 'galleryAlbums/a1')));
  await env.withSecurityRulesDisabled(async (c) => {
    await setDoc(doc(c.firestore(), 'church/bethelOnly'), { photos: true, notifications: true });
  });
  await assertFails(getDoc(doc(anyone(), 'galleryAlbums/a1')));
  await assertFails(getDoc(doc(member('grace'), 'galleryAlbums/a1')));
  await assertSucceeds(getDoc(doc(bethelMember(), 'galleryAlbums/a1')));
  await assertSucceeds(getDoc(doc(admin(), 'galleryAlbums/a1')));
  await env.withSecurityRulesDisabled(async (c) => {
    await setDoc(doc(c.firestore(), 'church/bethelOnly'), { photos: false, notifications: false });
  });
});

test('notices for Bethel members only are read by them alone', async () => {
  const bethelMember = () => env.authenticatedContext('ruth', { bethel: true, firebase: { sign_in_provider: 'password' } }).firestore();
  await env.withSecurityRulesDisabled(async (c) => {
    await setDoc(doc(c.firestore(), 'bethelNotices/n1'), { title: 'Members meeting' });
    await setDoc(doc(c.firestore(), 'announcements/a9'), { title: 'Members meeting', audience: 'bethel' });
  });
  await assertFails(getDoc(doc(anyone(), 'bethelNotices/n1')));
  await assertFails(getDoc(doc(member('grace'), 'bethelNotices/n1')));
  await assertSucceeds(getDoc(doc(bethelMember(), 'bethelNotices/n1')));
  await assertFails(setDoc(doc(bethelMember(), 'bethelNotices/n2'), { title: 'Fake' }));
  await assertSucceeds(getDocs(collection(admin(), 'bethelNotices')));
  await assertFails(getDoc(doc(member('grace'), 'announcements/a9')));
});

test('birthdays: the list is admin-only; members read their promise and can only say thanks', async () => {
  await assertFails(getDoc(doc(member('sam'), 'birthdays/b1')));
  await assertFails(setDoc(doc(member('sam'), 'birthdays/b1'), { name: 'Sam', month: 12, day: 25 }));
  await assertSucceeds(setDoc(doc(admin(), 'birthdays/b1'), { name: 'Sam', month: 12, day: 25, uid: 'sam' }));
  await assertSucceeds(setDoc(doc(admin(), 'birthdays/b1/promises/2026'), { ref: 'Numbers 6:24-25', word: 'Keep shining.' }));
  await assertFails(getDoc(doc(member('sam'), 'birthdays/b1/promises/2026')));
  await env.withSecurityRulesDisabled(async (c) => {
    await setDoc(doc(c.firestore(), 'users/sam/promises/2026'), { ref: 'Numbers 6:24-25', thanked: false, byUid: 'pastor' });
  });
  await assertSucceeds(getDoc(doc(member('sam'), 'users/sam/promises/2026')));
  await assertFails(getDoc(doc(member('bob'), 'users/sam/promises/2026')));
  await assertFails(updateDoc(doc(member('sam'), 'users/sam/promises/2026'), { word: 'changed' }));
  await assertSucceeds(updateDoc(doc(member('sam'), 'users/sam/promises/2026'), { thanked: true }));
  await assertFails(setDoc(doc(member('sam'), 'users/sam/promises/2027'), { ref: 'John 3:16' }));
  // Profile: celebrations off, and a photo.
  await assertSucceeds(setDoc(doc(member('sam'), 'users/sam'), { name: 'Sam', celebrate: false, photoUrl: 'https://example.com/p.jpg' }));
  await assertFails(setDoc(doc(member('sam'), 'users/sam'), { name: 'Sam', celebrate: 'no' }));
});

test('push counts (Church admin › Notifications) are read by admins only and written by the server only', async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'pushStats/2026-12-20'), { sent: 3, phones: 40 });
  });
  await assertSucceeds(getDoc(doc(admin(), 'pushStats/2026-12-20')));
  await assertFails(getDoc(doc(member('bob'), 'pushStats/2026-12-20')));
  await assertFails(setDoc(doc(admin(), 'pushStats/2026-12-21'), { sent: 1, phones: 1 }));
});

test('families: anniversaries are admin-only; a parent reads only their own copy of a child’s promise', async () => {
  await assertFails(getDoc(doc(member('vinod'), 'anniversaries/c1')));
  await assertFails(setDoc(doc(member('vinod'), 'anniversaries/c1'), { personIds: ['a', 'b'], month: 6, day: 14 }));
  await assertSucceeds(setDoc(doc(admin(), 'anniversaries/c1'), { personIds: ['a', 'b'], month: 6, day: 14 }));
  await assertSucceeds(setDoc(doc(admin(), 'anniversaries/c1/promises/2026'), { ref: 'Ecclesiastes 4:9' }));
  await assertFails(getDoc(doc(member('vinod'), 'anniversaries/c1/promises/2026')));
  await env.withSecurityRulesDisabled(async (c) => {
    await setDoc(doc(c.firestore(), 'users/vinod/promises/2026-c-jessie'), { kind: 'child', forName: 'Jessie', thanked: false });
  });
  await assertSucceeds(getDoc(doc(member('vinod'), 'users/vinod/promises/2026-c-jessie')));
  await assertFails(getDoc(doc(member('madhavi'), 'users/vinod/promises/2026-c-jessie')));
  await assertFails(updateDoc(doc(member('vinod'), 'users/vinod/promises/2026-c-jessie'), { forName: 'Sharon' }));
  await assertSucceeds(updateDoc(doc(member('vinod'), 'users/vinod/promises/2026-c-jessie'), { thanked: true }));
  // Settings › Celebrations.
  await assertSucceeds(setDoc(doc(member('vinod'), 'users/vinod'), { name: 'Vinod', celebrateAnniversary: false, celebrateChildren: true }));
  await assertFails(setDoc(doc(member('vinod'), 'users/vinod'), { name: 'Vinod', celebrateChildren: 'yes' }));
});
