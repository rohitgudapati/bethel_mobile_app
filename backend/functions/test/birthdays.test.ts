import { strict as assert } from 'node:assert';
import { test } from 'node:test';

import { addDaysKey, celebratedOn, dayBeforePush, dayLabel, firstName, phoneKey, realDate, wishPush } from '../src/birthdays';

test('real dates; Feb 29 is celebrated on Feb 28 in other years', () => {
  assert.ok(realDate(2, 29));
  assert.ok(!realDate(2, 31));
  assert.ok(!realDate(13, 1));
  assert.deepEqual(celebratedOn('2027-02-28'), [{ month: 2, day: 28 }, { month: 2, day: 29 }]);
  assert.deepEqual(celebratedOn('2028-02-28'), [{ month: 2, day: 28 }]);
  assert.equal(addDaysKey('2026-12-31', 1), '2027-01-01');
  assert.equal(dayLabel('2026-12-25'), 'Fri, Dec 25');
});

test('the admins’ push the day before, and the wish', () => {
  assert.equal(dayBeforePush([], '2026-12-25'), null);
  assert.deepEqual(dayBeforePush([{ name: 'Samuel Raju', hasPromise: false }], '2026-12-25'), {
    title: 'Birthday tomorrow',
    body: 'Samuel Raju, Fri, Dec 25. No promise written yet.',
  });
  assert.match(dayBeforePush([{ name: 'A', hasPromise: true }, { name: 'B', hasPromise: false }], '2026-12-25')!.title, /2 birthdays tomorrow/);
  assert.equal(wishPush('Samuel', true).title, 'Happy birthday, Samuel');
  assert.equal(firstName('Bro. Moses Polugari'), 'Moses');
  assert.equal(phoneKey('(630) 555-0101'), phoneKey('+1 630 555 0101'));
});
