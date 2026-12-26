import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { FieldValue, Timestamp, getFirestore } from 'firebase-admin/firestore';
import { getStorage } from 'firebase-admin/storage';
import { logger } from 'firebase-functions';
import { defineSecret, defineString } from 'firebase-functions/params';
import { onDocumentCreated, onDocumentDeleted, onDocumentWritten } from 'firebase-functions/v2/firestore';
import * as functionsV1 from 'firebase-functions/v1';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { onSchedule } from 'firebase-functions/v2/scheduler';
import { setGlobalOptions } from 'firebase-functions/v2';

import { REPORTS_TO_FLAG, addDays, centralDateKey, centralDayBounds, pickDaily, scoreAnswer, seedQuestions, shouldFlagLowScore, weekKey } from './quiz';
import { flagQuestion } from './quizFunctions';
import { callable } from './security';
import { syncChannel } from './sync';
import { refreshThumbnails } from './thumbnails';
import { refreshStock } from './stock';
import { YouTubeClient } from './youtube';

export { chargeMonthlyGifts, createGift, manageMonthlyGift, stripeWebhook } from './givingFunctions';
export { morningTrivia, morningVerse, onAnnouncementCreated, onEventNotify, onPollNotify, onServiceNotify, onLiveChanged, onPrayedNotify, onPrayerAnswered, onPrivatePrayerCreated, sendNotices, sendTestPush } from './notifyFunctions';
export { onPollVote } from './pollFunctions';
export { onRsvp } from './rsvpFunctions';
export { trimSongSearches } from './songSearchFunctions';
export { listAdmins, purgeDeleted, setAdmin, setElder } from './adminFunctions';
export { nightlyCatalogs, onSongWritten } from './songCatalog';
export { applySongBook, deleteSongBook, readSongBook, undoSongBook } from './songBookFunctions';
export { pickDailyVerse, readVerseFile, repickDailyVerse, saveVerseList } from './verseFunctions';
export { triviaUpload } from './uploadFunctions';
export { onCommentReported } from './commentFunctions';
export { onPrayerCreated, onPrayerReported } from './prayerFunctions';
export { triviaInsights } from './triviaInsights';
export { answerQuiz } from './quizFunctions';
export { monthChampion } from './championFunctions';
export { bethelPeople, expireVisitors, onJoinRequest, setBethelMember } from './bethelFunctions';
export { appAccounts, onAnniversaryWritten, onUserNamed, birthdayWishes, birthdaysToday, birthdaysTomorrow, importBirthdays, onAnniversaryPromise, onBirthdayPersonWritten, onBirthdayPromise, onPromiseThanks } from './birthdayFunctions';

initializeApp();
// Up to 50 copies of a function at once, so a Sunday rush (everyone answering trivia, opening the
// app after service) is served instead of queued. This is only a ceiling: a copy costs money only
// while it runs, and none is kept warm except answerQuiz (minInstances: 1, in quizFunctions.ts).
setGlobalOptions({ region: 'us-central1', maxInstances: 50 });

/** YouTube Data API key, stored in Secret Manager: `firebase functions:secrets:set YOUTUBE_API_KEY`. */
const youtubeApiKey = defineSecret('YOUTUBE_API_KEY');
/** The church channel: id (UC...), @handle or URL. Asked for on first deploy. */
const youtubeChannel = defineString('YOUTUBE_CHANNEL', {
  description: 'Church YouTube channel: @handle, channel id (UC...) or channel URL',
  default: '@bethelprayerhousenaperville',
});

async function runSync(full: boolean) {
  const result = await syncChannel(getFirestore(), new YouTubeClient(youtubeApiKey.value()), {
    channel: youtubeChannel.value(),
    full,
  });
  logger.info('YouTube sync finished', { full, ...result });
  return result;
}

/** Every 10 minutes: live status and the latest uploads. */
export const syncYouTube = onSchedule(
  { schedule: 'every 10 minutes', timeZone: 'America/Chicago', secrets: [youtubeApiKey], timeoutSeconds: 120 },
  async () => {
    await runSync(false);
  },
);

