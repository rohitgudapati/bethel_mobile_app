import 'dart:convert';

import '../bible/bible_text.dart';
import '../bible/books.dart';
import '../bible/verse_counts.dart';

/// Reading uploaded files for Church admin › Uploads (wireframes AF3–AF5): daily verses and
/// trivia questions, from Word, PDF, text, JSON or XML. Word and PDF arrive as lines read by the
/// server; the other formats are read here. Nothing here saves anything.

/// A line of the file with its number (1 = the first line), for the report.
typedef FileLine = ({int line, String text});

bool isJsonFile(String name) => name.toLowerCase().endsWith('.json');
bool isXmlFile(String name) => name.toLowerCase().endsWith('.xml');
bool isPlainFile(String name) => name.toLowerCase().endsWith('.txt') || isJsonFile(name) || isXmlFile(name);

/// Numbered, non-empty lines of a text file.
List<FileLine> textLines(String text) => [
      for (final (i, l) in const LineSplitter().convert(text).indexed)
        if (l.trim().isNotEmpty) (line: i + 1, text: l.trim()),
    ];

/// The line [offset] falls on in [text].
int _lineAt(String text, int offset) => '\n'.allMatches(text.substring(0, offset.clamp(0, text.length))).length + 1;

String _xmlText(String s) => s
    .replaceAll(RegExp(r'<!\[CDATA\[|\]\]>'), '')
    .replaceAll(RegExp(r'<[^>]*>'), ' ')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

// ------------------------------------------------------------------ verses

/// The candidate references in a verse file: each line of a text file; each string (or each
/// object's `ref`/`reference`) in a JSON file; each attribute value and element text in XML.
/// A line that isn't a reference is skipped later.
List<FileLine> verseLinesOf(String name, String text) {
  if (isJsonFile(name)) {
    final out = <FileLine>[];
    void walk(Object? v) {
      if (v is String) {
        out.add((line: out.length + 1, text: v.trim()));
      } else if (v is List) {
        v.forEach(walk);
      } else if (v is Map) {
        final r = v['ref'] ?? v['reference'] ?? v['verse'];
        if (r is String) {
          out.add((line: out.length + 1, text: r.trim()));
        } else {
          v.values.forEach(walk);
        }
      }
    }

    walk(jsonDecode(text));
    return out.where((l) => l.text.isNotEmpty).toList();
  }
  if (isXmlFile(name)) {
    final out = <FileLine>[];
    for (final m in RegExp(r'''(\w+)\s*=\s*("([^"]*)"|'([^']*)')''').allMatches(text)) {
      final v = (m.group(3) ?? m.group(4) ?? '').trim();
      if (v.isNotEmpty && parseBibleRef(v) != null) out.add((line: _lineAt(text, m.start), text: v));
    }
    for (final m in RegExp(r'>([^<>]+)<').allMatches(text)) {
      final v = _xmlText(m.group(1)!);
      if (v.isNotEmpty) out.add((line: _lineAt(text, m.start), text: v));
    }
    out.sort((a, b) => a.line.compareTo(b.line));
    return out;
  }
  return textLines(text);
}

// ------------------------------------------------------------------ trivia

/// One question read from a file, before any check.
class UploadQuestion {
  UploadQuestion({required this.line});
  final int line;
  String level = '';
  String type = 'one';
  String q = '';
  final List<String> choices = [];
  final List<int> right = [];
  String ref = '';

  /// What the file got wrong that the server can't see (a choice letter that isn't there).
  final List<String> readProblems = [];

  Map<String, Object?> toJson() => {'level': level, 'type': type, 'q': q, 'choices': choices, 'right': right, 'ref': ref, 'line': line};
}

String _typeOf(String v) {
  final t = v.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
  if (t.startsWith('true') || t == 'tf') return 'truefalse';
  if (t.startsWith('pick') || t.startsWith('multi') || t.startsWith('selectall') || t.startsWith('all')) return 'pickall';
  return 'one';
}

/// "B", "b, d", "A and C", or the answer's own words → indexes of [choices].
List<int>? _rightFrom(String v, List<String> choices) {
  final parts = v.split(RegExp(r'\s*(?:,|;|\band\b|&)\s*')).map((p) => p.trim()).where((p) => p.isNotEmpty);
  final out = <int>[];
  for (final p in parts) {
    final letter = RegExp(r'^\(?([A-Ea-e])\)?\.?$').firstMatch(p);
    if (letter != null) {
      out.add(letter.group(1)!.toUpperCase().codeUnitAt(0) - 65);
      continue;
    }
    final i = choices.indexWhere((c) => c.toLowerCase() == p.toLowerCase());
    if (i < 0) return null;
    out.add(i);
  }
  return out;
}

