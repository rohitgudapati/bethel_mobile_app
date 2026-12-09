/**
 * Verse of the day from the church's own list: the rules that need no Firebase.
 *
 * Each night one verse is picked at random from the list, never repeating until every verse in
 * the list has been used; then a new round starts. New Year, Good Friday, Easter and Christmas
 * keep their own verse (the same as the app's built-in list, lib/data/daily_verses.dart).
 */

export interface ListVerse {
  ref: string;
  text: string;
}

export const FIXED_VERSES: Record<string, ListVerse> = {
  'new-year': {
    ref: 'Isaiah 43:18–19',
    text: 'Remember ye not the former things, neither consider the things of old. Behold, I will do a new thing; now it shall spring forth; shall ye not know it? I will even make a way in the wilderness, and rivers in the desert.',
  },
  'good-friday': {
    ref: 'Isaiah 53:5',
    text: 'But he was wounded for our transgressions, he was bruised for our iniquities: the chastisement of our peace was upon him; and with his stripes we are healed.',
  },
  easter: { ref: 'Matthew 28:6', text: 'He is not here: for he is risen, as he said. Come, see the place where the Lord lay.' },
  christmas: { ref: 'Luke 2:11', text: 'For unto you is born this day in the city of David a Saviour, which is Christ the Lord.' },
};

/** Easter Sunday (Gregorian), as "YYYY-MM-DD". */
export function easterKey(year: number): string {
  const a = year % 19;
  const b = Math.floor(year / 100);
  const c = year % 100;
  const d = Math.floor(b / 4);
  const e = b % 4;
  const f = Math.floor((b + 8) / 25);
  const g = Math.floor((b - f + 1) / 3);
  const h = (19 * a + b - d - g + 15) % 30;
  const i = Math.floor(c / 4);
  const k = c % 4;
  const l = (32 + 2 * e + 2 * i - h - k) % 7;
  const m = Math.floor((a + 11 * h + 22 * l) / 451);
  const month = Math.floor((h + l - 7 * m + 114) / 31);
  const day = ((h + l - 7 * m + 114) % 31) + 1;
  return `${year}-${String(month).padStart(2, '0')}-${String(day).padStart(2, '0')}`;
}

/** The special-day verse for a Chicago date ("YYYY-MM-DD"), or null. */
export function fixedVerseFor(dayKey: string): ListVerse | null {
  const [y, mo, d] = dayKey.split('-').map(Number);
  if (mo === 1 && d === 1) return FIXED_VERSES['new-year'];
  if (mo === 12 && d === 25) return FIXED_VERSES.christmas;
  const easter = easterKey(y);
  if (dayKey === easter) return FIXED_VERSES.easter;
  const e = new Date(`${easter}T12:00:00Z`);
  e.setUTCDate(e.getUTCDate() - 2);
  if (dayKey === e.toISOString().slice(0, 10)) return FIXED_VERSES['good-friday'];
  return null;
}

/**
 * Picks a verse that hasn't been used this round. Returns its index and the round's new used
 * list (a fresh round starts when every verse has been used).
 */
export function pickUnused(count: number, used: number[], random: () => number = Math.random): { index: number; used: number[] } {
  if (count <= 0) throw new Error('The verse list is empty.');
  let round = used.filter((i) => Number.isInteger(i) && i >= 0 && i < count);
  if (round.length >= count) round = [];
  const taken = new Set(round);
  const free: number[] = [];
  for (let i = 0; i < count; i++) if (!taken.has(i)) free.push(i);
  const index = free[Math.min(free.length - 1, Math.floor(random() * free.length))];
  return { index, used: [...round, index] };
}

/** "day-YYYY-MM-DD": the verses document for a Chicago date (the same one that counts likes). */
export const verseDocId = (dayKey: string) => `day-${dayKey}`;
