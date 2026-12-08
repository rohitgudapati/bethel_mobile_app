/**
 * Giving: the rules that don't need Stripe or Firestore, so they can be tested on their own.
 *
 * Money is always in cents (US dollars). A member gives to one fund, once or every month.
 * Monthly gifts are charged by our own scheduled function on the same day each month
 * (the 29th–31st become the 28th), so Stripe's extra Billing fee never applies.
 */

/** The funds when admins haven't set their own (Church admin › Church details › Give funds). */
export const FUNDS = ['Tithe', 'Offering', 'Missions', 'Building fund'] as const;
export type Fund = string;

/** Funds from church/info.giveFunds, else the defaults. */
export function fundsFrom(info: Record<string, unknown> | undefined): string[] {
  const list = Array.isArray(info?.giveFunds) ? (info!.giveFunds as unknown[]).filter((f): f is string => typeof f === 'string' && f.trim().length > 0) : [];
  return list.length ? list : [...FUNDS];
}

/** $1 to $10,000 per gift. */
export const MIN_CENTS = 100;
export const MAX_CENTS = 1_000_000;

/** A monthly gift is stopped after this many failed charges in a row (card expired, declined…). */
export const MAX_MONTHLY_FAILURES = 3;

export interface GiftRequest {
  amountCents: number;
  fund: Fund;
  monthly: boolean;
}

/** Checks what the app sent against the church's funds. Throws a short, readable message when something is wrong. */
export function validateGift(data: unknown, funds: readonly string[] = FUNDS): GiftRequest {
  const d = (data ?? {}) as Record<string, unknown>;
  const amount = d.amountCents;
  if (typeof amount !== 'number' || !Number.isInteger(amount)) throw 'Amount must be a whole number of cents.';
  if (amount < MIN_CENTS) throw 'The smallest gift is $1.';
  if (amount > MAX_CENTS) throw 'The largest gift in the app is $10,000. Please contact the church office for more.';
  if (typeof d.fund !== 'string' || !funds.includes(d.fund)) throw 'Please choose a fund.';
  return { amountCents: amount, fund: d.fund, monthly: d.monthly === true };
}

/** The day of the month a monthly gift repeats on: the day it started, at most the 28th. */
export function monthlyDay(dateKey: string): number {
  return Math.min(Number(dateKey.slice(8, 10)), 28);
}

/** The next charge date after [dateKey] (YYYY-MM-DD) on [day] of the month. */
export function nextMonthlyDate(dateKey: string, day: number): string {
  const [y, m] = dateKey.split('-').map(Number);
  const ny = m === 12 ? y + 1 : y;
  const nm = m === 12 ? 1 : m + 1;
  return `${ny}-${String(nm).padStart(2, '0')}-${String(day).padStart(2, '0')}`;
}

/** The first charge date on or after [today] for a paused gift being resumed. */
export function resumeDate(today: string, day: number): string {
  const sameMonth = `${today.slice(0, 8)}${String(day).padStart(2, '0')}`;
  return sameMonth >= today ? sameMonth : nextMonthlyDate(today, day);
}

/** How the gift was paid, for My giving: "Apple Pay", "Google Pay", "Visa ending 4242", "Bank account". */
export function methodLabel(details: unknown): string {
  const d = (details ?? {}) as { type?: string; card?: { brand?: string; last4?: string; wallet?: { type?: string } | null } };
  if (d.type === 'card') {
    const wallet = d.card?.wallet?.type;
    if (wallet === 'apple_pay') return 'Apple Pay';
    if (wallet === 'google_pay') return 'Google Pay';
    const brand = d.card?.brand ? d.card.brand[0].toUpperCase() + d.card.brand.slice(1) : 'Card';
    return d.card?.last4 ? `${brand} ending ${d.card.last4}` : brand;
  }
  if (d.type === 'us_bank_account') return 'Bank account';
  return 'Card';
}
