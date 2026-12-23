import '../bible/bible_search.dart';
import '../bible/books.dart';
import '../data/models.dart';
import 'catalog.dart';

/// Song search for the Songs tab.
///
/// - Case, spaces and punctuation don't matter ("its well" finds "It Is Well").
/// - Telugu can be typed in English letters: "sthuthi", "stuti" and "stoti" all find స్తుతి.
/// - The first line of a song finds it.
/// - Small typos still find a title ("amazng grase" finds "Amazing Grace").
/// - Titles come first, then first lines, then other lyrics.
class SongSearch {
  SongSearch._();

  // ------------------------------------------------------------------ folding

  /// The search key for [text]: Telugu written in English letters, lower case, only letters
  /// and digits, and spellings that sound alike made the same (th → t, aa → a, o → u, e → i…).
  static String fold(String text) => _sound(_plain(teluguToLatin(text)));

  /// Lower case, letters and digits only.
  static String _plain(String s) {
    final b = StringBuffer();
    for (final r in s.toLowerCase().runes) {
      if ((r >= 0x61 && r <= 0x7a) || (r >= 0x30 && r <= 0x39)) {
        b.writeCharCode(r);
      } else if (r >= 0xc0 && r <= 0x24f) {
        b.write(_accent(r));
      }
    }
    return b.toString();
  }

  static String _accent(int r) {
    const map = {'àáâãäå': 'a', 'èéêë': 'e', 'ìíîï': 'i', 'òóôõö': 'o', 'ùúûü': 'u', 'ç': 'c', 'ñ': 'n', 'ý': 'y'};
    final c = String.fromCharCode(r);
    for (final e in map.entries) {
      if (e.key.contains(c)) return e.value;
    }
    return '';
  }

  /// Makes spellings that sound the same equal. Applied to both the query and the songs.
  static String _sound(String s) {
    var t = s;
    const pairs = [
      ['chh', 'c'], ['ch', 'c'], ['sh', 's'], ['th', 't'], ['dh', 'd'], ['bh', 'b'], ['ph', 'p'],
      ['kh', 'k'], ['gh', 'g'], ['jh', 'j'], ['w', 'v'], ['z', 'j'], ['q', 'k'], ['x', 'ks'],
      ['y', 'i'], ['o', 'u'], ['e', 'i'],
    ];
    for (final p in pairs) {
      t = t.replaceAll(p[0], p[1]);
    }
    // Double letters count once (aa → a, ee → i, ll → l).
    final b = StringBuffer();
    int? last;
    for (final r in t.runes) {
      if (r != last) b.writeCharCode(r);
      last = r;
    }
    return b.toString();
  }

  // ------------------------------------------------------------------ Telugu → English letters

  static const _consonants = {
    'క': 'k', 'ఖ': 'kh', 'గ': 'g', 'ఘ': 'gh', 'ఙ': 'n', 'చ': 'ch', 'ఛ': 'chh', 'జ': 'j', 'ఝ': 'jh', 'ఞ': 'n',
    'ట': 't', 'ఠ': 'th', 'డ': 'd', 'ఢ': 'dh', 'ణ': 'n', 'త': 't', 'థ': 'th', 'ద': 'd', 'ధ': 'dh', 'న': 'n',
    'ప': 'p', 'ఫ': 'ph', 'బ': 'b', 'భ': 'bh', 'మ': 'm', 'య': 'y', 'ర': 'r', 'ఱ': 'r', 'ల': 'l', 'ళ': 'l',
    'ఴ': 'l', 'వ': 'v', 'శ': 'sh', 'ష': 'sh', 'స': 's', 'హ': 'h',
  };
  static const _vowels = {
    'అ': 'a', 'ఆ': 'aa', 'ఇ': 'i', 'ఈ': 'ee', 'ఉ': 'u', 'ఊ': 'oo', 'ఋ': 'ru', 'ౠ': 'ru', 'ఎ': 'e', 'ఏ': 'e',
    'ఐ': 'ai', 'ఒ': 'o', 'ఓ': 'o', 'ఔ': 'au',
  };
  static const _signs = {
    'ా': 'aa', 'ి': 'i', 'ీ': 'ee', 'ు': 'u', 'ూ': 'oo', 'ృ': 'ru', 'ౄ': 'ru', 'ె': 'e', 'ే': 'e', 'ై': 'ai',
    'ొ': 'o', 'ో': 'o', 'ౌ': 'au',
  };
  static const _virama = '్';

