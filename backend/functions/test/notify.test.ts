import assert from 'node:assert/strict';
import { test } from 'node:test';

import { datesLabel, eventNoticesDue, isQuiet, livePush, prayerPush, triviaPush, versePush } from '../src/notify';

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
