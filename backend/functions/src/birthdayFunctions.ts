/**
 * Birthdays, server side.
 *
 *   birthdaysTomorrow  9 AM Central: one push to the admins for tomorrow's birthdays (Mondays also
 *                      "Birthdays this week").
 *   birthdaysToday     12:05 AM Central: copies the elders' promise to the person, their parents
 *                      and, for an anniversary, both spouses, so they see it only from the day.
 *   birthdayWishes     8 AM Central: "Happy birthday, Samuel" to the person, "Sharon's birthday
 *                      today" to each parent, "Happy anniversary" to both spouses.
 *   onBirthdayPromise  a promise written or changed on (or after) the day reaches the person at once.
 *   onPromiseThanks    "Say thanks" tells the elder who signed it.
 *   importBirthdays    (callable, admins) the upload: links rows to people in the app by phone or
 *                      email and reports what would change; with save, writes them.
 *
 * Firestore: birthdays/{id} {name, month?, day?, year?, uid?, phone, email, parentIds (people on the
 * list), parentUids (2.1), child, celebrate, note, listPhotoUrl, cake{YYYY: true}, source},
 * birthdays/{id}/promises/{YYYY} {ref, text, word, signed, byUid}; anniversaries/{id} {personIds
 * [a, b], month, day, year?, celebrate, note, cake}, anniversaries/{id}/promises/{YYYY};
 * users/{uid}/promises/{key} (a copy, plus thanked): key YYYY for the person's own birthday,
 * YYYY-c-{personId} for a child's, YYYY-a-{coupleId} for an anniversary. Members never read the lists.
 *
 * Families (option A, user Dec 23): every child's birthday also goes to each parent in the app,
 * whatever the child's age and whether the child has a phone.
 */
import { getAuth } from 'firebase-admin/auth';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';
import { logger } from 'firebase-functions';
import { onDocumentUpdated, onDocumentWritten } from 'firebase-functions/v2/firestore';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { onSchedule } from 'firebase-functions/v2/scheduler';
import { getStorage } from 'firebase-admin/storage';

import { usersWithClaim } from './adminFunctions';
import { addDaysKey, anniversaryPush, celebratedOn, childAge, coupleName, dayBeforePush, firstName, namesAgree, newSignInPush, normName, parentPush, phoneKey, promiseKey, realDate, wishPush, yearsMarried } from './birthdays';
import { dailyPushOn } from './notify';
import { queuePush } from './notifyFunctions';
import { centralDateKey } from './quiz';
import { callable } from './security';

type Doc = FirebaseFirestore.QueryDocumentSnapshot;
type Snap = FirebaseFirestore.DocumentSnapshot;

/** The users/{uid} profile, or undefined. */
async function profile(uid: string): Promise<FirebaseFirestore.DocumentData | undefined> {
  return (await getFirestore().doc(`users/${uid}`).get()).data();
}

/**
 * The person's account: their linked uid, or, when not linked yet, the account with the same
 * phone or email (then saved, so someone who joins the app later is found by themselves).
 */
async function uidOf(d: Snap): Promise<string | null> {
  const linked = d.get('uid');
  if (typeof linked === 'string' && linked) return linked;
  // An admin unlinked this person on purpose: don't link them again by phone or email.
  if (d.get('noAutoLink') === true) return null;
  const phone = String(d.get('phone') ?? ''), email = String(d.get('email') ?? '').toLowerCase();
  let uid: string | null = null;
  if (phone) {
    const k = phoneKey(phone);
    uid = (await getAuth().getUserByPhoneNumber(`+${k}`).catch(() => null))?.uid ?? null;
  }
  if (!uid && email) {
    // Only a verified email: anyone can make an email and password account with someone else's address.
    const u = await getAuth().getUserByEmail(email).catch(() => null);
    uid = u?.emailVerified ? u.uid : null;
  }
  if (uid) await d.ref.update({ uid }).catch(() => undefined);
  return uid;
}

/** People whose birthday is celebrated on [dateKey], without anyone the admins turned off. */
async function birthdaysOn(dateKey: string): Promise<Doc[]> {
  const db = getFirestore();
  const out: Doc[] = [];
  for (const { month, day } of celebratedOn(dateKey)) {
    const snap = await db.collection('birthdays').where('month', '==', month).where('day', '==', day).get();
    for (const d of snap.docs) {
      if (d.get('celebrate') === false) continue;
      // "Let the church celebrate my birthday" off: nobody is told, their parents and the admins included.
      const uid = d.get('uid');
      if (typeof uid === 'string' && uid && (await profile(uid))?.celebrate === false) continue;
      out.push(d);
    }
  }
  return out;
}

