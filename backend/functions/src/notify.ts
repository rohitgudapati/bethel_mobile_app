/**
 * Notifications: the rules that need no Firebase, so they can be tested on their own.
 *
 * Pushes go to topics the app subscribes to (live, events, announcements, verse, morningTrivia) or
 * to one member's phones (prayer). Nothing is sent between 9 PM and 7 AM Central, except "We're
 * live" and the 6 AM verse the member asked for: anything else waits in pendingPushes until 7 AM.
 */

export const TOPICS = ['live', 'events', 'announcements', 'verse', 'morningTrivia'] as const;
export type Topic = (typeof TOPICS)[number];

export interface Push {
  topic?: Topic;
  /** A member's uid: sent to the phones in pushTokens/{uid}. */
  uid?: string;
  title: string;
  body: string;
  /** Where tapping it goes in the app: live, event:<id>, prayer, home… */
  route: string;
  /** Sent even in quiet hours. */
  urgent?: boolean;
}

function centralParts(d: Date): { hour: number; date: string } {
  const f = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'America/Chicago',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    hourCycle: 'h23',
  }).formatToParts(d);
  const get = (t: string) => f.find((p) => p.type === t)?.value ?? '00';
  return { hour: Number(get('hour')), date: `${get('year')}-${get('month')}-${get('day')}` };
}

export function centralHour(d: Date): number {
  return centralParts(d).hour;
}

/** 9 PM to 7 AM Central. */
export function isQuiet(d: Date): boolean {
  const h = centralHour(d);
  return h >= 21 || h < 7;
}

/** A prayer notice goes out at these counts only, so nobody gets a push for every prayer. */
export const PRAYER_MILESTONES = [1, 3, 5, 10, 25, 50, 100];

export function prayerPush(count: number): Push | null {
  if (!PRAYER_MILESTONES.includes(count)) return null;
  return {
    title: count === 1 ? 'Someone prayed for you' : `${count} people prayed for you`,
    body: 'Your request on the prayer wall.',
    route: 'prayer',
  };
}

/** Told to everyone who prayed when the person who asked marks it answered. */
export function answeredPush(name: string): Push {
  const who = name.trim() && name.trim() !== 'Anonymous' ? name.trim() : 'Someone';
  return {
    title: 'A prayer was answered',
    body: `${who} marked a request you prayed for as answered. Tap to read.`,
    route: 'prayer',
  };
}

export interface EventForNotice {
  id: string;
  title: string;
  /** First and last day, YYYY-MM-DD (Central). */
  firstDay: string;
  lastDay: string;
  /** When the banner starts showing (Central date). */
  showFrom: string;
  speaker?: string;
  speakerTitle?: string;
  /** First session's time, e.g. "7:00 PM". */
  firstTime?: string;
  notices?: { announced?: boolean; eveningBefore?: boolean };
}

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
export function datesLabel(first: string, last: string): string {
  const [, m1, d1] = first.split('-').map(Number);
  const [, m2, d2] = last.split('-').map(Number);
  if (first === last) return `${MONTHS[m1 - 1]} ${d1}`;
  if (m1 === m2) return `${MONTHS[m1 - 1]} ${d1}–${d2}`;
  return `${MONTHS[m1 - 1]} ${d1} – ${MONTHS[m2 - 1]} ${d2}`;
}

function dayBefore(dateKey: string): string {
  const [y, m, d] = dateKey.split('-').map(Number);
  return new Date(Date.UTC(y, m - 1, d - 1)).toISOString().slice(0, 10);
}

/**
 * Which event pushes are due now: the announcement (once its banner shows, between 9 AM and
 * 8 PM) and "starts tomorrow" (6–8 PM the evening before). Each is sent once.
 */
