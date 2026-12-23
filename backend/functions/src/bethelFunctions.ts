/**
 * Bethel members (custom claim `bethel`, mirrored in bethelMembers/{uid}).
 *
 *   setBethelMember  (callable, admins) {uid, on, visitorUntil?}: adds or removes someone. Adding
 *                    clears their request and tells them; the app refreshes its sign-in to see it.
 *   bethelPeople     (callable, admins) people signed in with an account who aren't on the list.
 *   onJoinRequest    joinRequests/{uid} created → the admins' phones.
 *   expireVisitors   daily: visitors whose date has passed come off the list.
 *   sendToBethel     a push to every Bethel member's phones (and the admins').
 */
import { getAuth } from 'firebase-admin/auth';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';
import { logger } from 'firebase-functions';
import { onDocumentCreated } from 'firebase-functions/v2/firestore';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { onSchedule } from 'firebase-functions/v2/scheduler';

import { usersWithClaim } from './adminFunctions';
import { visitorEnded, withBethel } from './bethel';
import { Push } from './notify';
import { queuePush } from './notifyFunctions';
import { centralDateKey } from './quiz';
import { callable } from './security';

async function requireAdmin(uid: string | undefined, admin: unknown): Promise<string> {
  if (!uid) throw new HttpsError('unauthenticated', 'Sign in first.');
  if (admin !== true) throw new HttpsError('permission-denied', 'Only church admins can do this.');
  const u = await getAuth().getUser(uid).catch(() => null);
  return u?.displayName || u?.email || u?.phoneNumber || 'An admin';
}

export async function setBethel(uid: string, on: boolean, by: string, opts: { visitorUntil?: string | null; source?: string } = {}) {
  const auth = getAuth();
  const user = await auth.getUser(uid);
  await auth.setCustomUserClaims(uid, withBethel(user.customClaims, on));
  const db = getFirestore();
  const ref = db.doc(`bethelMembers/${uid}`);
  if (on) {
    const profile = (await db.doc(`users/${uid}`).get()).data() ?? {};
    const was = await ref.get();
    await ref.set(
      {
        name: String(profile.name || user.displayName || 'Member'),
        email: String(profile.email || user.email || ''),
        phone: String(profile.phone || user.phoneNumber || ''),
        visitorUntil: opts.visitorUntil ?? null,
        source: opts.source ?? (was.exists ? was.get('source') : 'admin'),
        addedBy: by,
        ...(was.exists ? {} : { since: FieldValue.serverTimestamp() }),
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true },
    );
  } else {
    await ref.delete();
  }
  await db.doc(`joinRequests/${uid}`).delete().catch(() => undefined);
}

export const setBethelMember = onCall(callable, async (req) => {
  const by = await requireAdmin(req.auth?.uid, req.auth?.token.admin);
  const uid = typeof req.data?.uid === 'string' ? req.data.uid : '';
  if (!uid) throw new HttpsError('invalid-argument', 'Who?');
  const on = req.data?.on !== false;
  const until = typeof req.data?.visitorUntil === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(req.data.visitorUntil) ? req.data.visitorUntil : null;
  const asked = (await getFirestore().doc(`joinRequests/${uid}`).get()).exists;
  try {
    await setBethel(uid, on, by, { visitorUntil: until, source: asked ? 'request' : undefined });
  } catch (e) {
    throw new HttpsError('not-found', 'That person has no account any more.');
  }
  if (on && asked) {
    await queuePush({ uid, title: 'You’re on the Bethel list', body: 'Church photos and Bethel notifications are open to you now.', route: 'home' });
  }
  await getFirestore().collection('adminLog').add({
    action: on ? 'edit' : 'delete',
    collection: 'bethelMembers',
    docId: uid,
    summary: on ? `Added someone to the Bethel list${until ? ` until ${until}` : ''}` : 'Took someone off the Bethel list',
    by,
    uid: req.auth?.uid,
    at: FieldValue.serverTimestamp(),
  });
  return { ok: true };
});

/** People who signed in with an account (not as a guest) and aren't on the list. */
export const bethelPeople = onCall(callable, async (req) => {
  await requireAdmin(req.auth?.uid, req.auth?.token.admin);
  const db = getFirestore();
  const on = new Set((await db.collection('bethelMembers').select().get()).docs.map((d) => d.id));
  const out: { uid: string; name: string; contact: string; lastSignIn: string }[] = [];
  let page: string | undefined;
  do {
    const r = await getAuth().listUsers(1000, page);
    for (const u of r.users) {
      if (on.has(u.uid) || u.customClaims?.bethel === true || u.customClaims?.admin === true) continue;
      if (!u.providerData.length) continue; // a guest (anonymous)
      out.push({ uid: u.uid, name: u.displayName || u.email || u.phoneNumber || 'Member', contact: u.email || u.phoneNumber || '', lastSignIn: u.metadata.lastSignInTime ?? '' });
    }
    page = r.pageToken;
  } while (page);
  return { people: out.sort((a, b) => a.name.localeCompare(b.name)).slice(0, 2000) };
});

export const onJoinRequest = onDocumentCreated('joinRequests/{uid}', async (event) => {
  const d = event.data?.data();
  if (!d) return;
  const name = String(d.name || 'Someone');
  for (const a of await usersWithClaim('admin')) {
    try {
      await queuePush({ uid: a.uid, title: 'Asking to join Bethel', body: `${name}: ${String(d.reason || 'wants to join')}. Church admin › Bethel members.`, route: 'home' });
    } catch (e) {
      logger.warn('Join request push failed', { error: String(e) });
    }
  }
});

export const expireVisitors = onSchedule({ schedule: 'every day 03:40', timeZone: 'America/Chicago' }, async () => {
  const today = centralDateKey(new Date());
  const snap = await getFirestore().collection('bethelMembers').where('visitorUntil', '!=', null).get();
  for (const d of snap.docs) {
    if (visitorEnded(d.get('visitorUntil'), today)) await setBethel(d.id, false, 'Visitor date passed').catch((e) => logger.warn('Expire failed', { uid: d.id, error: String(e) }));
  }
});

/** Sends [p] to every Bethel member and admin (once each). */
export async function sendToBethel(p: Omit<Push, 'topic' | 'uid'>) {
  const ids = new Set((await getFirestore().collection('bethelMembers').select().get()).docs.map((d) => d.id));
  for (const a of await usersWithClaim('admin')) ids.add(a.uid);
  for (const uid of ids) {
    try {
      await queuePush({ ...p, uid });
    } catch (e) {
      logger.warn('Bethel push failed', { uid, error: String(e) });
    }
  }
  return ids.size;
}
