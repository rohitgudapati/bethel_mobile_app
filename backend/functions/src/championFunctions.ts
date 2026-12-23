import { FieldValue, Timestamp, getFirestore } from 'firebase-admin/firestore';
import { logger } from 'firebase-functions';
import { onSchedule } from 'firebase-functions/v2/scheduler';

import { queuePush } from './notifyFunctions';
import { BoardRow, MONTH_NAMES, centralDateKey, monthKey, previousMonth, rankBoard } from './quiz';

/** The champion of [month] from its board, or null when nobody played. */
export async function championOf(month: string): Promise<(BoardRow & { month: string; monthName: string }) | null> {
  const snap = await getFirestore().collection('monthBoards').doc(month).collection('scores').orderBy('points', 'desc').limit(30).get();
  const rows = rankBoard(
    snap.docs.map((d) => ({
      uid: d.id,
      name: String(d.get('name') ?? 'Member'),
      points: Number(d.get('points') ?? 0),
      correct: Number(d.get('correct') ?? 0),
      days: Number(d.get('days') ?? 0),
      at: (d.get('updatedAt') as Timestamp | undefined)?.toMillis() ?? 0,
    })),
  ).filter((r) => r.points > 0);
  if (!rows.length) return null;
  return { ...rows[0], month, monthName: MONTH_NAMES[Number(month.slice(5, 7)) - 1] };
}

/**
 * On the 1st at 6 AM Central: last month's champion goes on Home (church/champion, shown on the
 * 1st and 2nd) and everyone who gets the trivia notification hears it.
 */
export const monthChampion = onSchedule({ schedule: '0 6 1 * *', timeZone: 'America/Chicago' }, async () => {
  const month = previousMonth(monthKey(centralDateKey(new Date())));
  const c = await championOf(month);
  if (!c) {
    logger.info('No champion: nobody played', { month });
    return;
  }
  await getFirestore().doc('church/champion').set({
    month: c.month,
    monthName: c.monthName,
    uid: c.uid,
    name: c.name,
    points: c.points,
    days: c.days ?? 0,
    at: FieldValue.serverTimestamp(),
  });
  await queuePush({
    topic: 'morningTrivia',
    title: `Champion of ${c.monthName}`,
    body: `${c.name}, with ${c.points} points. A new month starts today: play today's trivia.`,
    route: 'trivia',
  });
});
