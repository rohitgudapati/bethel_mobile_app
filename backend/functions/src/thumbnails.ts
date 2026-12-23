import { createHash } from 'node:crypto';
import { Firestore, Timestamp } from 'firebase-admin/firestore';

/**
 * Video pictures that go stale.
 *
 * YouTube keeps a video's picture address (i.ytimg.com/vi/<id>/maxresdefault.jpg) when the
 * picture behind it changes: a live stream shows its "live" frame, and the real thumbnail
 * replaces it later at the same address. Phones keep pictures by address, so members kept
 * seeing the live frame. Each night we look at the pictures of the last three weeks and, when
 * one has changed, add a version tag (`bv=`) to its address so phones fetch it again. This needs
 * no app update: the app shows whatever address the video document holds.
 */

const TAG = 'bv';

/** The address without our version tag. */
export function thumbBase(url: string): string {
  if (!url) return '';
  const q = url.indexOf('?');
  if (q < 0) return url;
  const rest = url
    .slice(q + 1)
    .split('&')
    .filter((p) => p && !p.startsWith(`${TAG}=`));
  return rest.length ? `${url.slice(0, q)}?${rest.join('&')}` : url.slice(0, q);
}

/** The address with version tag [v]. */
export function thumbTagged(base: string, v: string): string {
  return `${base}${base.includes('?') ? '&' : '?'}${TAG}=${v}`;
}

/** A short version for a picture from its response headers, or null when they say nothing. */
export function thumbVersion(headers: { get(name: string): string | null }): string | null {
  const key = headers.get('etag') ?? headers.get('last-modified') ?? headers.get('content-length');
  if (!key) return null;
  return createHash('sha1').update(key).digest('hex').slice(0, 8);
}

export type HeadFetch = (
  url: string,
  init: { method: 'HEAD'; signal?: AbortSignal },
) => Promise<{ ok: boolean; status: number; headers: { get(name: string): string | null } }>;

export interface ThumbResult {
  checked: number;
  updated: number;
  failed: number;
}

/**
 * Checks the pictures of videos published in the last [days] days and re-tags the ones that
 * changed. Videos marked removed are skipped; a picture that can't be reached keeps its address.
 */
export async function refreshThumbnails(
  db: Firestore,
  fetchFn: HeadFetch,
  opts: { now?: Date; days?: number } = {},
): Promise<ThumbResult> {
  const now = opts.now ?? new Date();
  const since = new Date(now.getTime() - (opts.days ?? 21) * 24 * 3600 * 1000);
  const snap = await db.collection('videos').where('publishedAt', '>=', Timestamp.fromDate(since)).get();

  let checked = 0;
  let updated = 0;
  let failed = 0;
  for (const d of snap.docs) {
    const m = d.data();
    if (m.removed === true) continue;
    const base = thumbBase(String(m.thumbnail ?? ''));
    if (!base.startsWith('https://')) continue;
    checked++;
    try {
      const res = await fetchFn(base, { method: 'HEAD', signal: AbortSignal.timeout(8000) });
      if (!res.ok) {
        failed++;
        continue;
      }
      const v = thumbVersion(res.headers);
      if (!v || v === m.thumbVersion) continue;
      await d.ref.set({ thumbnail: thumbTagged(base, v), thumbVersion: v }, { merge: true });
      updated++;
    } catch {
      failed++;
    }
  }
  return { checked, updated, failed };
}