export function eventNoticesDue(e: EventForNotice, now: Date): { key: 'announced' | 'eveningBefore'; push: Push }[] {
  const { hour, date } = centralParts(now);
  const out: { key: 'announced' | 'eveningBefore'; push: Push }[] = [];
  if (date > e.lastDay) return out;
  const who = e.speaker ? `${e.speakerTitle ? `${e.speakerTitle}: ` : ''}${e.speaker}` : '';
  const route = `event:${e.id}`;
  const before = dayBefore(e.firstDay);
  if (!e.notices?.announced && date >= e.showFrom && date < e.firstDay && date !== before && hour >= 9 && hour < 20) {
    out.push({
      key: 'announced',
      push: { topic: 'events', title: `${e.title} · ${datesLabel(e.firstDay, e.lastDay)}`, body: [who, 'Tap for the schedule.'].filter(Boolean).join('. '), route },
    });
  }
  if (!e.notices?.eveningBefore && date === before && hour >= 18 && hour < 21) {
    out.push({
      key: 'eveningBefore',
      push: {
        topic: 'events',
        title: `${e.title} start${e.firstDay === e.lastDay ? 's' : ''} tomorrow`,
        body: [e.firstTime ? `${datesLabel(e.firstDay, e.lastDay)} at ${e.firstTime}` : datesLabel(e.firstDay, e.lastDay), who].filter(Boolean).join(', ') + '.',
        route,
      },
    });
  }
  return out;
}

/** "We're live" for a new live stream (not for one already announced). */
export function livePush(before: { status?: string; videoId?: string | null } | undefined, after: { status?: string; videoId?: string | null; title?: string } | undefined): Push | null {
  if (!after || after.status !== 'live' || !after.videoId) return null;
  if (before?.status === 'live' && before.videoId === after.videoId) return null;
  return { topic: 'live', title: 'We’re live', body: after.title ? `${after.title}. Tap to watch.` : 'Tap to watch.', route: 'live', urgent: true };
}

type LiveDoc = { status?: string; videoId?: string | null; title?: string } | undefined;

/** "We're live" on iPhone Lock Screens: start it when a stream goes live, end it when it stops. */
export function liveActivityChange(before: LiveDoc, after: LiveDoc): 'start' | 'end' | null {
  const wasLive = before?.status === 'live' && !!before.videoId;
  const isLive = after?.status === 'live' && !!after?.videoId;
  if (isLive && (!wasLive || before!.videoId !== after!.videoId)) return 'start';
  if (wasLive && !isLive) return 'end';
  return null;
}

/** The APNs part of a Live Activity message (FCM HTTP v1 `apns`), for [token]. */
export function liveActivityApns(kind: 'start' | 'end', token: string, title: string, now: Date) {
  const ts = Math.floor(now.getTime() / 1000);
  const state = { title: title || 'Live now', detail: '' };
  const aps: Record<string, unknown> =
    kind === 'start'
      ? {
          timestamp: ts,
          event: 'start',
          'content-state': state,
          'attributes-type': 'BethelLiveAttributes',
          attributes: { church: 'Bethel Prayer House' },
          alert: { title: 'We’re live', body: title ? `${title}. Tap to watch.` : 'Tap to watch.' },
          // If the end never arrives (phone offline), it goes quiet after three hours.
          'stale-date': ts + 3 * 3600,
        }
      : { timestamp: ts, event: 'end', 'content-state': state, 'dismissal-date': ts };
  return { liveActivityToken: token, headers: { 'apns-priority': '10' }, payload: { aps } };
}

/**
 * A new private prayer request: only to the elders (or to the church admins when the church
 * had no elders when it was sent). Never the request itself, so a lock screen shows nothing private.
 */
export function privatePrayerPush(name: string, audience: 'elders' | 'admins'): Push {
  const who = name.trim() || 'Someone';
  return {
    title: 'New private prayer request',
    body: `${who} · only ${audience === 'admins' ? 'church admins' : 'elders'} get this`,
    route: 'prayer',
  };
}

/** 6 AM: the verse of the day. Uses the verse a pastor set for today when there is one. */
export function versePush(today?: { text?: string; reference?: string }): Push {
  const text = (today?.text ?? '').trim();
  const ref = (today?.reference ?? '').trim();
  return {
    topic: 'verse',
    title: ref ? `Verse of the day · ${ref}` : 'Verse of the day',
    body: text ? (text.length > 140 ? `${text.slice(0, 137).trimEnd()}…` : text) : 'Start your day with God’s word. Tap to read today’s verse.',
    route: 'verse',
    urgent: true,
  };
}

/** 7 AM: today's trivia is ready. */
export const triviaPush: Push = {
  topic: 'morningTrivia',
  title: 'Today’s trivia is ready',
  body: '5 new Bible questions. Keep your streak going!',
  route: 'trivia',
  urgent: true,
};