/** Couples whose wedding anniversary is celebrated on [dateKey]. */
async function anniversariesOn(dateKey: string): Promise<Doc[]> {
  const db = getFirestore();
  const out: Doc[] = [];
  for (const { month, day } of celebratedOn(dateKey)) {
    const snap = await db.collection('anniversaries').where('month', '==', month).where('day', '==', day).get();
    for (const d of snap.docs) if (d.get('celebrate') !== false && (d.get('personIds') as unknown[] | undefined)?.length === 2) out.push(d);
  }
  return out;
}

/** The person's parents in the list (option A: every child, any age, phone or not). */
async function parentsOf(d: Snap): Promise<Snap[]> {
  const ids = ((d.get('parentIds') as unknown[]) ?? []).filter((x): x is string => typeof x === 'string').slice(0, 4);
  const docs = await Promise.all(ids.map((id) => getFirestore().doc(`birthdays/${id}`).get()));
  return docs.filter((x) => x.exists);
}

/** The photo to show for a person: their own profile photo, else the one the admins added. */
async function photoOf(d: Snap, uid: string | null): Promise<string | null> {
  if (uid) {
    const own = (await profile(uid))?.photoUrl;
    if (typeof own === 'string' && own) return own;
  }
  const list = d.get('listPhotoUrl');
  return typeof list === 'string' && list ? list : null;
}

interface Delivery {
  uid: string;
  kind: 'birthday' | 'child' | 'anniversary';
  key: string;
}

/**
 * Who receives a person's birthday: the person (unless they turned it off) and each parent in
 * the app (unless that parent turned "My children's birthdays" off). Option A (user, Dec 23):
 * parents get every child's birthday, whatever the age, and whether the child has a phone.
 */
async function birthdayRecipients(d: Snap, year: string): Promise<{ self: string | null; to: Delivery[] }> {
  const self = await uidOf(d);
  const to: Delivery[] = [];
  if (self && (await profile(self))?.celebrate !== false) to.push({ uid: self, kind: 'birthday', key: promiseKey('birthday', year, d.id) });
  for (const p of await parentsOf(d)) {
    const uid = await uidOf(p);
    if (!uid || uid === self || to.some((t) => t.uid === uid)) continue;
    if ((await profile(uid))?.celebrateChildren === false) continue;
    to.push({ uid, kind: 'child', key: promiseKey('child', year, d.id) });
  }
  // Older lists (2.1) kept parents as accounts only.
  for (const uid of ((d.get('parentUids') as unknown[]) ?? []).filter((x): x is string => typeof x === 'string')) {
    if (uid === self || to.some((t) => t.uid === uid)) continue;
    if ((await profile(uid))?.celebrateChildren === false) continue;
    to.push({ uid, kind: 'child', key: promiseKey('child', year, d.id) });
  }
  return { self, to };
}

/** Both spouses, unless either turned "Our anniversary" off (then neither is told). */
async function coupleRecipients(c: Snap, year: string): Promise<{ people: Snap[]; uids: (string | null)[]; to: Delivery[] }> {
  const ids = (c.get('personIds') as string[]).slice(0, 2);
  const people = await Promise.all(ids.map((id) => getFirestore().doc(`birthdays/${id}`).get()));
  if (people.some((p) => !p.exists)) return { people, uids: [], to: [] };
  const uids = await Promise.all(people.map(uidOf));
  for (const uid of uids) if (uid && (await profile(uid))?.celebrateAnniversary === false) return { people, uids, to: [] };
  const to = uids.filter((u): u is string => !!u).map((uid) => ({ uid, kind: 'anniversary' as const, key: promiseKey('anniversary', year, c.id) }));
  return { people, uids, to };
}

async function toAdmins(p: { title: string; body: string }, skip: string[] = []) {
  for (const a of await usersWithClaim('admin')) {
    // Nobody is told about their own birthday or anniversary (a parent still is about a child).
    if (skip.includes(a.uid)) continue;
    try {
      await queuePush({ ...p, uid: a.uid, route: 'home' });
    } catch (e) {
      logger.warn('Birthday push failed', { error: String(e) });
    }
  }
}

/**
 * Someone signs in (their profile gets its first name): on the family list by phone or email,
 * they're linked at once; by name only, the admins are asked to check, since two people can
 * share a name. Nothing is linked by name alone.
 */
