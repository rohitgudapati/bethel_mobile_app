/**
 * Reads song books from the files admins upload (Admin › Songs › a book › Update from a file):
 * Word (.docx and old .doc), PDF with text, plain text and JSON. Turns them into song book
 * entries ({n, t, tt, r, rt, te, en, a}, the same shape as assets/songs/*.json).
 *
 * Layouts it understands (the same ones tools/songbooks/build_songbooks.py reads):
 *   - Songs of Zion: bold 15 pt "N. Title", small Bible references, then the words.
 *   - Records: "Main Title: N. Title", "Author: …", "<Start>" words "<End>".
 *   - Numbered: a short "N. Title" line (bold, or the next number), then the words.
 * Stanzas are separated by blank lines. Telugu words go to `te`, English to `en`.
 */
import { strFromU8, unzipSync } from 'fflate';

import { SongBookEntry } from './tools/seed';

export interface Para {
  text: string;
  bold?: boolean;
  /** Font size in points, when the file says. */
  size?: number;
}

export interface ReadResult {
  entries: SongBookEntry[];
  /** Plain-language notes for the preview ("Numbers 1–182, none missing"). */
  notes: string[];
  layout: string;
}

const TELUGU = /[ఀ-౿]/;
const TITLE = /^\s*(\d{1,4})\s*[.)]\s*(\S.*)$/;
// Word index markers (XE "Title") show up as text in some conversions.
const stripMarkers = (s: string) => s.replace(/\s*XE\s+"[^"]*"/g, '');
const clean = (s: string) => stripMarkers(s.replace(/ /g, ' ').replace(/\r/g, '\n'));

// ------------------------------------------------------------------ files → paragraphs

