/**
 * Prayer wall safety, server side.
 *
 *   onPrayerCreated   checks a new public request again (in case an old app skipped the check)
 *                     and holds it for a quick look when it has a link, phone number, email or
 *                     bad words, or when admins turned on "approve every request first".
 *   onPrayerReported  at two reports from different members the request hides until an admin
 *                     looks (Church admin › Prayer wall › Needs a look).
 */
import { getFirestore } from 'firebase-admin/firestore';
import { onDocumentCreated } from 'firebase-functions/v2/firestore';

import { REPORTS_TO_HIDE, prayerHoldReason } from './prayerSafety';
import { countCall } from './security';

export const onPrayerCreated = onDocumentCreated('prayerRequests/{id}', async (event) => {
  const d = event.data?.data();
  if (!d) return;
  // More than 5 requests in an hour from one person: hold the rest for a look (stops spam).
  if (d.uid && !(await countCall('prayer', String(d.uid), 5, 60 * 60 * 1000))) {
    await event.data!.ref.update({ public: false, held: true, heldReason: 'Many requests at once', needsReview: true });
    return;
  }
  if (d.public !== true) return;
  const approval = (await getFirestore().doc('church/info').get()).get('prayerApproval') === true;
  const reason = approval ? 'Waiting for approval' : prayerHoldReason(String(d.request ?? ''));
  if (!reason) return;
  await event.data!.ref.update({ public: false, held: true, heldReason: reason, needsReview: true });
});

export const onPrayerReported = onDocumentCreated('prayerRequests/{id}/reports/{uid}', async (event) => {
  const ref = getFirestore().doc(`prayerRequests/${event.params.id}`);
  const count = (await ref.collection('reports').count().get()).data().count;
  if (count < REPORTS_TO_HIDE) return;
  const snap = await ref.get();
  if (!snap.exists || snap.get('hidden') === true) return;
  await ref.update({ public: false, hidden: true, hiddenReason: `Hidden after ${count} reports`, needsReview: true });
});