export const onUserNamed = onDocumentWritten('users/{uid}', async (event) => {
  const before = event.data?.before?.data(), after = event.data?.after?.data();
  const name = typeof after?.name === 'string' ? after.name.trim() : '';
  if (!name || (typeof before?.name === 'string' && before.name.trim())) return;
  const uid = event.params.uid;
  const db = getFirestore();
  const all = (await db.collection('birthdays').limit(3000).get()).docs;
  if (all.some((d) => d.get('uid') === uid)) return;
  const user = await getAuth().getUser(uid).catch(() => null);
  if (!user || !user.providerData.length) return;
  const phone = user.phoneNumber ? phoneKey(user.phoneNumber) : '', email = user.emailVerified ? (user.email ?? '').toLowerCase() : '';
  const exact = all.filter(
    (d) => !d.get('uid') && d.get('noAutoLink') !== true && ((phone && d.get('phone') && phoneKey(String(d.get('phone'))) === phone) || (email && String(d.get('email') ?? '').toLowerCase() === email)),
  );
  if (exact.length === 1) {
    await exact[0].ref.update({ uid });
    return;
  }
  const byId = new Map(all.map((d) => [d.id, d]));
  const last = (n: unknown) => {
    const w = normName(String(n ?? '')).split(' ');
    return w.length > 1 ? w[w.length - 1] : null;
  };
  const me = normName(name);
  const matches = all
    .filter((d) => !d.get('uid') && !((d.get('notUids') as string[] | undefined) ?? []).includes(uid))
    .filter((d) => {
      const surnames = new Set(
        [d.get('name'), ...((d.get('parentIds') as string[] | undefined) ?? []).map((id) => byId.get(id)?.get('name'))].map(last).filter((x): x is string => !!x),
      );
      return namesAgree(normName(String(d.get('name') ?? '')), me, surnames);
    })
    .map((d) => String(d.get('name')));
  const push = newSignInPush(name, matches.slice(0, 3));
  if (push) await toAdmins(push);
});

/** One line per celebration on [dateKey] for the admins: name, promise written, and whose it is. */
async function adminLines(dateKey: string): Promise<{ items: { name: string; hasPromise: boolean; kind: 'birthday' | 'anniversary' }[]; skip: string[] }> {
  const year = dateKey.slice(0, 4);
  const items: { name: string; hasPromise: boolean; kind: 'birthday' | 'anniversary' }[] = [];
  const skip: string[] = [];
  for (const d of await birthdaysOn(dateKey)) {
    const self = await uidOf(d);
    if (self) skip.push(self);
    const parents = (await parentsOf(d)).map((p) => firstName(String(p.get('name') ?? '')));
    const age = childAge(d.get('year'), dateKey);
    const label = `${d.get('name') ?? 'Someone'}${age != null ? ` turns ${age}` : ''}${parents.length ? ` (${parents.join(' & ')}’s)` : ''}`;
    items.push({ name: label, kind: 'birthday', hasPromise: (await d.ref.collection('promises').doc(year).get()).exists });
  }
  for (const c of await anniversariesOn(dateKey)) {
    const { people, uids } = await coupleRecipients(c, year);
    if (people.some((p) => !p.exists)) continue;
    skip.push(...uids.filter((u): u is string => !!u));
    const years = yearsMarried(c.get('year'), dateKey);
    items.push({
      name: `${coupleName(String(people[0].get('name') ?? ''), String(people[1].get('name') ?? ''))}${years ? `, ${years} years` : ''}`,
      kind: 'anniversary',
      hasPromise: (await c.ref.collection('promises').doc(year).get()).exists,
    });
  }
  return { items, skip };
}

export const birthdaysTomorrow = onSchedule({ schedule: 'every day 09:00', timeZone: 'America/Chicago' }, async () => {
  if (!dailyPushOn((await getFirestore().doc('church/info').get()).data(), 'eldersBirthdays')) return;
  const today = centralDateKey(new Date());
  const tomorrow = addDaysKey(today, 1);
  const { items, skip } = await adminLines(tomorrow);
  const p = dayBeforePush(items, tomorrow);
  if (p) await toAdmins(p, skip);
  // Mondays: the week ahead.
  if (new Date(`${today}T12:00:00Z`).getUTCDay() === 1) {
    const week: string[] = [];
    const skipWeek: string[] = [];
    for (let i = 0; i < 7; i++) {
      const k = addDaysKey(today, i);
      const day = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'][new Date(`${k}T12:00:00Z`).getUTCDay()];
      const r = await adminLines(k);
      skipWeek.push(...r.skip);
      for (const it of r.items) week.push(`${it.name} (${day})`);
    }
    if (week.length > 1) await toAdmins({ title: 'Celebrations this week', body: `${week.length}: ${week.join(', ')}.` }, skipWeek);
  }
});

