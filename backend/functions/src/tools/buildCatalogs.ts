/**
 * Builds every song book's catalog file once (after importing songs with the seed script).
 *
 *   GOOGLE_CLOUD_PROJECT=<project-id> npm run build-catalogs
 *
 * Set STORAGE_BUCKET if the bucket isn't <project-id>.firebasestorage.app.
 */
import { initializeApp } from 'firebase-admin/app';

import { buildAllCatalogs } from '../songCatalog';

const project = process.env.GOOGLE_CLOUD_PROJECT ?? process.env.GCLOUD_PROJECT;
if (!project) {
  console.error('Set GOOGLE_CLOUD_PROJECT first.');
  process.exit(1);
}
initializeApp({ projectId: project, storageBucket: process.env.STORAGE_BUCKET ?? `${project}.firebasestorage.app` });
buildAllCatalogs()
  .then(() => console.log('Catalogs built.'))
  .catch((e) => {
    console.error(e.message ?? e);
    process.exit(1);
  });
