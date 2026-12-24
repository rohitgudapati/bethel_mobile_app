/**
 * Birthdays (wireframes Z1–Z9): the church birthday list, kept by admins and never readable by
 * members; a push to the admins the day before; a wish to the member on the day; and the
 * elders' promise, which the member sees only from that day.
 */

/** Whether [month]/[day] is a real date in some year (Feb 29 is). */
export function realDate(month: number, day: number): boolean {
  if (!Number.isInteger(month) || !Number.isInteger(day) || month < 1 || month > 12 || day < 1) return false;
  return day <= [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1];
}

function leap(y: number): boolean {
  return (y % 4 === 0 && y % 100 !== 0) || y % 400 === 0;
}

/** The birthdays celebrated on [dateKey] (YYYY-MM-DD): that day, and Feb 29 on Feb 28 in other years. */
export function celebratedOn(dateKey: string): { month: number; day: number }[] {
  const [y, m, d] = dateKey.split('-').map(Number);
  const out = [{ month: m, day: d }];
  if (m === 2 && d === 28 && !leap(y)) out.push({ month: 2, day: 29 });
  return out;
}

/** "2026-12-24" plus [n] days. */
export function addDaysKey(dateKey: string, n: number): string {
  const t = new Date(`${dateKey}T12:00:00Z`);
  t.setUTCDate(t.getUTCDate() + n);
  return t.toISOString().slice(0, 10);
}

const DAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/** "Fri, Dec 25". */
export function dayLabel(dateKey: string): string {
  const t = new Date(`${dateKey}T12:00:00Z`);
  return `${DAYS[t.getUTCDay()]}, ${MONTHS[t.getUTCMonth()]} ${t.getUTCDate()}`;
}

export interface BirthdayPerson {
  name: string;
  hasPromise: boolean;
  /** 'anniversary' for a couple ("Samuel & Grace"); a birthday otherwise. */
  kind?: 'birthday' | 'anniversary';
}

/** The admins' push the day before: one push for everyone that day, birthdays and anniversaries. */
export function dayBeforePush(people: BirthdayPerson[], dateKey: string): { title: string; body: string } | null {
  if (!people.length) return null;
  const when = dayLabel(dateKey);
  const anniversaries = people.filter((p) => p.kind === 'anniversary').length;
  if (people.length === 1) {
    const p = people[0];
    return {
      title: p.kind === 'anniversary' ? 'Anniversary tomorrow' : 'Birthday tomorrow',
      body: `${p.name}, ${when}.${p.hasPromise ? ' Promise ready.' : ' No promise written yet.'}`,
    };
  }
  const missing = people.filter((p) => !p.hasPromise).length;
  const what = anniversaries === 0 ? 'birthdays' : anniversaries === people.length ? 'anniversaries' : 'celebrations';
  return {
    title: `${people.length} ${what} tomorrow`,
    body: `${people.map((p) => p.name).join(', ')} (${when}).${missing ? ` ${missing} without a promise yet.` : ' Promises ready.'}`,
  };
}

/** A child's age on [dateKey] when the birth year is known and they are under 18; adults' ages are never shown. */
export function childAge(year: unknown, dateKey: string): number | null {
  const y = Number(year);
  if (!Number.isInteger(y) || y < 1900) return null;
  const age = Number(dateKey.slice(0, 4)) - y;
  return age >= 0 && age < 18 ? age : null;
}

/** Years married on [dateKey] when the wedding year is known. */
export function yearsMarried(year: unknown, dateKey: string): number | null {
  const y = Number(year);
  if (!Number.isInteger(y) || y < 1900) return null;
  const n = Number(dateKey.slice(0, 4)) - y;
  return n > 0 ? n : null;
}

/** "Sharon's birthday today" to each parent (every child, phone or not). */
export function parentPush(child: string, age: number | null, hasPromise: boolean): { title: string; body: string } {
  return {
    title: `${child}’s birthday today 🎂`,
    body: `${age != null ? `${child} turns ${age} today. ` : ''}The Bethel family thanks God for ${child}.${hasPromise ? ' The elders wrote a promise: it’s in the app.' : ''}`,
  };
}

/** The couple's wish: both spouses get it. */
export function anniversaryPush(names: string, years: number | null, hasPromise: boolean): { title: string; body: string } {
  return {
    title: `Happy anniversary, ${names}`,
    body: `${years != null ? `${years} years together. ` : ''}The Bethel family thanks God for you both.${hasPromise ? ' The elders wrote you a promise: it’s in the app.' : ''}`,
  };
}

/** "Samuel & Grace" from two names. */
export function coupleName(a: string, b: string): string {
  return `${firstName(a)} & ${firstName(b)}`;
}

/** The key of a promise copy under users/{uid}/promises: the person's own birthday keeps the year alone (2.1 apps read it). */
export function promiseKey(kind: 'birthday' | 'child' | 'anniversary', year: string, id: string): string {
  return kind === 'birthday' ? year : `${year}-${kind === 'child' ? 'c' : 'a'}-${id}`;
}

/** The member's wish on the day. */
export function wishPush(firstName: string, hasPromise: boolean): { title: string; body: string } {
  return {
    title: `Happy birthday, ${firstName}`,
    body: hasPromise ? 'The Bethel family thanks God for you. Open the app for a promise from the elders.' : 'The Bethel family thanks God for you today.',
  };
}

export function firstName(name: string): string {
  const parts = name.trim().split(/\s+/).filter((p) => !/^(bro|sis|pastor|elder|dr|mr|mrs|ms)\.?$/i.test(p));
  return parts[0] ?? name.trim();
}

/** A phone number reduced to its digits with a US +1 when it has 10 digits, for matching. */
export function phoneKey(p: string): string {
  const d = p.replace(/\D/g, '');
  if (d.length === 10) return `1${d}`;
  return d;
}

/** A name for matching (the app's normName): lower case, no titles, single spaces. */
export function normName(name: string): string {
  return name
    .toLowerCase()
    .replace(/\b(bro|sis|br|sr|pastor|pr|rev|dr|mr|mrs|ms|elder)\b\.?/g, ' ')
    .replace(/[^a-z\u0C00-\u0C7F ]/g, ' ')
    .trim()
    .replace(/\s+/g, ' ');
}

/**
 * The app's namesAgree: the same name, or the same first name where one has only the first
 * name; a first name on the list matches a full name only with one of the family's [surnames]
 * (or when the family has none written).
 */
export function namesAgree(listName: string, accountName: string, surnames: Set<string>): boolean {
  if (!listName || !accountName) return false;
  if (listName === accountName) return true;
  const a = listName.split(' '), b = accountName.split(' ');
  if (a[0] !== b[0]) return false;
  if (a.length === 1 && b.length > 1) return surnames.size === 0 || surnames.has(b[b.length - 1]);
  if (b.length === 1 && a.length > 1) return true;
  return false;
}

/** "Nathan Somepalli signed in…" for the admins, or null when nobody on the list matches. */
export function newSignInPush(accountName: string, matches: string[]): { title: string; body: string } | null {
  if (!matches.length) return null;
  const who = matches.length === 1 ? matches[0] : `${matches.slice(0, -1).join(', ')} or ${matches[matches.length - 1]}`;
  return {
    title: `${accountName} signed in to the app`,
    body: `Same name as ${who} on the church family list. Open Church admin › Birthdays › Church family list to link them, so the wishes go to their phone.`,
  };
}
