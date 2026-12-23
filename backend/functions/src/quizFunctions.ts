/**
 * answerQuiz: the app's one call to answer a trivia question. It checks the answer, scores it
 * and replies with everything the app shows (right or wrong, the right answer, the verse, points,
 * how much of the church got it right), in about a third of a second.
 *
 * Before this, the app wrote quizAnswers/{date}_{uid}_{i} and waited for the onQuizAnswer trigger
 * (index.ts) to fill in the result: a cold start, three reads one after another and a transaction
 * on quizStats/{date}, which every member writes to. Here:
 *   - one copy is always warm (minInstances: 1);
 *   - everything needed is read at once, in parallel;
 *   - the transaction only touches the member's own documents (their answer, progress, streak and
 *     leaderboard row), so members never wait for each other;
 *   - quizStats/{date} is counted with FieldValue.increment after the transaction, outside it.
 *
 * The answer document is written already checked (correct, points, checkedAt, via: 'answerQuiz'),
 * so onQuizAnswer, which still runs for older app builds, sees it and leaves it alone. Scoring is
 * shared with the trigger (scoreAnswer in quiz.ts), so both give exactly the same points.
 */
import { FieldValue, Timestamp, getFirestore } from 'firebase-admin/firestore';
import { logger } from 'firebase-functions';
import { HttpsError, onCall } from 'firebase-functions/v2/https';

import { monthKey, parseQuizAnswer, rightPercent, scoreAnswer, shouldFlagLowScore, weekKey } from './quiz';
import { callable, rateLimit, requireMember } from './security';

/** Takes a question out of use (it will never be picked again) and tells the admins why. */
export async function flagQuestion(id: string, reason: string) {
  const db = getFirestore();
  const ref = db.collection('questionBank').doc(id);
  const snap = await ref.get();
  if (!snap.exists || snap.get('status') === 'reported') return;
  await ref.update({ status: 'reported', reportedReason: reason, reportedAt: FieldValue.serverTimestamp() });
  await db.doc(`adminAlerts/question_${id}`).set({
    kind: 'question',
    questionId: id,
    q: snap.get('q'),
    ref: snap.get('ref'),
    reason,
    message: `Trivia question taken out of use: ${reason}. Please check it against ${snap.get('ref')}.`,
    at: FieldValue.serverTimestamp(),
  });
  logger.warn('Trivia question flagged', { id, reason });
}

/** What answerQuiz replies (and what an "already answered" error carries in its details). */
export interface QuizReply {
  index: number;
  choice: number;
  correct: boolean;
  /** The right choice, or for pick all the bitmask of right choices. */
  answer: number;
  /** The verse to read (KJV), e.g. "Judges 3:15". */
  ref: string;
  /** Points this answer earned, streak bonus included. */
  points: number;
  /** This question's answers so far, this one included. */
  stats: { answered: number; right: number; rightPercent: number | null };
}

type Stats = { answered?: Record<string, number>; right?: Record<string, number> } | undefined;

function statsFor(stats: Stats, index: number) {
  const answered = Number(stats?.answered?.[index] ?? 0);
  const right = Number(stats?.right?.[index] ?? 0);
  return { answered, right, rightPercent: rightPercent(answered, right) };
}

