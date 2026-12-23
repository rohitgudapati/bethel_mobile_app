/**
 * Birthdays, server side.
 *
 *   birthdaysTomorrow  9 AM Central: one push to the admins for tomorrow's birthdays (Mondays also
 *                      "Birthdays this week").
 *   birthdaysToday     12:05 AM Central: copies the elders' promise to each person in the app
 *                      (users/{uid}/promises/{year}), so they see it only from their day.
 *   birthdayWishes     8 AM Central: "Happy birthday, Samuel" to the person (and to the parents of
 *                      a child who isn't in the app).
 *   onBirthdayPromise  a promise written or changed on (or after) the day reaches the person at once.
 *   onPromiseThanks    "Say thanks" tells the elder who signed it.
 *   importBirthdays    (callable, admins) the upload: links rows to people in the app by phone or
 *                      email and reports what would change; with save, writes them.
 *
 * Firestore: birthdays/{id} {name, month, day, year?, uid?, phone, email, parentUids, child,
 * celebrate, note, cake{YYYY: true}, source}, birthdays/{id}/promises/{YYYY} {ref, text, word,
 * signed, byUid}, users/{uid}/promises/{YYYY} (a copy, plus thanked). Members never read birthdays/.
 */
import { getAuth } from 'firebase-admin/auth';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';
import { logger } from 'firebase-functions';
import { onDocumentUpdated, onDocumentWritten } from 'firebase-functions/v2/firestore';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { onSchedule } from 'firebase-functions/v2/scheduler';

import { usersWithClaim } from './adminFunctions';
import { addDaysKey, celebratedOn, dayBeforePush, firstName, phoneKey, realDate, wishPush } from './birthdays';
import { dailyPushOn } from './notify';
import { queuePush } from './notifyFunctions';
import { centralDateKey } from './quiz';
import { callable } from './security';

type Doc = FirebaseFirestore.QueryDocumentSnapshot;

/** The birthdays celebrated on [dateKey], without anyone who turned celebrations off. */
async function birthdaysOn(dateKey: string): Promise<Doc[]> {
  const db = getFirestore();
  const out: Doc[] = [];
  for (const { month, day } of celebratedOn(dateKey)) {
    const snap = await db.collection('birthdays').where('month', '==', month).where('day', '==', day).get();
    for (const d of snap.docs) {
      if (d.get('celebrate') === false) continue;
      const uid = d.get('uid');
      if (typeof uid === 'string' && uid && (await db.doc(`users/${uid}`).get()).get('celebrate') === false) continue;
      out.push(d);
    }
  }
  return out;
}

async function toAdmins(p: { title: string; body: string }) {
  for (const a of await usersWithClaim('admin')) {
    try {
      await queuePush({ ...p, uid: a.uid, route: 'home' });
    } catch (e) {
      logger.warn('Birthday push failed', { error: String(e) });
    }
  }
}

export const birthdaysTomorrow = onSchedule({ schedule: 'every day 09:00', timeZone: 'America/Chicago' }, async () => {
  if (!dailyPushOn((await getFirestore().doc('church/info').get()).data(), 'eldersBirthdays')) return;
  const today = centralDateKey(new Date());
  const tomorrow = addDaysKey(today, 1);
  const year = tomorrow.slice(0, 4);
  const people = await birthdaysOn(tomorrow);
  const list = await Promise.all(
    people.map(async (d) => ({ name: String(d.get('name') ?? 'Someone'), hasPromise: (await d.ref.collection('promises').doc(year).get()).exists })),
  );
  const p = dayBeforePush(list, tomorrow);
  if (p) await toAdmins(p);
  // Mondays: the week ahead.
  if (new Date(`${today}T12:00:00Z`).getUTCDay() === 1) {
    const week: string[] = [];
    for (let i = 0; i < 7; i++) {
      const k = addDaysKey(today, i);
      for (const d of await birthdaysOn(k)) week.push(`${d.get('name')} (${['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'][new Date(`${k}T12:00:00Z`).getUTCDay()]})`);
    }
    if (week.length > 1) await toAdmins({ title: 'Birthdays this week', body: `${week.length} birthdays: ${week.join(', ')}.` });
  }
});

