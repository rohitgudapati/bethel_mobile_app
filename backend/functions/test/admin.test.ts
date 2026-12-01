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

import { fundsFrom, validateGift } from '../src/giving';

test('Give accepts the funds admins set', () => {
  const funds = fundsFrom({ giveFunds: ['Tithe', 'Youth camp', ''] });
  assert.deepEqual(funds, ['Tithe', 'Youth camp']);
  assert.equal(validateGift({ amountCents: 2000, fund: 'Youth camp' }, funds).fund, 'Youth camp');
  assert.throws(() => validateGift({ amountCents: 2000, fund: 'Missions' }, funds), /fund/);
  assert.deepEqual(fundsFrom(undefined), ['Tithe', 'Offering', 'Missions', 'Building fund']);
});
