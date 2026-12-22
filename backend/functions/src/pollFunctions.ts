/**
 * Quick polls (Home card). Members write only their own answer (polls/{id}/votes/{uid});
 * this keeps the poll's counts, so nobody can see who answered what.
 */
import { getFirestore } from 'firebase-admin/firestore';
import { onDocumentWritten } from 'firebase-functions/v2/firestore';

/** One number per option, from the answers (choices outside the options are ignored). */
export function pollCounts(options: number, choices: number[]): number[] {
  const c = new Array<number>(Math.max(0, options)).fill(0);
  for (const x of choices) if (Number.isInteger(x) && x >= 0 && x < c.length) c[x]++;
  return c;
}

export const onPollVote = onDocumentWritten('polls/{id}/votes/{uid}', async (event) => {
  const poll = getFirestore().doc(`polls/${event.params.id}`);
  const snap = await poll.get();
  if (!snap.exists) return;
  const options = (snap.get('options') as unknown[] | undefined)?.length ?? 0;
  const counts = await Promise.all(
    Array.from({ length: options }, async (_, i) => (await poll.collection('votes').where('choice', '==', i).count().get()).data().count),
  );
  await poll.update({ counts, total: counts.reduce((a, b) => a + b, 0) });
});
