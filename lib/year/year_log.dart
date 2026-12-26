/// What a member did in the app each year, for "Your year at Bethel" (wireframe AH6–AH7).
/// Kept in their library, so it follows them to another phone. Only counts and the songs'
/// numbers: no words they wrote, nothing about who they prayed for.
library;

import '../app/clock.dart' show daysBetween;

String _dayKey(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class YearStats {
  YearStats({Set<String>? days, Set<String>? chapters, Map<String, int>? songs, Map<String, String>? songNames, Set<int>? prayed})
      : days = days ?? {},
        chapters = chapters ?? {},
        songs = songs ?? {},
        songNames = songNames ?? {},
        prayed = prayed ?? {};

  /// Days the member opened the Bible or a song (YYYY-MM-DD).
  final Set<String> days;

  /// Bible chapters opened ("book:chapter", book counted from 0).
  final Set<String> chapters;

  /// Song id → how many times it was opened, and the song's label ("47 · Yehova naa kaapari").
  final Map<String, int> songs;
  final Map<String, String> songNames;

  /// Prayer requests they prayed for (ids only).
  final Set<int> prayed;

  /// The song opened most, as its label; '' when none.
  String get topSong {
    if (songs.isEmpty) return '';
    final top = songs.entries.reduce((a, b) => b.value > a.value ? b : a);
    return songNames[top.key] ?? '';
  }

  /// Longest run of days in a row.
  int get longestRun {
    final sorted = days.map(DateTime.tryParse).whereType<DateTime>().toList()..sort();
    var best = 0, run = 0;
    DateTime? last;
    for (final d in sorted) {
      run = last != null && daysBetween(last, d) == 1 ? run + 1 : 1;
      if (run > best) best = run;
      last = d;
    }
    return best;
  }

  bool get isEmpty => days.isEmpty && prayed.isEmpty;

  Map<String, Object?> toJson() => {
        'days': days.toList()..sort(),
        'chapters': chapters.toList(),
        'songs': songs,
        'songNames': songNames,
        'prayed': prayed.toList(),
      };

  static YearStats fromJson(Object? v) {
    if (v is! Map) return YearStats();
    Set<String> strs(Object? l) => l is List ? l.whereType<String>().toSet() : {};
    return YearStats(
      days: strs(v['days']),
      chapters: strs(v['chapters']),
      songs: {if (v['songs'] is Map) for (final e in (v['songs'] as Map).entries) if (e.value is num) '${e.key}': (e.value as num).toInt()},
      songNames: {if (v['songNames'] is Map) for (final e in (v['songNames'] as Map).entries) if (e.value is String) '${e.key}': e.value as String},
      prayed: v['prayed'] is List ? (v['prayed'] as List).whereType<num>().map((n) => n.toInt()).toSet() : {},
    );
  }

  /// Both phones' counts together: sets joined, the higher count for each song.
  YearStats merge(YearStats o) => YearStats(
        days: {...days, ...o.days},
        chapters: {...chapters, ...o.chapters},
        songs: {
          for (final k in {...songs.keys, ...o.songs.keys}) k: (songs[k] ?? 0) > (o.songs[k] ?? 0) ? songs[k]! : (o.songs[k] ?? 0),
        },
        songNames: {...o.songNames, ...songNames},
        prayed: {...prayed, ...o.prayed},
      );
}

class YearLog {
  YearLog([Map<int, YearStats>? years]) : years = years ?? {};
  final Map<int, YearStats> years;

  YearStats of(int year) => years[year] ?? YearStats();
  YearStats _at(DateTime now) => years.putIfAbsent(now.year, YearStats.new);

  void openedChapter(int book, int chapter, DateTime now) {
    final y = _at(now);
    y.days.add(_dayKey(now));
    y.chapters.add('$book:$chapter');
  }

  void openedSong(int id, String label, DateTime now) {
    final y = _at(now);
    y.days.add(_dayKey(now));
    y.songs['$id'] = (y.songs['$id'] ?? 0) + 1;
    y.songNames['$id'] = label;
  }

  void prayed(int id, DateTime now) => _at(now).prayed.add(id);

  /// Only the last three years are kept.
  Map<String, Object?> toJson() {
    final keep = (years.keys.toList()..sort()).reversed.take(3);
    return {for (final y in keep) '$y': years[y]!.toJson()};
  }

  static YearLog fromJson(Object? v) => YearLog({
        if (v is Map)
          for (final e in v.entries)
            if (int.tryParse('${e.key}') != null) int.parse('${e.key}'): YearStats.fromJson(e.value),
      });

  YearLog merge(YearLog o) => YearLog({
        for (final y in {...years.keys, ...o.years.keys}) y: of(y).merge(o.of(y)),
      });
}

/// The first year with a recap: the app was new in December 2026, so there is no 2026 one.
const firstRecapYear = 2027;

/// The recap shows from Dec 20 until Jan 6, for the year that is ending (or just ended).
int? recapYear(DateTime now) {
  final year = switch (now.month) {
    12 when now.day >= 20 => now.year,
    1 when now.day <= 6 => now.year - 1,
    _ => null,
  };
  return year == null || year < firstRecapYear ? null : year;
}