/** Copies the promise for [dateKey]'s birthday to the person's own promises. */
async function deliver(d: FirebaseFirestore.DocumentSnapshot, dateKey: string) {
  const uid = d.get('uid');
  if (typeof uid !== 'string' || !uid) return;
  const year = dateKey.slice(0, 4);
  const promise = (await d.ref.collection('promises').doc(year).get()).data();
  const ref = getFirestore().doc(`users/${uid}/promises/${year}`);
  const was = (await ref.get()).data();
  await ref.set(
    {
      month: d.get('month'),
      day: d.get('day'),
      date: dateKey,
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

export const birthdaysToday = onSchedule({ schedule: 'every day 00:05', timeZone: 'America/Chicago' }, async () => {
  const today = centralDateKey(new Date());
  for (const d of await birthdaysOn(today)) await deliver(d, today).catch((e) => logger.warn('Promise copy failed', { id: d.id, error: String(e) }));
});

export const birthdayWishes = onSchedule({ schedule: 'every day 08:00', timeZone: 'America/Chicago' }, async () => {
  if (!dailyPushOn((await getFirestore().doc('church/info').get()).data(), 'birthdays')) return;
  const today = centralDateKey(new Date());
  const year = today.slice(0, 4);
  for (const d of await birthdaysOn(today)) {
    const hasPromise = (await d.ref.collection('promises').doc(year).get()).exists;
    const name = String(d.get('name') ?? '');
    const uid = d.get('uid');
    const to: string[] = typeof uid === 'string' && uid ? [uid] : [];
    const parents = ((d.get('parentUids') as unknown[]) ?? []).filter((x): x is string => typeof x === 'string');
    try {
      if (to.length) {
        const w = wishPush(firstName(name), hasPromise);
        await queuePush({ ...w, uid: to[0], route: 'home' });
      }
      if (!to.length) {
        for (const p of parents) await queuePush({ uid: p, title: `${firstName(name)}’s birthday today`, body: 'The Bethel family thanks God for your family today.', route: 'home' });
      }
    } catch (e) {
      logger.warn('Wish failed', { id: d.id, error: String(e) });
    }
  }
});

export const onBirthdayPromise = onDocumentWritten('birthdays/{id}/promises/{year}', async (event) => {
  const today = centralDateKey(new Date());
  if (event.params.year !== today.slice(0, 4)) return;
  const d = await getFirestore().doc(`birthdays/${event.params.id}`).get();
  if (!d.exists) return;
  const day = `${today.slice(0, 4)}-${String(d.get('month')).padStart(2, '0')}-${String(d.get('day')).padStart(2, '0')}`;
  // Only from the day (a later change is seen too): before it, the member mustn't see it yet.
  if (day <= today || celebratedOn(today).some((c) => c.month === d.get('month') && c.day === d.get('day'))) await deliver(d, day <= today ? day : today);
});

export const onPromiseThanks = onDocumentUpdated('users/{uid}/promises/{year}', async (event) => {
  const before = event.data?.before.data(), after = event.data?.after.data();
  if (!after || before?.thanked === true || after.thanked !== true) return;
  const elder = typeof after.byUid === 'string' ? after.byUid : '';
  if (!elder) return;
  const u = await getAuth().getUser(event.params.uid).catch(() => null);
  const who = firstName(String((await getFirestore().doc(`users/${event.params.uid}`).get()).get('name') ?? u?.displayName ?? 'Someone'));
  await queuePush({ uid: elder, title: `${who} says thank you`, body: 'For the birthday promise.', route: 'home' });
});

interface Row {
  line?: number;
  name?: string;
  month?: number;
  day?: number;
  year?: number | null;
  phone?: string;
  email?: string;
  parent?: string;
}

/**
 * The upload (wireframe Z9): {rows, save}. Each row is matched to the list (phone, email, then
 * name + date) and to people in the app (phone or email). Returns the counts, links, possible
 * matches and problems; with save, writes new and changed rows.
 */
export const importBirthdays = onCall({ ...callable, timeoutSeconds: 120 }, async (req) => {
  if (req.auth?.token.admin !== true) throw new HttpsError('permission-denied', 'Only church admins can do this.');
  const rows = (Array.isArray(req.data?.rows) ? req.data.rows : []) as Row[];
  if (!rows.length || rows.length > 3000) throw new HttpsError('invalid-argument', 'Add a file with 1 to 3,000 people.');
  const db = getFirestore();
  const list = await db.collection('birthdays').get();
  const byPhone = new Map<string, Doc>(), byEmail = new Map<string, Doc>(), byNameDate = new Map<string, Doc>();
  for (const d of list.docs) {
    if (d.get('phone')) byPhone.set(phoneKey(String(d.get('phone'))), d);
    if (d.get('email')) byEmail.set(String(d.get('email')).toLowerCase(), d);
    byNameDate.set(`${String(d.get('name')).toLowerCase()}|${d.get('month')}|${d.get('day')}`, d);
  }
  // People in the app, by phone and email.
  const appPhone = new Map<string, string>(), appEmail = new Map<string, string>(), appName = new Map<string, { uid: string; contact: string }>();
  let page: string | undefined;
  do {
    const r = await getAuth().listUsers(1000, page);
    for (const u of r.users) {
      if (u.phoneNumber) appPhone.set(phoneKey(u.phoneNumber), u.uid);
      if (u.email) appEmail.set(u.email.toLowerCase(), u.uid);
      if (u.displayName) appName.set(u.displayName.toLowerCase(), { uid: u.uid, contact: u.email ?? u.phoneNumber ?? '' });
    }
    page = r.pageToken;
  } while (page);

  let created = 0, updated = 0, same = 0, linked = 0;
  const problems: { line: number | null; name: string; why: string }[] = [];
  const possible: { line: number | null; name: string; contact: string }[] = [];
  const seen = new Map<string, number>();
  const writes: { ref: FirebaseFirestore.DocumentReference; data: Record<string, unknown> }[] = [];
  for (const r of rows) {
    const line = Number.isInteger(r.line) ? (r.line as number) : null;
    const name = String(r.name ?? '').trim().slice(0, 80);
    if (!name) {
      problems.push({ line, name: '', why: 'No name' });
      continue;
    }
    if (r.month == null || r.day == null) {
      problems.push({ line, name, why: 'No birthday' });
      continue;
    }
    if (!realDate(Number(r.month), Number(r.day))) {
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
    const existing = (phone && byPhone.get(phoneKey(phone))) || (email && byEmail.get(email)) || byNameDate.get(`${name.toLowerCase()}|${r.month}|${r.day}`);
    const uid = (phone && appPhone.get(phoneKey(phone))) || (email && appEmail.get(email)) || (existing?.get('uid') as string | undefined) || null;
    if (uid) linked++;
    else if (appName.has(name.toLowerCase())) possible.push({ line, name, contact: appName.get(name.toLowerCase())!.contact });
    const parentUid = r.parent ? appEmail.get(String(r.parent).toLowerCase()) ?? appPhone.get(phoneKey(String(r.parent))) : undefined;
    const data: Record<string, unknown> = {
      name,
      month: Number(r.month),
      day: Number(r.day),
      ...(r.year ? { year: Number(r.year) } : {}),
      phone,
      email,
      ...(uid ? { uid } : {}),
      ...(parentUid ? { parentUids: FieldValue.arrayUnion(parentUid) } : {}),
      source: 'upload',
      updatedAt: FieldValue.serverTimestamp(),
    };
    if (!existing) {
      created++;
      writes.push({ ref: db.collection('birthdays').doc(), data: { ...data, celebrate: true, createdAt: FieldValue.serverTimestamp() } });
    } else {
      const changed = existing.get('name') !== name || existing.get('month') !== Number(r.month) || existing.get('day') !== Number(r.day)
        || (phone && existing.get('phone') !== phone) || (email && existing.get('email') !== email) || (uid && existing.get('uid') !== uid);
      if (changed) {
        updated++;
        writes.push({ ref: existing.ref, data });
      } else {
        same++;
      }
    }
  }
  if (req.data?.save === true) {
    for (let i = 0; i < writes.length; i += 400) {
      const b = db.batch();
      for (const w of writes.slice(i, i + 400)) b.set(w.ref, w.data, { merge: true });
      await b.commit();
    }
    await db.collection('adminLog').add({
      action: 'import',
      collection: 'birthdays',
      docId: 'upload',
      summary: `Birthday list: ${created} new, ${updated} updated`,
      uid: req.auth?.uid,
      at: FieldValue.serverTimestamp(),
    });
  }
  return { created, updated, same, linked, possible, problems, saved: req.data?.save === true ? writes.length : 0 };
});
