/**
 * Church admin, server side.
 *
 *   listAdmins    (callable, admins) everyone with the admin role.
 *   setAdmin      (callable, admins) {who: email or phone, admin: true|false}. The person must
 *                 have signed in to the app once. Nobody can remove themselves or the last admin.
 *   purgeDeleted  daily: Recently deleted items older than 30 days go for good.
 */
import { getAuth, UserRecord } from 'firebase-admin/auth';
import { Timestamp, getFirestore, FieldValue } from 'firebase-admin/firestore';
import { logger } from 'firebase-functions';
import { HttpsError, onCall, CallableRequest } from 'firebase-functions/v2/https';
import { onSchedule } from 'firebase-functions/v2/scheduler';

import { callable, rateLimit } from './security';
import { adminChangeProblem, isExpired, looksLikeEmail, normalizePhone } from './admin';

function requireAdmin(req: CallableRequest): string {
  if (!req.auth) throw new HttpsError('unauthenticated', 'Sign in first.');
  if (req.auth.token.admin !== true) throw new HttpsError('permission-denied', 'Only church admins can do this.');
  return req.auth.uid;
}

async function allAdmins(): Promise<UserRecord[]> {
  const out: UserRecord[] = [];
  let page: string | undefined;
  do {
    const r = await getAuth().listUsers(1000, page);
    out.push(...r.users.filter((u) => u.customClaims?.admin === true));
    page = r.pageToken;
  } while (page);
  return out;
}

function describe(u: UserRecord) {
  return { uid: u.uid, name: u.displayName ?? u.email ?? u.phoneNumber ?? 'Admin', contact: u.email ?? u.phoneNumber ?? '' };
}

export const listAdmins = onCall(callable, async (req) => {
  requireAdmin(req);
  return { admins: (await allAdmins()).map(describe) };
});

export const setAdmin = onCall(callable, async (req) => {
  const callerUid = requireAdmin(req);
  await rateLimit('set-admin', callerUid, 20, 60 * 60 * 1000, 'Too many admin changes. Please wait a little and try again.');
  const who = String(req.data?.who ?? '').trim();
  const makeAdmin = req.data?.admin === true;
  const phone = normalizePhone(who);
  if (!phone && !looksLikeEmail(who)) throw new HttpsError('invalid-argument', 'Enter an email address or a phone number.');

  let user: UserRecord;
  try {
    user = phone ? await getAuth().getUserByPhoneNumber(phone) : await getAuth().getUserByEmail(who.toLowerCase());
  } catch {
    throw new HttpsError('not-found', `No account for ${who} yet. Ask them to sign in to the app once, then try again.`);
  }

  const problem = adminChangeProblem({ callerUid, targetUid: user.uid, makeAdmin, adminCount: (await allAdmins()).length });
  if (problem) throw new HttpsError('failed-precondition', problem);

  await getAuth().setCustomUserClaims(user.uid, { ...(user.customClaims ?? {}), admin: makeAdmin });
  const caller = await getAuth().getUser(callerUid);
  const name = describe(user).name;
  await getFirestore().collection('adminLog').add({
    action: makeAdmin ? 'admin' : 'unadmin',
    collection: 'admins',
    docId: user.uid,
    summary: makeAdmin ? `Made ${name} an admin` : `Removed ${name} as admin`,
    by: describe(caller).name,
    uid: callerUid,
    at: FieldValue.serverTimestamp(),
  });
  return { ok: true, name };
});

export const purgeDeleted = onSchedule({ schedule: 'every day 03:30', timeZone: 'America/Chicago' }, async () => {
  const now = new Date();
  const snap = await getFirestore().collection('deleted').orderBy('deletedAt').limit(500).get();
  let n = 0;
  for (const d of snap.docs) {
    const at = d.get('deletedAt');
    if (!(at instanceof Timestamp) || !isExpired(at.toDate(), now)) break;
    await d.ref.delete();
    n++;
  }
  if (n) logger.info('Purged recently deleted items', { count: n });
});
