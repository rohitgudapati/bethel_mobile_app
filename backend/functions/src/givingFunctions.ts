/**
 * Giving with Stripe.
 *
 *   createGift          (callable)  starts a payment; the app shows Stripe's payment sheet with it.
 *   stripeWebhook       (https)     Stripe tells us a payment went through → gifts/{id}, and a
 *                                   monthlyGifts/{id} for a new monthly gift.
 *   chargeMonthlyGifts  (daily)     charges the saved card of every monthly gift due today.
 *   manageMonthlyGift   (callable)  pause, resume, cancel or change the amount of your monthly gift.
 *
 * Card numbers never reach the app's code or Firebase: Stripe's sheet sends them straight to Stripe.
 * Secrets (Secret Manager):
 *   firebase functions:secrets:set STRIPE_SECRET_KEY       (sk_test_… / sk_live_… or a restricted key)
 *   firebase functions:secrets:set STRIPE_WEBHOOK_SECRET   (whsec_…, from the webhook in the Stripe dashboard)
 * Webhook events: payment_intent.succeeded, payment_intent.payment_failed.
 */
import { getAuth } from 'firebase-admin/auth';
import { FieldValue, Timestamp, getFirestore } from 'firebase-admin/firestore';
import { logger } from 'firebase-functions';
import { defineSecret, defineString } from 'firebase-functions/params';
import { HttpsError, onCall, onRequest } from 'firebase-functions/v2/https';
import { onSchedule } from 'firebase-functions/v2/scheduler';
import Stripe from 'stripe';

import { MAX_MONTHLY_FAILURES, fundsFrom, methodLabel, monthlyDay, nextMonthlyDate, resumeDate, validateGift } from './giving';
import { centralDateKey } from './quiz';
import { callable, callerIp, rateLimit, requireMember } from './security';

const stripeSecret = defineSecret('STRIPE_SECRET_KEY');
const stripeWebhookSecret = defineSecret('STRIPE_WEBHOOK_SECRET');
/**
 * The publishable key (pk_test_… / pk_live_…) that goes with STRIPE_SECRET_KEY. It is public by
 * design, so it lives in functions/.env.bethel-prayer-house-eb47e and is sent to the app with each
 * gift: switching test → live is a server change only, never an app update, and the two keys
 * always match.
 */
const stripePublishableKey = defineString('STRIPE_PUBLISHABLE_KEY', { default: '' });

const stripe = () => new Stripe(stripeSecret.value(), { timeout: 20_000, maxNetworkRetries: 1 });

/** Payment methods the Give sheet never offers (cards only). */
export const NOT_FOR_GIFTS: Stripe.PaymentIntentCreateParams.ExcludedPaymentMethodType[] = [
  'us_bank_account', 'cashapp', 'amazon_pay', 'affirm', 'afterpay_clearpay', 'klarna', 'paypal', 'zip', 'revolut_pay', 'samsung_pay',
];
const CHURCH = 'Bethel Prayer House';

/** The member's Stripe customer (made the first time they give while signed in). */
async function customerFor(uid: string): Promise<{ id: string; email?: string }> {
  const db = getFirestore();
  const ref = db.doc(`stripeCustomers/${uid}`);
  const snap = await ref.get();
  const user = await getAuth().getUser(uid);
  if (snap.exists) return { id: snap.get('id') as string, email: user.email ?? undefined };
  const c = await stripe().customers.create({
    email: user.email ?? undefined,
    name: user.displayName ?? undefined,
    phone: user.phoneNumber ?? undefined,
    metadata: { uid },
  });
  await ref.set({ id: c.id, createdAt: FieldValue.serverTimestamp() });
  return { id: c.id, email: user.email ?? undefined };
}

/**
 * Starts a gift. Guests can give once; monthly needs an account (so it can be managed later).
 * Returns the payment's client secret for Stripe's sheet, and whether the sheet must ask for
 * an email (for the receipt) because we don't have one.
 */