/** Copies a promise to each recipient's own promises (users/{uid}/promises/{key}). */
async function copyTo(to: Delivery[], fields: Record<string, unknown>, promise: FirebaseFirestore.DocumentData | undefined) {
  for (const t of to) {
    const ref = getFirestore().doc(`users/${t.uid}/promises/${t.key}`);
    const was = (await ref.get()).data();
    await ref.set(
      {
        ...fields,
        kind: t.kind,
        ref: promise?.ref ?? null,
        text: promise?.text ?? null,
        word: promise?.word ?? null,
        signed: promise?.signed ?? null,
        byUid: promise?.byUid ?? null,
        thanked: was?.thanked === true,
        at: FieldValue.serverTimestamp(),
      },
      { merge: true },
    );
  }
}

/** A person's birthday on [dateKey]: their own copy and their parents'. */
async function deliver(d: Snap, dateKey: string) {
  const year = dateKey.slice(0, 4);
  const { self, to } = await birthdayRecipients(d, year);
  if (!to.length) return;
  const promise = (await d.ref.collection('promises').doc(year).get()).data();
  await copyTo(to, {
    month: d.get('month'),
    day: d.get('day'),
    date: dateKey,
    forId: d.id,
    forName: firstName(String(d.get('name') ?? '')),
    age: childAge(d.get('year'), dateKey),
    photoUrls: [await photoOf(d, self)].filter((x) => !!x),
    // The child has the app: their parents get the card, not the full-screen welcome.
    hasApp: !!self,
  }, promise);
}

/** A couple's anniversary on [dateKey]: both spouses' copies. */
async function deliverCouple(c: Snap, dateKey: string) {
  const year = dateKey.slice(0, 4);
  const { people, uids, to } = await coupleRecipients(c, year);
  if (!to.length) return;
  const promise = (await c.ref.collection('promises').doc(year).get()).data();
  await copyTo(to, {
    month: c.get('month'),
    day: c.get('day'),
    date: dateKey,
    forId: c.id,
    forName: coupleName(String(people[0].get('name') ?? ''), String(people[1].get('name') ?? '')),
    years: yearsMarried(c.get('year'), dateKey),
    photoUrls: (await Promise.all(people.map((p, i) => photoOf(p, uids[i] ?? null)))).filter((x) => !!x),
    hasApp: true,
  }, promise);
}

export const birthdaysToday = onSchedule({ schedule: 'every day 00:05', timeZone: 'America/Chicago' }, async () => {
  const today = centralDateKey(new Date());
  for (const d of await birthdaysOn(today)) await deliver(d, today).catch((e) => logger.warn('Promise copy failed', { id: d.id, error: String(e) }));
  for (const c of await anniversariesOn(today)) await deliverCouple(c, today).catch((e) => logger.warn('Anniversary copy failed', { id: c.id, error: String(e) }));
});

export const birthdayWishes = onSchedule({ schedule: 'every day 08:00', timeZone: 'America/Chicago' }, async () => {
  if (!dailyPushOn((await getFirestore().doc('church/info').get()).data(), 'birthdays')) return;
  const today = centralDateKey(new Date());
  const year = today.slice(0, 4);
  for (const d of await birthdaysOn(today)) {
    try {
      const hasPromise = (await d.ref.collection('promises').doc(year).get()).exists;
      const name = firstName(String(d.get('name') ?? ''));
      for (const t of (await birthdayRecipients(d, year)).to) {
        const p = t.kind === 'birthday' ? wishPush(name, hasPromise) : parentPush(name, childAge(d.get('year'), today), hasPromise);
        await queuePush({ ...p, uid: t.uid, route: 'home' });
      }
    } catch (e) {
      logger.warn('Wish failed', { id: d.id, error: String(e) });
    }
  }
  for (const c of await anniversariesOn(today)) {
    try {
      const { people, to } = await coupleRecipients(c, year);
      if (!to.length) continue;
      const hasPromise = (await c.ref.collection('promises').doc(year).get()).exists;
      const p = anniversaryPush(coupleName(String(people[0].get('name') ?? ''), String(people[1].get('name') ?? '')), yearsMarried(c.get('year'), today), hasPromise);
      for (const t of to) await queuePush({ ...p, uid: t.uid, route: 'home' });
    } catch (e) {
      logger.warn('Anniversary wish failed', { id: c.id, error: String(e) });
    }
  }
});

