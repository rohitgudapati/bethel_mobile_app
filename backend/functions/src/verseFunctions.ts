/**
 * Verse of the day from the church's own list (Church admin › Verse of the day).
 *
 *   pickDailyVerse   every day at 12:02 AM Central: writes today's verse to verses/day-YYYY-MM-DD
 *                    (unless a pastor already set that day): a special-day verse, otherwise one
 *                    picked at random from the list without repeats. Until the church uploads a
 *                    list, the starter list (src/starterVerses.ts) is used.
 *   repickDailyVerse (callable, admins) picks another verse for today.
 *   saveVerseList    (callable, admins) {entries: [{ref, text}], replace} saves the list. The web
 *                    admin checks every reference and fills in the KJV text first.
 *   readVerseFile    (callable, admins) {files: [{name, data: base64}]} returns the file's lines
 *                    (Word, PDF or text), for the web admin to check.
 *
 * Firestore: verseList/meta {count, used, updatedAt, by}, verseListItems/{i} {i, ref, text}.
 */
import { getAuth } from 'firebase-admin/auth';
import { FieldValue, Timestamp, getFirestore } from 'firebase-admin/firestore';
import { HttpsError, onCall, CallableRequest } from 'firebase-functions/v2/https';
import { onSchedule } from 'firebase-functions/v2/scheduler';

import { centralDateKey } from './quiz';
import { callable } from './security';
import { readFile } from './songFiles';
import { STARTER_VERSES } from './starterVerses';
import { refreshStock } from './stock';
import { ListVerse, fixedVerseFor, pickUnused, verseDocId } from './verseList';

const MAX_VERSES = 5000;

export async function requireAdmin(req: CallableRequest): Promise<{ uid: string; name: string }> {
  if (!req.auth) throw new HttpsError('unauthenticated', 'Sign in first.');
  if (req.auth.token.admin !== true) throw new HttpsError('permission-denied', 'Only church admins can do this.');
  const u = await getAuth().getUser(req.auth.uid).catch(() => null);
  return { uid: req.auth.uid, name: u?.displayName || u?.email || u?.phoneNumber || 'An admin' };
}

/**
 * Writes the verse for [dayKey]. A pastor's verse for that day is never replaced; a verse picked
 * from the list is replaced only when [again]. Returns the verse that day now has.
 */
export async function pickVerseFor(dayKey: string, again = false): Promise<ListVerse & { pastor?: boolean }> {
  const db = getFirestore();
  const ref = db.doc(`verses/${verseDocId(dayKey)}`);
  const cur = await ref.get();
  if (cur.get('picked') === true && cur.get('reference')) return { ref: cur.get('reference'), text: cur.get('text') ?? '', pastor: true };
  if (!again && cur.get('fromList') === true && cur.get('reference')) return { ref: cur.get('reference'), text: cur.get('text') ?? '' };

  let verse = fixedVerseFor(dayKey);
  if (!verse) {
    const metaRef = db.doc('verseList/meta');
    verse = await db.runTransaction(async (tx) => {
      const meta = await tx.get(metaRef);
      const count = Number(meta.get('count') ?? 0);
      const own = count > 0;
      const size = own ? count : STARTER_VERSES.length;
      const usedField = own ? 'used' : 'starterUsed';
      const pick = pickUnused(size, (meta.get(usedField) as number[] | undefined) ?? []);
      let v: ListVerse;
      if (own) {
        const item = await tx.get(db.doc(`verseListItems/${pick.index}`));
        v = { ref: String(item.get('ref') ?? ''), text: String(item.get('text') ?? '') };
      } else {
        v = STARTER_VERSES[pick.index];
      }
      tx.set(metaRef, { [usedField]: pick.used }, { merge: true });
      return v;
    });
  }
  // Noon UTC is the morning of the same day in Chicago, inside the day the app looks for.
  await ref.set(
    { date: Timestamp.fromDate(new Date(`${dayKey}T12:00:00Z`)), reference: verse.ref, text: verse.text, fromList: true, picked: false },
    { merge: true },
  );
  return verse;
}

export const pickDailyVerse = onSchedule({ schedule: 'every day 00:02', timeZone: 'America/Chicago' }, async () => {
  await pickVerseFor(centralDateKey(new Date()));
  await refreshStock(getFirestore(), ['verses']);
});