function decodeXml(s: string): string {
  return s
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&apos;/g, "'")
    .replace(/&#x([0-9a-f]+);/gi, (_, h) => String.fromCodePoint(parseInt(h, 16)))
    .replace(/&#(\d+);/g, (_, d) => String.fromCodePoint(Number(d)))
    .replace(/&amp;/g, '&');
}

const isOn = (tag: string | undefined) => !!tag && !/w:val="(0|false|off)"/.test(tag);

/** The paragraphs of a .docx, with bold and size from the runs (field codes left out). */
export function docxParas(bytes: Uint8Array): Para[] {
  const files = unzipSync(bytes, { filter: (f) => f.name === 'word/document.xml' });
  const xml = files['word/document.xml'];
  if (!xml) throw new Error('This doesn’t look like a Word file.');
  const doc = strFromU8(xml);
  const out: Para[] = [];
  for (const p of doc.match(/<w:p[ >][\s\S]*?<\/w:p>/g) ?? []) {
    let text = '';
    let bold = false;
    const sizes: number[] = [];
    for (const r of p.match(/<w:r[ >][\s\S]*?<\/w:r>/g) ?? []) {
      let t = '';
      for (const m of r.matchAll(/<w:t(?:\s[^>]*)?>([\s\S]*?)<\/w:t>|<w:tab\/>|<w:br\/>|<w:cr\/>/g)) {
        if (m[1] !== undefined) t += decodeXml(m[1]);
        else t += m[0] === '<w:tab/>' ? '\t' : '\n';
      }
      if (!t) continue;
      text += t;
      const rpr = r.match(/<w:rPr>[\s\S]*?<\/w:rPr>/)?.[0] ?? '';
      if (t.trim() && isOn(rpr.match(/<w:b(?:\s[^>]*)?\/>/)?.[0])) bold = true;
      const sz = rpr.match(/<w:sz w:val="(\d+)"/);
      if (sz && t.trim()) sizes.push(Number(sz[1]) / 2);
    }
    out.push({ text, bold, size: sizes.length ? Math.max(...sizes) : undefined });
  }
  return out;
}

const lines = (text: string): Para[] => text.split(/\r?\n/).map((t) => ({ text: t }));

async function docParas(bytes: Uint8Array): Promise<Para[]> {
  const WordExtractor = (await import('word-extractor')).default;
  const doc = await new WordExtractor().extract(Buffer.from(bytes));
  return lines(doc.getBody());
}

async function pdfParas(bytes: Uint8Array): Promise<Para[]> {
  const { PDFParse } = await import('pdf-parse');
  const parser = new PDFParse({ data: bytes });
  try {
    const r = await parser.getText();
    if (!r.text.replace(/\s|--\s*\d+\s*of\s*\d+\s*--/g, '')) {
      throw new Error('This PDF has no text in it (it may be scanned pages). Please use the Word file instead.');
    }
    // pdf-parse marks page breaks as "-- 3 of 40 --".
    return lines(r.text.replace(/^\s*--\s*\d+\s*of\s*\d+\s*--\s*$/gm, ''));
  } finally {
    await parser.destroy();
  }
}

/** Reads one uploaded file. JSON comes back as entries; everything else as paragraphs. */
export async function readFile(name: string, bytes: Uint8Array): Promise<{ paras?: Para[]; entries?: SongBookEntry[] }> {
  const ext = name.toLowerCase().split('.').pop() ?? '';
  const head = strFromU8(bytes.subarray(0, 8), true);
  if (ext === 'json' || head.trimStart().startsWith('[') || head.trimStart().startsWith('{')) {
    return { entries: entriesFromJson(JSON.parse(strFromU8(bytes))) };
  }
  if (head.startsWith('PK')) return { paras: docxParas(bytes) };
  if (head.startsWith('%PDF')) return { paras: await pdfParas(bytes) };
  if (bytes[0] === 0xd0 && bytes[1] === 0xcf) return { paras: await docParas(bytes) };
  if (ext === 'pages' || ext === 'odt') throw new Error('Please save this file as Word (.docx) or PDF first.');
  return { paras: lines(strFromU8(bytes)) };
}

// ------------------------------------------------------------------ JSON

const str = (v: unknown) => (typeof v === 'string' ? v.trim() : typeof v === 'number' ? String(v) : '');

/** Accepts our own book files and the usual spellings ({number, title, lyrics: {English}}…). */
export function entriesFromJson(data: unknown): SongBookEntry[] {
  const list = Array.isArray(data) ? data : Array.isArray((data as { songs?: unknown })?.songs) ? (data as { songs: unknown[] }).songs : null;
  if (!list) throw new Error('The JSON file should be a list of songs.');
  return list.map((raw, i) => {
    const s = (raw ?? {}) as Record<string, unknown>;
    const lyrics = (s.lyrics ?? {}) as Record<string, unknown>;
    const e: SongBookEntry = {
      n: Number(s.n ?? s.number ?? s.no ?? i + 1),
      t: str(s.t ?? s.title),
      tt: str(s.tt ?? s.altTitle ?? s.teluguTitle),
      r: str(s.r ?? s.reference),
      rt: str(s.rt ?? s.referenceTelugu),
      te: str(s.te ?? s.telugu ?? lyrics.Telugu),
      en: str(s.en ?? s.english ?? lyrics.English ?? (typeof s.lyrics === 'string' ? s.lyrics : '')),
      a: str(s.a ?? s.author ?? s.lyricist),
    };
    return tidy(e);
  });
}

// ------------------------------------------------------------------ paragraphs → songs

interface Raw {
  n: number;
  t: string;
  a?: string;
  refs: string[];
  lines: string[];
}

const STANZA_START = /^\s*(\d+\s*[.)]|pallavi\s*:|a\.?\s*p\.?\s*:|anupallavi\s*:|పల్లవి\s*:|అనుపల్లవి\s*:|అ\.?\s*ప\.?\s*:)/i;

function stanzas(rawLines: string[], splitOnMarkers = false): string {
  const out: string[][] = [];
  let buf: string[] = [];
  for (const line of rawLines.flatMap((l) => l.split('\n'))) {
    if (!line.trim()) {
      if (buf.length) out.push(buf);
      buf = [];
      continue;
    }
    if (splitOnMarkers && STANZA_START.test(line) && buf.length) {
      out.push(buf);
      buf = [];
    }
    buf.push(line.trim());
  }
  if (buf.length) out.push(buf);
  return out.map((b) => b.join('\n')).join('\n\n');
}