/**
 * Sundays 2:00–5:58 PM Central, every 2 minutes: the 3:00 PM service shows as LIVE
 * within about two minutes of the stream starting, and drops off soon after it ends.
 */
export const syncYouTubeSunday = onSchedule(
  { schedule: '*/2 14-17 * * 0', timeZone: 'America/Chicago', secrets: [youtubeApiKey], timeoutSeconds: 100 },
  async () => {
    await runSync(false);
  },
);

/** Every night: whole channel history and all playlists. */
export const syncYouTubeFull = onSchedule(
  { schedule: 'every day 03:15', timeZone: 'America/Chicago', secrets: [youtubeApiKey], timeoutSeconds: 540, memory: '512MiB' },
  async () => {
    await runSync(true);
  },
);

/**
 * Every night at 1 AM: pictures of the last three weeks' videos that changed after they were
 * first saved (a live stream's frame replaced by the real thumbnail) get a new address so
 * phones show the new picture.
 */
export const refreshVideoThumbnails = onSchedule(
  { schedule: 'every day 01:00', timeZone: 'America/Chicago', timeoutSeconds: 300 },
  async () => {
    const result = await refreshThumbnails(getFirestore(), fetch);
    logger.info('Thumbnails checked', result);
  },
);

/** Admins can trigger a sync from the app (e.g. right after going live). */
export const syncYouTubeNow = onCall({ ...callable, secrets: [youtubeApiKey], timeoutSeconds: 540 }, async (req) => {
  if (req.auth?.token.admin !== true) throw new HttpsError('permission-denied', 'Only church admins can run a sync.');
  return runSync(Boolean(req.data?.full));
});

// ---------------------------------------------------------------- counters
// Counters are kept by functions so one person can't inflate them.

export const onPrayed = onDocumentCreated('prayerRequests/{id}/prayedBy/{uid}', async (event) => {
  await getFirestore()
    .collection('prayerRequests')
    .doc(event.params.id)
    .update({ prayedCount: FieldValue.increment(1) });
});

export const onVerseLiked = onDocumentCreated('verses/{id}/likes/{uid}', async (event) => {
  // set+merge: the built-in daily verse has no document until its first like.
  await getFirestore().collection('verses').doc(event.params.id).set({ likes: FieldValue.increment(1) }, { merge: true });
});

export const onVerseUnliked = onDocumentDeleted('verses/{id}/likes/{uid}', async (event) => {
  await getFirestore().collection('verses').doc(event.params.id).set({ likes: FieldValue.increment(-1) }, { merge: true });
});

// ---------------------------------------------------------------- daily questions
// questionBank/{id}   every question with its answer; only the server reads it.
// quiz/{date}         the day's five questions, without answers (public).
// quizKeys/{date}     the day's answers (server only).
// quizAnswers/{date}_{uid}_{i}  a member's answer to question i, created once. The app calls
//                     answerQuiz (quizFunctions.ts), which writes it already checked. Older app
//                     builds create it themselves; onQuizAnswer then checks it, fills in
//                     correct/answer/ref/points and adds the points to leaderboards/{monday}/scores/{uid}.
// quizStats/{date}    how many answered / got each question right (public).
// stock/trivia, adminAlerts/quizBank  counters and the 30/14-day alerts (stock.ts).

