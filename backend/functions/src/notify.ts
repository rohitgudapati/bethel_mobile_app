/**
 * Notifications: the rules that need no Firebase, so they can be tested on their own.
 *
 * Pushes go to topics the app subscribes to (live, events, announcements, verse, morningTrivia) or
 * to one member's phones (prayer). Nothing is sent between 9 PM and 7 AM Central, except "We're
 * live" and the 6 AM verse the member asked for: anything else waits in pendingPushes until 7 AM.
 */

export const TOPICS = ['live', 'events', 'announcements', 'verse', 'morningTrivia', 'all'] as const;
export type Topic = (typeof TOPICS)[number];

/**
 * "Important": reaches every phone with any of these on, once each. Apps from build 19
 * always join 'all'; older apps are reached through the topics they have on.
 */
export const IMPORTANT_CONDITION = "'all' in topics || 'events' in topics || 'announcements' in topics || 'live' in topics || 'verse' in topics";

/**
 * Notify phones (wireframe NP1), on a banner or event, a one-time service or a poll:
 * who gets it, and when. 'church' follows Church admin › Bethel only › Notifications.
 */
export interface PushChoice {
  to: 'none' | 'church' | 'bethel' | 'everyone';
  now: boolean;
  appears: boolean;
  eveningBefore: boolean;
  onDay: boolean;
  important: boolean;
}

/** The choice saved on an item; older banners had only notify: true (appears + evening before). */
export function readPushChoice(m: { push?: unknown; notify?: unknown }): PushChoice {
  const p = m.push;
  if (p && typeof p === 'object') {
    const o = p as Record<string, unknown>;
    const to = o.to === 'none' || o.to === 'bethel' || o.to === 'everyone' ? o.to : 'church';
    return { to, now: o.now === true, appears: o.appears === true, eveningBefore: o.eveningBefore === true, onDay: o.onDay === true, important: o.important === true };
  }
  const on = m.notify === true;
  return { to: on ? 'church' : 'none', now: false, appears: on, eveningBefore: on, onDay: false, important: false };
}

/** Bethel members or everyone, for a choice that sends at all. */
export function audienceFor(c: PushChoice, bethelOnly: boolean): 'bethel' | 'everyone' | null {
  if (c.to === 'none') return null;
  if (c.to === 'church') return bethelOnly ? 'bethel' : 'everyone';
  return c.to;
}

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
  /** An FCM topic condition (Important), in place of [topic]. */
  condition?: string;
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
  notices?: { announced?: boolean; eveningBefore?: boolean; onDay?: boolean };
  /** Which of these to send (older banners: appears and evening before). */
  choice?: PushChoice;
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
export function eventNoticesDue(e: EventForNotice, now: Date): { key: 'announced' | 'eveningBefore' | 'onDay'; push: Push }[] {
  const { hour, date } = centralParts(now);
  const out: { key: 'announced' | 'eveningBefore' | 'onDay'; push: Push }[] = [];
  const c = e.choice ?? { to: 'church', now: false, appears: true, eveningBefore: true, onDay: false, important: false };
  if (c.to === 'none') return out;
  if (date > e.lastDay) return out;
  const who = e.speaker ? `${e.speakerTitle ? `${e.speakerTitle}: ` : ''}${e.speaker}` : '';
  const route = `event:${e.id}`;
  const before = dayBefore(e.firstDay);
  if (c.appears && !e.notices?.announced && date >= e.showFrom && date < e.firstDay && date !== before && hour >= 9 && hour < 20) {
    out.push({
      key: 'announced',
      push: { topic: 'events', title: `${e.title} · ${datesLabel(e.firstDay, e.lastDay)}`, body: [who, 'Tap for the schedule.'].filter(Boolean).join('. '), route },
    });
  }
  if (c.eveningBefore && !e.notices?.eveningBefore && date === before && hour >= 18 && hour < 21) {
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
  if (c.onDay && !e.notices?.onDay && date === e.firstDay && hour >= 7 && hour < 12) {
    out.push({
      key: 'onDay',
      push: {
        topic: 'events',
        title: e.firstDay === e.lastDay ? `${e.title} is today` : `${e.title} starts today`,
        body: [e.firstTime ? `At ${e.firstTime}` : '', who].filter(Boolean).join(', ') + (e.firstTime || who ? '. ' : '') + 'See you there!',
        route,
      },
    });
  }
  return out;
}

/** The push for "Send now": the item's title and dates (a poll: its question). */
export function nowPush(kind: 'event' | 'service' | 'poll', id: string, m: Record<string, unknown>, firstDay: string, lastDay: string, firstTime: string): Push {
  if (kind === 'poll') return { topic: 'announcements', title: 'A new poll', body: `${String(m.question ?? '')} Tap to answer.`.trim(), route: 'home' };
  const title = String(m.title ?? m.name ?? (kind === 'service' ? 'Service' : 'Event'));
  const when = firstDay ? `${datesLabel(firstDay, lastDay || firstDay)}${firstTime ? ` at ${firstTime}` : ''}` : '';
  const speakers = Array.isArray(m.speakers) ? (m.speakers as string[]).join(', ') : '';
  const who = speakers ? `${m.speakerTitle ? `${m.speakerTitle}: ` : ''}${speakers}` : '';
  return {
    topic: 'events',
    title: when ? `${title} · ${when}` : title,
    body: [who, kind === 'service' ? 'Tap for the details.' : 'Tap for the schedule.'].filter(Boolean).join('. '),
    route: kind === 'event' ? `event:${id}` : 'calendar',
  };
}

/** "We're live" for a new live stream (not for one already announced). */
export function livePush(before: { status?: string; videoId?: string | null } | undefined, after: { status?: string; videoId?: string | null; title?: string } | undefined): Push | null {
  if (!after || after.status !== 'live' || !after.videoId) return null;
  if (before?.status === 'live' && before.videoId === after.videoId) return null;
  return { topic: 'live', title: 'We’re live', body: after.title ? `${after.title}. Tap to watch.` : 'Tap to watch.', route: 'live', urgent: true };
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

/**
 * Church admin › Notifications (and › Features for trivia): may this daily push go out?
 * `info` is church/info; a missing switch means on.
 */
export function dailyPushOn(info: Record<string, unknown> | undefined, key: 'verse' | 'trivia' | 'birthdays' | 'eldersBirthdays'): boolean {
  const pushes = (info?.pushes ?? {}) as Record<string, unknown>;
  const features = (info?.features ?? {}) as Record<string, unknown>;
  if (pushes[key] === false) return false;
  if (key === 'trivia' && features.trivia === false) return false;
  if ((key === 'birthdays' || key === 'eldersBirthdays') && features.birthdays === false) return false;
  return true;
}
