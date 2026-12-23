import { strict as assert } from 'node:assert';
import { test } from 'node:test';

import { classifyVideo, parseChannelRef, parseDuration, pickLive, playlistDoc } from '../src/youtube';
import { scenario } from './fakeYouTube';

test('parseDuration handles hours, minutes, seconds and live placeholders', () => {
  assert.equal(parseDuration('PT1H20M5S'), 4805);
  assert.equal(parseDuration('PT45S'), 45);
  assert.equal(parseDuration('PT2M'), 120);
  assert.equal(parseDuration('P0D'), 0);
  assert.equal(parseDuration(undefined), 0);
});

test('parseChannelRef accepts ids, handles and URLs', () => {
  assert.deepEqual(parseChannelRef('UCbethelPrayerHouse00001'), { kind: 'id', value: 'UCbethelPrayerHouse00001' });
  assert.deepEqual(parseChannelRef('https://www.youtube.com/channel/UCbethelPrayerHouse00001'), {
    kind: 'id',
    value: 'UCbethelPrayerHouse00001',
  });
  assert.deepEqual(parseChannelRef('https://www.youtube.com/@BethelPrayerHouse/videos'), {
    kind: 'handle',
    value: '@BethelPrayerHouse',
  });
  assert.deepEqual(parseChannelRef('bethelprayerhouse'), { kind: 'handle', value: '@bethelprayerhouse' });
});

test('classifyVideo sorts videos into sermons, shorts, testimonies and interviews', () => {
  const s = scenario();
  const byVideo = new Map<string, { id: string; title: string }[]>();
  for (const p of s.playlists) for (const id of p.items) byVideo.set(id, [...(byVideo.get(id) ?? []), p]);
  const c = (id: string) => classifyVideo(s.videos.find((v) => v.id === id)!, byVideo);

  assert.equal(c('liveNow0001'), null, 'live streams are not listed as videos');
  assert.equal(c('upcoming001'), null, 'scheduled streams are not listed as videos');
  assert.equal(c('privateVid1'), null, 'private videos are skipped');

  const rec = c('recording01')!;
  assert.equal(rec.type, 'sermon');
  assert.equal(rec.series, 'Romans Series');
  assert.equal(rec.isStreamRecording, true);
  assert.equal(rec.publishedAt, '2026-11-22T15:30:00Z', 'stream recordings use the stream start time');
  assert.equal(rec.durationSec, 4805);

  assert.equal(c('plainUpload')!.type, 'sermon');
  assert.equal(c('plainUpload')!.series, null, 'ignored playlists (Favorites) do not become series');
  assert.equal(c('shortClip01')!.type, 'short');
  assert.equal(c('shortClip02')!.type, 'short', '#shorts up to 3 minutes counts as a Short');
  assert.equal(c('longNotShrt')!.type, 'sermon', 'over 60s without #shorts is not a Short');
  assert.equal(c('testimony01')!.type, 'testimony');
  assert.equal(c('interview01')!.type, 'interview');
  assert.match(c('recording01')!.thumbnail, /recording01/);
});

test('pickLive prefers a live stream, then the next scheduled one', () => {
  const s = scenario();
  const live = pickLive(s.videos, s.now);
  assert.equal(live.status, 'live');
  assert.equal(live.videoId, 'liveNow0001');
  assert.equal(live.viewers, 87);

  const noLive = s.videos.filter((v) => v.id !== 'liveNow0001');
  const next = pickLive(noLive, s.now);
  assert.equal(next.status, 'upcoming');
  assert.equal(next.videoId, 'upcoming001');

  assert.equal(pickLive([], s.now).status, 'none');
});

test('playlistDoc keeps the channel order and labels testimony and interview playlists', () => {
  const p = { id: 'PL1', title: 'Sunday Services', thumbnail: 'https://i.ytimg.com/x.jpg', itemCount: 84 };
  assert.deepEqual(playlistDoc(p, 0), {
    title: 'Sunday Services',
    thumbnail: 'https://i.ytimg.com/x.jpg',
    itemCount: 84,
    position: 0,
    kind: 'series',
    removed: false,
  });
  assert.equal(playlistDoc({ ...p, title: 'Testimonies 2026' }, 3).kind, 'testimony');
  assert.equal(playlistDoc({ ...p, title: 'Pastor Interviews' }, 4).kind, 'interview');
});

