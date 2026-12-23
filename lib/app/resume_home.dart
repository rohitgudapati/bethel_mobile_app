import 'package:flutter/widgets.dart';

import '../bible/books.dart';
import '../data/models.dart';
import '../widgets/bethel_app_bar.dart' show RouteTrail;

/// Where a member was when the app sent them back to Home after a long time away: shown on
/// Home as "Continue reading John 3" or "Back to Song 47" for a day (wireframe AA5).
class ContinuePlace {
  const ContinuePlace.bible({required this.book, required this.chapter, required this.at})
      : song = null;
  const ContinuePlace.song({required SetlistSong this.song, required this.at})
      : book = 0,
        chapter = 0;

  final int book;
  final int chapter;
  final SetlistSong? song;
  final DateTime at;

  bool get isBible => song == null;

  /// How long the chip stays on Home.
  static const keep = Duration(hours: 24);

  bool fresh(DateTime now) => now.difference(at) < keep;

  String get title {
    final s = song;
    if (s == null) return 'Continue reading ${bibleBooks[book.clamp(0, 65)].name} $chapter';
    return s.number > 0 ? 'Back to Song ${s.number}' : 'Back to ${s.title}';
  }

  String subtitle(DateTime now) {
    final ago = now.difference(at);
    final when = ago.inMinutes < 60
        ? 'a few minutes ago'
        : ago.inHours < 2
            ? 'an hour ago'
            : '${ago.inHours} hours ago';
    final s = song;
    if (s == null) return 'You were reading · $when';
    return s.number > 0 ? '${s.title} · $when' : 'You were here $when';
  }

  Map<String, Object?> toMap() => {
        if (song == null) ...{'book': book, 'chapter': chapter} else 'song': song!.toMap(),
        'at': at.millisecondsSinceEpoch,
      };

  static ContinuePlace? fromMap(Object? m) {
    if (m is! Map) return null;
    final at = (m['at'] as num?)?.toInt();
    if (at == null) return null;
    final when = DateTime.fromMillisecondsSinceEpoch(at);
    final song = SetlistSong.fromMap(m['song']);
    if (song != null) return ContinuePlace.song(song: song, at: when);
    final b = (m['book'] as num?)?.toInt(), c = (m['chapter'] as num?)?.toInt();
    if (b == null || c == null || b < 0 || b > 65 || c < 1) return null;
    return ContinuePlace.bible(book: b, chapter: c, at: when);
  }
}

/// Screens that may be closed when the member comes back after a long time away.
///
/// Only screens that are read and left (a song, the Bible) mark themselves; everything else
/// (giving, writing a note or a prayer, a video, any form or sheet) stays as it was.
class ResumeMarks {
  ResumeMarks._();
  static final _marks = Expando<ContinuePlace? Function()>('resume');

  /// Call from build: this screen can be closed, and [place] says what Home should offer.
  static void mark(BuildContext context, ContinuePlace? Function() place) {
    final r = ModalRoute.of(context);
    if (r == null) return;
    _marks[r] = place;
    RouteTrail.closable = (route) => _marks[route] != null;
  }

  /// The mark of [route], or null when it must stay open.
  static ContinuePlace? Function()? of(Route<dynamic> route) => _marks[route];
}
