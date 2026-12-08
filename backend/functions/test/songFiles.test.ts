import assert from 'node:assert/strict';
import { test } from 'node:test';

import { strToU8, zipSync } from 'fflate';

import { looksDifferent, planBook } from '../src/bookLoad';
import { shouldRebuild } from '../src/songCatalog';
import { docxParas, entriesFromJson, mergeEntries, parseParas, readSongFiles } from '../src/songFiles';

/** A tiny Word file: each paragraph [text, bold?, size in pt?]. Index markers go in field codes. */
function docx(paras: [string, boolean?, number?][]): Uint8Array {
  const body = paras
    .map(([text, bold, size]) => {
      const rpr = `<w:rPr>${bold ? '<w:b/>' : ''}${size ? `<w:sz w:val="${size * 2}"/>` : ''}</w:rPr>`;
      const runs = text
        .split('\n')
        .map((t, i) => `<w:r>${rpr}${i ? '<w:br/>' : ''}<w:t xml:space="preserve">${t.replace(/&/g, '&amp;')}</w:t></w:r>`)
        .join('');
      return `<w:p>${runs}<w:r><w:instrText> XE "${text.slice(0, 10)}" </w:instrText></w:r></w:p>`;
    })
    .join('');
  return zipSync({ 'word/document.xml': strToU8(`<?xml version="1.0"?><w:document><w:body>${body}</w:body></w:document>`) });
}

test('reads a Word file: bold titles, verses split by blank lines, index markers ignored', async () => {
  const bytes = docx([
    ['1. Amazing Grace', true],
    ['Amazing grace! how sweet the sound\nThat saved a wretch like me!'],
    [''],
    ['Through many dangers, toils and snares'],
    ['2. Rock of Ages', false], // lost its bold, but it's the next number
    ['Rock of Ages, cleft for me'],
    ['1. Rock of Ages, cleft for me, verse one'], // a numbered verse line stays words
  ]);
  assert.equal(docxParas(bytes)[0].text, '1. Amazing Grace');
  const r = await readSongFiles([{ name: 'book.docx', bytes }]);
  assert.deepEqual(
    r.entries.map((e) => [e.n, e.t]),
    [
      [1, 'Amazing Grace'],
      [2, 'Rock of Ages'],
    ],
  );
  assert.equal(r.entries[0].en, 'Amazing grace! how sweet the sound\nThat saved a wretch like me!\n\nThrough many dangers, toils and snares');
  assert.equal(r.layout, 'numbered');
});

test('Songs of Zion layout: 15 pt titles, small references, Telugu words go to te', () => {
  const r = parseParas([
    { text: '1. యేసు నామము', bold: true, size: 15 },
    { text: '― కీర్తన 23', size: 10.5 },
    { text: 'పల్లవి: యేసు నామము', size: 12 },
    { text: '1. మొదటి చరణం', size: 12 },
    { text: '2. రెండవ పాట', bold: true, size: 15 },
    { text: 'మాటలు', size: 12 },
    { text: '3. మూడవ పాట', bold: true, size: 15 },
  ]);
  assert.equal(r.layout, 'Songs of Zion');
  assert.equal(r.entries[0].tt, 'యేసు నామము');
  assert.equal(r.entries[0].rt, 'కీర్తన 23');
  assert.equal(r.entries[0].te, 'పల్లవి: యేసు నామము\n\n1. మొదటి చరణం', 'stanza markers start a new stanza');
});

test('records layout: Main Title / Author / <Start> … <End>', () => {
  const r = parseParas(
    ['Main Title: 5. Blessed Assurance', 'Author: Fanny Crosby', '<Start>', 'Blessed assurance, Jesus is mine', 'This is my story', '<End>'].map((text) => ({ text })),
  );
  assert.deepEqual(r.entries, [{ n: 5, t: 'Blessed Assurance', en: 'Blessed assurance, Jesus is mine\n\nThis is my story', a: 'Fanny Crosby' }]);
});

test('JSON in our shape or the usual spellings; plain text; scanned PDF is refused kindly', async () => {
  assert.deepEqual(entriesFromJson([{ number: 3, title: 'X', lyrics: { English: 'a' }, author: 'Y' }]), [{ n: 3, t: 'X', en: 'a', a: 'Y' }]);
  assert.deepEqual(entriesFromJson({ songs: [{ n: 1, t: 'A', te: 'ఆ' }] }), [{ n: 1, t: 'A', te: 'ఆ' }]);
  const txt = await readSongFiles([{ name: 'p.txt', bytes: strToU8('1. One\nline a\n\n2. Two\nline b\n') }]);
  assert.deepEqual(txt.entries.map((e) => e.n), [1, 2]);
  assert.match(txt.notes[1], /No numbers missing/);
  await assert.rejects(readSongFiles([{ name: 'x.pages', bytes: new Uint8Array([1, 2]) }]), /Word/);
});

test('an English and a Telugu file join by number', () => {
  const merged = mergeEntries([
    [{ n: 1, t: 'Jesus Name', r: 'Psalm 23', en: 'Jesus name' }],
    [
      { n: 1, t: '', tt: 'యేసు నామము', te: 'యేసు' },
      { n: 2, t: '', tt: 'రెండు', te: 'రెం' },
    ],
  ]);
  assert.deepEqual(merged, [
    { n: 1, t: 'Jesus Name', r: 'Psalm 23', en: 'Jesus name', tt: 'యేసు నామము', te: 'యేసు' },
    { n: 2, t: 'రెండు', tt: 'రెండు', te: 'రెం' },
  ]);
});

test('replace takes every detail from the file and lists songs to remove; update keeps what the file lacks', () => {
  const existing = new Map<string, Record<string, unknown>>([
    ['b-1', { number: 1, title: 'Amazing Grace', lyricist: 'John Newton', lyrics: { English: 'a', Telugu: 't' } }],
    ['b-2', { number: 2, title: 'Stuti Paadedanu', lyrics: { Telugu: 'stuti' } }],
    ['b-3', { number: 3, title: 'Old one' }],
  ]);
  const docs = [
    { number: 1, title: 'Amazing Grace', altTitle: '', lyricist: '', lyrics: { English: 'a2' } },
    { number: 2, title: 'Nannu Preminchina Yesu', altTitle: '', lyricist: '', lyrics: { Telugu: 'nannu' } },
  ];
  const up = planBook('b', existing, docs, 'update');
  assert.deepEqual(up.update[0], ['b-1', { lyrics: { English: 'a2', Telugu: 't' } }], 'author and Telugu kept');
  assert.deepEqual(up.check, [['b-2', 'Stuti Paadedanu']], 'a different song at number 2');
  const rep = planBook('b', existing, docs, 'replace');
  assert.deepEqual(rep.update[0], ['b-1', { altTitle: '', lyricist: '', lyrics: { English: 'a2' } }]);
  assert.deepEqual(rep.missing, [['b-3', 'Old one']]);
  assert.equal(looksDifferent({ title: 'It Is Well' }, { number: 1, title: 'It is well with my soul' }), false);
});

test('bulk writes that keep the admin stamps do not rebuild the catalog song by song', () => {
  const stamped = { title: 'x', updatedBy: 'Vijay', updatedAt: 1 };
  assert.equal(shouldRebuild(stamped, { ...stamped, title: 'y' }), false, 'bulk tool kept the stamps');
  assert.equal(shouldRebuild(stamped, { ...stamped, updatedAt: 2 }), true, 'an admin saved it again');
});
