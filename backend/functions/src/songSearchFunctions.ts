import { Timestamp, getFirestore } from 'firebase-admin/firestore';
import { onSchedule } from 'firebase-functions/v2/scheduler';

/** Song searches are kept 120 days for the admins' report (Church admin › Song searches), then removed. */
export const trimSongSearches = onSchedule({ schedule: 'every day 02:30', timeZone: 'America/Chicago', timeoutSeconds: 300 }, async () => {
  const db = getFirestore();
  const before = Timestamp.fromMillis(Date.now() - 120 * 24 * 3600 * 1000);
  for (;;) {
    const old = await db.collection('songSearches').where('at', '<', before).limit(400).get();
    if (old.empty) return;
    const batch = db.batch();
    for (const d of old.docs) batch.delete(d.ref);
    await batch.commit();
  }
});
