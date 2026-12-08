/**
 * Church admin, server side.
 *
 *   listAdmins    (callable, admins) everyone with the admin role.
 *   setAdmin      (callable, admins) {who: email or phone, admin: true|false}. The person must
 *                 have signed in to the app once. Nobody can remove themselves or the last admin.
 *   setElder      (callable, admins) {uid or who, elder: true|false}. Elders (custom claim `elder`)
 *                 see private prayer requests and get a push for each one. Only admins can be
 *                 elders; anyone may turn their own switch off, and the last elder can go.
 *                 Keeps prayerTeam/elders {names} up to date for the prayer form.
 *   purgeDeleted  daily: Recently deleted items older than 30 days go for good.
 */
import { getAuth, UserRecord } from 'firebase-admin/auth';
import { Timestamp, getFirestore, FieldValue } from 'firebase-admin/firestore';
import { logger } from 'firebase-functions';
import { HttpsError, onCall, CallableRequest } from 'firebase-functions/v2/https';
import { onSchedule } from 'firebase-functions/v2/scheduler';

import { callable, rateLimit } from './security';
import { adminChangeProblem, elderChangeProblem, elderNameList, isExpired, looksLikeEmail, normalizePhone } from './admin';

function requireAdmin(req: CallableRequest): string {
  if (!req.auth) throw new HttpsError('unauthenticated', 'Sign in first.');
  if (req.auth.token.admin !== true) throw new HttpsError('permission-denied', 'Only church admins can do this.');
  return req.auth.uid;
}

/** Everyone whose sign-in has [claim] set to true (`admin` or `elder`). */
export async function usersWithClaim(claim: 'admin' | 'elder'): Promise<UserRecord[]> {
  const out: UserRecord[] = [];
  let page: string | undefined;
  do {
    const r = await getAuth().listUsers(1000, page);
    out.push(...r.users.filter((u) => u.customClaims?.[claim] === true));
    page = r.pageToken;
  } while (page);
  return out;
}

const allAdmins = () => usersWithClaim('admin');

function describe(u: UserRecord) {
  return {
    uid: u.uid,
    name: u.displayName ?? u.email ?? u.phoneNumber ?? 'Admin',
    contact: u.email ?? u.phoneNumber ?? '',
    elder: u.customClaims?.elder === true,
  };
}

/**
 * prayerTeam/elders {names}: the elders' names, so the prayer form can say who reads a private
 * request. Members can read it; only functions write it. No uids here: pushes find elders by
 * their claim.
 */
async function syncElderNames(): Promise<string[]> {
  const names = elderNameList((await usersWithClaim('elder')).map((u) => describe(u).name));
  await getFirestore().doc('prayerTeam/elders').set({ names, count: names.length, updatedAt: FieldValue.serverTimestamp() });
  return names;
}

async function findUser(who: string): Promise<UserRecord> {
  const phone = normalizePhone(who);
  if (!phone && !looksLikeEmail(who)) throw new HttpsError('invalid-argument', 'Enter an email address or a phone number.');
  try {
    return phone ? await getAuth().getUserByPhoneNumber(phone) : await getAuth().getUserByEmail(who.toLowerCase());
  } catch {
    throw new HttpsError('not-found', `No account for ${who} yet. Ask them to sign in to the app once, then try again.`);
  }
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
  const user = await findUser(who);

  const problem = adminChangeProblem({ callerUid, targetUid: user.uid, makeAdmin, adminCount: (await allAdmins()).length });
  if (problem) throw new HttpsError('failed-precondition', problem);

  // Only admins can be elders: someone who stops being an admin stops being an elder too.
  const wasElder = user.customClaims?.elder === true;
  await getAuth().setCustomUserClaims(user.uid, { ...(user.customClaims ?? {}), admin: makeAdmin, ...(makeAdmin ? {} : { elder: false }) });
  if (!makeAdmin && wasElder) await syncElderNames();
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

export const setElder = onCall(callable, async (req) => {
  const callerUid = requireAdmin(req);
  await rateLimit('set-elder', callerUid, 20, 60 * 60 * 1000, 'Too many elder changes. Please wait a little and try again.');
  const makeElder = req.data?.elder === true;
  const uid = String(req.data?.uid ?? '').trim();
  const who = String(req.data?.who ?? req.data?.email ?? '').trim();
  let user: UserRecord;
  if (uid) {
    try {
      user = await getAuth().getUser(uid);
    } catch {
      throw new HttpsError('not-found', 'That account no longer exists.');
    }
  } else {
    user = await findUser(who);
  }

  const problem = elderChangeProblem({ targetIsAdmin: user.customClaims?.admin === true, makeElder });
  if (problem) throw new HttpsError('failed-precondition', problem);

  await getAuth().setCustomUserClaims(user.uid, { ...(user.customClaims ?? {}), elder: makeElder });
  const names = await syncElderNames();
  const caller = await getAuth().getUser(callerUid);
  const name = describe(user).name;
  await getFirestore().collection('adminLog').add({
    action: makeElder ? 'elder' : 'unelder',
    collection: 'admins',
    docId: user.uid,
    summary: makeElder ? `Made ${name} an elder` : `${name} is no longer an elder`,
    by: describe(caller).name,
    uid: callerUid,
    at: FieldValue.serverTimestamp(),
  });
  return { ok: true, name, elders: names };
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
