import { FieldValue, getFirestore } from 'firebase-admin/firestore';
import { HttpsError, onCall } from 'firebase-functions/v2/https';

import { checkUploads } from './questionUpload';
import { questionId } from './quiz';
import { callable } from './security';
import { refreshStock } from './stock';
import { requireAdmin } from './verseFunctions';

const MAX = 3000;

/**
 * triviaUpload (callable, admins) {questions, save}: checks uploaded trivia questions and
 * returns a report; with save, also adds the good ones to the bank (status ready, unused).
 */
export const triviaUpload = onCall({ ...callable, timeoutSeconds: 120, memory: '512MiB' as const }, async (req) => {
  const who = await requireAdmin(req);
  const items = Array.isArray(req.data?.questions) ? (req.data.questions as unknown[]) : [];
  if (!items.length) throw new HttpsError('invalid-argument', 'There are no questions in this file.');
  if (items.length > MAX) throw new HttpsError('invalid-argument', `Upload ${MAX} questions at most at a time.`);
  const db = getFirestore();
  const bank = (await db.collection('questionBank').select('q').get()).docs.map((d) => ({ id: d.id, q: String(d.get('q') ?? '') }));
  const report = checkUploads(items as Record<string, unknown>[], bank);
  const good = report.filter((r) => r.ok && r.doc);

  if (req.data?.save === true && good.length) {
    for (let i = 0; i < good.length; i += 400) {
      const batch = db.batch();
      for (const r of good.slice(i, i + 400)) {
        batch.set(db.collection('questionBank').doc(questionId(r.doc!.q)), {
          ...r.doc,
          status: 'ready',
          usedOn: null,
          source: 'upload',
          by: who.name,
          createdAt: FieldValue.serverTimestamp(),
        });
      }
      await batch.commit();
    }
    await refreshStock(db, ['trivia']);
    await db.collection('adminLog').add({
      action: 'import',
      collection: 'questionBank',
      docId: 'upload',
      summary: `Uploaded ${good.length} trivia questions`,
      by: who.name,
      uid: who.uid,
      at: FieldValue.serverTimestamp(),
    });
  }
  return {
    saved: req.data?.save === true ? good.length : 0,
    ready: good.length,
    duplicates: report.filter((r) => r.duplicate).length,
    problems: report
      .filter((r) => !r.ok && !r.duplicate)
      .map((r) => ({ index: r.index, line: r.line, q: r.q, why: r.why })),
    repeats: report.filter((r) => r.duplicate).map((r) => ({ index: r.index, line: r.line, q: r.q, why: r.why })),
  };
});
