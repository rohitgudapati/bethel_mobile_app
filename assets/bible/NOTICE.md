# Bible texts

Both texts are bundled so the Bible works offline.

- `kjv.json.gz`: King James Version (1769 text). Public domain outside the UK.
  Source file: github.com/thiagobodruk/bible (`json/en_kjv.json`).
- `te.json.gz`: Telugu Bible, Bible Society of India old version (1880). Public domain.
  Source file: github.com/godlytalias/Bible-Database (`Telugu/bible.json`).

Format: a JSON array of 66 books; each book is an array of chapters; each chapter is an
array of verse strings. Book 0 is Genesis. Both files have identical chapter and verse counts.

# Commentary

- `mhcc.json.gz`: Matthew Henry's Concise Commentary on the Whole Bible (1706). Public domain
  ("Public Domain--Copy Freely"). Source: CrossWire SWORD module MHCC 2.0 (Debian package
  `sword-comm-mhcc`, upstream gitlab.com/crosswire-bible-society/mhcc), text from CCEL.
  Made with `tools/commentary/extract_mhcc.py`.

Format: 66 books → chapters → `{"o": [[outline line, "1-21"], …], "s": [[from, to, text], …]}`.
Each `s` entry is one "Verses 1–21" section; paragraphs are separated by a blank line. `to` = 0
means the whole chapter.