function field(s: string, name: string): string | null {
  const m = s.match(new RegExp(`^\\s*${name}\\s*:\\s*(.*)$`, 'i'));
  return m ? m[1].trim() : null;
}

/** "Main Title: N. Title" … "<Start>" words "<End>" records. */
function parseRecords(paras: Para[]): Raw[] {
  const songs: Raw[] = [];
  let cur: Raw | null = null;
  let mode = '';
  for (const p of paras) {
    const t = clean(p.text);
    const s = t.trim();
    const mt = field(s, 'Main Title');
    if (mt !== null) {
      const m = mt.match(/^(\d+)\s*[.)]\s*(.*)$/);
      cur = { n: m ? Number(m[1]) : songs.length + 1, t: (m ? m[2] : mt).trim(), refs: [], lines: [] };
      songs.push(cur);
      mode = 'head';
      continue;
    }
    if (!cur) continue;
    if (mode === 'head') {
      const author = field(s, 'Author');
      if (author !== null) cur.a = author;
      else if (s.startsWith('<Start>')) {
        mode = 'lyrics';
        const rest = s.slice(7).trim();
        if (rest) cur.lines.push(rest);
      }
    } else if (mode === 'lyrics') {
      if (s.includes('<End>')) {
        const before = s.replace('<End>', '').trim();
        if (before) cur.lines.push(before);
        mode = 'done';
      } else {
        cur.lines.push(t, '');
      }
    }
  }
  return songs;
}

/** Songs of Zion: bold 15 pt titles, references in small type. */
function parseZion(paras: Para[]): Raw[] {
  const songs: Raw[] = [];
  let cur: Raw | null = null;
  for (const p of paras) {
    const text = clean(p.text).trimEnd();
    if (p.bold && p.size === 15) {
      const m = text.match(/^\s*(\d+)\s*[.)]\s*(.*)$/);
      if (m) {
        cur = { n: Number(m[1]), t: m[2].trim(), refs: [], lines: [] };
        songs.push(cur);
      }
    } else if (!cur) {
      continue;
    } else if (p.size !== undefined && p.size <= 11) {
      if (text.trim()) cur.refs.push(text.trim());
    } else {
      cur.lines.push(text);
    }
  }
  return songs;
}

/** Short "N. Title" lines start songs: bold ones, or the next number when bold isn't known. */
function parseNumbered(paras: Para[]): Raw[] {
  const hasBold = paras.some((p) => p.bold);
  const songs: Raw[] = [];
  let cur: Raw | null = null;
  for (const p of paras) {
    const t = clean(p.text);
    const m = t.trim().match(TITLE);
    const n = m ? Number(m[1]) : 0;
    const expected = cur ? n === cur.n + 1 : n >= 1;
    if (m && t.trim().length < 90 && ((hasBold && p.bold) || expected)) {
      cur = { n, t: m[2].trim(), refs: [], lines: [] };
      songs.push(cur);
    } else if (cur) {
      cur.lines.push(...t.split('\n').map((l) => l.trimEnd()));
    }
  }
  return songs;
}

function tidy(e: SongBookEntry): SongBookEntry {
  const out: SongBookEntry = { n: e.n, t: e.t };
  for (const k of ['tt', 'r', 'rt', 'te', 'en', 'a'] as const) if (e[k]) out[k] = e[k];
  return out;
}

function toEntries(raws: Raw[], splitOnMarkers: boolean): SongBookEntry[] {
  return raws.map((s) => {
    const words = stanzas(s.lines, splitOnMarkers);
    const ref = s.refs.join(' ').replace(/^[\s―—–\-,]+/, '').trim();
    const telugu = TELUGU.test(words) || TELUGU.test(s.t);
    return tidy({
      n: s.n,
      t: telugu ? '' : s.t,
      tt: telugu ? s.t : '',
      r: telugu ? '' : ref,
      rt: telugu ? ref : '',
      te: telugu ? words : '',
      en: telugu ? '' : words,
      a: s.a ?? '',
    });
  });
}