  /// Writes Telugu text in English letters the way people type it (స్తుతి → stuti).
  /// Text that isn't Telugu is returned as it is.
  static String teluguToLatin(String text) {
    if (!text.runes.any((r) => r >= 0x0c00 && r <= 0x0c7f)) return text;
    final chars = text.split('');
    final b = StringBuffer();
    for (var i = 0; i < chars.length; i++) {
      final c = chars[i];
      final next = i + 1 < chars.length ? chars[i + 1] : '';
      final cons = _consonants[c];
      if (cons != null) {
        b.write(cons);
        if (next == _virama) {
          i++;
        } else if (_signs.containsKey(next)) {
          b.write(_signs[next]);
          i++;
        } else {
          b.write('a');
        }
      } else if (_vowels.containsKey(c)) {
        b.write(_vowels[c]);
      } else if (_signs.containsKey(c)) {
        b.write(_signs[c]);
      } else if (c == 'ం') {
        // m before p/b/m and at the end of a word, n elsewhere (సంతోషం → santosham).
        final after = next.isEmpty ? '' : (_consonants[next] ?? '');
        b.write(after.isEmpty || 'pbm'.contains(after[0]) ? 'm' : 'n');
      } else if (c == 'ః') {
        b.write('h');
      } else if (c == 'ఁ') {
        b.write('n');
      } else if (c == _virama) {
        // stray virama: nothing
      } else {
        b.write(c);
      }
    }
    return b.toString();
  }

  // ------------------------------------------------------------------ keys per song

  static final Expando<_Keys> _cache = Expando('songSearchKeys');

  static _Keys _keysOf(Song s) {
    final k = _cache[s];
    if (k != null && k.lyricsHash == s.lyrics.hashCode) return k;
    final lines = <String>[];
    for (final l in s.lyrics.values) {
      for (final line in l.split('\n')) {
        if (line.trim().isNotEmpty) lines.add(line);
      }
    }
    final firsts = <String>[];
    for (final l in s.lyrics.values) {
      final first = l.split('\n').firstWhere((x) => x.trim().isNotEmpty, orElse: () => '');
      if (first.isNotEmpty) firsts.add(first);
    }
    final made = _Keys(
      title: fold(s.title),
      alt: fold(s.altTitle),
      people: fold('${s.lyricist} ${s.artist}'),
      firstLines: [for (final f in firsts) fold(f)],
      lines: lines,
      lineKeys: [for (final l in lines) fold(l)],
      lyricsHash: s.lyrics.hashCode,
    );
    _cache[s] = made;
    return made;
  }

  // ------------------------------------------------------------------ search

  /// Finds songs for [query] across [catalog]'s books.
  static SongHits search(SongCatalog catalog, String query) {
    final hits = SongHits();
    final raw = query.trim();
    if (raw.isEmpty) return hits;
    final n = int.tryParse(raw);
    if (n != null) {
      for (final b in catalog.books) {
        for (final s in b.songs) {
          if (s.number == n) hits.numbers.add(SongHit(s, b.album.title, 100));
        }
      }
      return hits;
    }
    final q = fold(raw);
    if (q.isEmpty) return hits;
    for (final b in catalog.books) {
      for (final s in b.songs) {
        final k = _keysOf(s);
        final t = _titleScore(k, q);
        if (t > 0) {
          hits.titles.add(SongHit(s, b.album.title, t));
          continue;
        }
        if (q.length >= 3 && k.firstLines.any((f) => f.contains(q))) {
          hits.firstLines.add(SongHit(s, b.album.title, 70, line: _firstLine(s)));
          continue;
        }
        for (var i = 0; i < k.lineKeys.length; i++) {
          if (k.lineKeys[i].contains(q)) {
            hits.lyrics.add(SongHit(s, b.album.title, 50, line: '“${k.lines[i].trim()}”'));
            break;
          }
        }
      }
    }
    // Nothing found: allow small typos in titles.
    if (hits.isEmpty && q.length >= 4) {
      final allowed = q.length >= 8 ? 2 : 1;
      for (final b in catalog.books) {
        for (final s in b.songs) {
          final k = _keysOf(s);
          final d = [k.title, k.alt].where((x) => x.isNotEmpty).map((x) => _nearest(q, x)).fold<int>(99, (a, b) => a < b ? a : b);
          if (d <= allowed) hits.close.add(SongHit(s, b.album.title, 40 - d));
        }
      }
    }
    for (final l in [hits.titles, hits.firstLines, hits.lyrics, hits.close]) {
      l.sort((a, b) {
        final c = b.score.compareTo(a.score);
        return c != 0 ? c : a.song.number.compareTo(b.song.number);
      });
    }
    return hits;
  }

  static int _titleScore(_Keys k, String q) {
    var best = 0;
    for (final t in [k.title, k.alt]) {
      if (t.isEmpty) continue;
      if (t == q) {
        best = 100;
      } else if (t.startsWith(q)) {
        best = best < 90 ? 90 : best;
      } else if (t.contains(q)) {
        best = best < 80 ? 80 : best;
      }
    }
    if (best == 0 && k.people.contains(q)) best = 60;
    return best;
  }

  static String? _firstLine(Song s) {
    for (final l in s.lyrics.values) {
      final f = l.split('\n').firstWhere((x) => x.trim().isNotEmpty, orElse: () => '');
      if (f.isNotEmpty) return '“${f.trim()}”';
    }
    return null;
  }

