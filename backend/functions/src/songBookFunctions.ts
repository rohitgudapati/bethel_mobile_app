/**
 * Song books from files, for admins (Admin › Songs › a book › Update from a file).
 *
 *   readSongBook   (callable, admins) {files: [{name, data: base64}], bookId?, mode}
 *                  Reads the files and, for an existing book, works out what would change.
 *                  Writes nothing.
 *   applySongBook  (callable, admins) {bookId? | newBook: {title, language}, mode, entries, keep?}
 *                  Saves a backup of the book, writes the songs (only that book changes; songs
 *                  keep their ids, so favourites stay), rebuilds its catalog and notes it in
 *                  History. `keep` lists song numbers a replace must not remove.
 *   undoSongBook   (callable, admins) {backupId} puts the book back as it was before.
 *   deleteSongBook (callable, admins) {bookId} backs the book up, then deletes it and its songs.
 *                  It shows in Recently deleted for 30 days; putting it back runs undoSongBook.
 */
import { randomUUID } from 'crypto';
import { getAuth } from 'firebase-admin/auth';
import { FieldValue, Timestamp, getFirestore } from 'firebase-admin/firestore';
import { getStorage } from 'firebase-admin/storage';
import { HttpsError, onCall, CallableRequest } from 'firebase-functions/v2/https';

import { BookMode, planBook } from './bookLoad';
import { callable } from './security';
import { buildCatalog } from './songCatalog';
import { readSongFiles } from './songFiles';
import { SongBookEntry, songBookDocs } from './tools/seed';

const MAX_SONGS = 3000;
// Admins only and rarely used: a few copies at most, so a flood of calls can't run up the bill.
const opts = { ...callable, memory: '1GiB' as const, timeoutSeconds: 300, maxInstances: 3 };

async function requireAdmin(req: CallableRequest): Promise<{ uid: string; name: string }> {
  if (!req.auth) throw new HttpsError('unauthenticated', 'Sign in first.');
  if (req.auth.token.admin !== true) throw new HttpsError('permission-denied', 'Only church admins can do this.');
  const u = await getAuth().getUser(req.auth.uid).catch(() => null);
  return { uid: req.auth.uid, name: u?.displayName || u?.email || u?.phoneNumber || 'An admin' };
}

const modeOf = (v: unknown): BookMode => (v === 'replace' ? 'replace' : 'update');

async function bookSongs(bookId: string) {
  const snap = await getFirestore().collection('songs').where('bookId', '==', bookId).get();
  return new Map(snap.docs.map((d) => [d.id, d.data() as Record<string, unknown>]));
}

const numberOf = (id: string) => Number(id.slice(id.lastIndexOf('-') + 1));

/** The bits of a song the preview shows next to the file's version. */
function brief(m: Record<string, unknown>) {
  return {
    title: m.title ?? '',
    altTitle: m.altTitle ?? '',
    reference: m.reference ?? '',
    referenceTelugu: m.referenceTelugu ?? '',
    lyricist: m.lyricist ?? '',
    lyrics: m.lyrics ?? {},
  };
}

