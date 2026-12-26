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
import { audienceOf } from './bethel';
import { sendToBethel } from './bethelFunctions';
import { IMPORTANT_CONDITION, Push, PushChoice, answeredPush, audienceFor, nowPush, readPushChoice, dailyPushOn, eventNoticesDue, isQuiet, livePush, prayerPush, privatePrayerPush, triviaPush, versePush } from './notify';
import { prayerHoldReason } from './prayerSafety';
import { centralDateKey } from './quiz';
import { callable, countCall, rateLimit } from './security';
import { pickVerseFor } from './verseFunctions';

/** Sends now, or (outside "urgent") holds it until quiet hours end. */
export async function queuePush(p: Push, now = new Date()) {
  if (!p.urgent && isQuiet(now)) {
    await getFirestore().collection('pendingPushes').add({ ...p, createdAt: FieldValue.serverTimestamp() });
    return;
  }
  await sendPush(p);
}

/** Church admin › Notifications › Last 7 days: pushes sent and phones reached, per day. */
async function countPush(phones: number) {
  try {
    await getFirestore()
      .doc(`pushStats/${centralDateKey(new Date())}`)
      .set({ sent: FieldValue.increment(1), phones: FieldValue.increment(phones) }, { merge: true });
  } catch (e) {
    logger.warn('Push count failed', { error: String(e) });
  }
}

async function sendPush(p: Push) {
  const notification = { title: p.title, body: p.body };
  const data = { route: p.route };
  const apns = { payload: { aps: { sound: 'default' } } };
  if (p.condition) {
    await getMessaging().send({ condition: p.condition, notification, data, apns, android: { priority: 'high' } });
    await countPush(0);
    return;
  }
  if (p.topic) {
    await getMessaging().send({ topic: p.topic, notification, data, apns, android: { priority: 'high' } });
    await countPush(0);
    return;
  }
  if (!p.uid) return;
  const ref = getFirestore().doc(`pushTokens/${p.uid}`);
  const snap = await ref.get();
  const tokens: string[] = snap.get('tokens') ?? [];
  // The prayer switch only stops prayer pushes, not birthdays or Bethel notices.
  if (!tokens.length || (snap.get('prayer') === false && p.route.startsWith('prayer'))) return;
  const res = await getMessaging().sendEachForMulticast({ tokens, notification, data, apns });
  await countPush(res.successCount);
  // Phones that uninstalled the app: forget their tokens.
  const dead = res.responses
    .map((r, i) => (r.error?.code === 'messaging/registration-token-not-registered' || r.error?.code === 'messaging/invalid-registration-token' ? tokens[i] : null))
    .filter((t): t is string => !!t);
  if (dead.length) await ref.update({ tokens: FieldValue.arrayRemove(...dead) });
}

export const onLiveChanged = onDocumentWritten('church/live', async (event) => {
  const p = livePush(event.data?.before?.data(), event.data?.after?.data());
  if (p) await sendPush(p);
});

/**
 * Sends [p] as [c] says: to the Bethel list, or to everyone (Important: every phone with any
 * notifications on). Also puts it in the bell, so people who open the app later still see it.
 * Returns where it went, or null when it isn't sent.
 */
export async function sendChoice(c: PushChoice, p: Push, bellId: string): Promise<'bethel' | 'everyone' | null> {
  const audience = audienceFor(c, (await bethelOnly()).notifications);
  if (!audience) return null;
  if (audience === 'bethel') await sendToBethel({ title: p.title, body: p.body, route: p.route });
  else if (c.important) await queuePush({ title: p.title, body: p.body, route: p.route, condition: IMPORTANT_CONDITION });
  else await queuePush(p);
  await getFirestore().collection(bellFor(audience)).doc(bellId).set({
    title: p.title,
    detail: p.body,
    kind: 'notice',
    route: p.route,
    audience,
    at: FieldValue.serverTimestamp(),
  });
  await getFirestore().collection('pushLog').add({ title: p.title, body: p.body, audience, important: c.important, at: FieldValue.serverTimestamp() });
  return audience;
}

/** The bell's list: Bethel members' notices are kept where only they can read them (rules). */
function bellFor(audience: 'bethel' | 'everyone'): 'bethelNotices' | 'notifications' {
  return audience === 'bethel' ? 'bethelNotices' : 'notifications';
}

/** Central date and time of a timestamp: ['2026-12-25', '6:00 PM']. */
function centralKeyAndTime(t: unknown): [string, string] {
  if (!(t instanceof Timestamp)) return ['', ''];
  const d = t.toDate();
  return [centralDateKey(d), new Intl.DateTimeFormat('en-US', { timeZone: 'America/Chicago', hour: 'numeric', minute: '2-digit' }).format(d)];
}

function clock(h: number, m: number): string {
  return `${h % 12 === 0 ? 12 : h % 12}:${String(m).padStart(2, '0')} ${h < 12 ? 'AM' : 'PM'}`;
}

/** A one-time service's date and time, from its onceRule. */
function onceOf(m: FirebaseFirestore.DocumentData): { day: string; time: string } | null {
  const r = m.onceRule as { start?: string; hour?: number; minute?: number } | undefined;
  if (!r?.start) return null;
  return { day: r.start, time: typeof r.hour === 'number' ? clock(r.hour, r.minute ?? 0) : '' };
}