test('classifyVideo sorts uploads into songs and testimonies by title, but never a live service', () => {
  const up = (id: string, title: string, live = false) => ({
    id,
    snippet: { title, publishedAt: '2026-11-01T10:00:00Z', liveBroadcastContent: 'none' as const },
    contentDetails: { duration: live ? 'PT2H5M' : 'PT6M10S' },
    status: { privacyStatus: 'public', embeddable: true },
    ...(live ? { liveStreamingDetails: { actualStartTime: '2026-11-01T15:00:00Z', actualEndTime: '2026-11-01T17:00:00Z' } } : {}),
  });
  const none = new Map<string, { id: string; title: string }[]>();
  assert.equal(classifyVideo(up('song00000001', 'Yesu Raja | New Telugu Christian Song 2026'), none)!.type, 'song');
  assert.equal(classifyVideo(up('song00000002', 'దేవుని పాట'), none)!.type, 'song');
  assert.equal(classifyVideo(up('test00000001', 'Testimony - Sis. Mary'), none)!.type, 'testimony');
  assert.equal(classifyVideo(up('serm00000001', 'Walking in the light'), none)!.type, 'sermon');
  assert.equal(classifyVideo(up('live00000001', 'Sunday worship with songs', true), none)!.type, 'sermon', 'live services stay services');
  const inSongs = new Map([['plain0000001', [{ id: 'PLsongs', title: 'Worship Songs' }]]]);
  assert.equal(classifyVideo(up('plain0000001', 'Nee Prema'), inSongs)!.type, 'song', 'a video in a Songs playlist is a song');
  assert.equal(playlistDoc({ id: 'PLsongs', title: 'Worship Songs', thumbnail: '', itemCount: 3 }, 0).kind, 'song');
});

import { LOW_STOCK, QUESTIONS, addDays, bankStock, centralDateKey, centralDayBounds, monthKey, nearDuplicates, nextStreak, parseQuizAnswer, pickDaily, points, previousMonth, questionId, rankBoard, rightPercent, scoreAnswer, seedQuestions, similarity, weekKey } from '../src/quiz';

test('quiz bank: four choices, a valid answer, no repeats', () => {
  assert.ok(QUESTIONS.length >= 30);
  assert.equal(new Set(QUESTIONS.map((q) => q.q)).size, QUESTIONS.length);
  for (const q of QUESTIONS) {
    assert.equal(q.choices.length, 4, q.q);
    assert.ok(q.answer >= 0 && q.answer < 4, q.q);
    assert.equal(new Set(q.choices).size, 4, q.q);
  }
});

test('quiz days and weeks follow Central time', () => {
  assert.equal(centralDateKey(new Date('2026-11-28T05:30:00Z')), '2026-11-27', '11:30 PM Friday in Chicago');
  assert.equal(centralDateKey(new Date('2026-11-28T06:30:00Z')), '2026-11-28');
  assert.equal(weekKey('2026-11-28'), '2026-11-23', 'Saturday belongs to the week starting Monday');
  assert.equal(weekKey('2026-11-30'), '2026-11-30');
  assert.equal(weekKey('2026-11-29'), '2026-11-23', 'Sunday ends the week');
  assert.equal(addDays('2026-12-31', 1), '2027-01-01');
  const { opens, closes } = centralDayBounds('2026-11-28');
  assert.equal(opens.toISOString(), '2026-11-28T06:00:00.000Z');
  assert.equal(closes.toISOString(), '2026-11-29T06:00:00.000Z');
  assert.equal(centralDayBounds('2026-07-04').opens.toISOString(), '2026-07-04T05:00:00.000Z', 'daylight saving');
});

