import assert from 'node:assert/strict';
import { test } from 'node:test';

import { answeredPush, dailyPushOn, datesLabel, eventNoticesDue, isQuiet, livePush, prayerPush, triviaPush, versePush } from '../src/notify';
import { pollCounts } from '../src/pollFunctions';
import { rsvpTotals } from '../src/rsvpFunctions';

// December is CST: Central = UTC − 6.
const ct = (day: string, hour: number) => new Date(new Date(`${day}T00:00:00Z`).getTime() + (hour + 6) * 3600_000);

test('quiet hours are 9 PM to 7 AM Central', () => {
  assert.equal(isQuiet(ct('2026-12-01', 20)), false);
  assert.equal(isQuiet(new Date('2026-12-02T03:00:00Z')), true); // 9 PM Central
  assert.equal(isQuiet(ct('2026-12-01', 6)), true);
  assert.equal(isQuiet(ct('2026-12-01', 7)), false);
});

test('prayer pushes only at milestones', () => {
  assert.equal(prayerPush(1)?.title, 'Someone prayed for you');
  assert.equal(prayerPush(2), null);
  assert.equal(prayerPush(10)?.title, '10 people prayed for you');
});

test('answered prayer: everyone who prayed hears, without the request itself', () => {
  assert.equal(answeredPush('Grace').body, 'Grace marked a request you prayed for as answered. Tap to read.');
  assert.match(answeredPush('Anonymous').body, /^Someone /);
  assert.equal(answeredPush('').route, 'prayer');
});

test('We’re live: once per stream', () => {
  assert.equal(livePush({ status: 'upcoming', videoId: 'a' }, { status: 'live', videoId: 'a', title: 'Sunday' })?.topic, 'live');
  assert.equal(livePush({ status: 'live', videoId: 'a' }, { status: 'live', videoId: 'a' }), null);
  assert.equal(livePush(undefined, { status: 'none', videoId: null }), null);
});

test('event notices: announced once its banner shows, and the evening before', () => {
  const e = { id: 'sm', title: 'Special Meetings 2026', firstDay: '2026-12-05', lastDay: '2026-12-08', showFrom: '2026-11-21', speaker: 'Bro. David Aravindam', speakerTitle: 'Man of God', firstTime: '7:00 PM' };
  assert.equal(datesLabel(e.firstDay, e.lastDay), 'Dec 5–8');
  assert.deepEqual(eventNoticesDue(e, ct('2026-11-20', 10)), []);
  const a = eventNoticesDue(e, ct('2026-11-21', 10));
  assert.equal(a.length, 1);
  assert.equal(a[0].key, 'announced');
  assert.equal(a[0].push.title, 'Special Meetings 2026 · Dec 5–8');
  assert.equal(a[0].push.route, 'event:sm');
  assert.deepEqual(eventNoticesDue({ ...e, notices: { announced: true } }, ct('2026-11-22', 10)), []);
  const b = eventNoticesDue({ ...e, notices: { announced: true } }, ct('2026-12-04', 18));
  assert.equal(b[0].key, 'eveningBefore');
  assert.equal(b[0].push.title, 'Special Meetings 2026 start tomorrow');
  assert.equal(b[0].push.body, 'Dec 5–8 at 7:00 PM, Man of God: Bro. David Aravindam.');
  assert.deepEqual(eventNoticesDue(e, ct('2026-12-09', 10)), []);
});

import { privatePrayerPush } from '../src/notify';

test('private prayer pushes say who, never what', () => {
  const p = privatePrayerPush('Ruth K', 'elders');
  assert.equal(p.title, 'New private prayer request');
  assert.equal(p.body, 'Ruth K · only elders get this');
  assert.equal(p.topic, undefined, 'never to a topic');
  assert.equal(privatePrayerPush('  ', 'admins').body, 'Someone · only church admins get this');
});

test('morning pushes: the 6 AM verse uses the pastor’s verse when set, the 7 AM trivia goes to its own topic', () => {
  const plain = versePush();
  assert.equal(plain.topic, 'verse');
  assert.equal(plain.urgent, true, 'sent at 6 AM, inside quiet hours, because the member asked for it');
  assert.match(plain.body, /today’s verse/);
  const set = versePush({ text: 'Be strong and of a good courage.', reference: 'Joshua 1:9' });
  assert.equal(set.title, 'Verse of the day · Joshua 1:9');
  assert.equal(set.body, 'Be strong and of a good courage.');
  assert.ok(versePush({ text: 'x'.repeat(300) }).body.length <= 140);
  assert.equal(triviaPush.topic, 'morningTrivia');
});

import { STARTER_VERSES } from '../src/starterVerses';
import { easterKey, fixedVerseFor, pickUnused } from '../src/verseList';

test('verse of the day: special days keep their verse; Easter and Good Friday move with the year', () => {
  assert.equal(easterKey(2026), '2026-04-05');
  assert.equal(easterKey(2027), '2027-03-28');
  assert.equal(fixedVerseFor('2027-03-28')?.ref, 'Matthew 28:6');
  assert.equal(fixedVerseFor('2027-03-26')?.ref, 'Isaiah 53:5');
  assert.equal(fixedVerseFor('2026-12-25')?.ref, 'Luke 2:11');
  assert.equal(fixedVerseFor('2027-01-01')?.ref, 'Isaiah 43:18–19');
  assert.equal(fixedVerseFor('2026-12-08'), null);
});

