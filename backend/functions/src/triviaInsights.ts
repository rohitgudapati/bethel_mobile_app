/**
 * Church admin › Trivia › Insights: totals and percentages, worked out on the server so no
 * phone ever sees one person's answers. Saved in adminStats/trivia and reused for 30 minutes,
 * so opening the screen again costs nothing.
 */
import { FieldValue, Timestamp, getFirestore } from 'firebase-admin/firestore';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { callable } from './security';

import { QUESTIONS_PER_DAY, addDays, centralDateKey, weekKey } from './quiz';

const BOOKS = [
  'genesis', 'exodus', 'leviticus', 'numbers', 'deuteronomy', 'joshua', 'judges', 'ruth', '1samuel', '2samuel', '1kings', '2kings',
  '1chronicles', '2chronicles', 'ezra', 'nehemiah', 'esther', 'job', 'psalms', 'proverbs', 'ecclesiastes', 'songofsolomon', 'isaiah',
  'jeremiah', 'lamentations', 'ezekiel', 'daniel', 'hosea', 'joel', 'amos', 'obadiah', 'jonah', 'micah', 'nahum', 'habakkuk',
  'zephaniah', 'haggai', 'zechariah', 'malachi', 'matthew', 'mark', 'luke', 'john', 'acts', 'romans', '1corinthians', '2corinthians',
  'galatians', 'ephesians', 'philippians', 'colossians', '1thessalonians', '2thessalonians', '1timothy', '2timothy', 'titus',
  'philemon', 'hebrews', 'james', '1peter', '2peter', '1john', '2john', '3john', 'jude', 'revelation',
];
const ALIASES: Record<string, string> = { psalm: 'psalms', songofsongs: 'songofsolomon', song: 'songofsolomon', revelations: 'revelation' };

/** "1 Kings 6:38" → "History" (same groups as lib/bible/parts.dart). */
export function biblePart(ref: string): string | null {
  const m = /^\s*((?:[1-3]\s*)?[A-Za-z][A-Za-z .]*?)\s*\d+/.exec(ref ?? '');
  if (!m) return null;
  let name = m[1].toLowerCase().replace(/[^a-z0-9]/g, '');
  name = ALIASES[name] ?? name;
  const b = BOOKS.indexOf(name);
  if (b < 0) return null;
  if (b <= 4) return 'Law (Gen–Deut)';
  if (b <= 16) return 'History';
  if (b <= 21) return 'Psalms & wisdom';
  if (b <= 38) return 'Prophets';
  if (b <= 42) return 'Gospels';
  if (b === 43) return 'History';
  if (b <= 64) return 'Letters';
  return 'Revelation';
}

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
function short(dateKey: string, withMonth: boolean): string {
  const [, m, d] = dateKey.split('-').map(Number);
  return withMonth ? `${MONTHS[m - 1]} ${d}` : `${d}`;
}