final _choiceLine = RegExp(r'^\(?([A-Ea-e])[).:\]]\s*(.+)$');
final _field = RegExp(r'^(level|type|q|question|ref|reference|answer|answers|right)\s*[:：]\s*(.*)$', caseSensitive: false);

/// The template format (Word, PDF or text):
///
///     Level: Easy
///     Type: One
///     Q: Who built the ark?
///     A) Moses
///     B) Noah *
///     C) Abraham
///     D) Jonah
///     Ref: Genesis 6:14
///
/// `*` marks the right answer(s) (or `Answer: B`). Level and Type carry on to the next
/// questions until changed. True or false needs no answer lines: `Answer: True`.
List<UploadQuestion> triviaFromLines(List<FileLine> lines) {
  final out = <UploadQuestion>[];
  var level = '', type = 'one';
  UploadQuestion? cur;
  String? pendingAnswer;

  void finish() {
    final c = cur;
    if (c == null) return;
    if (c.type == 'truefalse' && c.choices.isEmpty) c.choices.addAll(['True', 'False']);
    final a = pendingAnswer;
    if (a != null && c.right.isEmpty) {
      final r = _rightFrom(a, c.choices);
      if (r == null) {
        c.readProblems.add('Answer “$a” is not one of the answers');
      } else {
        c.right.addAll(r);
      }
    }
    out.add(c);
    cur = null;
    pendingAnswer = null;
  }

  for (final l in lines) {
    final f = _field.firstMatch(l.text);
    if (f != null) {
      final key = f.group(1)!.toLowerCase(), v = f.group(2)!.trim();
      switch (key) {
        case 'level':
          if (cur != null && cur!.q.isNotEmpty) finish();
          level = v.toLowerCase();
          cur?.level = level;
        case 'type':
          if (cur != null && cur!.q.isNotEmpty) finish();
          type = _typeOf(v);
          cur?.type = type;
        case 'q' || 'question':
          if (cur != null && cur!.q.isNotEmpty) finish();
          cur ??= UploadQuestion(line: l.line);
          cur!
            ..level = level
            ..type = type
            ..q = v;
        case 'ref' || 'reference':
          cur?.ref = v;
        default:
          pendingAnswer = v;
      }
      continue;
    }
    final c = _choiceLine.firstMatch(l.text);
    if (c != null && cur != null) {
      var text = c.group(2)!.trim();
      final marked = text.endsWith('*') || text.startsWith('*');
      text = text.replaceAll(RegExp(r'^\*\s*|\s*\*$'), '').trim();
      if (marked) cur!.right.add(cur!.choices.length);
      cur!.choices.add(text);
      continue;
    }
    // Any other line: more words for the question, before its answers start.
    if (cur != null && cur!.choices.isEmpty && cur!.q.isNotEmpty) cur!.q = '${cur!.q} ${l.text}';
  }
  finish();
  return out;
}

/// JSON: a list of `{level, type, question (or q), choices, answer (or answers), ref}`, where
/// the answer is a letter ("B"), a list of letters, or the answer's words.
List<UploadQuestion> triviaFromJson(String text) {
  final data = jsonDecode(text);
  final list = data is List ? data : (data is Map ? (data['questions'] ?? data.values.firstWhere((v) => v is List, orElse: () => const [])) : const []);
  final out = <UploadQuestion>[];
  for (final (i, m) in (list as List).indexed) {
    final u = UploadQuestion(line: i + 1);
    if (m is! Map) {
      u.readProblems.add('Not a question');
      out.add(u);
      continue;
    }
    u
      ..level = '${m['level'] ?? ''}'.toLowerCase()
      ..type = _typeOf('${m['type'] ?? 'one'}')
      ..q = '${m['question'] ?? m['q'] ?? ''}'
      ..ref = '${m['ref'] ?? m['reference'] ?? ''}';
    final ch = m['choices'] ?? m['options'];
    if (ch is List) u.choices.addAll(ch.map((c) => '$c'));
    if (u.type == 'truefalse' && u.choices.isEmpty) u.choices.addAll(['True', 'False']);
    final a = m['answer'] ?? m['answers'] ?? m['right'];
    final r = _rightFrom(a is List ? a.join(', ') : '${a ?? ''}', u.choices);
    if (r == null) {
      u.readProblems.add('Answer “$a” is not one of the answers');
    } else {
      u.right.addAll(r);
    }
    out.add(u);
  }
  return out;
}