test('verse of the day: random, no repeats until the whole list is used, then a new round', () => {
  let used: number[] = [];
  const seen = new Set<number>();
  for (let day = 0; day < 5; day++) {
    const p = pickUnused(5, used);
    assert.ok(!seen.has(p.index), 'no repeat within a round');
    seen.add(p.index);
    used = p.used;
  }
  assert.equal(seen.size, 5);
  const next = pickUnused(5, used);
  assert.deepEqual(next.used, [next.index], 'a new round starts');
  assert.equal(pickUnused(3, [9, 1]).used.includes(9), false, 'stale numbers from a longer list are dropped');
});

test('the starter list has at least a year of verses, each with its words and no repeats', () => {
  assert.ok(STARTER_VERSES.length >= 365);
  assert.equal(new Set(STARTER_VERSES.map((v) => v.ref)).size, STARTER_VERSES.length);
  for (const v of STARTER_VERSES) assert.ok(v.text.length > 10, v.ref);
});

test('poll counts: one number per option, odd answers ignored', () => {
  assert.deepEqual(pollCounts(3, [0, 2, 2, 5, -1, 1.5]), [1, 0, 2]);
  assert.deepEqual(pollCounts(0, [0]), []);
});

test('RSVP totals: families count their people, maybe apart, odd sizes kept in range', () => {
  assert.deepEqual(
    rsvpTotals([{ answer: 'yes', people: 4 }, { answer: 'yes' }, { answer: 'maybe', people: 3 }, { answer: 'no', people: 0 }, { answer: 'yes', people: 99 }]),
    { coming: 25, maybe: 3, no: 1, families: 3 },
  );
});

test('dailyPushOn: on unless Notifications or Features turned it off', () => {
  assert.equal(dailyPushOn(undefined, 'verse'), true);
  assert.equal(dailyPushOn({}, 'trivia'), true);
  assert.equal(dailyPushOn({ pushes: { verse: false } }, 'verse'), false);
  assert.equal(dailyPushOn({ pushes: { verse: false } }, 'trivia'), true);
  assert.equal(dailyPushOn({ features: { trivia: false } }, 'trivia'), false);
  assert.equal(dailyPushOn({ features: { trivia: false } }, 'verse'), true);
  assert.equal(dailyPushOn({ features: { birthdays: false } }, 'birthdays'), false);
  assert.equal(dailyPushOn({ pushes: { eldersBirthdays: false } }, 'eldersBirthdays'), false);
  assert.equal(dailyPushOn({ pushes: { eldersBirthdays: false } }, 'birthdays'), true);
});

import { IMPORTANT_CONDITION, nowPush, readPushChoice, audienceFor } from '../src/notify';

test('Notify phones: the saved choice, older banners, who gets it', () => {
  assert.deepEqual(readPushChoice({ notify: true }), { to: 'church', now: false, appears: true, eveningBefore: true, onDay: false, important: false });
  assert.equal(readPushChoice({}).to, 'none');
  const c = readPushChoice({ push: { to: 'bethel', now: true, onDay: true } });
  assert.equal(c.to, 'bethel');
  assert.equal(c.appears, false);
  assert.equal(audienceFor(c, false), 'bethel');
  assert.equal(audienceFor({ ...c, to: 'church' }, true), 'bethel');
  assert.equal(audienceFor({ ...c, to: 'church' }, false), 'everyone');
  assert.equal(audienceFor({ ...c, to: 'none' }, false), null);
  assert.ok(IMPORTANT_CONDITION.includes("'all' in topics"));
  assert.ok(IMPORTANT_CONDITION.split('||').length <= 5, 'FCM allows 5 topics in a condition');
});

test('Notify phones: only the times that were ticked; on the day in the morning', () => {
  const e = { id: 'x', title: 'Christmas Service', firstDay: '2026-12-25', lastDay: '2026-12-25', showFrom: '2026-12-20', firstTime: '6:00 PM' };
  const choice = readPushChoice({ push: { to: 'everyone', onDay: true } });
  assert.deepEqual(eventNoticesDue({ ...e, choice }, ct('2026-12-24', 18)), [], 'evening before not ticked');
  const d = eventNoticesDue({ ...e, choice }, ct('2026-12-25', 8));
  assert.equal(d[0].key, 'onDay');
  assert.equal(d[0].push.title, 'Christmas Service is today');
  assert.equal(d[0].push.body, 'At 6:00 PM. See you there!');
  assert.deepEqual(eventNoticesDue({ ...e, choice: { ...choice, to: 'none' } }, ct('2026-12-25', 8)), []);
});

test('Send now: title and dates; a poll its question', () => {
  const p = nowPush('event', 'e1', { title: 'Christmas Service' }, '2026-12-25', '2026-12-25', '6:00 PM');
  assert.equal(p.title, 'Christmas Service · Dec 25 at 6:00 PM');
  assert.equal(p.route, 'event:e1');
  assert.equal(nowPush('service', 's1', { name: 'Watch Night' }, '2026-12-31', '', '10:00 PM').route, 'calendar');
  assert.equal(nowPush('poll', 'p', { question: 'Lunch after service?' }, '', '', '').body, 'Lunch after service? Tap to answer.');
});
