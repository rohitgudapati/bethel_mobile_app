/**
 * How long the daily verses and trivia questions last, and the admins' alerts.
 *
 *   stock/verses  {count, left, daysLeft}           one verse a day from the church's list
 *   stock/trivia  {easy, medium, hard, total, daysLeft}  five a day (two easy, two medium, one hard)
 *   adminAlerts/{verses|quizBank} {daysLeft, message, notified}  while 30 days or fewer are left
 *
 * Admins get one push at 30 days left and one more at 14 (quiet hours apply). Uploading more
 * clears the alert, and the pushes start again next time.
 */
import { FieldValue, Firestore } from 'firebase-admin/firestore';
import { logger } from 'firebase-functions';

import { usersWithClaim } from './adminFunctions';
import { queuePush } from './notifyFunctions';
import { bankStock } from './quiz';
import { STARTER_VERSES } from './starterVerses';

export type StockKind = 'verses' | 'trivia';

/** 30 or 14 when an alert is due, else null; [notify] when that step wasn't pushed yet. */
export function stockAlertStep(daysLeft: number, notified: number | undefined): { step: 30 | 14 | null; notify: boolean } {
  const step = daysLeft <= 14 ? 14 : daysLeft <= 30 ? 30 : null;
  return { step, notify: step != null && (notified == null || step < notified) };
}

export function stockMessage(kind: StockKind, daysLeft: number): { title: string; body: string } {
  const days = daysLeft === 1 ? '1 day' : `${daysLeft} days`;
  if (kind === 'verses') {
    return {
      title: 'Daily verses running low',
      body: daysLeft <= 0
        ? 'Every verse in the list has been used, so verses now repeat. Upload more in Church admin › Uploads.'
        : `About ${days} of new verses left, then they start repeating. Upload more in Church admin › Uploads.`,
    };
  }
  return {
    title: 'Trivia questions running low',
    body: daysLeft <= 0
      ? 'No unused trivia questions left. Upload more in Church admin › Uploads.'
      : `About ${days} of trivia questions left. Upload more in Church admin › Uploads.`,
  };
}

async function alert(db: Firestore, kind: StockKind, daysLeft: number) {
  const ref = db.doc(`adminAlerts/${kind === 'verses' ? 'verses' : 'quizBank'}`);
  const prev = await ref.get();
  const { step, notify } = stockAlertStep(daysLeft, prev.exists ? (prev.get('notified') as number | undefined) : undefined);
  if (step == null) {
    if (prev.exists) await ref.delete();
    return;
  }
  const m = stockMessage(kind, daysLeft);
  await ref.set({ kind, daysLeft, message: m.body, notified: notify ? step : (prev.get('notified') ?? step), at: FieldValue.serverTimestamp() });
  if (!notify) return;
  for (const u of await usersWithClaim('admin')) {
    try {
      await queuePush({ uid: u.uid, title: m.title, body: m.body, route: 'home' });
    } catch (e) {
      logger.warn('Stock push failed', { uid: u.uid, error: String(e) });
    }
  }
}

/** Counts what's left, saves the counters, and raises or clears the alerts. */
export async function refreshStock(db: Firestore, kinds: StockKind[] = ['verses', 'trivia']) {
  if (kinds.includes('trivia')) {
    const unused = await db.collection('questionBank').where('status', '==', 'ready').where('usedOn', '==', null).select('level').get();
    const s = bankStock(unused.docs.map((d) => ({ level: d.get('level') })));
    await db.doc('stock/trivia').set({ ...s, updatedAt: FieldValue.serverTimestamp() });
    await alert(db, 'trivia', s.daysLeft);
  }
  if (kinds.includes('verses')) {
    const meta = await db.doc('verseList/meta').get();
    const own = Number(meta.get('count') ?? 0);
    const count = own > 0 ? own : STARTER_VERSES.length;
    const used = ((meta.get(own > 0 ? 'used' : 'starterUsed') as unknown[] | undefined) ?? []).length;
    const left = Math.max(0, count - used);
    await db.doc('stock/verses').set({ count, left, daysLeft: left, starter: own === 0, updatedAt: FieldValue.serverTimestamp() });
    // The starter list starts over by itself; only the church's own list needs more verses.
    if (own > 0) await alert(db, 'verses', left);
  }
}
