/**
 * Shared protection for the functions the app calls directly (giving, admin, trivia).
 *
 * App Check: proves a call comes from our real app on a real phone, not a script.
 *   Turned on with ENFORCE_APP_CHECK=true in functions/.env.bethel-prayer-house-eb47e, after the
 *   iOS and Android apps are registered in Firebase › App Check and its metrics show the app's
 *   calls as verified. Until then calls are accepted with or without a token.
 *
 * Rate limits: a fixed window per key (a member or an IP address), stored in rateLimits/{key},
 * which the security rules keep away from the app.
 */
import { createHash } from 'node:crypto';

import { FieldValue, Timestamp, getFirestore } from 'firebase-admin/firestore';
import { CallableRequest, HttpsError } from 'firebase-functions/v2/https';

/**
 * Refuse calls that don't come from the real Bethel app. Read straight from the .env file (loaded
 * both when deploying and when running), so deploys no longer warn about reading a parameter early:
 * the functions' enforceAppCheck option takes a plain true/false.
 */
export const enforceAppCheck = process.env.ENFORCE_APP_CHECK === 'true';

/**
 * Websites allowed to call our functions from a browser: the web app and the web admin (and a
 * computer's own localhost while developing). The phone apps don't send an Origin, so they're
 * unaffected; any other website is refused by the browser.
 */
export const allowedOrigins: (string | RegExp)[] = [
  'https://bethel-prayer-house-eb47e.web.app',
  'https://bethel-prayer-house-eb47e.firebaseapp.com',
  'https://bethel-prayer-house-admin.web.app',
  'https://bethel-prayer-house-admin.firebaseapp.com',
  /^https:\/\/([a-z0-9-]+\.)?bethelprayerhouse\.org$/,
  /^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/,
];

/** Options for every callable function the app uses. */
export const callable = { enforceAppCheck, cors: allowedOrigins } as const;

/** A short, safe document id for a rate-limit key (never contains "/"). */
export function limitId(scope: string, who: string): string {
  return `${scope}_${createHash('sha256').update(who).digest('hex').slice(0, 32)}`;
}

/** Whether one more call fits in the window, and the counter to store. */
export function nextWindow(
  prev: { start: number; count: number } | undefined,
  now: number,
  max: number,
  windowMs: number,
): { ok: boolean; start: number; count: number } {
  if (!prev || now - prev.start >= windowMs) return { ok: true, start: now, count: 1 };
  if (prev.count >= max) return { ok: false, start: prev.start, count: prev.count };
  return { ok: true, start: prev.start, count: prev.count + 1 };
}

/** Throws "resource-exhausted" when [who] has made more than [max] calls of [scope] in [windowMs]. */
export async function rateLimit(scope: string, who: string, max: number, windowMs: number, message: string): Promise<void> {
  if (!(await countCall(scope, who, max, windowMs))) throw new HttpsError('resource-exhausted', message);
}

/** Counts one call of [scope] by [who]; false when that is more than [max] in [windowMs]. */
export async function countCall(scope: string, who: string, max: number, windowMs: number): Promise<boolean> {
  const db = getFirestore();
  const ref = db.doc(`rateLimits/${limitId(scope, who)}`);
  const ok = await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const start = snap.get('start');
    const prev = snap.exists && start instanceof Timestamp ? { start: start.toMillis(), count: Number(snap.get('count') ?? 0) } : undefined;
    const next = nextWindow(prev, Date.now(), max, windowMs);
    if (next.ok) {
      tx.set(ref, {
        start: Timestamp.fromMillis(next.start),
        count: next.count,
        // Firestore TTL on `expires` (set once in the console) clears old counters.
        expires: Timestamp.fromMillis(next.start + windowMs * 2),
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
    return next.ok;
  });
  return ok;
}

/** The caller's IP address, for limits that also cover guests. */
export function callerIp(req: CallableRequest): string {
  const fwd = String(req.rawRequest?.headers?.['x-forwarded-for'] ?? '').split(',')[0].trim();
  return fwd || req.rawRequest?.ip || 'unknown';
}

/** A member with a real account (not an anonymous guest), or throws. */
export function requireMember(req: CallableRequest, message = 'Sign in first.'): string {
  const provider = (req.auth?.token as { firebase?: { sign_in_provider?: string } } | undefined)?.firebase?.sign_in_provider;
  if (!req.auth || provider === 'anonymous') throw new HttpsError('unauthenticated', message);
  return req.auth.uid;
}
