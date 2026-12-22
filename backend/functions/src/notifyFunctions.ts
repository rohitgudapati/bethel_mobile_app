/**
 * Push notifications (Firebase Cloud Messaging).
 *
 *   onLiveChanged          church/live turns live → "We're live" to topic `live` (any hour).
 *   onAnnouncementCreated  announcements/{id} {title, body} → topic `announcements`.
 *   onPrayedNotify         prayers on a request → its owner's phones at 1, 3, 5, 10, 25… prayers.
 *   onPrivatePrayerCreated a private prayer request → only the elders' phones (or the admins'
 *                          when the church had no elders when it was sent).
 *   sendTestPush           an admin's "Send me a test notification": only to their own phones.
 *   sendNotices            hourly: event announcements and "starts tomorrow" (events with
 *                          notify: true), and anything held back during quiet hours.
 *
 * Quiet hours: nothing between 9 PM and 7 AM Central except "We're live"; the rest waits in
 * pendingPushes. iPhones also need the APNs key uploaded in Firebase (Project settings ›
 * Cloud Messaging); Android works without it.
 */
import { FieldValue, Timestamp, getFirestore } from 'firebase-admin/firestore';
import { getMessaging } from 'firebase-admin/messaging';
import { logger } from 'firebase-functions';
import { onDocumentCreated, onDocumentUpdated, onDocumentWritten } from 'firebase-functions/v2/firestore';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { onSchedule } from 'firebase-functions/v2/scheduler';

import { announcementDue } from './admin';
import { usersWithClaim } from './adminFunctions';
import { answeredPush, eventNoticesDue, isQuiet, liveActivityApns, liveActivityChange, livePush, prayerPush, privatePrayerPush, Push, triviaPush, versePush } from './notify';
import { prayerHoldReason } from './prayerSafety';
import { centralDateKey } from './quiz';
import { callable, countCall, rateLimit } from './security';
import { pickVerseFor } from './verseFunctions';

/** Sends now, or (outside "urgent") holds it until quiet hours end. */
async function queuePush(p: Push, now = new Date()) {
  if (!p.urgent && isQuiet(now)) {
    await getFirestore().collection('pendingPushes').add({ ...p, createdAt: FieldValue.serverTimestamp() });
    return;
  }
  await sendPush(p);
}

async function sendPush(p: Push) {
  const notification = { title: p.title, body: p.body };
  const data = { route: p.route };
  const apns = { payload: { aps: { sound: 'default' } } };
  if (p.topic) {
    await getMessaging().send({ topic: p.topic, notification, data, apns, android: { priority: 'high' } });
    return;
  }
  if (!p.uid) return;
  const ref = getFirestore().doc(`pushTokens/${p.uid}`);
  const snap = await ref.get();
  const tokens: string[] = snap.get('tokens') ?? [];
  if (!tokens.length || snap.get('prayer') === false) return;
  const res = await getMessaging().sendEachForMulticast({ tokens, notification, data, apns });
  // Phones that uninstalled the app: forget their tokens.
  const dead = res.responses
    .map((r, i) => (r.error?.code === 'messaging/registration-token-not-registered' || r.error?.code === 'messaging/invalid-registration-token' ? tokens[i] : null))
    .filter((t): t is string => !!t);
  if (dead.length) await ref.update({ tokens: FieldValue.arrayRemove(...dead) });
}

export const onLiveChanged = onDocumentWritten('church/live', async (event) => {
  const before = event.data?.before?.data(), after = event.data?.after?.data();
  const p = livePush(before, after);
  if (p) await sendPush(p);
  const change = liveActivityChange(before, after);
  if (change) await sendLiveActivities(change, String((change === 'start' ? after : before)?.title ?? ''));
});

/**
 * Starts (or ends) "We're live" on the Lock Screen of every iPhone that gave us its token and
 * has We're live on. Tokens Apple no longer accepts are removed.
 */
async function sendLiveActivities(kind: 'start' | 'end', title: string) {
  const db = getFirestore();
  const field = kind === 'start' ? 'start' : 'activity';
  const docs = (await db.collection('liveActivities').where('on', '==', true).get()).docs.filter((d) => typeof d.get(field) === 'string');
  const now = new Date();
  for (let i = 0; i < docs.length; i += 500) {
    const part = docs.slice(i, i + 500);
    const r = await getMessaging().sendEach(part.map((d) => ({ token: d.id, apns: liveActivityApns(kind, String(d.get(field)), title, now) })));
    r.responses.forEach((res, j) => {
      const code = res.error?.code ?? '';
      if (code === 'messaging/registration-token-not-registered' || code === 'messaging/invalid-registration-token') {
        part[j].ref.delete().catch(() => undefined);
      }
    });
    logger.info('Live Activity sent', { kind, sent: r.successCount, failed: r.failureCount });
  }
}

