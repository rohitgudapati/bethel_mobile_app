/**
 * Video comment safety, server side.
 *
 *   onCommentReported  a member reported a comment (videos/{videoId}/comments/{id}/reports/{uid}).
 *                      The comment is marked for a look (Church admin › Video comments) and, at
 *                      two reports from different members, hidden until an admin decides.
 */
import { getFirestore } from 'firebase-admin/firestore';
import { onDocumentCreated } from 'firebase-functions/v2/firestore';

import { REPORTS_TO_HIDE } from './prayerSafety';

export const onCommentReported = onDocumentCreated('videos/{videoId}/comments/{id}/reports/{uid}', async (event) => {
  const db = getFirestore();
  const ref = db.doc(`videos/${event.params.videoId}/comments/${event.params.id}`);
  const snap = await ref.get();
  if (!snap.exists) return;
  const count = (await ref.collection('reports').count().get()).data().count;
  const video = await db.doc(`videos/${event.params.videoId}`).get();
  const update: Record<string, unknown> = {
    reportCount: count,
    needsReview: true,
    videoTitle: String(video.get('title') ?? ''),
  };
  if (count >= REPORTS_TO_HIDE && snap.get('hidden') !== true) {
    update.hidden = true;
    update.hiddenReason = `Hidden after ${count} reports`;
  }
  await ref.update(update);
});