export const readSongBook = onCall(opts, async (req) => {
  await requireAdmin(req);
  const files = Array.isArray(req.data?.files) ? (req.data.files as { name?: unknown; data?: unknown }[]) : [];
  if (!files.length || files.length > 4) throw new HttpsError('invalid-argument', 'Add one to four files.');
  const decoded = files.map((f) => ({ name: String(f.name ?? 'songs.txt'), bytes: new Uint8Array(Buffer.from(String(f.data ?? ''), 'base64')) }));
  if (decoded.reduce((n, f) => n + f.bytes.length, 0) > 12 * 1024 * 1024) throw new HttpsError('invalid-argument', 'The files are too big (12 MB at most).');

  let read;
  try {
    read = await readSongFiles(decoded);
  } catch (e) {
    throw new HttpsError('invalid-argument', e instanceof Error ? e.message : 'The file could not be read.');
  }
  if (read.entries.length > MAX_SONGS) throw new HttpsError('invalid-argument', `That's ${read.entries.length} songs; a book can have ${MAX_SONGS} at most.`);

  const bookId = typeof req.data?.bookId === 'string' ? req.data.bookId : '';
  if (!bookId) return { ...read, plan: null, current: {} };
  const existing = await bookSongs(bookId);
  const plan = planBook(bookId, existing, songBookDocs(bookId, read.entries) as never, modeOf(req.data?.mode));
  const current: Record<number, unknown> = {};
  for (const [id] of [...plan.update, ...plan.missing]) current[numberOf(id)] = brief(existing.get(id)!);
  return {
    ...read,
    current,
    plan: {
      create: plan.create.map(([id]) => numberOf(id)),
      update: plan.update.map(([id, changed]) => ({ n: numberOf(id), fields: Object.keys(changed) })),
      same: plan.same.map(numberOf),
      missing: plan.missing.map(([id, title]) => ({ n: numberOf(id), title })),
      check: plan.check.map(([id, was]) => ({ n: numberOf(id), was })),
      existing: existing.size,
    },
  };
});

function cleanEntries(raw: unknown): SongBookEntry[] {
  if (!Array.isArray(raw) || !raw.length) throw new HttpsError('invalid-argument', 'There are no songs to save.');
  if (raw.length > MAX_SONGS) throw new HttpsError('invalid-argument', `A book can have ${MAX_SONGS} songs at most.`);
  const seen = new Set<number>();
  return raw.map((r) => {
    const e = (r ?? {}) as Record<string, unknown>;
    const n = Number(e.n);
    if (!Number.isInteger(n) || n < 1 || n > 99999) throw new HttpsError('invalid-argument', `A song has a wrong number (${String(e.n)}).`);
    if (seen.has(n)) throw new HttpsError('invalid-argument', `Number ${n} is used twice.`);
    seen.add(n);
    const s = (k: string) => (typeof e[k] === 'string' ? (e[k] as string).trim().slice(0, 20000) : '');
    const out: SongBookEntry = { n, t: s('t') || s('tt') || `Song ${n}` };
    for (const k of ['tt', 'r', 'rt', 'te', 'en', 'a'] as const) if (s(k)) out[k] = s(k);
    return out;
  });
}

const slug = (s: string) => s.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '');

/** Writes in batches, with the book marked busy so the per-song trigger doesn't rebuild 900 times. */
async function commit(bookId: string, ops: ((b: FirebaseFirestore.WriteBatch) => void)[]) {
  const db = getFirestore();
  await db.doc(`songBooks/${bookId}`).set({ bulkUntil: Timestamp.fromMillis(Date.now() + 10 * 60_000) }, { merge: true });
  for (let i = 0; i < ops.length; i += 400) {
    const batch = db.batch();
    for (const op of ops.slice(i, i + 400)) op(batch);
    await batch.commit();
  }
  await db.doc(`songBooks/${bookId}`).set({ bulkUntil: FieldValue.delete() }, { merge: true });
}

