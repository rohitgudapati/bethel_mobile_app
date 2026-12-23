import { strict as assert } from 'node:assert';
import { test } from 'node:test';

import { audienceOf, visitorEnded, withBethel } from '../src/bethel';

test('visitors: access ends after their day', () => {
  assert.equal(visitorEnded('2027-03-01', '2027-03-01'), false);
  assert.equal(visitorEnded('2027-03-01', '2027-03-02'), true);
  assert.equal(visitorEnded(null, '2027-03-02'), false);
  assert.equal(visitorEnded('soon', '2027-03-02'), false);
});

test('the bethel claim is added or removed; other claims stay', () => {
  assert.deepEqual(withBethel({ admin: true }, true), { admin: true, bethel: true });
  assert.deepEqual(withBethel({ admin: true, bethel: true }, false), { admin: true });
  assert.deepEqual(withBethel(undefined, true), { bethel: true });
});

test('announcement audience: as chosen, else Bethel members once the switch is on', () => {
  assert.equal(audienceOf({ audience: 'everyone' }, true), 'everyone');
  assert.equal(audienceOf({ audience: 'bethel' }, false), 'bethel');
  assert.equal(audienceOf({}, true), 'bethel');
  assert.equal(audienceOf({}, false), 'everyone');
});