test('quiz bank: every question once, no near-duplicates, valid answers', () => {
  const bank = seedQuestions();
  assert.ok(bank.length >= 80, `bank has ${bank.length}`);
  assert.equal(new Set(bank.map((q) => q.id)).size, bank.length, 'ids are unique');
  assert.deepEqual(nearDuplicates(bank), [], 'no two questions ask the same thing');
  for (const q of bank) {
    assert.equal(new Set(q.choices).size, 4, q.q);
    assert.ok(q.answer >= 0 && q.answer < 4, q.q);
    assert.ok(q.ref.length > 2, q.q);
  }
  assert.ok(bank.filter((q) => q.level === 'hard').length >= 40);
});

test('question ids ignore case and punctuation; similar wording is caught', () => {
  assert.equal(questionId('Who built the ark?'), questionId('who built the ARK'));
  assert.notEqual(questionId('Who built the ark?'), questionId('Who built the temple?'));
  assert.ok(similarity('Who carried the cross of Jesus?', 'Who carried Jesus’ cross?') < 1);
  assert.ok(similarity('How old was Methuselah when he died?', 'How old was Methuselah when he died') === 1);
});

test('daily pick: two easy, two medium, one hard; the same for the same day; never a used one', () => {
  const pool = [
    ...Array.from({ length: 40 }, (_, i) => ({ id: `e${i}`, level: 'easy', type: i % 10 === 0 ? 'truefalse' : 'one' })),
    ...Array.from({ length: 40 }, (_, i) => ({ id: `m${i}`, level: 'medium', type: i % 10 === 0 ? 'pickall' : 'one' })),
    ...Array.from({ length: 20 }, (_, i) => ({ id: `h${i}`, level: 'hard', type: 'one' })),
  ];
  const a = pickDaily(pool, '2026-12-06');
  assert.equal(a.length, 5);
  assert.deepEqual(a, pickDaily(pool, '2026-12-06'), 'same day, same pick');
  const count = (p: string) => a.filter((id) => id.startsWith(p)).length;
  assert.deepEqual([count('e'), count('m'), count('h')], [2, 2, 1]);
  const types = new Map(pool.map((q) => [q.id, q.type]));
  assert.ok(a.some((id) => types.get(id) === 'truefalse'), 'a true-or-false when the bank has one');
  assert.ok(a.some((id) => types.get(id) === 'pickall'), 'a pick-all when the bank has one');
  // Many days: nothing repeats until the bank runs out.
  let unused = pool;
  const seen = new Set<string>();
  for (let d = 0; d < Math.floor(pool.length / 5); d++) {
    const ids = pickDaily(unused, addDays('2026-12-01', d));
    assert.equal(ids.length, 5);
    for (const id of ids) {
      assert.ok(!seen.has(id), 'a question was repeated');
      seen.add(id);
    }
    unused = unused.filter((q) => !ids.includes(q.id));
  }
  assert.ok(pickDaily([], '2026-12-06').length === 0);
  assert.equal(LOW_STOCK, 300);
});

test('daily pick: a level that ran out is filled from the next one', () => {
  const onlyHard = Array.from({ length: 12 }, (_, i) => ({ id: `h${i}`, level: 'hard' }));
  assert.equal(pickDaily(onlyHard, '2026-12-06').length, 5);
  const noEasy = [
    ...Array.from({ length: 6 }, (_, i) => ({ id: `m${i}`, level: 'medium' })),
    ...Array.from({ length: 6 }, (_, i) => ({ id: `h${i}`, level: 'hard' })),
  ];
  const a = pickDaily(noEasy, '2026-12-07');
  assert.equal(a.filter((id) => id.startsWith('m')).length, 4, 'easy slots take medium first');
  // Seeded questions without a level count as medium.
  assert.equal(pickDaily(seedQuestions().map((q) => ({ id: q.id, level: q.level })), '2026-12-06').length, 5);
});

test('bank stock by level', () => {
  assert.deepEqual(bankStock([{ level: 'easy' }, { level: 'hard' }, {}, { level: 'x' }]), { easy: 1, medium: 2, hard: 1, total: 4, daysLeft: 0 });
});