/// XML: `<question level="easy" type="one" ref="Genesis 6:14"><q>…</q><choice right="true">…</choice>…</question>`
/// (`text` for `q`, `correct="yes"` for `right` work too).
List<UploadQuestion> triviaFromXml(String text) {
  final out = <UploadQuestion>[];
  String? attr(String tag, String name) {
    final m = RegExp('$name\\s*=\\s*("([^"]*)"|\'([^\']*)\')', caseSensitive: false).firstMatch(tag);
    return m == null ? null : (m.group(2) ?? m.group(3));
  }

  for (final m in RegExp(r'<question\b([^>]*)>([\s\S]*?)</question>', caseSensitive: false).allMatches(text)) {
    final u = UploadQuestion(line: _lineAt(text, m.start));
    final head = m.group(1)!, body = m.group(2)!;
    u
      ..level = (attr(head, 'level') ?? '').toLowerCase()
      ..type = _typeOf(attr(head, 'type') ?? 'one')
      ..ref = attr(head, 'ref') ?? attr(head, 'reference') ?? '';
    final q = RegExp(r'<(q|text|prompt)\b[^>]*>([\s\S]*?)</\1>', caseSensitive: false).firstMatch(body);
    u.q = q == null ? '' : _xmlText(q.group(2)!);
    if (u.ref.isEmpty) {
      final r = RegExp(r'<(ref|reference)\b[^>]*>([\s\S]*?)</\1>', caseSensitive: false).firstMatch(body);
      if (r != null) u.ref = _xmlText(r.group(2)!);
    }
    for (final c in RegExp(r'<(choice|option|answer)\b([^>]*)>([\s\S]*?)</\1>', caseSensitive: false).allMatches(body)) {
      final right = (attr(c.group(2)!, 'right') ?? attr(c.group(2)!, 'correct') ?? '').toLowerCase();
      if (right == 'true' || right == 'yes' || right == '1') u.right.add(u.choices.length);
      u.choices.add(_xmlText(c.group(3)!));
    }
    if (u.type == 'truefalse' && u.choices.isEmpty) u.choices.addAll(['True', 'False']);
    out.add(u);
  }
  return out;
}

/// Why a trivia question's reference isn't in the Bible, or null when it is. Takes
/// "Genesis 6:14", "Acts 9:36-37" and whole chapters ("1 Samuel 17").
String? refProblem(String ref) {
  final r = ref.trim();
  if (r.isEmpty) return 'Add a Bible reference';
  if (parseBibleRef(r) != null) {
    final p = parseBibleRef(r)!;
    final count = bibleVerseCounts[p.book][p.chapter - 1];
    return p.to > count ? '$r is not in the Bible (${bibleBooks[p.book].name} ${p.chapter} has $count verses)' : null;
  }
  final m = RegExp(r'^\s*((?:[1-3]\s*)?[A-Za-z][A-Za-z .]*?)\s*(\d+)(?:\s*[:.]\s*(\d+)(?:\s*[-–—]\s*(\d+))?)?\s*$').firstMatch(r);
  if (m == null) return 'Reference not understood: $r';
  String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  const aliases = {'psalm': 'psalms', 'songofsongs': 'songofsolomon', 'song': 'songofsolomon', 'revelations': 'revelation'};
  final name = aliases[norm(m.group(1)!)] ?? norm(m.group(1)!);
  final book = bibleBooks.indexWhere((b) => norm(b.name) == name);
  if (book < 0) return 'There’s no book called “${m.group(1)!.trim()}”';
  final chapter = int.parse(m.group(2)!);
  if (chapter < 1 || chapter > bibleBooks[book].chapters) return '$r is not in the Bible (${bibleBooks[book].name} has ${bibleBooks[book].chapters} chapters)';
  if (m.group(3) == null) return null; // a whole chapter
  final count = bibleVerseCounts[book][chapter - 1];
  return '$r is not in the Bible (${bibleBooks[book].name} $chapter has $count verses)';
}

/// The template files offered for download.
const verseTemplateText = '''Psalm 31:24
Isaiah 41:10
Philippians 4:13
Proverbs 3:5-6
''';

const triviaTemplateText = '''Level: Easy
Type: One
Q: Who built the ark?
A) Moses
B) Noah *
C) Abraham
D) Jonah
Ref: Genesis 6:14

Level: Medium
Type: True or false
Q: Noah had three sons.
Answer: True
Ref: Genesis 6:10

Level: Hard
Type: Pick all
Q: Which of these were sons of Noah?
A) Shem *
B) Ham *
C) Japheth *
D) Abel
Ref: Genesis 6:10
''';