async function compute() {
  const db = getFirestore();
  const today = centralDateKey(new Date());
  const thisWeek = weekKey(today);
  const firstWeek = addDays(thisWeek, -7 * 7);

  // Players per week (distinct members), finish rate and average score, from quizProgress.
  const progress = await db.collection('quizProgress').where('date', '>=', firstWeek).select('uid', 'date', 'done', 'right').get();
  const players = new Map<string, Set<string>>();
  let weekDays = 0, weekFinished = 0, weekRight = 0;
  for (const d of progress.docs) {
    const date = String(d.get('date'));
    const w = weekKey(date);
    if (!players.has(w)) players.set(w, new Set());
    players.get(w)!.add(String(d.get('uid')));
    if (w === thisWeek) {
      weekDays++;
      if (Number(d.get('done') ?? 0) >= QUESTIONS_PER_DAY) weekFinished++;
      weekRight += Number(d.get('right') ?? 0);
    }
  }
  const weekly = [];
  for (let i = 0; i < 8; i++) {
    const w = addDays(firstWeek, 7 * i);
    weekly.push({ week: short(w, i === 0 || w.endsWith('-01') || Number(w.slice(8)) <= 7), players: players.get(w)?.size ?? 0 });
  }

  // When people play (this week's answers).
  const hours = new Array(24).fill(0);
  const answers = await db.collection('quizAnswers').where('date', '>=', thisWeek).select('checkedAt').limit(5000).get();
  for (const a of answers.docs) {
    const at = a.get('checkedAt');
    if (at instanceof Timestamp) {
      const h = Number(new Intl.DateTimeFormat('en-US', { timeZone: 'America/Chicago', hour: 'numeric', hourCycle: 'h23' }).format(at.toDate()));
      hours[h % 24]++;
    }
  }
  const peak = hours.some((n) => n > 0) ? hours.indexOf(Math.max(...hours)) : null;

  // Hardest questions this week (at least 5 answers).
  const hardest: { q: string; ref: string; percent: number; answered: number }[] = [];
  for (let i = 0; i < 7; i++) {
    const date = addDays(thisWeek, i);
    if (date > today) break;
    const [stats, quiz, key] = await Promise.all([db.doc(`quizStats/${date}`).get(), db.doc(`quiz/${date}`).get(), db.doc(`quizKeys/${date}`).get()]);
    const answered = (stats.get('answered') ?? {}) as Record<string, number>;
    const right = (stats.get('right') ?? {}) as Record<string, number>;
    const qs = (quiz.get('questions') ?? []) as { q: string }[];
    const refs = (key.get('refs') ?? []) as string[];
    qs.forEach((q, idx) => {
      const n = answered[idx] ?? 0;
      if (n >= 5) hardest.push({ q: q.q, ref: refs[idx] ?? '', percent: Math.round((100 * (right[idx] ?? 0)) / n), answered: n });
    });
  }
  hardest.sort((a, b) => a.percent - b.percent);

  // The bank.
  const bank = await db.collection('questionBank').select('status', 'usedOn', 'type', 'ref').get();
  let total = 0, unused = 0, reported = 0;
  const byType: Record<string, number> = { one: 0, truefalse: 0, pickall: 0 };
  const byPart: Record<string, number> = {};
  for (const q of bank.docs) {
    const status = q.get('status');
    if (status === 'reported') reported++;
    if (status === 'retired') continue;
    total++;
    if (status === 'ready' && (q.get('usedOn') ?? null) === null) unused++;
    const type = String(q.get('type') ?? 'one');
    byType[type] = (byType[type] ?? 0) + 1;
    const part = biblePart(String(q.get('ref') ?? ''));
    if (part) byPart[part] = (byPart[part] ?? 0) + 1;
  }
  const sortedParts = Object.fromEntries(Object.entries(byPart).sort((a, b) => b[1] - a[1]));

  return {
    thisWeek: {
      players: players.get(thisWeek)?.size ?? 0,
      lastWeekPlayers: players.get(addDays(thisWeek, -7))?.size ?? 0,
      finishRate: weekDays ? weekFinished / weekDays : 0,
      avgScore: weekDays ? weekRight / weekDays : 0,
      peakHour: peak,
    },
    weekly,
    hardest: hardest.slice(0, 5),
    bank: { total, unused, daysLeft: Math.floor(unused / QUESTIONS_PER_DAY), byType, byPart: sortedParts },
    reported,
  };
}

export const triviaInsights = onCall(callable, async (req) => {
  if (req.auth?.token.admin !== true) throw new HttpsError('permission-denied', 'Only church admins can see this.');
  const ref = getFirestore().doc('adminStats/trivia');
  const cached = await ref.get();
  const at = cached.get('at');
  if (cached.exists && at instanceof Timestamp && Date.now() - at.toMillis() < 30 * 60 * 1000) return cached.get('data');
  const data = await compute();
  await ref.set({ data, at: FieldValue.serverTimestamp() });
  return data;
});