test('monthly board: keys, the month before, ties', () => {
  assert.equal(monthKey('2026-12-24'), '2026-12');
  assert.equal(previousMonth('2027-01'), '2026-12');
  assert.equal(previousMonth('2026-12'), '2026-11');
  const r = rankBoard([
    { uid: 'a', name: 'A', points: 400, correct: 30, at: 5 },
    { uid: 'b', name: 'B', points: 455, correct: 31, at: 9 },
    { uid: 'c', name: 'C', points: 400, correct: 32, at: 9 },
    { uid: 'd', name: 'D', points: 400, correct: 30, at: 2 },
  ]);
  assert.deepEqual(r.map((x) => x.uid), ['b', 'c', 'd', 'a'], 'points, then more right, then earlier');
});

test('quiz scoring and streaks', () => {
  assert.equal(points(false, 9), 0);
  assert.equal(points(true, 1), 10);
  assert.equal(points(true, 3), 14);
  assert.equal(points(true, 30), 20, 'bonus caps at 10');
  assert.equal(nextStreak(undefined, 0, '2026-11-28'), 1);
  assert.equal(nextStreak('2026-11-27', 4, '2026-11-28'), 5);
  assert.equal(nextStreak('2026-11-25', 4, '2026-11-28'), 1);
});

test('answer scoring: 10 a right answer, the streak bonus once a day on the last question, capped at +10', () => {
  const day = { total: 5, date: '2026-12-07' };
  // Not the last question: just the answer, the streak stays as it was.
  assert.deepEqual(scoreAnswer({ ...day, correct: true, done: 0, lastDate: '2026-12-06', lastStreak: 3 }), { done: 1, finished: false, streak: 3, earned: 10 });
  assert.deepEqual(scoreAnswer({ ...day, correct: false, done: 2, lastStreak: 0 }), { done: 3, finished: false, streak: 0, earned: 0 });
  // The last question: yesterday played, so the streak goes 3 → 4 and adds 2 × 3 = 6, right or wrong.
  assert.deepEqual(scoreAnswer({ ...day, correct: true, done: 4, lastDate: '2026-12-06', lastStreak: 3 }), { done: 5, finished: true, streak: 4, earned: 16 });
  assert.deepEqual(scoreAnswer({ ...day, correct: false, done: 4, lastDate: '2026-12-06', lastStreak: 3 }), { done: 5, finished: true, streak: 4, earned: 6 });
  // A first day (or a missed day) starts again at 1: no bonus.
  assert.equal(scoreAnswer({ ...day, correct: true, done: 4, lastDate: '2026-12-01', lastStreak: 9 }).earned, 10);
  // A long streak: the bonus stops at +10.
  assert.equal(scoreAnswer({ ...day, correct: true, done: 4, lastDate: '2026-12-06', lastStreak: 40 }).earned, 20);
  assert.equal(scoreAnswer({ ...day, correct: false, done: 4, lastDate: '2026-12-06', lastStreak: 40 }).earned, 10);
});

test('answerQuiz input: a day, a question and a choice (or a pick-all bitmask), nothing else', () => {
  assert.deepEqual(parseQuizAnswer({ date: '2026-12-07', index: 2, choice: 3 }), { date: '2026-12-07', index: 2, choice: 3 });
  assert.deepEqual(parseQuizAnswer({ date: '2026-12-07', index: 4, choice: 0b1011 }), { date: '2026-12-07', index: 4, choice: 11 });
  assert.equal(parseQuizAnswer(null), null);
  assert.equal(parseQuizAnswer({ date: '2026-12-07/../x', index: 0, choice: 0 }), null);
  assert.equal(parseQuizAnswer({ date: '2026-12-07', index: -1, choice: 0 }), null);
  assert.equal(parseQuizAnswer({ date: '2026-12-07', index: 1.5, choice: 0 }), null);
  assert.equal(parseQuizAnswer({ date: '2026-12-07', index: '1', choice: 0 }), null);
  assert.equal(parseQuizAnswer({ date: '2026-12-07', index: 0, choice: 32 }), null);
  assert.equal(rightPercent(0, 0), null);
  assert.equal(rightPercent(3, 1), 33);
  assert.equal(rightPercent(8, 8), 100);
});

// ---------------------------------------------------------------- security helpers
import { limitId, nextWindow } from '../src/security';

