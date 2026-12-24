import { strict as assert } from 'node:assert';
import { test } from 'node:test';

import { addDaysKey, anniversaryPush, celebratedOn, childAge, coupleName, dayBeforePush, dayLabel, firstName, parentPush, phoneKey, promiseKey, realDate, wishPush, yearsMarried } from '../src/birthdays';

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

test('families and couples: ages only for children, years when known, the right words', () => {
  assert.equal(childAge(2016, '2026-12-27'), 10);
  assert.equal(childAge(1990, '2026-12-27'), null, 'an adult’s age is never shown');
  assert.equal(childAge(undefined, '2026-12-27'), null);
  assert.equal(yearsMarried(2001, '2026-06-14'), 25);
  assert.equal(yearsMarried(null, '2026-06-14'), null);
  assert.deepEqual(parentPush('Jessie', 10, true), {
    title: 'Jessie’s birthday today 🎂',
    body: 'Jessie turns 10 today. The Bethel family thanks God for Jessie. The elders wrote a promise: it’s in the app.',
  });
  assert.equal(parentPush('Nathan', null, false).body, 'The Bethel family thanks God for Nathan.');
  assert.equal(anniversaryPush('Vinod & Madhavi', 25, false).title, 'Happy anniversary, Vinod & Madhavi');
  assert.match(anniversaryPush('Vinod & Madhavi', 25, false).body, /^25 years together\./);
  assert.equal(coupleName('Bro. Vinod Kumar', 'Madhavi Kumar'), 'Vinod & Madhavi');
  assert.equal(promiseKey('birthday', '2026', 'p1'), '2026', '2.1 apps read the year alone');
  assert.equal(promiseKey('child', '2026', 'p1'), '2026-c-p1');
  assert.equal(promiseKey('anniversary', '2026', 'c1'), '2026-a-c1');
  assert.equal(dayBeforePush([{ name: 'Vinod & Madhavi, 25 years', hasPromise: true, kind: 'anniversary' }], '2026-06-14')!.title, 'Anniversary tomorrow');
  assert.match(dayBeforePush([{ name: 'A', hasPromise: true }, { name: 'B & C', hasPromise: true, kind: 'anniversary' }], '2026-06-14')!.title, /2 celebrations tomorrow/);
});

import { namesAgree, newSignInPush, normName } from '../src/birthdays';

test('names: first name in the family matches; another family or a different name does not', () => {
  assert.equal(normName('Bro.  Nathan  Somepalli'), 'nathan somepalli');
  const fam = new Set(['somepalli']);
  assert.ok(namesAgree('nathan', 'nathan somepalli', fam));
  assert.ok(!namesAgree('nathan', 'nathan paul', fam));
  assert.ok(namesAgree('nathan somepalli', 'nathan', fam), 'the account has only the first name');
  assert.ok(!namesAgree('nathan somepalli', 'nathan s', fam));
  assert.ok(namesAgree('nathan', 'nathan paul', new Set()), 'no family name written: a suggestion');
  assert.equal(newSignInPush('Nathan Somepalli', []), null);
  assert.equal(newSignInPush('Nathan Somepalli', ['Nathan'])!.title, 'Nathan Somepalli signed in to the app');
});