export const createGift = onCall({ ...callable, secrets: [stripeSecret] }, async (req) => {
  // Stops card testing and runaway scripts: a few payment starts per person and per network an hour.
  const busy = 'Too many tries. Please wait a little and try again, or contact the church office.';
  await rateLimit('gift-ip', callerIp(req), 30, 60 * 60 * 1000, busy);
  if (req.auth) await rateLimit('gift-uid', req.auth.uid, 10, 60 * 60 * 1000, busy);
  let gift;
  try {
    const funds = fundsFrom((await getFirestore().doc('church/info').get()).data());
    gift = validateGift(req.data, funds);
  } catch (e) {
    throw new HttpsError('invalid-argument', String(e));
  }
  // Guests are signed in anonymously: they give as guests (no history, no monthly gifts).
  const anonymous = (req.auth?.token as { firebase?: { sign_in_provider?: string } } | undefined)?.firebase?.sign_in_provider === 'anonymous';
  const uid = req.auth && !anonymous ? req.auth.uid : null;
  if (gift.monthly && !uid) throw new HttpsError('unauthenticated', 'Sign in to give every month.');
  const customer = uid ? await customerFor(uid) : null;
  const base = {
    amount: gift.amountCents,
    currency: 'usd',
    customer: customer?.id,
    receipt_email: customer?.email,
    setup_future_usage: gift.monthly ? ('off_session' as const) : undefined,
    description: `${gift.fund} · ${CHURCH}`,
    metadata: { source: 'app', fund: gift.fund, monthly: String(gift.monthly), uid: uid ?? '' },
  };
  // Cards only (Apple Pay and Google Pay ride on cards once they're set up), whatever the Stripe
  // dashboard has switched on: no bank (ACH) payments, which take days and can fail later, and no
  // buy-now-pay-later or other wallets. The app's sheet also hides Stripe Link. If Stripe ever
  // refuses the exclusion list, giving still works with the dashboard's own choice.
  let pi: Stripe.PaymentIntent;
  try {
    pi = await stripe().paymentIntents.create({
      ...base,
      automatic_payment_methods: { enabled: true },
      excluded_payment_method_types: NOT_FOR_GIFTS,
    });
  } catch (e) {
    logger.warn('Gift: Stripe refused the card-only setting; using the dashboard methods', { error: String(e) });
    pi = await stripe().paymentIntents.create({ ...base, automatic_payment_methods: { enabled: true } });
  }
  logger.info('Gift started', { id: pi.id, methods: pi.payment_method_types, monthly: gift.monthly });
  return { id: pi.id, clientSecret: pi.client_secret, needsEmail: !customer?.email, publishableKey: stripePublishableKey.value() };
});

/** Records a successful app gift; for a new monthly gift, also its schedule. Safe to run twice. */
async function recordGift(pi: Stripe.PaymentIntent) {
  const md = pi.metadata ?? {};
  if (md.source !== 'app') return; // Other payments in the church's Stripe account aren't ours.
  const s = stripe();
  const db = getFirestore();
  const charge = typeof pi.latest_charge === 'string' ? await s.charges.retrieve(pi.latest_charge) : pi.latest_charge;
  const method = methodLabel(charge?.payment_method_details);
  // Guests type their email in the sheet: setting it now makes Stripe send the receipt.
  const email = charge?.billing_details?.email;
  if (!pi.receipt_email && email) await s.paymentIntents.update(pi.id, { receipt_email: email });
  const created = new Date(pi.created * 1000);
  const date = centralDateKey(created);
  await db.doc(`gifts/${pi.id}`).set(
    {
      uid: md.uid || null,
      amountCents: pi.amount_received || pi.amount,
      fund: md.fund ?? 'Offering',
      method,
      monthly: md.monthly === 'true',
      monthlyId: md.monthlyId || null,
      date,
      createdAt: Timestamp.fromDate(created),
    },
    { merge: true },
  );
  const paymentMethod = typeof pi.payment_method === 'string' ? pi.payment_method : pi.payment_method?.id;
  const customer = typeof pi.customer === 'string' ? pi.customer : pi.customer?.id;
  if (md.monthly === 'true' && !md.monthlyId && md.uid && paymentMethod && customer) {
    const day = monthlyDay(date);
    // The first payment's id is the monthly gift's id, so a repeated webhook changes nothing.
    await db.doc(`monthlyGifts/${pi.id}`).set(
      {
        uid: md.uid,
        customerId: customer,
        paymentMethodId: paymentMethod,
        amountCents: pi.amount,
        fund: md.fund ?? 'Offering',
        method,
        day,
        nextDate: nextMonthlyDate(date, day),
        status: 'active',
        failures: 0,
        createdAt: Timestamp.fromDate(created),
      },
      { merge: true },
    );
  }
}