test('rate limit: allows up to max calls in a window, then refuses until the window passes', () => {
  const hour = 3600_000;
  let w = nextWindow(undefined, 0, 3, hour);
  assert.deepEqual(w, { ok: true, start: 0, count: 1 });
  w = nextWindow(w, 10, 3, hour);
  w = nextWindow(w, 20, 3, hour);
  assert.equal(w.count, 3);
  assert.equal(nextWindow(w, 30, 3, hour).ok, false);
  assert.deepEqual(nextWindow(w, hour, 3, hour), { ok: true, start: hour, count: 1 });
});

test('rate limit ids never contain a slash and do not reveal the caller', () => {
  const id = limitId('gift-ip', '203.0.113.9/../../users');
  assert.match(id, /^gift-ip_[0-9a-f]{32}$/);
  assert.notEqual(limitId('gift-uid', 'a'), limitId('gift-uid', 'b'));
});

test('song or service: the description, tags, category, length and live timing all count', () => {
  const none = new Map<string, { id: string; title: string }[]>();
  const vid = (id: string, o: { title: string; description?: string; tags?: string[]; categoryId?: string; duration: string; live?: boolean }) => ({
    id,
    snippet: { title: o.title, description: o.description ?? '', tags: o.tags, categoryId: o.categoryId, publishedAt: '2026-12-02T18:00:00Z', liveBroadcastContent: 'none' as const },
    contentDetails: { duration: o.duration },
    status: { privacyStatus: 'public', embeddable: true },
    ...(o.live ? { liveStreamingDetails: { actualStartTime: '2026-12-02T18:00:00Z', actualEndTime: '2026-12-02T18:06:00Z' } } : {}),
  });
  const c = (v: ReturnType<typeof vid>) => classifyVideo(v, none)!;
  // A song premiere: YouTube marks it like a live stream, but every other clue says song.
  const premiere = c(vid('prem00000001', { title: 'Yesu Raja', description: 'Lyrics & Tune: Bro. Paul\nSinger: Sis. Grace', categoryId: '10', duration: 'PT5M40S', live: true }));
  assert.equal(premiere.type, 'song');
  assert.equal(premiere.confidence, 'sure');
  // Only the description says it is a song.
  assert.equal(c(vid('desc00000001', { title: 'Nee Krupa', description: 'Music by Bethel Worship Team', duration: 'PT4M50S' })).type, 'song');
  // Telugu description.
  assert.equal(c(vid('desc00000002', { title: 'Nee Prema', description: 'రచన, సంగీతం: బ్రదర్ జాన్', duration: 'PT5M' })).type, 'song');
  // A Sunday service whose description lists the songs sung is still a service.
  const sunday = c(vid('serv00000001', { title: 'Sunday Worship Service | Dec 1', description: 'Songs: Yesu Raja, Nee Prema. Message by Bro. Moses', duration: 'PT2H10M', live: true }));
  assert.equal(sunday.type, 'sermon');
  assert.equal(sunday.confidence, 'sure');
  // Unclear: a 9-minute upload with no words either way. Not a song, and an admin is asked.
  const unclear = c(vid('uncl00000001', { title: 'Christmas 2026', duration: 'PT9M' }));
  assert.equal(unclear.type, 'sermon');
  assert.equal(unclear.confidence, 'unsure');
});

test('a song Premiere never becomes the LIVE service card', async () => {
  const { pickLive: pick } = await import('../src/youtube');
  const premiere = {
    id: 'prem00000002',
    snippet: { title: 'Nee Krupa | New Song', liveBroadcastContent: 'live' as const },
    contentDetails: { duration: 'PT5M10S' },
    liveStreamingDetails: { actualStartTime: '2026-12-02T18:00:00Z' },
  };
  const service = {
    id: 'live00000009',
    snippet: { title: 'Sunday Worship Service', liveBroadcastContent: 'live' as const },
    contentDetails: { duration: 'P0D' },
    liveStreamingDetails: { actualStartTime: '2026-12-06T21:00:00Z' },
  };
  assert.equal(pick([premiere]).status, 'none');
  assert.equal(pick([premiere, service]).videoId, 'live00000009');
});
