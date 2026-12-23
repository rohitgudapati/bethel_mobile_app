import { strict as assert } from 'node:assert';
import { test } from 'node:test';

import { thumbBase, thumbTagged, thumbVersion } from '../src/thumbnails';

const h = (m: Record<string, string>) => ({ get: (n: string) => m[n.toLowerCase()] ?? null });

test('thumbBase drops only our version tag', () => {
  assert.equal(thumbBase('https://i.ytimg.com/vi/a/maxresdefault.jpg'), 'https://i.ytimg.com/vi/a/maxresdefault.jpg');
  assert.equal(thumbBase('https://i.ytimg.com/vi/a/maxresdefault.jpg?bv=12ab34cd'), 'https://i.ytimg.com/vi/a/maxresdefault.jpg');
  assert.equal(thumbBase('https://i.ytimg.com/vi/a/hq.jpg?sqp=x&bv=1&rs=y'), 'https://i.ytimg.com/vi/a/hq.jpg?sqp=x&rs=y');
  assert.equal(thumbBase(''), '');
});

test('thumbTagged adds the tag with ? or &', () => {
  assert.equal(thumbTagged('https://x/a.jpg', 'v1'), 'https://x/a.jpg?bv=v1');
  assert.equal(thumbTagged('https://x/a.jpg?s=1', 'v1'), 'https://x/a.jpg?s=1&bv=v1');
  assert.equal(thumbBase(thumbTagged('https://x/a.jpg?s=1', 'v1')), 'https://x/a.jpg?s=1');
});

test('thumbVersion follows etag, then last-modified, then size', () => {
  const a = thumbVersion(h({ etag: '"1"' }));
  const b = thumbVersion(h({ etag: '"2"' }));
  assert.ok(a && a.length === 8);
  assert.notEqual(a, b);
  assert.equal(thumbVersion(h({ etag: '"1"', 'last-modified': 'x' })), a);
  assert.ok(thumbVersion(h({ 'content-length': '123' })));
  assert.equal(thumbVersion(h({})), null);
});
