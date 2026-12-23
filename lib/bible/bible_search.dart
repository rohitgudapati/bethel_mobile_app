import 'bible_text.dart';
import 'books.dart';
import 'verse_counts.dart';

/// Where to look: the whole Bible, one Testament, or one book.
enum BibleScope { all, oldTestament, newTestament, book }

/// A reference typed into search, e.g. "jn 3 16" → John 3:16. [verse] is null for a whole chapter.
class SearchRef {
  const SearchRef(this.book, this.chapter, [this.verse]);
  final int book;
  final int chapter;
  final int? verse;

  String label({bool telugu = false}) => bibleRef(book, chapter, verses: verse == null ? const [] : [verse!], telugu: telugu);

  @override
  bool operator ==(Object other) => other is SearchRef && other.book == book && other.chapter == chapter && other.verse == verse;
  @override
  int get hashCode => Object.hash(book, chapter, verse);
  @override
  String toString() => label();
}

/// One verse found by a word search.
class VerseHit {
  const VerseHit(this.book, this.chapter, this.verse, this.text, {required this.phrase});
  final int book;
  final int chapter;
  final int verse;
  final String text;

  /// True when the words were found together, in order.
  final bool phrase;
}

class BibleResults {
  const BibleResults(this.hits, this.total);
  final List<VerseHit> hits;

  /// All matching verses, also those past the limit.
  final int total;
}

/// Offline search of the bundled Bibles: references ("john 3 16", "ps 23", "యోహాను 3:16")
/// and words ("love one another", "నిత్యజీవము").
class BibleSearch {
  BibleSearch._();

  // ------------------------------------------------------------------ references