/** The songs in one file's paragraphs, and which layout they were read as. */
export function parseParas(paras: Para[]): { entries: SongBookEntry[]; layout: string } {
  if (paras.some((p) => /^\s*Main Title\s*:/i.test(p.text))) return { entries: toEntries(parseRecords(paras), false), layout: 'records' };
  const zionTitles = paras.filter((p) => p.bold && p.size === 15 && TITLE.test(clean(p.text))).length;
  if (zionTitles >= 3) return { entries: toEntries(parseZion(paras), true), layout: 'Songs of Zion' };
  return { entries: toEntries(parseNumbered(paras), false), layout: 'numbered' };
}

/**
 * Joins songs from several files by number: an English and a Telugu file of the same book
 * become one song with both. The first file wins where both have the same detail.
 */
export function mergeEntries(lists: SongBookEntry[][]): SongBookEntry[] {
  const byNumber = new Map<number, SongBookEntry>();
  for (const list of lists) {
    for (const e of list) {
      const cur = byNumber.get(e.n);
      if (!cur) {
        byNumber.set(e.n, { ...e });
        continue;
      }
      for (const k of ['t', 'tt', 'r', 'rt', 'te', 'en', 'a'] as const) if (!cur[k] && e[k]) cur[k] = e[k];
    }
  }
  return [...byNumber.values()]
    .map((e) => (e.t ? e : { ...e, t: e.tt ?? '' }))
    .sort((a, b) => a.n - b.n);
}

/** Notes for the preview: the numbers, gaps, repeats and songs without words. */
export function describe(entries: SongBookEntry[], dupes: number[] = []): string[] {
  if (!entries.length) return ['No songs were found. Each song should start with its number, like “12. Title”.'];
  const nums = entries.map((e) => e.n);
  const seen = new Set(nums);
  const missing: number[] = [];
  for (let n = Math.min(...nums); n <= Math.max(...nums); n++) if (!seen.has(n)) missing.push(n);
  const list = (ns: number[]) => (ns.length > 12 ? `${ns.slice(0, 12).join(', ')}… (${ns.length})` : ns.join(', '));
  const notes = [`${entries.length} songs, numbers ${Math.min(...nums)}–${Math.max(...nums)}`];
  notes.push(missing.length ? `Missing numbers: ${list(missing)}` : 'No numbers missing');
  if (dupes.length) notes.push(`Numbers used twice (the first one is kept): ${list(dupes)}`);
  const empty = entries.filter((e) => !e.en && !e.te).map((e) => e.n);
  if (empty.length) notes.push(`Songs without words: ${list(empty)}`);
  const telugu = entries.filter((e) => e.te).length;
  const english = entries.filter((e) => e.en).length;
  if (telugu && english) notes.push(`${english} with English words, ${telugu} with Telugu words`);
  return notes;
}

/** Reads all the uploaded files of one book into one list of songs. */
export async function readSongFiles(files: { name: string; bytes: Uint8Array }[]): Promise<ReadResult> {
  const lists: SongBookEntry[][] = [];
  const layouts: string[] = [];
  const dupes: number[] = [];
  for (const f of files) {
    const r = await readFile(f.name, f.bytes);
    let entries = r.entries;
    if (!entries) {
      const parsed = parseParas(r.paras ?? []);
      entries = parsed.entries;
      layouts.push(parsed.layout);
    } else {
      layouts.push('JSON');
    }
    const seen = new Set<number>();
    entries = entries.filter((e) => {
      if (!Number.isInteger(e.n) || e.n < 1) return false;
      if (seen.has(e.n)) {
        dupes.push(e.n);
        return false;
      }
      seen.add(e.n);
      return true;
    });
    lists.push(entries);
  }
  const entries = mergeEntries(lists);
  return { entries, notes: describe(entries, [...new Set(dupes)]), layout: [...new Set(layouts)].join(' + ') };
}
