/**
 * Church admin rules that need no Firebase, so they can be tested on their own.
 */

/** "6305551234", "(630) 555-1234", "+1 630 555 1234" → "+16305551234". Null if it isn't a phone number. */
export function normalizePhone(input: string): string | null {
  const s = input.trim();
  if (!s || s.includes('@')) return null;
  const digits = s.replace(/\D/g, '');
  if (s.startsWith('+')) return digits.length >= 8 && digits.length <= 15 ? `+${digits}` : null;
  if (digits.length === 10) return `+1${digits}`;
  if (digits.length === 11 && digits.startsWith('1')) return `+${digits}`;
  return null;
}

export function looksLikeEmail(s: string): boolean {
  return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(s.trim());
}

/** Why an admin change can't happen, or null when it can. */
export function adminChangeProblem(opts: { callerUid: string; targetUid: string; makeAdmin: boolean; adminCount: number }): string | null {
  if (opts.makeAdmin) return null;
  if (opts.targetUid === opts.callerUid) return 'You can’t remove yourself. Ask another admin.';
  if (opts.adminCount <= 1) return 'There must always be at least one admin.';
  return null;
}

/** Recently deleted items are kept this long. */
export const KEEP_DELETED_DAYS = 30;

export function isExpired(deletedAt: Date, now: Date): boolean {
  return now.getTime() - deletedAt.getTime() > KEEP_DELETED_DAYS * 24 * 3600 * 1000;
}

/** An announcement waits when it has a sendAt later than now. */
export function announcementDue(sendAt: Date | null | undefined, now: Date): boolean {
  return !sendAt || sendAt.getTime() <= now.getTime();
}
