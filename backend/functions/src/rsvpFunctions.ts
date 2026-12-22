/**
 * Event RSVP ("Are you coming?"). Members write only their own answer
 * (events/{id}/rsvps/{uid}); this keeps the totals on the event, which everyone can read.
 * The names are for admins only (Church admin › Banners and events › Who is coming).
 */
import { getFirestore } from 'firebase-admin/firestore';
import { onDocumentWritten } from 'firebase-functions/v2/firestore';

export interface RsvpTotals {
  /** People coming (each answer counts its family size). */
  coming: number;
  /** People who said maybe. */
  maybe: number;
  /** Answers "can't come". */
  no: number;
  /** Answers "coming" (families). */
  families: number;
}

export function rsvpTotals(answers: { answer?: unknown; people?: unknown }[]): RsvpTotals {
  const t: RsvpTotals = { coming: 0, maybe: 0, no: 0, families: 0 };
  for (const a of answers) {
    const n = typeof a.people === 'number' && Number.isInteger(a.people) ? Math.min(20, Math.max(1, a.people)) : 1;
    if (a.answer === 'yes') {
      t.coming += n;
      t.families++;
    } else if (a.answer === 'maybe') {
      t.maybe += n;
    } else if (a.answer === 'no') {
      t.no++;
    }
  }
  return t;
}

export const onRsvp = onDocumentWritten('events/{id}/rsvps/{uid}', async (event) => {
  const ev = getFirestore().doc(`events/${event.params.id}`);
  const all = await ev.collection('rsvps').get();
  const snap = await ev.get();
  if (!snap.exists) return;
  await ev.update({ rsvpCounts: rsvpTotals(all.docs.map((d) => d.data())) });
});