export const answerQuiz = onCall(
  // Always one warm copy: the first answer on a Sunday morning should not wait for a cold start.
  { ...callable, minInstances: 1, memory: '256MiB', maxInstances: 50, timeoutSeconds: 20 },
  async (req): Promise<QuizReply> => {
    // Only members answer (the same as the security rules for quizAnswers); guests see "Sign in to play".
    const uid = requireMember(req, 'Sign in to play trivia.');
    const input = parseQuizAnswer(req.data);
    if (!input) throw new HttpsError('invalid-argument', 'That answer could not be read. Please try again.');
    const { date, index, choice } = input;

    const db = getFirestore();
    const answerRef = db.doc(`quizAnswers/${date}_${uid}_${index}`);
    const progressRef = db.doc(`quizProgress/${date}_${uid}`);
    const streakRef = db.doc(`quizStreaks/${uid}`);
    const statsRef = db.doc(`quizStats/${date}`);

    // Everything at once. Five questions a day; 60 an hour leaves plenty of room for retries.
    const [, quizSnap, keySnap, existing, profileSnap, statsSnap] = await Promise.all([
      rateLimit('quiz-answer', uid, 60, 60 * 60 * 1000, 'Too many answers. Please wait a little and try again.'),
      db.doc(`quiz/${date}`).get(),
      db.doc(`quizKeys/${date}`).get(),
      answerRef.get(),
      db.doc(`users/${uid}`).get(),
      statsRef.get(),
    ]);
    const stats = statsSnap.data() as Stats;

    // A second answer to the same question is refused. The first result goes with the refusal,
    // so an app that lost the reply (bad signal) can still show it.
    if (existing.exists) throw alreadyAnswered(existing.data(), index, stats);

    // Only while the day's questions are open (the same check as the security rules).
    const quiz = quizSnap.data() as { count?: number; opensAt?: Timestamp; closesAt?: Timestamp } | undefined;
    const key = keySnap.data() as { answers?: number[]; refs?: string[]; ids?: string[] } | undefined;
    const now = Date.now();
    if (!quiz || !key?.answers || !(quiz.opensAt instanceof Timestamp) || !(quiz.closesAt instanceof Timestamp)) {
      throw new HttpsError('not-found', 'These questions are not available. Pull down to refresh.');
    }
    if (now < quiz.opensAt.toMillis() || now >= quiz.closesAt.toMillis()) {
      throw new HttpsError('failed-precondition', 'These questions have closed. New ones are up every day.');
    }
    const total = key.answers.length;
    if (index >= total || index >= Number(quiz.count ?? total)) throw new HttpsError('invalid-argument', 'That question could not be found.');

    const answer = key.answers[index];
    const correct = choice === answer;
    const ref = key.refs?.[index] ?? '';
    const profile = profileSnap.data();
    const name = String(profile?.name || req.auth?.token.name || 'Member').trim() || 'Member';
    // Edit profile › "Show me on the leaderboard" off: points and streak still count, name stays off the board.
    const listed = profile?.showOnLeaderboard !== false;
    const week = weekKey(date);
    const scoreRef = db.collection('leaderboards').doc(week).collection('scores').doc(uid);

    // Only this member's own documents: nobody else ever writes these, so no waiting on others.
    const scored = await db.runTransaction(async (tx) => {
      const [answerNow, progressSnap, streakSnap] = await tx.getAll(answerRef, progressRef, streakRef);
      if (answerNow.exists) return null; // answered a moment ago (two taps, or an older build)
      const progress = progressSnap.data() as { done?: number; right?: number; points?: number } | undefined;
      const prev = streakSnap.data() as { last?: string; streak?: number } | undefined;
      const s = scoreAnswer({ correct, done: progress?.done ?? 0, total, date, lastDate: prev?.last, lastStreak: prev?.streak ?? 0 });

      tx.create(answerRef, {
        uid,
        date,
        index,
        choice,
        correct,
        answer,
        ref,
        points: s.earned,
        checkedAt: FieldValue.serverTimestamp(),
        // onQuizAnswer skips answers that are already checked.
        via: 'answerQuiz',
      });
      tx.set(
        progressRef,
        { uid, date, done: s.done, right: (progress?.right ?? 0) + (correct ? 1 : 0), points: (progress?.points ?? 0) + s.earned, streak: s.streak },
        { merge: true },
      );
      if (s.finished) tx.set(streakRef, { last: date, streak: s.streak }, { merge: true });
      if (listed) {
        const row = {
          name,
          points: FieldValue.increment(s.earned),
          correct: FieldValue.increment(correct ? 1 : 0),
          played: FieldValue.increment(1),
          streak: s.streak,
          updatedAt: FieldValue.serverTimestamp(),
        };
        tx.set(scoreRef, row, { merge: true });
        // The month's board and the all-time board (Leaderboard › December / All time); days
        // played counts the first answer of each day.
        const days = { days: FieldValue.increment(s.done === 1 ? 1 : 0) };
        tx.set(db.collection('monthBoards').doc(monthKey(date)).collection('scores').doc(uid), { ...row, ...days }, { merge: true });
        tx.set(db.collection('monthBoards').doc('all').collection('scores').doc(uid), { ...row, ...days }, { merge: true });
      }
      return s;
    });
    if (!scored) throw alreadyAnswered((await answerRef.get()).data(), index, stats);

    // The church-wide counts, outside the transaction: increments never conflict.
    const before = statsFor(stats, index);
    const answered = before.answered + 1;
    const right = before.right + (correct ? 1 : 0);
    const questionDocId = key.ids?.[index];
    await Promise.all([
      statsRef.set({ answered: { [index]: FieldValue.increment(1) }, right: { [index]: FieldValue.increment(correct ? 1 : 0) } }, { merge: true }),
      // Almost nobody right after many answers often means the marked answer is wrong: flag it.
      questionDocId && shouldFlagLowScore(answered, right) ? flagQuestion(questionDocId, `Only ${right} of ${answered} got it right`) : null,
    ]);

    return { index, choice, correct, answer, ref, points: scored.earned, stats: { answered, right, rightPercent: rightPercent(answered, right) } };
  },
);

/** "already-exists", with the first answer's result when it has been checked. */
function alreadyAnswered(doc: FirebaseFirestore.DocumentData | undefined, index: number, stats: Stats): HttpsError {
  const checked = doc && typeof doc.correct === 'boolean';
  const details: QuizReply | undefined = checked
    ? {
        index,
        choice: Number(doc.choice ?? 0),
        correct: doc.correct,
        answer: Number(doc.answer ?? 0),
        ref: String(doc.ref ?? ''),
        points: Number(doc.points ?? 0),
        stats: statsFor(stats, index),
      }
    : undefined;
  return new HttpsError('already-exists', 'You already answered this question.', details);
}