export const repickDailyVerse = onCall(callable, async (req) => {
  const who = await requireAdmin(req);
  const day = centralDateKey(new Date());
  const cur = await getFirestore().doc(`verses/${verseDocId(day)}`).get();
  if (cur.get('picked') === true) throw new HttpsError('failed-precondition', 'A verse was set by hand for today. Change it in the list of days.');
  const v = await pickVerseFor(day, true);
  await getFirestore().collection('adminLog').add({
    action: 'edit',
    collection: 'verses',
    docId: verseDocId(day),
    summary: `Picked another verse for today: ${v.ref}`,
    by: who.name,
    uid: who.uid,
    at: FieldValue.serverTimestamp(),
  });
  return v;
});

export const saveVerseList = onCall(callable, async (req) => {
  const who = await requireAdmin(req);
  const raw = Array.isArray(req.data?.entries) ? (req.data.entries as unknown[]) : [];
  const replace = req.data?.replace !== false;
  const seen = new Set<string>();
  const entries: ListVerse[] = [];
  for (const r of raw) {
    const e = (r ?? {}) as Record<string, unknown>;
    const ref = typeof e.ref === 'string' ? e.ref.trim().slice(0, 80) : '';
    const text = typeof e.text === 'string' ? e.text.trim().slice(0, 2000) : '';
    if (!ref || !text || seen.has(ref.toLowerCase())) continue;
    seen.add(ref.toLowerCase());
    entries.push({ ref, text });
  }
  if (!entries.length) throw new HttpsError('invalid-argument', 'There are no verses to save.');

  const db = getFirestore();
  const metaRef = db.doc('verseList/meta');
  const meta = await metaRef.get();
  let start = replace ? 0 : Number(meta.get('count') ?? 0);
  if (!replace) {
    // Adding: skip verses the list already has.
    const have = await db.collection('verseListItems').select('ref').get();
    const known = new Set(have.docs.map((d) => String(d.get('ref')).toLowerCase()));
    for (let i = entries.length - 1; i >= 0; i--) if (known.has(entries[i].ref.toLowerCase())) entries.splice(i, 1);
    if (!entries.length) return { count: start, added: 0 };
  }
  if (start + entries.length > MAX_VERSES) throw new HttpsError('invalid-argument', `A list can have ${MAX_VERSES} verses at most.`);

  const ops: ((b: FirebaseFirestore.WriteBatch) => void)[] = [];
  if (replace) {
    const old = await db.collection('verseListItems').listDocuments();
    for (const d of old) ops.push((b) => b.delete(d));
    start = 0;
  }
  entries.forEach((e, k) => ops.push((b) => b.set(db.doc(`verseListItems/${start + k}`), { i: start + k, ref: e.ref, text: e.text })));
  for (let i = 0; i < ops.length; i += 400) {
    const batch = db.batch();
    for (const op of ops.slice(i, i + 400)) op(batch);
    await batch.commit();
  }
  const count = start + entries.length;
  await metaRef.set(
    { count, ...(replace ? { used: [] } : {}), updatedAt: FieldValue.serverTimestamp(), by: who.name },
    { merge: true },
  );
  await refreshStock(db, ['verses']);
  await db.collection('adminLog').add({
    action: 'import',
    collection: 'verses',
    docId: 'verseList',
    summary: replace ? `New verse list: ${count} verses` : `Added ${entries.length} verses to the list (${count} in all)`,
    by: who.name,
    uid: who.uid,
    at: FieldValue.serverTimestamp(),
  });
  return { count, added: entries.length };
});

export const readVerseFile = onCall({ ...callable, memory: '512MiB' as const, maxInstances: 3 }, async (req) => {
  await requireAdmin(req);
  const files = Array.isArray(req.data?.files) ? (req.data.files as { name?: unknown; data?: unknown }[]) : [];
  if (!files.length || files.length > 4) throw new HttpsError('invalid-argument', 'Add one to four files.');
  const lines: string[] = [];
  try {
    for (const f of files) {
      const bytes = new Uint8Array(Buffer.from(String(f.data ?? ''), 'base64'));
      if (bytes.length > 8 * 1024 * 1024) throw new Error('That file is too big (8 MB at most).');
      const r = await readFile(String(f.name ?? 'verses.txt'), bytes);
      if (r.entries) lines.push(...r.entries.map((e) => [e.r, e.t].filter(Boolean).join(' ')));
      for (const p of r.paras ?? []) lines.push(...p.text.split('\n'));
    }
  } catch (e) {
    throw new HttpsError('invalid-argument', e instanceof Error ? e.message : 'The file could not be read.');
  }
  return { lines: lines.map((l) => l.trim()).filter(Boolean).slice(0, 20000) };
});