export const applySongBook = onCall(opts, async (req) => {
  const who = await requireAdmin(req);
  const db = getFirestore();
  const mode = modeOf(req.data?.mode);
  const entries = cleanEntries(req.data?.entries);
  const keep = new Set<number>(Array.isArray(req.data?.keep) ? (req.data.keep as unknown[]).map(Number) : []);

  // The book: an existing one, or a new one made now.
  let bookId = typeof req.data?.bookId === 'string' ? req.data.bookId : '';
  let createdBook = false;
  if (!bookId) {
    const title = String(req.data?.newBook?.title ?? '').trim();
    if (!title) throw new HttpsError('invalid-argument', 'Give the new song book a name.');
    const language = ['English', 'Telugu', 'Both'].includes(req.data?.newBook?.language) ? req.data.newBook.language : 'English';
    bookId = slug(title) || `book-${Date.now()}`;
    if ((await db.doc(`songBooks/${bookId}`).get()).exists) throw new HttpsError('already-exists', `There's already a song book called ${title}.`);
    const last = await db.collection('songBooks').orderBy('order', 'desc').limit(1).get();
    const order = last.empty ? 0 : Number(last.docs[0].get('order') ?? 0) + 1;
    await db.doc(`songBooks/${bookId}`).set({ title, language, order, songCount: 0 });
    createdBook = true;
  }
  const book = await db.doc(`songBooks/${bookId}`).get();
  if (!book.exists) throw new HttpsError('not-found', 'That song book is gone.');
  const title = String(book.get('title') ?? bookId);

  const existing = await bookSongs(bookId);
  const plan = planBook(bookId, existing, songBookDocs(bookId, entries) as never, mode);

  // A backup first, so the change can be undone.
  const backupId = randomUUID();
  const path = `backups/songBooks/${bookId}/${backupId}.json`;
  await getStorage()
    .bucket()
    .file(path)
    .save(JSON.stringify([...existing].map(([id, data]) => ({ id, data }))), { gzip: true, contentType: 'application/json', resumable: false });

  const remove = mode === 'replace' ? plan.missing.filter(([id]) => !keep.has(numberOf(id))) : [];
  const ops: ((b: FirebaseFirestore.WriteBatch) => void)[] = [];
  for (const [id, d] of plan.create) ops.push((b) => b.set(db.doc(`songs/${id}`), d));
  for (const [id, changed] of plan.update) ops.push((b) => b.set(db.doc(`songs/${id}`), changed, { merge: true }));
  for (const [id] of remove) ops.push((b) => b.delete(db.doc(`songs/${id}`)));
  await commit(bookId, ops);

  const total = existing.size + plan.create.length - remove.length;
  await db.doc(`songBooks/${bookId}`).set({ songCount: total, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
  await buildCatalog(bookId);

  const summary =
    `${mode === 'replace' ? 'Replaced' : createdBook ? 'Made' : 'Updated'} ${title} from a file: ` +
    `${plan.create.length} new, ${plan.update.length} changed${remove.length ? `, ${remove.length} removed` : ''}`;
  await db.doc(`songBookBackups/${backupId}`).set({
    bookId,
    title,
    path,
    count: existing.size,
    createdBook,
    summary,
    by: who.name,
    uid: who.uid,
    at: FieldValue.serverTimestamp(),
  });
  await db.collection('adminLog').add({
    action: 'import',
    collection: 'songs',
    docId: bookId,
    backupId,
    summary,
    by: who.name,
    uid: who.uid,
    at: FieldValue.serverTimestamp(),
  });
  return { bookId, backupId, added: plan.create.length, changed: plan.update.length, removed: remove.length, total };
});

export const undoSongBook = onCall(opts, async (req) => {
  const who = await requireAdmin(req);
  const db = getFirestore();
  const backupId = String(req.data?.backupId ?? '');
  if (!/^[0-9a-f-]{36}$/.test(backupId)) throw new HttpsError('invalid-argument', 'Which update should be undone?');
  const ref = db.doc(`songBookBackups/${backupId}`);
  const backup = await ref.get();
  if (!backup.exists) throw new HttpsError('not-found', 'That update can’t be undone any more.');
  if (backup.get('restoredAt')) throw new HttpsError('failed-precondition', 'That update was already undone.');
  const bookId = String(backup.get('bookId'));
  const [buf] = await getStorage().bucket().file(String(backup.get('path'))).download();
  const saved = JSON.parse(buf.toString('utf8')) as { id: string; data: Record<string, unknown> }[];
  const deletedBook = backup.get('deletedBook') === true;
  if (deletedBook) {
    // The whole book was deleted: make it again as it was, before its songs come back.
    if ((await db.doc(`songBooks/${bookId}`).get()).exists) {
      throw new HttpsError('already-exists', `There's a song book called ${String(backup.get('title') ?? bookId)} again. Rename or delete it first.`);
    }
    await db.doc(`songBooks/${bookId}`).set({ ...((backup.get('bookData') as Record<string, unknown>) ?? {}), songCount: saved.length });
  }

  const keepIds = new Set(saved.map((s) => s.id));
  const current = await bookSongs(bookId);
  const ops: ((b: FirebaseFirestore.WriteBatch) => void)[] = [];
  for (const id of current.keys()) if (!keepIds.has(id)) ops.push((b) => b.delete(db.doc(`songs/${id}`)));
  for (const s of saved) ops.push((b) => b.set(db.doc(`songs/${s.id}`), s.data));
  await commit(bookId, ops);

  const title = String(backup.get('title') ?? bookId);
  if (backup.get('createdBook') === true) {
    await db.doc(`songBooks/${bookId}`).delete();
  } else {
    await db.doc(`songBooks/${bookId}`).set({ songCount: saved.length, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
    await buildCatalog(bookId);
  }
  await ref.set({ restoredAt: FieldValue.serverTimestamp(), restoredBy: who.name }, { merge: true });
  // Its entry in Recently deleted, if it had one, is done.
  for (const d of (await db.collection('deleted').where('backupId', '==', backupId).get()).docs) await d.ref.delete();
  await db.collection('adminLog').add({
    action: deletedBook ? 'restore' : 'undo',
    collection: deletedBook ? 'songBooks' : 'songs',
    docId: bookId,
    summary: deletedBook ? `Put back the song book ${title}` : `Undid the file update of ${title}`,
    by: who.name,
    uid: who.uid,
    at: FieldValue.serverTimestamp(),
  });
  return { bookId, total: saved.length };
});

export const deleteSongBook = onCall(opts, async (req) => {
  const who = await requireAdmin(req);
  const db = getFirestore();
  const bookId = String(req.data?.bookId ?? '');
  if (!/^[a-z0-9-]{1,80}$/.test(bookId)) throw new HttpsError('invalid-argument', 'Which song book?');
  const book = await db.doc(`songBooks/${bookId}`).get();
  if (!book.exists) throw new HttpsError('not-found', 'That song book is gone already.');
  const bookData = { ...(book.data() as Record<string, unknown>) };
  delete bookData.bulkUntil;
  const title = String(bookData.title ?? bookId);
  const existing = await bookSongs(bookId);

  // A backup first, like a file update, so it can be put back.
  const backupId = randomUUID();
  const path = `backups/songBooks/${bookId}/${backupId}.json`;
  await getStorage()
    .bucket()
    .file(path)
    .save(JSON.stringify([...existing].map(([id, data]) => ({ id, data }))), { gzip: true, contentType: 'application/json', resumable: false });
  const summary = `Deleted the song book ${title} (${existing.size} songs)`;
  await db.doc(`songBookBackups/${backupId}`).set({
    bookId,
    title,
    path,
    count: existing.size,
    deletedBook: true,
    bookData,
    summary,
    by: who.name,
    uid: who.uid,
    at: FieldValue.serverTimestamp(),
  });

  await commit(bookId, [...existing.keys()].map((id) => (b: FirebaseFirestore.WriteBatch) => b.delete(db.doc(`songs/${id}`))));
  await db.doc(`songBooks/${bookId}`).delete();
  await getStorage().bucket().file(`catalog/${bookId}.json`).delete().catch(() => undefined);

  // Recently deleted (30 days): putting it back there runs undoSongBook with this backup.
  await db.collection('deleted').add({
    collection: 'songBooks',
    docId: bookId,
    data: { title, songCount: existing.size },
    backupId,
    summary,
    by: who.name,
    deletedAt: FieldValue.serverTimestamp(),
  });
  await db.collection('adminLog').add({
    action: 'delete',
    collection: 'songBooks',
    docId: bookId,
    backupId,
    summary,
    by: who.name,
    uid: who.uid,
    at: FieldValue.serverTimestamp(),
  });
  return { bookId, backupId, removed: existing.size };
});