/** The day this year that [doc] (a person or couple) is celebrated, as YYYY-MM-DD. */
function dayThisYear(doc: Snap, year: string): string {
  const y = Number(year), m = Number(doc.get('month')), d = Number(doc.get('day'));
  const leap = (y % 4 === 0 && y % 100 !== 0) || y % 400 === 0;
  const day = m === 2 && d === 29 && !leap ? 28 : d;
  return `${year}-${String(m).padStart(2, '0')}-${String(day).padStart(2, '0')}`;
}

// A promise written or changed on (or after) the day reaches everyone at once; before the day,
// nobody may see it yet.
export const onBirthdayPromise = onDocumentWritten('birthdays/{id}/promises/{year}', async (event) => {
  const today = centralDateKey(new Date());
  if (event.params.year !== today.slice(0, 4)) return;
  const d = await getFirestore().doc(`birthdays/${event.params.id}`).get();
  if (!d.exists || d.get('month') == null) return;
  const day = dayThisYear(d, event.params.year);
  if (day <= today) await deliver(d, day);
});

export const onAnniversaryPromise = onDocumentWritten('anniversaries/{id}/promises/{year}', async (event) => {
  const today = centralDateKey(new Date());
  if (event.params.year !== today.slice(0, 4)) return;
  const c = await getFirestore().doc(`anniversaries/${event.params.id}`).get();
  if (!c.exists) return;
  const day = dayThisYear(c, event.params.year);
  if (day <= today) await deliverCouple(c, day);
});

export const onPromiseThanks = onDocumentUpdated('users/{uid}/promises/{key}', async (event) => {
  const before = event.data?.before.data(), after = event.data?.after.data();
  if (!after || before?.thanked === true || after.thanked !== true) return;
  const elder = typeof after.byUid === 'string' ? after.byUid : '';
  if (!elder) return;
  const u = await getAuth().getUser(event.params.uid).catch(() => null);
  const who = firstName(String((await getFirestore().doc(`users/${event.params.uid}`).get()).get('name') ?? u?.displayName ?? 'Someone'));
  const forName = String(after.forName ?? '');
  const what = after.kind === 'child' ? `For ${forName}’s birthday promise.` : after.kind === 'anniversary' ? 'For the anniversary promise.' : 'For the birthday promise.';
  await queuePush({ uid: elder, title: `${who} says thank you`, body: what, route: 'home' });
});

/**
 * users/{uid}.family {married, parent}: Edit profile shows the anniversary and children
 * switches only to those they apply to. Kept from the list (people with a linked account).
 */
async function refreshFamily(personIds: string[]) {
  const db = getFirestore();
  for (const id of new Set(personIds)) {
    try {
      const p = await db.doc(`birthdays/${id}`).get();
      const uid = p.get('uid');
      if (!p.exists || typeof uid !== 'string' || !uid) continue;
      const married = !(await db.collection('anniversaries').where('personIds', 'array-contains', id).limit(1).get()).empty;
      const parent = !(await db.collection('birthdays').where('parentIds', 'array-contains', id).limit(1).get()).empty;
      await db.doc(`users/${uid}`).set({ family: { married, parent } }, { merge: true });
    } catch (e) {
      logger.warn('Family flags failed', { id, error: String(e) });
    }
  }
}

export const onAnniversaryWritten = onDocumentWritten('anniversaries/{id}', async (event) => {
  const ids = [...((event.data?.before?.get('personIds') as string[] | undefined) ?? []), ...((event.data?.after?.get('personIds') as string[] | undefined) ?? [])];
  await refreshFamily(ids);
});

/**
 * Taking someone off the list (it goes to Recently deleted): their couple ends quietly, and
 * children lose them as a parent. A changed admin photo: the old file goes.
 */
export const onBirthdayPersonWritten = onDocumentWritten('birthdays/{id}', async (event) => {
  const db = getFirestore();
  const before = event.data?.before.data(), after = event.data?.after.data();
  const id = event.params.id;
  // Their own flags (linked now), and their parents' (a child added or taken off).
  await refreshFamily([
    id,
    ...((before?.parentIds as string[] | undefined) ?? []),
    ...((after?.parentIds as string[] | undefined) ?? []),
  ]);
  if (before && !after) {
    for (const c of (await db.collection('anniversaries').where('personIds', 'array-contains', id).get()).docs) await c.ref.delete();
    for (const k of (await db.collection('birthdays').where('parentIds', 'array-contains', id).get()).docs) await k.ref.update({ parentIds: FieldValue.arrayRemove(id) });
    return;
  }
  const old = typeof before?.listPhotoUrl === 'string' ? before.listPhotoUrl : '';
  if (old && old !== after?.listPhotoUrl) {
    const path = /\/o\/([^?]+)/.exec(old)?.[1];
    const name = path ? decodeURIComponent(path) : '';
    // Only the list's own photos (never a profile photo or someone else's file).
    if (name.startsWith('churchList/')) await getStorage().bucket().file(name).delete().catch(() => undefined);
  }
});

