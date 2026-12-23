/**
 * Song book catalogs: one small file per book, so phones download a whole book once (and
 * again only after it changes) instead of reading hundreds of Firestore documents every time
 * someone opens Songs.
 *
 *   onSongWritten     an admin adds, changes or deletes a song → that book's catalog and
 *                     songCount are rebuilt. Bulk imports (the seed script) don't trigger
 *                     rebuilds; they run buildAllCatalogs once at the end.
 *   nightlyCatalogs   every night, every book: a safety net.
 *
 * The file is catalog/<bookId>.json in Storage (gzip), and songBooks/<bookId> gets
 * catalogUrl and catalogVersion; the app keeps the file until the version changes.
 */
import { createHash } from 'crypto';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';
import { getDownloadURL, getStorage } from 'firebase-admin/storage';
import { logger } from 'firebase-functions';
import { onDocumentWritten } from 'firebase-functions/v2/firestore';
import { onSchedule } from 'firebase-functions/v2/scheduler';

/** A song as it goes into the catalog file (short keys keep the file small). */
export function catalogEntry(id: string, m: FirebaseFirestore.DocumentData) {
  const lyrics = (m.lyrics ?? {}) as Record<string, string>;
  const e: Record<string, unknown> = { id, n: m.number ?? 0, t: m.title ?? '' };
  if (m.altTitle) e.tt = m.altTitle;
  if (m.reference) e.r = m.reference;
  if (m.referenceTelugu) e.rt = m.referenceTelugu;
  if (Array.isArray(m.refs) && m.refs.length) e.v = m.refs.filter((r: unknown) => typeof r === 'string' && r.trim()).slice(0, 12);
  if (m.lyricist) e.a = m.lyricist;
  if (lyrics.Telugu) e.te = lyrics.Telugu;
  if (lyrics.English) e.en = lyrics.English;
  if (m.chordKey) e.k = m.chordKey;
  if (m.chords) e.c = m.chords;
  if (m.audioUrl) e.au = m.audioUrl;
  return e;
}

/**
 * Rebuilds when an admin changed it (the app stamps updatedBy and updatedAt) or deleted it.
 * A write that leaves both stamps as they were came from a bulk tool, which rebuilds once itself.
 */
export function shouldRebuild(before: FirebaseFirestore.DocumentData | undefined, after: FirebaseFirestore.DocumentData | undefined): boolean {
  if (!after) return !!before;
  if (typeof after.updatedBy !== 'string' || !after.updatedBy) return false;
  if (!before) return true;
  const stamp = (m: FirebaseFirestore.DocumentData) => JSON.stringify([m.updatedBy ?? null, m.updatedAt ?? null]);
  return stamp(before) !== stamp(after);
}

/** While a bulk tool works on a book (songBooks/{id}.bulkUntil in the future), single rebuilds wait. */
async function inBulk(bookId: string): Promise<boolean> {
  const until = (await getFirestore().doc(`songBooks/${bookId}`).get()).get('bulkUntil');
  return typeof until?.toMillis === 'function' && until.toMillis() > Date.now();
}

/** A fingerprint of a catalog file's contents: the same songs give the same hash. */
export function catalogHash(json: string): string {
  return createHash('sha256').update(json).digest('hex').slice(0, 32);
}

export async function buildCatalog(bookId: string): Promise<number> {
  const db = getFirestore();
  const snap = await db.collection('songs').where('bookId', '==', bookId).get();
  const entries = snap.docs.map((d) => catalogEntry(d.id, d.data())).sort((a, b) => (a.n as number) - (b.n as number));
  const json = JSON.stringify(entries);
  const hash = catalogHash(json);
  // Nothing changed (the nightly safety net, usually): keep the version, so phones don't
  // download the whole book again every day.
  const current = (await db.doc(`songBooks/${bookId}`).get()).data();
  if (current?.catalogHash === hash && typeof current?.catalogUrl === 'string' && current.catalogUrl) return entries.length;
  const file = getStorage().bucket().file(`catalog/${bookId}.json`);
  await file.save(json, {
    gzip: true,
    contentType: 'application/json',
    metadata: { cacheControl: 'public, max-age=300' },
  });
  const url = await getDownloadURL(file);
  await db.doc(`songBooks/${bookId}`).set(
    { songCount: entries.length, catalogUrl: url, catalogVersion: Date.now(), catalogHash: hash, catalogBuiltAt: FieldValue.serverTimestamp() },
    { merge: true },
  );
  return entries.length;
}

export async function buildAllCatalogs() {
  const books = await getFirestore().collection('songBooks').get();
  for (const b of books.docs) {
    const n = await buildCatalog(b.id);
    logger.info('Catalog built', { book: b.id, songs: n });
  }
}

export const onSongWritten = onDocumentWritten('songs/{id}', async (event) => {
  const before = event.data?.before?.data();
  const after = event.data?.after?.data();
  if (!shouldRebuild(before, after)) return;
  const books = new Set([before?.bookId, after?.bookId].filter((b): b is string => typeof b === 'string' && b.length > 0));
  for (const b of books) if (!(await inBulk(b))) await buildCatalog(b);
});

export const nightlyCatalogs = onSchedule({ schedule: 'every day 03:00', timeZone: 'America/Chicago' }, buildAllCatalogs);
