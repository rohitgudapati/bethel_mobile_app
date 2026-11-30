/**
 * Adds accepted trivia questions to the bank (Firestore `questionBank`), ready to be picked.
 * Only files from backend/questions/accepted/ — questions that passed every check.
 *
 *   Emulator:   FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 npm run import-questions -- ../questions/accepted/batch-001.json
 *   Production: GOOGLE_CLOUD_PROJECT=bethel-prayer-house-eb47e npm run import-questions -- ../questions/accepted/*.json --production
 *   (one file, several, or all of them at once)
 *               (needs `gcloud auth application-default login` first)
 *
 * A question already in the bank (same text, or a near copy of one) is skipped, so running
 * it twice is safe.
 */
import { readFileSync } from 'node:fs';
import { basename, resolve } from 'node:path';

import { initializeApp } from 'firebase-admin/app';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';

import { DraftQuestion, typeOf } from '../questions';
import { questionId, similarity } from '../quiz';

async function main() {
  const files = process.argv.slice(2).filter((a) => !a.startsWith('--')).map((f) => resolve(f));
  if (files.length === 0) throw new Error('Usage: import-questions <accepted/batch-NNN.json …> [--production]');
  for (const file of files) {
    // Compare with forward slashes so the check also works with Windows paths.
    if (!file.replace(/\\/g, '/').includes('/accepted/')) throw new Error(`Only import files from backend/questions/accepted/ (they passed every check): ${file}`);
  }
  const production = process.argv.includes('--production');
  if (!production && !process.env.FIRESTORE_EMULATOR_HOST) throw new Error('Set FIRESTORE_EMULATOR_HOST, or pass --production.');
  initializeApp(process.env.GOOGLE_CLOUD_PROJECT ? { projectId: process.env.GOOGLE_CLOUD_PROJECT } : undefined);
  const db = getFirestore();

  const bank = (await db.collection('questionBank').select('q').get()).docs.map((d) => ({ id: d.id, q: String(d.get('q') ?? '') }));
  let total = 0;
  for (const file of files) total += await importFile(db, file, bank);
  console.log(`Done: ${total} questions added in all. The bank now holds ${bank.length}.`);
}

async function importFile(db: FirebaseFirestore.Firestore, file: string, bank: { id: string; q: string }[]): Promise<number> {
  const questions = JSON.parse(readFileSync(file, 'utf8')) as DraftQuestion[];
  const source = basename(file, '.json');
  let added = 0, skipped = 0;
  let batch = db.batch(), inBatch = 0;
  for (const q of questions) {
    const id = questionId(q.q);
    if (bank.some((b) => b.id === id || similarity(b.q, q.q) >= 0.6)) {
      skipped++;
      continue;
    }
    batch.set(db.collection('questionBank').doc(id), {
      q: q.q,
      type: typeOf(q),
      choices: q.choices,
      answer: q.answer,
      ref: q.ref,
      quote: q.quote,
      level: q.level ?? 'hard',
      status: 'ready',
      usedOn: null,
      reports: 0,
      source,
      createdAt: FieldValue.serverTimestamp(),
    });
    bank.push({ id, q: q.q });
    added++;
    if (++inBatch === 400) {
      await batch.commit();
      batch = db.batch();
      inBatch = 0;
    }
  }
  if (inBatch) await batch.commit();
  console.log(`${source}: ${added} added, ${skipped} skipped (already in the bank).`);
  return added;
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