/** Sends an announcement now and copies it to the in-app notifications list. */
async function sendAnnouncement(ref: FirebaseFirestore.DocumentReference, d: FirebaseFirestore.DocumentData) {
  await queuePush({ topic: 'announcements', title: String(d.title), body: String(d.body ?? ''), route: String(d.route ?? 'home') });
  // Same id as the announcement, so removing the announcement in the admin removes it from the bell.
  await getFirestore().collection('notifications').doc(ref.id).set({
    title: String(d.title),
    detail: String(d.body ?? ''),
    kind: 'announcement',
    route: String(d.route ?? 'home'),
    announcementId: ref.id,
    at: FieldValue.serverTimestamp(),
  });
  await ref.update({ sentAt: FieldValue.serverTimestamp(), status: 'sent' });
}

export const onAnnouncementCreated = onDocumentCreated('announcements/{id}', async (event) => {
  const d = event.data?.data();
  if (!d?.title || !event.data) return;
  // Put back from Recently deleted: it was sent already, don't send it again.
  if (d.sentAt || d.status === 'sent') return;
  const sendAt = d.sendAt instanceof Timestamp ? d.sendAt.toDate() : null;
  if (!announcementDue(sendAt, new Date())) return; // sendNotices sends it when its time comes
  await sendAnnouncement(event.data.ref, d);
});

export const onPrayedNotify = onDocumentCreated('prayerRequests/{id}/prayedBy/{uid}', async (event) => {
  const req = await getFirestore().doc(`prayerRequests/${event.params.id}`).get();
  const owner = req.get('uid') as string | undefined;
  if (!owner || owner === event.params.uid) return;
  // onPrayed adds this prayer to prayedCount at the same moment; count the prayers directly.
  const count = (await req.ref.collection('prayedBy').count().get()).data().count;
  const p = prayerPush(count);
  if (p) await queuePush({ ...p, uid: owner });
});

/**
 * prayerRequests/{id} marked answered by the person who asked: the line of thanks gets the same
 * check as a new request (a link or phone number is taken off and an admin takes a look), then
 * everyone who prayed is told, once.
 */
export const onPrayerAnswered = onDocumentUpdated('prayerRequests/{id}', async (event) => {
  const before = event.data?.before.data();
  const after = event.data?.after.data();
  if (!before || !after || before.answered === true || after.answered !== true) return;
  const note = String(after.answerNote ?? '');
  if (note && prayerHoldReason(note)) {
    await event.data!.after.ref.update({ answerNote: '', needsReview: true, heldReason: `Answer note: ${prayerHoldReason(note)}` });
  }
  if (after.public !== true) return;
  const prayed = await event.data!.after.ref.collection('prayedBy').get();
  const p = answeredPush(String(after.name ?? ''));
  for (const d of prayed.docs) {
    if (d.id === after.uid) continue;
    try {
      await queuePush({ ...p, uid: d.id });
    } catch (e) {
      logger.warn('Answered prayer push failed', { uid: d.id, error: String(e) });
    }
  }
});

/**
 * privatePrayers/{id}: tells only the people who can read it. audience 'elders' → everyone with
 * the elder claim; 'admins' (sent when the church had no elders) → the admins. The push never
 * holds the request itself. Quiet hours apply, like other prayer pushes.
 */
export const onPrivatePrayerCreated = onDocumentCreated('privatePrayers/{id}', async (event) => {
  const d = event.data?.data();
  if (!d) return;
  // Many requests at once from one person: keep them, but stop pushing (stops spam).
  if (d.uid && !(await countCall('private-prayer', String(d.uid), 5, 60 * 60 * 1000))) return;
  const audience = d.audience === 'admins' ? 'admins' : 'elders';
  const people = await usersWithClaim(audience === 'admins' ? 'admin' : 'elder');
  // An elder must also be an admin (setAdmin takes elder away with admin).
  const to = people.filter((u) => u.uid !== d.uid && (audience === 'admins' || u.customClaims?.admin === true));
  if (!to.length) logger.warn('Private prayer request with nobody to tell', { id: event.params.id, audience });
  const p = privatePrayerPush(String(d.name ?? ''), audience);
  for (const u of to) {
    try {
      await queuePush({ ...p, uid: u.uid });
    } catch (e) {
      logger.warn('Private prayer push failed', { uid: u.uid, error: String(e) });
    }
  }
});

function dayKey(v: unknown): string {
  return v instanceof Timestamp ? centralDateKey(v.toDate()) : '';
}

