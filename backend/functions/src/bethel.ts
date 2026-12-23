/**
 * Bethel members: the people who worship at Bethel, approved by the admins (wireframes AC1–AC5).
 * Signing in alone isn't enough for church photos and Bethel notifications, since anyone can sign
 * in with Google in seconds.
 */

/** A visitor's access ends after this day (YYYY-MM-DD, Central). Null: no end. */
export function visitorEnded(visitorUntil: string | null | undefined, todayKey: string): boolean {
  return !!visitorUntil && /^\d{4}-\d{2}-\d{2}$/.test(visitorUntil) && visitorUntil < todayKey;
}

export const JOIN_REASONS = ['I come on Sundays', 'My family attends', "I'm visiting for a while"];

/** The claims after turning Bethel on or off, keeping every other claim as it was. */
export function withBethel(claims: Record<string, unknown> | undefined, on: boolean): Record<string, unknown> {
  const c = { ...(claims ?? {}) };
  if (on) c.bethel = true;
  else delete c.bethel;
  return c;
}

/** Who an announcement goes to: Bethel members (their phones), or everyone with the app (the topic). */
export function audienceOf(d: { audience?: unknown }, bethelOnly: boolean): 'bethel' | 'everyone' {
  if (d.audience === 'bethel' || d.audience === 'everyone') return d.audience;
  return bethelOnly ? 'bethel' : 'everyone';
}