  static String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\u0c00-\u0c7f]'), '');

  /// Book name without its number: "1 Samuel" → "samuel".
  static String _stripped(String name) => _norm(name.replaceFirst(RegExp(r'^[1-3]\s+'), ''));
  static int? _numberOf(String name) => int.tryParse(RegExp(r'^([1-3])\s').firstMatch(name)?.group(1) ?? '');

  /// Short forms that aren't simply the start of the name.
  static const _short = {
    'jn': 'john', 'jhn': 'john', 'mt': 'matthew', 'mk': 'mark', 'mrk': 'mark', 'lk': 'luke', 'ezk': 'ezekiel',
    'jnh': 'jonah', 'phm': 'philemon', 'jas': 'james', 'jm': 'james', 'rv': 'revelation', 'sos': 'songofsolomon',
    'sng': 'songofsolomon', 'cant': 'songofsolomon', 'dt': 'deuteronomy', 'jdg': 'judges', 'jg': 'judges', 'jb': 'job',
    'rm': 'romans', 'nm': 'numbers', 'lv': 'leviticus', 'jl': 'joel', 'jr': 'jeremiah', 'dn': 'daniel',
    'qoh': 'ecclesiastes', 'sm': 'samuel', 'kgs': 'kings', 'ki': 'kings', 'chr': 'chronicles', 'th': 'thessalonians',
    'thes': 'thessalonians', 'tm': 'timothy', 'pt': 'peter', 'psalm': 'psalms', 'songofsongs': 'songofsolomon',
    'revelations': 'revelation',
  };

  /// The book a typed name means, or null. [number] is the 1/2/3 typed before it, if any.
  static int? bookFor(String typed, {int? number}) {
    final t = _norm(typed);
    if (t.isEmpty) return null;
    final telugu = RegExp(r'[\u0c00-\u0c7f]').hasMatch(t);
    bool numberOk(BibleBook b) => number == null ? true : _numberOf(b.name) == number;
    List<BibleBook> found;
    if (telugu) {
      // Telugu numbered books are written "సమూయేలు మొదటి గ్రంథము", so match the start of the name.
      found = bibleBooks.where((b) => numberOk(b) && t.length >= 2 && _stripped(b.teName).startsWith(t)).toList();
      // "కీర్తనలు" for "కీర్తనల గ్రంథము": the plural ending people write.
      if (found.isEmpty && t.endsWith('ు') && t.length > 3) {
        final u = t.substring(0, t.length - 1);
        found = bibleBooks.where((b) => numberOk(b) && _stripped(b.teName).startsWith(u)).toList();
      }
    } else {
      final want = _short[t];
      if (want != null) {
        found = bibleBooks.where((b) => numberOk(b) && _stripped(b.name) == want).toList();
      } else {
        found = bibleBooks.where((b) => numberOk(b) && _norm(b.name) == t).toList();
        if (found.isEmpty && t.length >= 2) found = bibleBooks.where((b) => numberOk(b) && _stripped(b.name).startsWith(t)).toList();
      }
    }
    if (found.isEmpty) return null;
    // "john" means John, not 1 John, unless a number was typed.
    if (number == null) {
      final plain = found.where((b) => _numberOf(b.name) == null).toList();
      if (plain.isNotEmpty) return plain.first.index;
    }
    return found.first.index;
  }

  static final _refPattern = RegExp(r'^\s*(?:([1-3])\s*)?([a-zA-Z\u0c00-\u0c7f][a-zA-Z\u0c00-\u0c7f .]*?)\s*(\d+)(?:\s*[:.,\s]\s*(\d+))?\s*(?:[-–—]\s*\d+)?\s*$');

  /// Understands "john 3 16", "jn 3:16", "jhn 3.16", "1 cor 13", "ps 23", "John 3", "యోహాను 3:16".
  /// Returns null when the text isn't a reference that exists.
  static SearchRef? reference(String text) {
    final m = _refPattern.firstMatch(text);
    if (m == null) return null;
    final number = int.tryParse(m.group(1) ?? '');
    final book = bookFor(m.group(2)!, number: number);
    if (book == null) return null;
    final chapter = int.parse(m.group(3)!);
    if (chapter < 1 || chapter > bibleBooks[book].chapters) return null;
    final verse = int.tryParse(m.group(4) ?? '');
    if (verse != null && (verse < 1 || verse > bibleVerseCounts[book][chapter - 1])) return null;
    return SearchRef(book, chapter, verse);
  }

  // ------------------------------------------------------------------ words

  static final Expando<List<List<List<String>>>> _folded = Expando('bibleSearchFolded');

  static bool isTelugu(String s) => RegExp(r'[\u0c00-\u0c7f]').hasMatch(s);

  /// Lower case, punctuation and joiners turned into single spaces, with a space at each end.
  static String fold(String s) =>
      ' ${s.toLowerCase().replaceAll(RegExp('[\u200c\u200d]'), '').replaceAll(RegExp(r'[^a-z0-9\u0c00-\u0c7f]+'), ' ').trim()} ';

  static List<List<List<String>>> _foldedOf(BibleData data) =>
      _folded[data] ??= [for (final b in data) [for (final c in b) [for (final v in c) fold(v)]]];

  // Telugu without spaces, since the same word is sometimes written apart (నిత్య జీవము).
  static final Expando<List<List<List<String>>>> _tight = Expando('bibleSearchTight');
  static List<List<List<String>>> _tightOf(BibleData data) =>
      _tight[data] ??= [for (final b in _foldedOf(data)) [for (final c in b) [for (final v in c) v.replaceAll(' ', '')]]];

  /// Verses containing every word of [query], phrase matches first, then in Bible order.
  /// English words match from their start ("love" finds "loved", not "glove"); Telugu words
  /// match anywhere, since Telugu adds endings to words.
  static BibleResults words(BibleData data, String query, {BibleScope scope = BibleScope.all, int? book, int limit = 300}) {
    final q = fold(query);
    final words = q.trim().split(' ').where((w) => w.isNotEmpty).toList();
    if (words.isEmpty || (words.length == 1 && words.first.length < 2)) return const BibleResults([], 0);
    final telugu = isTelugu(query);
    final folded = _foldedOf(data);
    final tight = telugu ? _tightOf(data) : null;
    final tq = q.replaceAll(' ', '');
    final phrase = <VerseHit>[], all = <VerseHit>[];
    var total = 0;
    for (var b = 0; b < data.length; b++) {
      if (scope == BibleScope.oldTestament && b >= 39) break;
      if (scope == BibleScope.newTestament && b < 39) continue;
      if (scope == BibleScope.book && b != book) continue;
      for (var c = 0; c < data[b].length; c++) {
        final verses = folded[b][c];
        for (var v = 0; v < verses.length; v++) {
          final f = verses[v];
          final isPhrase = telugu ? tight![b][c][v].contains(tq) : words.length > 1 && f.contains(q);
          final ok = isPhrase || words.every((w) => telugu ? f.contains(w) : f.contains(' $w'));
          if (!ok) continue;
          total++;
          if (phrase.length + all.length >= limit && !isPhrase) continue;
          final hit = VerseHit(b, c + 1, v + 1, data[b][c][v], phrase: isPhrase);
          (isPhrase ? phrase : all).add(hit);
        }
      }
    }
    final hits = [...phrase, ...all];
    return BibleResults(hits.length > limit ? hits.sublist(0, limit) : hits, total);
  }

  /// Where the query's words appear in [text], for highlighting: (start, end) pairs, sorted.
  static List<(int, int)> highlights(String text, String query) {
    final words = fold(query).trim().split(' ').where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return const [];
    final telugu = isTelugu(query);
    final ranges = <(int, int)>[];
    for (final w in words) {
      final pattern = RegExp(telugu ? RegExp.escape(w) : '\\b${RegExp.escape(w)}', caseSensitive: false, unicode: true);
      for (final m in pattern.allMatches(text)) {
        ranges.add((m.start, m.end));
      }
    }
    ranges.sort((a, b) => a.$1.compareTo(b.$1));
    final merged = <(int, int)>[];
    for (final r in ranges) {
      if (merged.isNotEmpty && r.$1 <= merged.last.$2) {
        final last = merged.removeLast();
        merged.add((last.$1, r.$2 > last.$2 ? r.$2 : last.$2));
      } else {
        merged.add(r);
      }
    }
    return merged;
  }
}
