import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'verse_counts.dart';

/// One "Verses 1–21" part of a chapter's commentary.
class CommentarySection {
  const CommentarySection(this.from, this.to, this.text);
  final int from;

  /// Last verse covered (the chapter's last verse for a chapter written as one piece).
  final int to;
  final String text;

  bool covers(int verse) => verse >= from && verse <= to;

  /// The text in paragraphs. The source has long single paragraphs, so a long one is split
  /// after a sentence once it passes about 600 characters, to read easily on a phone.
  List<String> get paragraphs => [for (final p in text.split('\n\n')) ...splitLongParagraph(p)];
}

/// Splits [p] after sentences into parts of roughly [target] characters (never mid-sentence).
List<String> splitLongParagraph(String p, {int target = 600}) {
  if (p.length <= target * 1.4) return [p];
  final sentences = RegExp(r'[^.!?]+[.!?]+["”’)]*\s*').allMatches(p).map((m) => m.group(0)!).toList();
  final joined = sentences.join();
  if (sentences.isEmpty || joined.length < p.length * .9) return [p];
  final out = <String>[];
  var buf = StringBuffer();
  for (final s in sentences) {
    buf.write(s);
    if (buf.length >= target) {
      out.add(buf.toString().trim());
      buf = StringBuffer();
    }
  }
  final rest = buf.toString().trim();
  if (rest.isNotEmpty) {
    // A short tail joins the part before it.
    if (rest.length < target / 3 && out.isNotEmpty) {
      out[out.length - 1] = '${out.last} $rest';
    } else {
      out.add(rest);
    }
  }
  if (joined.length < p.length) out[out.length - 1] = '${out.last}${p.substring(joined.length)}'.trim();
  return out;
}

/// The commentary on one chapter: the outline Matthew Henry gives, then the sections.
class CommentaryChapter {
  const CommentaryChapter(this.outline, this.sections);

  /// e.g. ("Christ's discourse with Nicodemus.", "1-21").
  final List<(String, String)> outline;
  final List<CommentarySection> sections;

  /// The section that explains [verse], or the nearest one before it.
  CommentarySection? sectionFor(int verse) {
    CommentarySection? best;
    for (final s in sections) {
      if (s.covers(verse)) return s;
      if (s.from <= verse) best = s;
    }
    return best ?? (sections.isEmpty ? null : sections.first);
  }
}

typedef CommentaryData = List<List<CommentaryChapter>>;

/// Matthew Henry's Concise Commentary (1706, public domain), bundled so it works offline.
/// Made by tools/commentary/extract_mhcc.py; see assets/bible/NOTICE.md.
class Commentary {
  Commentary._();

  static const name = 'Matthew Henry';
  static const fullName = "Matthew Henry's Concise Commentary";
  static const asset = 'assets/bible/mhcc.json.gz';

  static Future<CommentaryData>? _loading;
  static CommentaryData? _ready;

  static CommentaryData? get ready => _ready;

  static Future<CommentaryData> load() => _loading ??= () async {
        try {
          final bytes = await rootBundle.load(asset);
          final data = await compute(decodeCommentary, bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes));
          return _ready = data;
        } catch (e) {
          _loading = null;
          rethrow;
        }
      }();

  /// The commentary on [book] (0 = Genesis) chapter [chapter] (from 1), or null.
  static Future<CommentaryChapter?> chapter(int book, int chapter) async {
    final d = await load();
    if (book < 0 || book >= d.length || chapter < 1 || chapter > d[book].length) return null;
    return d[book][chapter - 1];
  }
}

CommentaryData decodeCommentary(Uint8List gz) {
  final books = jsonDecode(utf8.decode(const GZipDecoder().decodeBytes(gz))) as List;
  return [
    for (var b = 0; b < books.length; b++)
      [
        for (var c = 0; c < (books[b] as List).length; c++) parseCommentaryChapter((books[b] as List)[c] as Map, b, c + 1),
      ]
  ];
}

/// One chapter from the file: {"o": [[line, "1-21"], …], "s": [[from, to, text], …]}.
/// A section with to = 0 is the whole chapter.
CommentaryChapter parseCommentaryChapter(Map m, int book, int chapter) {
  final last = book < bibleVerseCounts.length && chapter <= bibleVerseCounts[book].length ? bibleVerseCounts[book][chapter - 1] : 999;
  return CommentaryChapter(
    [for (final o in (m['o'] as List? ?? const [])) ('${(o as List)[0]}', '${o[1]}')],
    [
      for (final s in (m['s'] as List? ?? const []))
        CommentarySection((s as List)[0] as int, (s[1] as int) == 0 ? last : s[1] as int, s[2] as String),
    ],
  );
}
