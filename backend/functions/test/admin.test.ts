import assert from 'node:assert/strict';
import { test } from 'node:test';

import { adminChangeProblem, announcementDue, isExpired, looksLikeEmail, normalizePhone } from '../src/admin';

test('phone numbers are normalized to +1…', () => {
  assert.equal(normalizePhone('6505551234'), '+16505551234');
  assert.equal(normalizePhone('(650) 555-1234'), '+16505551234');
  assert.equal(normalizePhone('1 650 555 1234'), '+16505551234');
  assert.equal(normalizePhone('+91 98480 12345'), '+919848012345');
  assert.equal(normalizePhone('someone@example.com'), null);
  assert.equal(normalizePhone('12345'), null);
});

test('emails', () => {
  assert.ok(looksLikeEmail('vijay@gmail.com'));
  assert.ok(!looksLikeEmail('vijay@gmail'));
});

test('nobody removes themselves or the last admin', () => {
  assert.equal(adminChangeProblem({ callerUid: 'a', targetUid: 'b', makeAdmin: true, adminCount: 1 }), null);
  assert.match(adminChangeProblem({ callerUid: 'a', targetUid: 'a', makeAdmin: false, adminCount: 3 }) ?? '', /yourself/);
  assert.match(adminChangeProblem({ callerUid: 'a', targetUid: 'b', makeAdmin: false, adminCount: 1 }) ?? '', /at least one/);
  assert.equal(adminChangeProblem({ callerUid: 'a', targetUid: 'b', makeAdmin: false, adminCount: 2 }), null);
});

test('recently deleted lasts 30 days; scheduled announcements wait', () => {
  const now = new Date('2026-12-31T12:00:00Z');
  assert.ok(!isExpired(new Date('2026-12-02T12:00:00Z'), now));
  assert.ok(isExpired(new Date('2026-11-30T12:00:00Z'), now));
  assert.ok(announcementDue(null, now));
  assert.ok(!announcementDue(new Date('2027-01-01T00:00:00Z'), now));
});

import { catalogEntry, catalogHash, shouldRebuild } from '../src/songCatalog';

test('song catalog entries are short, and only admin changes rebuild', () => {
  assert.deepEqual(catalogEntry('songs-of-zion-12', { number: 12, title: 'Grace', lyrics: { Telugu: 'te', English: 'en' }, altTitle: '' }), {
    id: 'songs-of-zion-12', n: 12, t: 'Grace', te: 'te', en: 'en',
  });
  assert.equal(shouldRebuild(undefined, { title: 'x' }), false, 'a bulk import');
  assert.equal(shouldRebuild(undefined, { title: 'x', updatedBy: 'Vijay' }), true);
  assert.equal(shouldRebuild({ title: 'x' }, undefined), true, 'a delete');
});

test('an unchanged song book keeps its catalog version (phones skip the download)', () => {
  const a = JSON.stringify([catalogEntry('s1', { number: 1, title: 'Grace' })]);
  const b = JSON.stringify([catalogEntry('s1', { number: 1, title: 'Grace' })]);
  const c = JSON.stringify([catalogEntry('s1', { number: 1, title: 'Grace!' })]);
  assert.equal(catalogHash(a), catalogHash(b));
  assert.notEqual(catalogHash(a), catalogHash(c));
});

import { fundsFrom, validateGift } from '../src/giving';

test('Give accepts the funds admins set', () => {
  const funds = fundsFrom({ giveFunds: ['Tithe', 'Youth camp', ''] });
  assert.deepEqual(funds, ['Tithe', 'Youth camp']);
  assert.equal(validateGift({ amountCents: 2000, fund: 'Youth camp' }, funds).fund, 'Youth camp');
  assert.throws(() => validateGift({ amountCents: 2000, fund: 'Missions' }, funds), /fund/);
  assert.deepEqual(fundsFrom(undefined), ['Tithe', 'Offering', 'Missions', 'Building fund']);
});

import { prayerHoldReason } from '../src/prayerSafety';
import { biblePart } from '../src/triviaInsights';

test('prayer requests with links, numbers or bad words wait for a look', () => {
  assert.equal(prayerHoldReason('Please pray for my mother’s surgery on Thursday.'), null);
  assert.equal(prayerHoldReason('Pray for healing, John 3:16 and Psalm 23'), null);
  assert.equal(prayerHoldReason('Visit www.example.com for blessings'), 'Has a link');
  assert.equal(prayerHoldReason('Call me at (630) 555-1234 please'), 'Has a phone number');
  assert.equal(prayerHoldReason('email me at a@b.com'), 'Has an email address');
  assert.equal(prayerHoldReason('this is shit'), 'Has words that need a look');
});

test('questions are grouped by part of the Bible', () => {
  assert.equal(biblePart('1 Kings 6:38'), 'History');
  assert.equal(biblePart('Psalm 23:1'), 'Psalms & wisdom');
  assert.equal(biblePart('John 3:16'), 'Gospels');
  assert.equal(biblePart('Jude 1:3'), 'Letters');
  assert.equal(biblePart('Revelation 21:4'), 'Revelation');
  assert.equal(biblePart('Nowhere 1:1'), null);
});

import { elderChangeProblem, elderNameList } from '../src/admin';

test('only admins can be elders; anyone can stop being one', () => {
  assert.match(elderChangeProblem({ targetIsAdmin: false, makeElder: true }) ?? '', /Only admins/);
  assert.equal(elderChangeProblem({ targetIsAdmin: true, makeElder: true }), null);
  assert.equal(elderChangeProblem({ targetIsAdmin: false, makeElder: false }), null);
  assert.deepEqual(elderNameList(['Samuel Raju', ' Pastor John ', '', null, 'Samuel Raju']), ['Pastor John', 'Samuel Raju']);
});

import { planBook } from '../src/bookLoad';

test('loading a song book again keeps ids, updates only what changed, and keeps songs the file lacks', () => {
  const existing = new Map<string, Record<string, unknown>>([
    ['bethel-english-1', { number: 1, title: 'Amazing Grace', lyrics: { English: 'old' }, image: 'x.jpg', trendingScore: 9 }],
    ['bethel-english-2', { number: 2, title: 'Be Still', lyrics: { English: 'same' } }],
    ['bethel-english-99', { number: 99, title: 'Old sample song' }],
  ]);
  const plan = planBook('bethel-english', existing, [
    { number: 1, title: 'Amazing Grace', lyrics: { English: 'new' } },
    { number: 2, title: 'Be Still', lyrics: { English: 'same' } },
    { number: 3, title: 'Blessed Assurance', lyrics: { English: 'b' } },
  ]);
  assert.deepEqual(plan.create.map(([id]) => id), ['bethel-english-3']);
  assert.deepEqual(plan.update, [['bethel-english-1', { lyrics: { English: 'new' } }]], 'only lyrics change; picture and trend kept');
  assert.deepEqual(plan.same, ['bethel-english-2']);
  assert.deepEqual(plan.missing, [['bethel-english-99', 'Old sample song']]);
});