/** "Send now" on a banner, a one-time service or a poll: once, when saved (not a draft). */
async function pushNowIfAsked(kind: 'event' | 'service' | 'poll', id: string, ref: FirebaseFirestore.DocumentReference, m: FirebaseFirestore.DocumentData | undefined) {
  if (!m || m.draft === true || m.paused === true) return;
  const c = readPushChoice(m);
  if (!c.now || c.to === 'none' || m.notices?.now === true) return;
  let first = '', last = '', time = '';
  if (kind === 'event') {
    [first] = centralKeyAndTime(m.date);
    [last] = centralKeyAndTime(m.endDate);
    const s0 = (m.sessions as { start?: Timestamp }[] | undefined)?.[0]?.start;
    time = s0 ? centralKeyAndTime(s0)[1] : String(m.time ?? '');
  } else if (kind === 'service') {
    const o = onceOf(m);
    if (o) [first, last, time] = [o.day, o.day, o.time];
  }
  // Marked first, so a second write while sending can't send it twice.
  await ref.update({ 'notices.now': true, 'notices.nowAt': FieldValue.serverTimestamp() });
  try {
    await sendChoice(c, nowPush(kind, id, m, first, last, time), `${kind}-${id}-now`);
  } catch (e) {
    logger.warn('Send now failed', { kind, id, error: String(e) });
  }
}

export const onEventNotify = onDocumentWritten('events/{id}', async (event) => {
  if (event.data?.after) await pushNowIfAsked('event', event.params.id, event.data.after.ref, event.data.after.data());
});

export const onServiceNotify = onDocumentWritten('services/{id}', async (event) => {
  if (event.data?.after) await pushNowIfAsked('service', event.params.id, event.data.after.ref, event.data.after.data());
});

export const onPollNotify = onDocumentWritten('polls/{id}', async (event) => {
  if (event.data?.after) await pushNowIfAsked('poll', event.params.id, event.data.after.ref, event.data.after.data());
});

/** Sends an announcement now and copies it to the in-app notifications list. */
/** church/bethelOnly {photos, notifications}: Church admin › Bethel only (wireframe AC5). */
async function bethelOnly(): Promise<{ photos: boolean; notifications: boolean }> {
  const d = (await getFirestore().doc('church/bethelOnly').get()).data();
  return { photos: d?.photos === true, notifications: d?.notifications === true };
}

async function sendAnnouncement(ref: FirebaseFirestore.DocumentReference, d: FirebaseFirestore.DocumentData) {
  const audience = audienceOf(d, (await bethelOnly()).notifications);
  const push = { title: String(d.title), body: String(d.body ?? ''), route: String(d.route ?? 'home') };
  if (audience === 'bethel') await sendToBethel(push);
  else await queuePush({ topic: 'announcements', ...push });
  // Same id as the announcement, so removing the announcement in the admin removes it from the bell.
  await getFirestore().collection(bellFor(audience)).doc(ref.id).set({
    title: String(d.title),
    detail: String(d.body ?? ''),
    kind: 'announcement',
    route: String(d.route ?? 'home'),
    announcementId: ref.id,
    audience,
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
        choice: readPushChoice(m),
      },
      now,
    );
    for (const n of due) {
      try {
        await d.ref.update({ [`notices.${n.key}`]: true });
        await sendChoice(readPushChoice(m), n.push, `event-${d.id}-${n.key}`);
      } catch (e) {
        logger.warn('Event notice failed', { id: d.id, key: n.key, error: String(e) });
      }
    }
  }

  // One-time services that asked for "the evening before" or "on the day".
  for (const d of (await db.collection('services').where('notify', '==', true).get()).docs) {
    const m = d.data();
    const o = onceOf(m);
    if (!o || m.paused === true || o.day < today) continue;
    const choice = readPushChoice(m);
    const due = eventNoticesDue(
      { id: d.id, title: String(m.name ?? 'Service'), firstDay: o.day, lastDay: o.day, showFrom: o.day, firstTime: o.time, notices: m.notices, choice: { ...choice, appears: false } },
      now,
    );
    for (const n of due) {
      try {
        await d.ref.update({ [`notices.${n.key}`]: true });
        await sendChoice(choice, { ...n.push, route: 'calendar' }, `service-${d.id}-${n.key}`);
      } catch (e) {
        logger.warn('Service notice failed', { id: d.id, key: n.key, error: String(e) });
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
  if (!dailyPushOn((await getFirestore().doc('church/info').get()).data(), 'verse')) return;
  await sendPush(versePush({ text: v.text, reference: v.ref }));
});

/** Every morning at 7:00 AM Central: today's 5 trivia questions are ready (topic "morningTrivia"). */
export const morningTrivia = onSchedule({ schedule: 'every day 07:00', timeZone: 'America/Chicago' }, async () => {
  if (!dailyPushOn((await getFirestore().doc('church/info').get()).data(), 'trivia')) return;
  await sendPush(triviaPush);
});
