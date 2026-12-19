"""Extract Matthew Henry's Concise Commentary (public domain; CrossWire SWORD module MHCC,
Debian package sword-comm-mhcc) into the app's compact JSON.

Output: a list of 66 books; each book a list of chapters; each chapter
  {"o": [[outline line, "1-21"], ...], "s": [[from, to, text], ...]}
where each "s" entry is one "Verses 1-8" section and text paragraphs are separated by "\n\n".

Usage: python3 -I extract.py <module data dir> <out.json.gz>
"""
import gzip
import html
import json
import re
import struct
import sys
import zlib

data_dir, out = sys.argv[1].rstrip("/") + "/", sys.argv[2]


def blocks(testament):
    bzs = open(data_dir + testament + ".bzs", "rb").read()
    bzz = open(data_dir + testament + ".bzz", "rb").read()
    for i in range(len(bzs) // 12):
        off, size, _ = struct.unpack("<III", bzs[i * 12:i * 12 + 12])
        if size:
            text = zlib.decompress(bzz[off:off + size]).decode("utf-8")
            if 'type="book"' in text:
                yield text


def clean(fragment):
    t = re.sub(r'<div[^>]*type="x-p"[^>]*/>', "\n\n", fragment)
    t = re.sub(r"<[^>]+>", " ", t)
    t = html.unescape(t)
    t = re.sub(r"[ \t\r\n]*\n\n[ \t\r\n]*", "\n\n", t)
    t = re.sub(r"[ \t\r]+", " ", t)
    t = re.sub(r"\n\n+", "\n\n", t)
    t = re.sub(r" +([,.;:!?)])", r"\1", t)
    t = re.sub(r"(^|\n\n)--\s*", r"\1", t)  # "--" that starts some paragraphs
    return t.strip()


SECTION = re.compile(r'<hi type="bold">\s*Verses?\s+(\d+)(?:\s*[-–]\s*(\d+))?\s*</hi>')
CHAPTER = re.compile(r'<chapter n="(\d+)"[^>]*sID="[^"]*"\s*/>')
ROW = re.compile(r"<row><cell>(.*?)</cell><cell>\((.*?)\)</cell></row>", re.S)

books = []
for t in ("ot", "nt"):
    books.extend(blocks(t))
assert len(books) == 66, len(books)

result = []
sections = 0
chars = 0
for b in books:
    starts = list(CHAPTER.finditer(b))
    chapters = []
    for i, m in enumerate(starts):
        body = b[m.end(): starts[i + 1].start() if i + 1 < len(starts) else len(b)]
        outline = [[clean(a), c.strip()] for a, c in ROW.findall(body)]
        secs = []
        found = list(SECTION.finditer(body))
        for j, s in enumerate(found):
            text = clean(body[s.end(): found[j + 1].start() if j + 1 < len(found) else len(body)])
            frm = int(s.group(1))
            to = int(s.group(2) or s.group(1))
            if text:
                secs.append([frm, to, text])
                sections += 1
                chars += len(text)
        # Some headings are missing in the module (John 3 goes from "Verses 1-8" to "Verses 22-36"),
        # so each section runs up to the next one.
        for k in range(len(secs) - 1):
            if secs[k + 1][0] > secs[k][1] + 1:
                secs[k][1] = secs[k + 1][0] - 1
        if not found:  # a chapter written as one piece (no "Verses" headings)
            rest = re.sub(r"<table>.*?</table>", " ", body, flags=re.S)
            rest = re.sub(r"<title[^>]*>.*?</title>", " ", rest, flags=re.S)
            text = clean(rest)
            if text:
                secs.append([1, 0, text])
                sections += 1
                chars += len(text)
        chapters.append({"o": outline, "s": secs})
    result.append(chapters)

with gzip.open(out, "wt", encoding="utf-8", compresslevel=9) as f:
    json.dump(result, f, ensure_ascii=False, separators=(",", ":"))
print("books", len(result), "chapters", sum(len(c) for c in result), "sections", sections, "chars", chars)