export const sendNotices = onSchedule({ schedule: 'every 1 hours', timeZone: 'America/Chicago' }, async () => {
  const db = getFirestore();
  const now = new Date();
  if (isQuiet(now)) return;

  // Held back overnight.
  for (const d of (await db.collection('pendingPushes').limit(200).get()).docs) {
    try {
      await sendPush(d.data() as Push);
    } catch (e) {
      logger.warn('Pending push failed', { id: d.id, error: String(e) });
    }
    await d.ref.delete();
  }

  // Announcements scheduled for later.
  for (const d of (await db.collection('announcements').where('status', '==', 'scheduled').get()).docs) {
    const sendAt = d.get('sendAt');
    if (sendAt instanceof Timestamp && announcementDue(sendAt.toDate(), now)) {
      try {
        await sendAnnouncement(d.ref, d.data());
      } catch (e) {
        logger.warn('Scheduled announcement failed', { id: d.id, error: String(e) });
      }
    }
  }

  // Events that asked to tell everyone.
  const today = centralDateKey(now);
  for (const d of (await db.collection('events').where('notify', '==', true).get()).docs) {
    const m = d.data();
    // A draft banner isn't announced (it isn't on Home yet).
    if (m.draft === true) continue;
    const firstDay = dayKey(m.date);
    const lastDay = dayKey(m.endDate) || firstDay;
    if (!firstDay || lastDay < today) continue;
    const showFrom = dayKey(m.showFrom) || firstDay;
    const sessions = (m.sessions as { start?: Timestamp }[] | undefined) ?? [];
    const firstTime = sessions[0]?.start
      ? new Intl.DateTimeFormat('en-US', { timeZone: 'America/Chicago', hour: 'numeric', minute: '2-digit' }).format(sessions[0].start.toDate())
      : String(m.time ?? '');
    const due = eventNoticesDue(
      {
        id: d.id,
        title: String(m.title ?? 'Event'),
        firstDay,
        lastDay,
        showFrom,
        speaker: ((m.speakers as string[] | undefined) ?? []).join(', '),
        speakerTitle: String(m.speakerTitle ?? ''),
        firstTime,
        notices: m.notices,
      },
      now,
    );
    for (const n of due) {
      try {
        await sendPush(n.push);
        await d.ref.update({ [`notices.${n.key}`]: true });
      } catch (e) {
        logger.warn('Event notice failed', { id: d.id, key: n.key, error: String(e) });
      }
    }
  }
});

/**
 * "Send me a test notification" (More › Notifications, admins): sends one notification to the
 * caller's own phones only, at any hour, and says what happened so problems can be found:
 * no token saved (iPhone without the APNs key in Firebase, or notifications not allowed),
 * or what Firebase answered for each phone.
 */
export const sendTestPush = onCall(callable, async (req) => {
  if (!req.auth) throw new HttpsError('unauthenticated', 'Sign in first.');
  if (req.auth.token.admin !== true) throw new HttpsError('permission-denied', 'Only church admins can do this.');
  const uid = req.auth.uid;
  await rateLimit('test-push', uid, 10, 60 * 60 * 1000, 'Too many test notifications. Please wait a little and try again.');
  const ref = getFirestore().doc(`pushTokens/${uid}`);
  const tokens: string[] = (await ref.get()).get('tokens') ?? [];
  if (!tokens.length) return { sent: 0, failed: 0, problem: 'no-token' };
  const res = await getMessaging().sendEachForMulticast({
    tokens,
    notification: { title: 'Test from Bethel', body: 'Notifications work on this phone.' },
    data: { route: 'home' },
    apns: { payload: { aps: { sound: 'default' } } },
  });
  const dead = res.responses
    .map((r, i) => (r.error?.code === 'messaging/registration-token-not-registered' || r.error?.code === 'messaging/invalid-registration-token' ? tokens[i] : null))
    .filter((t): t is string => !!t);
  if (dead.length) await ref.update({ tokens: FieldValue.arrayRemove(...dead) });
  const codes = [...new Set(res.responses.map((r) => r.error?.code).filter((c): c is string => !!c))];
  if (codes.length) logger.warn('Test push failed for some phones', { uid, codes });
  return { sent: res.successCount, failed: res.failureCount, problem: res.successCount > 0 ? null : codes[0] ?? 'unknown' };
});

/** Every morning at 6:00 AM Central: the verse of the day (topic "verse"). */
export const morningVerse = onSchedule({ schedule: 'every day 06:00', timeZone: 'America/Chicago' }, async () => {
  // Today's verse: a pastor's, or the one picked from the list at midnight (picked now if the
  // midnight job didn't run).
  const v = await pickVerseFor(centralDateKey(new Date()));
  await sendPush(versePush({ text: v.text, reference: v.ref }));
});

/** Every morning at 7:00 AM Central: today's 5 trivia questions are ready (topic "morningTrivia"). */
export const morningTrivia = onSchedule({ schedule: 'every day 07:00', timeZone: 'America/Chicago' }, async () => {
  await sendPush(triviaPush);
});
