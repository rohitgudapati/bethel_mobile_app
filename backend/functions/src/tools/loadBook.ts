/**
 * Loads ONE song book from its file into the live database, safely: only that book's songs and
 * its song count change (services, events, church details and everything admins edited are left
 * alone, unlike the first-time seed). Songs keep their ids, so members' favourites keep working.
 *
 *   Look first (writes nothing):
 *     GOOGLE_CLOUD_PROJECT=bethel-prayer-house-eb47e npm run load-book -- --book bethel-english=../../assets/songs/bethel_english.json
 *   Then load it:
 *     ... the same, plus --apply
 *   Songs the file doesn't have are kept; add --remove-missing to delete them.
 *
 * Needs `gcloud auth application-default login` first. The book's catalog file is rebuilt at the end,
 * so phones pick the new songs up the next time Songs refreshes.
 */
import { readFileSync } from 'node:fs';

import { getApps, initializeApp } from 'firebase-admin/app';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';

import { planBook } from '../bookLoad';
import { buildCatalog } from '../songCatalog';
import { SongBookEntry, songBookDocs } from './seed';

async function main() {
  const project = process.env.GOOGLE_CLOUD_PROJECT ?? process.env.GCLOUD_PROJECT;
  const i = process.argv.indexOf('--book');
  const arg = i >= 0 ? process.argv[i + 1] : '';
  if (!project || !arg?.includes('=')) {
    console.error('Usage: GOOGLE_CLOUD_PROJECT=<project> npm run load-book -- --book <bookId>=<file.json> [--apply] [--remove-missing]');
    process.exit(1);
  }
  const apply = process.argv.includes('--apply');
  const removeMissing = process.argv.includes('--remove-missing');
  const [bookId, file] = arg.split('=');
  const entries = JSON.parse(readFileSync(file, 'utf8')) as SongBookEntry[];
  if (!getApps().length) initializeApp({ projectId: project, storageBucket: process.env.STORAGE_BUCKET ?? `${project}.firebasestorage.app` });
  const db = getFirestore();

  const book = await db.doc(`songBooks/${bookId}`).get();
  if (!book.exists) {
    console.error(`There's no song book "${bookId}" in the database. Check the id (e.g. bethel-english).`);
    process.exit(1);
  }
  const snap = await db.collection('songs').where('bookId', '==', bookId).get();
  const existing = new Map(snap.docs.map((d) => [d.id, d.data()]));
  const plan = planBook(bookId, existing, songBookDocs(bookId, entries) as never);

  console.log(`${book.get('title')}: the file has ${entries.length} songs; the app has ${existing.size} now.`);
  console.log(`  new: ${plan.create.length}   changed: ${plan.update.length}   same: ${plan.same.length}   not in the file: ${plan.missing.length}`);
  for (const [id, title] of plan.missing.slice(0, 20)) console.log(`    not in the file: ${id} ${title}`);
  if (!apply) {
    console.log('Nothing was written. Run again with --apply to load it.');
    return;
  }

  const writes: ((b: FirebaseFirestore.WriteBatch) => void)[] = [];
  for (const [id, d] of plan.create) writes.push((b) => b.set(db.doc(`songs/${id}`), d));
  for (const [id, changed] of plan.update) writes.push((b) => b.set(db.doc(`songs/${id}`), changed, { merge: true }));
  if (removeMissing) for (const [id] of plan.missing) writes.push((b) => b.delete(db.doc(`songs/${id}`)));
  for (let k = 0; k < writes.length; k += 400) {
    const batch = db.batch();
    for (const w of writes.slice(k, k + 400)) w(batch);
    await batch.commit();
  }
  const count = plan.create.length + plan.update.length + plan.same.length + (removeMissing ? 0 : plan.missing.length);
  await db.doc(`songBooks/${bookId}`).set({ songCount: count, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
  const built = await buildCatalog(bookId);
  await db.collection('adminLog').add({
    action: 'import',
    collection: 'songs',
    docId: bookId,
    summary: `Loaded ${book.get('title')} from a file: ${plan.create.length} new, ${plan.update.length} changed`,
    by: 'Song book tool',
    at: FieldValue.serverTimestamp(),
  });
  console.log(`Done: ${book.get('title')} now has ${built} songs. Phones show them the next time Songs refreshes.`);
}

main().catch((e) => {
  console.error(e.message ?? e);
  process.exit(1);
});