interface Row {
  line?: number;
  name?: string;
  month?: number;
  day?: number;
  year?: number | null;
  /** The birthday as written (empty: none given, which is fine for a parent or spouse). */
  raw?: string;
  phone?: string;
  email?: string;
  child?: boolean;
  parent?: string;
  parent2?: string;
  spouse?: string;
  anniversaryMonth?: number;
  anniversaryDay?: number;
  anniversaryYear?: number | null;
  anniversaryRaw?: string;
}

/**
 * The upload (wireframe Z9, with families): {rows, save}. Each row is matched to the list (phone,
 * email, then name + date) and to people in the app (phone or email). Parent 1, Parent 2 and
 * Spouse name another person in the file or the list (by phone, email or name). Returns the
 * counts, links, families, couples and problems; with save, writes them.
 */
export const importBirthdays = onCall({ ...callable, timeoutSeconds: 120 }, async (req) => {
  if (req.auth?.token.admin !== true) throw new HttpsError('permission-denied', 'Only church admins can do this.');
  const rows = (Array.isArray(req.data?.rows) ? req.data.rows : []) as Row[];
  if (!rows.length || rows.length > 3000) throw new HttpsError('invalid-argument', 'Add a file with 1 to 3,000 people.');
  const db = getFirestore();
  const list = await db.collection('birthdays').get();
  const byPhone = new Map<string, Doc>(), byEmail = new Map<string, Doc>(), byNameDate = new Map<string, Doc>();
  const listByName = new Map<string, string[]>();
  for (const d of list.docs) {
    if (d.get('phone')) byPhone.set(phoneKey(String(d.get('phone'))), d);
    if (d.get('email')) byEmail.set(String(d.get('email')).toLowerCase(), d);
    byNameDate.set(`${String(d.get('name')).toLowerCase()}|${d.get('month')}|${d.get('day')}`, d);
    const n = String(d.get('name') ?? '').toLowerCase().trim();
    listByName.set(n, [...(listByName.get(n) ?? []), d.id]);
  }
  // People in the app, by phone and email.
  const appPhone = new Map<string, string>(), appEmail = new Map<string, string>(), appName = new Map<string, { uid: string; contact: string }>();
  let page: string | undefined;
  do {
    const r = await getAuth().listUsers(1000, page);
    for (const u of r.users) {
      if (u.phoneNumber) appPhone.set(phoneKey(u.phoneNumber), u.uid);
      if (u.email && u.emailVerified) appEmail.set(u.email.toLowerCase(), u.uid);
      if (u.displayName) appName.set(u.displayName.toLowerCase(), { uid: u.uid, contact: u.email ?? u.phoneNumber ?? '' });
    }
    page = r.pageToken;
  } while (page);

  let created = 0, updated = 0, same = 0, linked = 0;
  const problems: { line: number | null; name: string; why: string }[] = [];
  const possible: { line: number | null; name: string; contact: string }[] = [];
  const seen = new Map<string, number>();
  const writes: { ref: FirebaseFirestore.DocumentReference; data: Record<string, unknown> }[] = [];
  // Each accepted row: its person id (new or existing), for families and couples.
  const accepted: { r: Row; line: number | null; name: string; id: string; existing: Doc | undefined }[] = [];
  const fileByPhone = new Map<string, string>(), fileByEmail = new Map<string, string>(), fileByName = new Map<string, string[]>();
  for (const r of rows) {
    const line = Number.isInteger(r.line) ? (r.line as number) : null;
    const name = String(r.name ?? '').trim().slice(0, 80);
    if (!name) {
      problems.push({ line, name: '', why: 'No name' });
      continue;
    }
    const hasDate = r.month != null && r.day != null;
    const wroteDate = String(r.raw ?? '').trim() !== '';
    if (!hasDate && wroteDate) {
      problems.push({ line, name, why: 'Birthday isn’t understood' });
      continue;
    }
    if (hasDate && !realDate(Number(r.month), Number(r.day))) {
      problems.push({ line, name, why: 'Birthday is not a real date' });
      continue;
    }
    const phone = String(r.phone ?? '').trim().slice(0, 30), email = String(r.email ?? '').trim().toLowerCase().slice(0, 120);
    const key = phone ? `p:${phoneKey(phone)}` : email ? `e:${email}` : `n:${name.toLowerCase()}|${r.month}|${r.day}`;
    if (seen.has(key)) {
      problems.push({ line, name, why: `In the file twice (L${seen.get(key)}, L${line}) · first one kept` });
      continue;
    }
    seen.set(key, line ?? 0);
    const existing = (phone && byPhone.get(phoneKey(phone))) || (email && byEmail.get(email)) || byNameDate.get(`${name.toLowerCase()}|${r.month}|${r.day}`) || undefined;
    const uid = (phone && appPhone.get(phoneKey(phone))) || (email && appEmail.get(email)) || (existing?.get('uid') as string | undefined) || null;
    if (uid) linked++;
    else if (appName.has(name.toLowerCase())) possible.push({ line, name, contact: appName.get(name.toLowerCase())!.contact });
    const data: Record<string, unknown> = {
      name,
      ...(hasDate ? { month: Number(r.month), day: Number(r.day) } : {}),
      ...(r.year ? { year: Number(r.year) } : {}),
      phone,
      email,
      ...(uid ? { uid } : {}),
      ...(r.child === true ? { child: true } : {}),
      source: 'upload',
      updatedAt: FieldValue.serverTimestamp(),
    };
    const ref = existing?.ref ?? db.collection('birthdays').doc();
    if (!existing) {
      created++;
      writes.push({ ref, data: { ...data, celebrate: true, createdAt: FieldValue.serverTimestamp() } });
    } else {
      const changed = existing.get('name') !== name || (hasDate && (existing.get('month') !== Number(r.month) || existing.get('day') !== Number(r.day)))
        || (phone && existing.get('phone') !== phone) || (email && existing.get('email') !== email) || (uid && existing.get('uid') !== uid)
        || (r.child === true && existing.get('child') !== true);
      if (changed) {
        updated++;
        writes.push({ ref, data });
      } else {
        same++;
      }
    }
    accepted.push({ r, line, name, id: ref.id, existing });
    if (phone) fileByPhone.set(phoneKey(phone), ref.id);
    if (email) fileByEmail.set(email, ref.id);
    fileByName.set(name.toLowerCase(), [...(fileByName.get(name.toLowerCase()) ?? []), ref.id]);
  }

  /** A person named in a Parent or Spouse cell: in the file first, then the list. */
  const find = (cell: string): { id?: string; why?: string } => {
    const c = cell.trim();
    if (!c) return {};
    if (c.includes('@')) {
      const id = fileByEmail.get(c.toLowerCase()) ?? byEmail.get(c.toLowerCase())?.id;
      return id ? { id } : { why: `“${c}” isn’t in the file or the list` };
    }
    if (/\d{7,}/.test(c.replace(/\D/g, ''))) {
      const id = fileByPhone.get(phoneKey(c)) ?? byPhone.get(phoneKey(c))?.id;
      return id ? { id } : { why: `“${c}” isn’t in the file or the list` };
    }
    const inFile = fileByName.get(c.toLowerCase()) ?? [];
    if (inFile.length === 1) return { id: inFile[0] };
    if (inFile.length > 1) return { why: `Two people are called “${c}”: use their phone or email` };
    const inList = listByName.get(c.toLowerCase()) ?? [];
    if (inList.length === 1) return { id: inList[0] };
    if (inList.length > 1) return { why: `Two people are called “${c}”: use their phone or email` };
    return { why: `“${c}” isn’t in the file or the list` };
  };

  // Families: a child's parents (up to 4, kept with any already set).
  let families = 0;
  const parentWrites = new Map<string, string[]>();
  for (const a of accepted) {
    const ids: string[] = [];
    for (const cell of [a.r.parent, a.r.parent2]) {
      const f = find(String(cell ?? ''));
      if (f.why) problems.push({ line: a.line, name: a.name, why: `Parent: ${f.why}` });
      else if (f.id && f.id !== a.id && !ids.includes(f.id)) ids.push(f.id);
    }
    if (!ids.length) continue;
    const had = ((a.existing?.get('parentIds') as string[] | undefined) ?? []).filter((x) => typeof x === 'string');
    const all = [...new Set([...had, ...ids])].slice(0, 4);
    if (all.length !== had.length || all.some((x) => !had.includes(x))) parentWrites.set(a.id, all);
    families++;
  }

  // Couples: Spouse + Anniversary. One couple per person; the same pair twice in the file is one.
  const couples = await db.collection('anniversaries').get();
  const coupleOf = new Map<string, FirebaseFirestore.QueryDocumentSnapshot>();
  for (const c of couples.docs) for (const p of (c.get('personIds') as string[] | undefined) ?? []) coupleOf.set(p, c);
  let couplesMade = 0;
  const coupleWrites: { ref: FirebaseFirestore.DocumentReference; data: Record<string, unknown> }[] = [];
  const pairDone = new Set<string>();
  for (const a of accepted) {
    const spouseCell = String(a.r.spouse ?? '').trim();
    const wroteAnniversary = String(a.r.anniversaryRaw ?? '').trim() !== '';
    if (!spouseCell && !wroteAnniversary) continue;
    if (!spouseCell) {
      problems.push({ line: a.line, name: a.name, why: 'Anniversary without a spouse' });
      continue;
    }
    const f = find(spouseCell);
    if (f.why || !f.id) {
      problems.push({ line: a.line, name: a.name, why: `Spouse: ${f.why ?? 'not found'}` });
      continue;
    }
    const pair = [a.id, f.id].sort().join('|');
    if (pairDone.has(pair)) continue;
    pairDone.add(pair);
    const m = a.r.anniversaryMonth, d = a.r.anniversaryDay;
    if (m == null || d == null || !realDate(Number(m), Number(d))) {
      problems.push({ line: a.line, name: a.name, why: wroteAnniversary ? 'Anniversary is not a real date' : 'Spouse without an anniversary date' });
      continue;
    }
    const mine = coupleOf.get(a.id), theirs = coupleOf.get(f.id);
    if ((mine && mine.id !== theirs?.id) || (theirs && theirs.id !== mine?.id)) {
      problems.push({ line: a.line, name: a.name, why: 'Already married to someone else on the list' });
      continue;
    }
    const data: Record<string, unknown> = {
      personIds: [a.id, f.id],
      month: Number(m),
      day: Number(d),
      ...(a.r.anniversaryYear ? { year: Number(a.r.anniversaryYear) } : {}),
      source: 'upload',
      updatedAt: FieldValue.serverTimestamp(),
    };
    if (mine) {
      if (mine.get('month') !== Number(m) || mine.get('day') !== Number(d) || (a.r.anniversaryYear && mine.get('year') !== Number(a.r.anniversaryYear))) coupleWrites.push({ ref: mine.ref, data });
    } else {
      coupleWrites.push({ ref: db.collection('anniversaries').doc(), data: { ...data, celebrate: true, createdAt: FieldValue.serverTimestamp() } });
    }
    couplesMade++;
  }

  if (req.data?.save === true) {
    const all = [
      ...writes.map((w) => ({ ref: w.ref, data: parentWrites.has(w.ref.id) ? { ...w.data, parentIds: parentWrites.get(w.ref.id) } : w.data })),
      ...[...parentWrites.entries()].filter(([id]) => !writes.some((w) => w.ref.id === id)).map(([id, ids]) => ({ ref: db.doc(`birthdays/${id}`), data: { parentIds: ids } as Record<string, unknown> })),
      ...coupleWrites,
    ];
    for (let i = 0; i < all.length; i += 400) {
      const b = db.batch();
      for (const w of all.slice(i, i + 400)) b.set(w.ref, w.data, { merge: true });
      await b.commit();
    }
    await db.collection('adminLog').add({
      action: 'import',
      collection: 'birthdays',
      docId: 'upload',
      summary: `Birthday list: ${created} new, ${updated} updated, ${families} families, ${couplesMade} couples`,
      uid: req.auth?.uid,
      at: FieldValue.serverTimestamp(),
    });
  }
  return { created, updated, same, linked, families, couples: couplesMade, possible, problems, saved: req.data?.save === true ? writes.length : 0 };
});

/**
 * Every account signed in to the app (not guests), with the name from their profile, for linking
 * people on the church family list to the app (Church family list › a person › App account, and
 * Possible matches). Admins only.
 */
export const appAccounts = onCall({ ...callable, timeoutSeconds: 60 }, async (req) => {
  if (req.auth?.token.admin !== true) throw new HttpsError('permission-denied', 'Only church admins can do this.');
  const db = getFirestore();
  const names = new Map<string, string>();
  for (const d of (await db.collection('users').select('name').get()).docs) {
    const n = d.get('name');
    if (typeof n === 'string' && n.trim()) names.set(d.id, n.trim());
  }
  const out: { uid: string; name: string; contact: string }[] = [];
  let page: string | undefined;
  do {
    const r = await getAuth().listUsers(1000, page);
    for (const u of r.users) {
      if (!u.providerData.length) continue; // a guest
      out.push({ uid: u.uid, name: names.get(u.uid) || u.displayName || u.email || u.phoneNumber || 'Member', contact: u.email || u.phoneNumber || '' });
    }
    page = r.pageToken;
  } while (page);
  return { accounts: out };
});