/** Stripe calls this. The signature check makes sure the call really came from Stripe. */
export const stripeWebhook = onRequest({ secrets: [stripeSecret, stripeWebhookSecret] }, async (req, res) => {
  let event: Stripe.Event;
  try {
    event = stripe().webhooks.constructEvent(req.rawBody, req.get('stripe-signature') ?? '', stripeWebhookSecret.value());
  } catch (e) {
    logger.warn('Stripe webhook: bad signature', { error: String(e) });
    res.status(400).send('Bad signature');
    return;
  }
  try {
    if (event.type === 'payment_intent.succeeded') await recordGift(event.data.object as Stripe.PaymentIntent);
    if (event.type === 'payment_intent.payment_failed') {
      const pi = event.data.object as Stripe.PaymentIntent;
      logger.info('Gift payment failed', { id: pi.id, fund: pi.metadata?.fund, reason: pi.last_payment_error?.message });
    }
    res.json({ received: true });
  } catch (e) {
    logger.error('Stripe webhook failed', { type: event.type, error: String(e) });
    res.status(500).send('Error'); // Stripe retries later.
  }
});

/** Every morning: charge the monthly gifts due today (or missed since). */
export const chargeMonthlyGifts = onSchedule(
  { schedule: 'every day 08:05', timeZone: 'America/Chicago', secrets: [stripeSecret], timeoutSeconds: 300 },
  async () => {
    const db = getFirestore();
    const s = stripe();
    const today = centralDateKey(new Date());
    // One field only, so no extra index is needed; paused and canceled gifts are skipped below.
    const due = await db.collection('monthlyGifts').where('nextDate', '<=', today).get();
    for (const doc of due.docs) {
      const g = doc.data();
      if (g.status !== 'active') continue;
      try {
        await s.paymentIntents.create(
          {
            amount: g.amountCents,
            currency: 'usd',
            customer: g.customerId,
            payment_method: g.paymentMethodId,
            off_session: true,
            confirm: true,
            description: `${g.fund} (monthly) · ${CHURCH}`,
            metadata: { source: 'app', fund: g.fund, monthly: 'true', uid: g.uid, monthlyId: doc.id },
          },
          // The same gift and date never charges twice, even if this runs again.
          { idempotencyKey: `monthly-${doc.id}-${g.nextDate}` },
        );
        await doc.ref.update({ nextDate: nextMonthlyDate(g.nextDate, g.day), lastChargedOn: today, failures: 0, lastError: FieldValue.delete() });
      } catch (e) {
        const failures = (g.failures ?? 0) + 1;
        logger.warn('Monthly gift failed', { id: doc.id, failures, error: String(e) });
        await doc.ref.update({
          failures,
          lastError: e instanceof Error ? e.message : String(e),
          status: failures >= MAX_MONTHLY_FAILURES ? 'failed' : 'active',
          // Try again tomorrow.
          nextDate: failures >= MAX_MONTHLY_FAILURES ? g.nextDate : addOneDay(today),
        });
      }
    }
  },
);

function addOneDay(dateKey: string): string {
  const [y, m, d] = dateKey.split('-').map(Number);
  return new Date(Date.UTC(y, m - 1, d + 1)).toISOString().slice(0, 10);
}

/** Pause, resume, cancel or change the amount of one of your monthly gifts. */
export const manageMonthlyGift = onCall(callable, async (req) => {
  const uid = requireMember(req);
  await rateLimit('monthly', uid, 30, 60 * 60 * 1000, 'Too many changes. Please wait a little and try again.');
  const { id, action, amountCents } = (req.data ?? {}) as { id?: string; action?: string; amountCents?: number };
  if (typeof id !== 'string' || !/^[A-Za-z0-9_-]{1,64}$/.test(id) || !['pause', 'resume', 'cancel', 'amount'].includes(action ?? '')) throw new HttpsError('invalid-argument', 'Unknown change.');
  const ref = getFirestore().doc(`monthlyGifts/${id}`);
  const snap = await ref.get();
  if (!snap.exists || snap.get('uid') !== uid) throw new HttpsError('not-found', 'Monthly gift not found.');
  const g = snap.data()!;
  const today = centralDateKey(new Date());
  switch (action) {
    case 'pause':
      await ref.update({ status: 'paused' });
      break;
    case 'resume':
      await ref.update({ status: 'active', failures: 0, nextDate: g.nextDate >= today ? g.nextDate : resumeDate(today, g.day) });
      break;
    case 'cancel':
      await ref.update({ status: 'canceled', canceledAt: FieldValue.serverTimestamp() });
      break;
    case 'amount': {
      let v;
      try {
        // A monthly gift keeps its fund even if admins later rename or remove it.
        v = validateGift({ amountCents, fund: g.fund, monthly: true }, [String(g.fund)]);
      } catch (e) {
        throw new HttpsError('invalid-argument', String(e));
      }
      await ref.update({ amountCents: v.amountCents });
      break;
    }
  }
  return { ok: true };
});