  /// Smallest number of letter changes that turn [q] into some part of [t].
  static int _nearest(String q, String t) {
    // Edit distance of q to the best-matching substring of t (Sellers).
    var prev = List<int>.filled(t.length + 1, 0);
    for (var i = 1; i <= q.length; i++) {
      final cur = List<int>.filled(t.length + 1, i);
      for (var j = 1; j <= t.length; j++) {
        final cost = q.codeUnitAt(i - 1) == t.codeUnitAt(j - 1) ? 0 : 1;
        final a = prev[j - 1] + cost, b = prev[j] + 1, c = cur[j - 1] + 1;
        cur[j] = a < b ? (a < c ? a : c) : (b < c ? b : c);
      }
      prev = cur;
    }
    return prev.reduce((a, b) => a < b ? a : b);
  }
}

/// Songs for a Bible reference typed into song search ("psalm 100", "ps 100",
/// "కీర్తనలు 100"): the songs on that passage, then the others from the same book.
class ScriptureHits {
  ScriptureHits(this.ref);
  final SearchRef ref;
  final exact = <SongHit>[];
  final sameBook = <SongHit>[];

  String get label => ref.label().replaceFirst(RegExp(r'^Psalms '), 'Psalm ');
  String get bookName => bibleBooks[ref.book].name;
}

class SongScripture {
  SongScripture._();

  /// The passages a song is on: its printed reference and the verses admins tagged.
  /// "Psalm 2:1-10; Psalm 3" counts as two.
  static List<SearchRef> refsOf(Song s) => [for (final r in _ranges(s)) r.$1];

  /// Each passage with the last verse of its range ("Psalm 100:1-2" → Psalm 100:1, to 2).
  static List<(SearchRef, int?)> _ranges(Song s) {
    final out = <(SearchRef, int?)>[];
    for (final text in [s.reference, ...s.refs]) {
      for (final part in text.split(RegExp(r'\s*[;,/]\s*(?=[^\d])|\s*;\s*'))) {
        final r = BibleSearch.reference(part.trim());
        if (r == null || out.any((x) => x.$1 == r)) continue;
        final end = int.tryParse(RegExp(r'[-–—]\s*(\d+)\s*$').firstMatch(part.trim())?.group(1) ?? '');
        out.add((r, end));
      }
    }
    return out;
  }

  /// [r] (from a song, maybe a range up to [to]) covers what was searched.
  static bool _covers(SearchRef r, int? to, SearchRef q) {
    if (r.book != q.book || r.chapter != q.chapter) return false;
    if (q.verse == null || r.verse == null) return true;
    return q.verse! >= r.verse! && q.verse! <= (to ?? r.verse!);
  }

  /// When [query] is a Bible reference: the songs on it, then the rest of that book. Null when
  /// it isn't a reference (or is only a book name with a number that's a song number).
  static ScriptureHits? search(SongCatalog catalog, String query) {
    final q = query.trim();
    if (int.tryParse(q) != null) return null;
    final ref = BibleSearch.reference(q);
    if (ref == null) return null;
    final hits = ScriptureHits(ref);
    for (final b in catalog.books) {
      for (final s in b.songs) {
        final ranges = _ranges(s);
        final refs = [for (final r in ranges) r.$1];
        if (ranges.any((r) => _covers(r.$1, r.$2, ref))) {
          hits.exact.add(SongHit(s, b.album.title, 100, line: s.refs.isNotEmpty || s.reference.isNotEmpty ? _refText(s, ref.book) : null));
        } else if (refs.any((r) => r.book == ref.book)) {
          hits.sameBook.add(SongHit(s, b.album.title, 50, line: _refText(s, ref.book)));
        }
      }
    }
    int byChapter(SongHit a, SongHit b) {
      int ch(SongHit h) => refsOf(h.song).where((r) => r.book == ref.book).map((r) => r.chapter).fold(999, (m, c) => c < m ? c : m);
      final c = ch(a).compareTo(ch(b));
      return c != 0 ? c : a.song.number.compareTo(b.song.number);
    }

    hits.exact.sort(byChapter);
    hits.sameBook.sort(byChapter);
    return hits;
  }

  /// The song's reference in [book], as written ("Psalm 100:1–2").
  static String _refText(Song s, int book) {
    for (final text in [s.reference, ...s.refs]) {
      final r = BibleSearch.reference(text.trim());
      if (r != null && r.book == book) return text.trim();
    }
    return s.reference;
  }
}

class _Keys {
  _Keys({required this.title, required this.alt, required this.people, required this.firstLines, required this.lines, required this.lineKeys, required this.lyricsHash});
  final String title, alt, people;
  final List<String> firstLines, lines, lineKeys;
  final int lyricsHash;
}

/// One song found by a search, with the book it is in.
class SongHit {
  SongHit(this.song, this.book, this.score, {this.line});
  final Song song;
  final String book;
  final int score;

  /// The lyric line that matched, in quotes, for first-line and lyric matches.
  final String? line;
}

class SongHits {
  final numbers = <SongHit>[], titles = <SongHit>[], firstLines = <SongHit>[], lyrics = <SongHit>[], close = <SongHit>[];
  bool get isEmpty => numbers.isEmpty && titles.isEmpty && firstLines.isEmpty && lyrics.isEmpty && close.isEmpty;
  SongHit? get first => [...numbers, ...titles, ...firstLines, ...lyrics, ...close].firstOrNull;
}
