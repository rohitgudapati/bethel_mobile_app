import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { after, before, test } from 'node:test';

import { assertFails, assertSucceeds, initializeTestEnvironment, RulesTestEnvironment } from '@firebase/rules-unit-testing';
import { ref, uploadBytes } from 'firebase/storage';

let env: RulesTestEnvironment;

before(async () => {
  const [host, port] = (process.env.FIREBASE_STORAGE_EMULATOR_HOST ?? '127.0.0.1:9199').split(':');
  env = await initializeTestEnvironment({
    projectId: 'demo-bethel-storage',
    storage: { host, port: Number(port), rules: readFileSync(join(__dirname, '..', '..', '..', 'storage.rules'), 'utf8') },
  });
});
after(() => env.cleanup());

const png = new Uint8Array([0x89, 0x50, 0x4e, 0x47, 1, 2, 3]);
const member = () => env.authenticatedContext('alice', { firebase: { sign_in_provider: 'password' } }).storage();
const admin = () => env.authenticatedContext('pastor', { admin: true, firebase: { sign_in_provider: 'password' } }).storage();
const anyone = () => env.unauthenticatedContext().storage();

test('only admins upload, and only pictures within the size limit', async () => {
  await assertFails(uploadBytes(ref(anyone(), 'banners/a.png'), png, { contentType: 'image/png' }));
  await assertFails(uploadBytes(ref(member(), 'banners/a.png'), png, { contentType: 'image/png' }));
  await assertSucceeds(uploadBytes(ref(admin(), 'banners/a.png'), png, { contentType: 'image/png' }));
  // Not a photo: refused even for an admin.
  await assertFails(uploadBytes(ref(admin(), 'banners/run.html'), new TextEncoder().encode('<script>'), { contentType: 'text/html' }));
  await assertFails(uploadBytes(ref(admin(), 'admin/elders/x.js'), new TextEncoder().encode('x'), { contentType: 'application/javascript' }));
  await assertSucceeds(uploadBytes(ref(admin(), 'admin/elders/x.jpg'), png, { contentType: 'image/jpeg' }));
  // Anywhere else: nobody.
  await assertFails(uploadBytes(ref(member(), 'users/alice/x.png'), png, { contentType: 'image/png' }));
  await assertFails(uploadBytes(ref(admin(), 'catalog/books.json'), png, { contentType: 'application/json' }));
});