/** Adds any question the app ships with that the bank doesn't have yet (by id, so never twice). */
async function seedBank() {
  const db = getFirestore();
  const have = new Set((await db.collection('questionBank').select().get()).docs.map((d) => d.id));
  const missing = seedQuestions().filter((q) => !have.has(q.id));
  for (let i = 0; i < missing.length; i += 400) {
    const batch = db.batch();
    for (const q of missing.slice(i, i + 400)) {
      batch.set(db.collection('questionBank').doc(q.id), {
        q: q.q,
        choices: q.choices,
        answer: q.answer,
        ref: q.ref,
        level: q.level ?? 'medium',
        status: 'ready',
        usedOn: null,
        source: 'app',
        createdAt: FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
  }
  return missing.length;
}

async function publishQuizDays(days: number) {
  const db = getFirestore();
  await seedBank();
  const today = centralDateKey(new Date());
  for (let i = 0; i < days; i++) {
    const date = addDays(today, i);
    if ((await db.collection('quiz').doc(date).get()).exists) continue; // already published: never re-pick
    const unused = await db.collection('questionBank').where('status', '==', 'ready').where('usedOn', '==', null).get();
    const ids = pickDaily(unused.docs.map((d) => ({ id: d.id, level: d.get('level'), type: d.get('type') })), date);
    if (ids.length === 0) {
      logger.error('Question bank is empty: no quiz published', { date });
      break;
    }
    const byId = new Map(unused.docs.map((d) => [d.id, d.data()]));
    const qs = ids.map((id) => ({ id, ...(byId.get(id) as { q: string; type?: string; choices: string[]; answer: number; ref: string }) }));
    const { opens, closes } = centralDayBounds(date);
    const batch = db.batch();
    for (const q of qs) batch.update(db.collection('questionBank').doc(q.id), { usedOn: date });
    batch.set(db.collection('quiz').doc(date), {
      date,
      week: weekKey(date),
      count: qs.length,
      // type: 'one', 'truefalse' or 'pickall'. A pick-all answer (and the member's choice) is a bitmask of choices.
      questions: qs.map((q) => ({ id: q.id, q: q.q, type: q.type ?? 'one', choices: q.choices })),
      opensAt: Timestamp.fromDate(opens),
      closesAt: Timestamp.fromDate(closes),
    });
    batch.set(db.collection('quizKeys').doc(date), { ids, answers: qs.map((q) => q.answer), refs: qs.map((q) => q.ref) });
    await batch.commit();
  }
  await refreshStock(db, ['trivia']);
}

/** Shortly after midnight Central: today's questions and the next two days'. */
export const publishQuiz = onSchedule({ schedule: 'every day 00:01', timeZone: 'America/Chicago' }, async () => {
  await publishQuizDays(3);
});

/** Admins can publish right away (e.g. after the first deploy). */
export const publishQuizNow = onCall(callable, async (req) => {
  if (req.auth?.token.admin !== true) throw new HttpsError('permission-denied', 'Only church admins can do this.');
  await publishQuizDays(3);
  return { ok: true };
});

/**
 * Older app builds (TestFlight 5 and 6) create the answer document themselves and this checks it.
 * Answers from answerQuiz arrive already checked (via: 'answerQuiz'), so they are skipped here and
 * never scored twice. TODO: delete once build 7 or later is everyone's version.
 */
export const onQuizAnswer = onDocumentCreated('quizAnswers/{id}', async (event) => {
  const snap = event.data;
  if (!snap) return;
  const a = snap.data() as { uid: string; date: string; index: number; choice: number; correct?: boolean; via?: string };
  // Written (and scored) by answerQuiz. The rules don't let the app set these fields itself.
  if (a.via === 'answerQuiz' || typeof a.correct === 'boolean') return;
  const db = getFirestore();
  const key = (await db.doc(`quizKeys/${a.date}`).get()).data() as { answers: number[]; refs: string[] } | undefined;
  if (!key || a.index < 0 || a.index >= key.answers.length) return;
  const answer = key.answers[a.index];
  const correct = a.choice === answer;
  const total = key.answers.length;

  let name = 'Member';
  let member = true;
  let listed = true;
  try {
    const user = await getAuth().getUser(a.uid);
    // Guests (anonymous sign-in) get their answers checked but don't go on the leaderboard.
    member = user.providerData.length > 0;
    const profile = (await db.collection('users').doc(a.uid).get()).data();
    name = String(profile?.name || user.displayName || name).trim() || 'Member';
    // Edit profile › "Show me on the leaderboard" off: points and streak still count, name stays off the board.
    listed = profile?.showOnLeaderboard !== false;
  } catch (e) {
    logger.warn('No name for quiz player', { uid: a.uid, e: String(e) });
  }

  const week = weekKey(a.date);
  const questionDocId = (key as { ids?: string[] }).ids?.[a.index];
  const scored = await db.runTransaction(async (tx) => {
    const progressRef = db.collection('quizProgress').doc(`${a.date}_${a.uid}`);
    const streakRef = db.collection('quizStreaks').doc(a.uid);
    const scoreRef = db.collection('leaderboards').doc(week).collection('scores').doc(a.uid);
    const [answerNow, progressSnap, streakSnap] = await tx.getAll(snap.ref, progressRef, streakRef);
    // Already checked (a repeated delivery of this event): never score it twice.
    if (answerNow.get('checkedAt') != null) return false;
    const progress = progressSnap.data() as { done?: number; right?: number; points?: number } | undefined;
    const prev = streakSnap.data() as { last?: string; streak?: number } | undefined;
    const { done, finished, streak, earned } = scoreAnswer({ correct, done: progress?.done ?? 0, total, date: a.date, lastDate: prev?.last, lastStreak: prev?.streak ?? 0 });

    tx.update(snap.ref, { correct, answer, ref: key.refs[a.index], points: member ? earned : 0, checkedAt: FieldValue.serverTimestamp() });
    tx.set(
      db.collection('quizStats').doc(a.date),
      { answered: { [a.index]: FieldValue.increment(1) }, right: { [a.index]: FieldValue.increment(correct ? 1 : 0) } },
      { merge: true },
    );
    tx.set(progressRef, { uid: a.uid, date: a.date, done, right: (progress?.right ?? 0) + (correct ? 1 : 0), points: (progress?.points ?? 0) + (member ? earned : 0), streak }, { merge: true });
    if (!member) return true;
    if (finished) tx.set(streakRef, { last: a.date, streak }, { merge: true });
    if (!listed) return true;
    tx.set(
      scoreRef,
      {
        name,
        points: FieldValue.increment(earned),
        correct: FieldValue.increment(correct ? 1 : 0),
        played: FieldValue.increment(1),
        streak,
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true },
    );
    return true;
  });

  // Almost nobody right after many answers often means the marked answer is wrong: flag it.
  if (scored && questionDocId) {
    const stats = (await db.doc(`quizStats/${a.date}`).get()).data() as { answered?: Record<string, number>; right?: Record<string, number> } | undefined;
    const answered = stats?.answered?.[a.index] ?? 0;
    const right = stats?.right?.[a.index] ?? 0;
    if (shouldFlagLowScore(answered, right)) await flagQuestion(questionDocId, `Only ${right} of ${answered} got it right`);
  }
});

/** "Report this question": counts reports; at 3 different members the question is flagged. */
export const onQuizReport = onDocumentCreated('quizReports/{id}', async (event) => {
  const r = event.data?.data() as { uid: string; date: string; index: number; reason?: string } | undefined;
  if (!r) return;
  const db = getFirestore();
  const key = (await db.doc(`quizKeys/${r.date}`).get()).data() as { ids?: string[] } | undefined;
  const id = key?.ids?.[r.index];
  if (!id) return;
  const ref = db.collection('questionBank').doc(id);
  await ref.set({ reports: FieldValue.increment(1) }, { merge: true });
  const reports = Number((await ref.get()).get('reports') ?? 0);
  if (reports >= REPORTS_TO_FLAG) await flagQuestion(id, `${reports} members reported it`);
});

/** This person's row on every month's board and the all-time board. */
async function monthRows(uid: string): Promise<FirebaseFirestore.DocumentReference[]> {
  return (await getFirestore().collection('monthBoards').listDocuments()).map((m) => m.collection('scores').doc(uid));
}

/** Takes the Champion of the month off Home when it's this person. */
async function dropChampion(uid: string) {
  const ref = getFirestore().doc('church/champion');
  if ((await ref.get()).get('uid') === uid) await ref.delete();
}

// users/{uid} changed (Edit profile): keep their leaderboard rows (week, months, all time) in step. A new name
// shows straight away; turning "Show me on the leaderboard" off takes the row down.
export const onUserProfileWritten = onDocumentWritten('users/{uid}', async (event) => {
  const after = event.data?.after.data() as { name?: string; showOnLeaderboard?: boolean } | undefined;
  const before = event.data?.before.data() as { name?: string; showOnLeaderboard?: boolean } | undefined;
  if (!after) return;
  const uid = event.params.uid;
  const week = weekKey(centralDateKey(new Date()));
  const scoreRef = getFirestore().collection('leaderboards').doc(week).collection('scores').doc(uid);
  if (after.showOnLeaderboard === false) {
    if (before?.showOnLeaderboard !== false) {
      await scoreRef.delete();
      await Promise.all((await monthRows(uid)).map((r) => r.delete()));
      await dropChampion(uid);
    }
    return;
  }
  const name = String(after.name ?? '').trim();
  if (name && name !== String(before?.name ?? '').trim()) {
    const row = await scoreRef.get();
    if (row.exists) await scoreRef.update({ name });
    for (const r of await monthRows(uid)) if ((await r.get()).exists) await r.update({ name });
  }
});

/**
 * Delete my account, done by the server: for phone and email sign-ins, Firebase only lets the
 * app delete the sign-in right after signing in. Apple wants deleting to work any time, so the
 * app asks the server (the member's own valid sign-in is enough). onUserDeleted then removes
 * everything kept about them.
 */
export const deleteMyAccount = onCall(callable, async (req) => {
  if (!req.auth) throw new HttpsError('unauthenticated', 'Please sign in again.');
  await getAuth().deleteUser(req.auth.uid);
  logger.info('Account deleted by its owner', { uid: req.auth.uid });
  return { deleted: true };
});

// Delete my account (Edit profile): the app deletes the sign-in; this removes everything
// kept about the member. Uses the v1 auth trigger (v2 has no "user deleted" event).
export const onUserDeleted = functionsV1.auth.user().onDelete(async (user) => {
  const db = getFirestore();
  const uid = user.uid;
  const writer = db.bulkWriter();
  const byUid = async (collection: string) => {
    const docs = await db.collection(collection).where('uid', '==', uid).get();
    docs.forEach((d) => writer.delete(d.ref));
  };
  // The profile with the member's own notes and library under it (users/{uid}/notes, /private).
  await db.recursiveDelete(db.collection('users').doc(uid));
  // Their profile photo, their place on the Bethel list and in the birthday list.
  await getStorage().bucket().deleteFiles({ prefix: `users/${uid}/` }).catch(() => undefined);
  writer.delete(db.collection('bethelMembers').doc(uid));
  writer.delete(db.collection('joinRequests').doc(uid));
  for (const b of (await db.collection('birthdays').where('uid', '==', uid).get()).docs) writer.update(b.ref, { uid: FieldValue.delete() });
  for (const b of (await db.collection('birthdays').where('parentUids', 'array-contains', uid).get()).docs) writer.update(b.ref, { parentUids: FieldValue.arrayRemove(uid) });
  writer.delete(db.collection('quizStreaks').doc(uid));
  writer.delete(db.collection('pushTokens').doc(uid));
  await Promise.all(['quizProgress', 'quizAnswers', 'prayerRequests', 'prayerContacts', 'privatePrayers', 'serviceRequests'].map(byUid));
  // Monthly gifts stop (never charge a deleted account). Past gifts stay for the church's tax records.
  const monthly = await db.collection('monthlyGifts').where('uid', '==', uid).get();
  monthly.forEach((d) => {
    if (d.get('status') !== 'canceled') writer.update(d.ref, { status: 'canceled', canceledAt: FieldValue.serverTimestamp(), canceledReason: 'account deleted' });
  });
  // Event RSVPs and video comments by this member.
  for (const event of await db.collection('events').listDocuments()) writer.delete(event.collection('rsvps').doc(uid));
  const comments = await db.collectionGroup('comments').where('uid', '==', uid).get();
  comments.forEach((d) => writer.delete(d.ref));
  // One leaderboard per week: remove this member's row from each.
  for (const week of await db.collection('leaderboards').listDocuments()) writer.delete(week.collection('scores').doc(uid));
  for (const row of await monthRows(uid)) writer.delete(row);
  await dropChampion(uid);
  // Their poll answers.
  for (const poll of await db.collection('polls').listDocuments()) writer.delete(poll.collection('votes').doc(uid));
  await writer.close();
  logger.info('Deleted member data', { uid });
});
