import '../bible/parts.dart';
import 'models.dart';

/// Today's date in Central time (YYYY-MM-DD), which is how trivia days are named.
String centralToday([DateTime? now]) {
  // Central is UTC−6 (−5 in summer). Close enough for "which day is it" outside 11 PM–1 AM.
  final utc = (now ?? DateTime.now()).toUtc();
  final offset = _isDst(utc) ? 5 : 6;
  final c = utc.subtract(Duration(hours: offset));
  return '${c.year.toString().padLeft(4, '0')}-${c.month.toString().padLeft(2, '0')}-${c.day.toString().padLeft(2, '0')}';
}

bool _isDst(DateTime utc) {
  // US daylight time: second Sunday of March to first Sunday of November.
  DateTime nthSunday(int year, int month, int n) {
    var d = DateTime.utc(year, month, 1);
    while (d.weekday != DateTime.sunday) {
      d = d.add(const Duration(days: 1));
    }
    return d.add(Duration(days: 7 * (n - 1)));
  }

  final start = nthSunday(utc.year, 3, 2).add(const Duration(hours: 8));
  final end = nthSunday(utc.year, 11, 1).add(const Duration(hours: 7));
  return !utc.isBefore(start) && utc.isBefore(end);
}

String _shift(String dateKey, int days) {
  final p = dateKey.split('-').map(int.parse).toList();
  final d = DateTime.utc(p[0], p[1], p[2]).add(Duration(days: days));
  return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

/// Works out My trivia from the member's own quizProgress days and quizAnswers.
MyTriviaStats buildTriviaStats({
  required List<Map<String, dynamic>> progress,
  required List<Map<String, dynamic>> answers,
  required int streak,
  required String today,
  int? weekRank,
  int weekPoints = 0,
  int questionsPerDay = 5,
}) {
  int n(Object? v) => (v as num?)?.toInt() ?? 0;
  final finished = <String>{
    for (final p in progress)
      if (n(p['done']) >= questionsPerDay && p['date'] is String) p['date'] as String,
  };
  // Longest run of finished days in a row.
  var best = 0, run = 0;
  String? prev;
  for (final d in finished.toList()..sort()) {
    run = prev != null && _shift(prev, 1) == d ? run + 1 : 1;
    if (run > best) best = run;
    prev = d;
  }
  final byPart = <String, (int, int)>{};
  for (final a in answers) {
    if (a['correct'] is! bool) continue; // not checked yet
    final part = biblePartOf(a['ref'] as String?);
    if (part == null) continue;
    final (r, t) = byPart[part] ?? (0, 0);
    byPart[part] = (r + (a['correct'] == true ? 1 : 0), t + 1);
  }
  final parts = [
    for (final e in byPart.entries)
      if (e.value.$2 >= 3) TriviaPart(e.key, e.value.$1, e.value.$2),
  ]..sort((a, b) => b.percent.compareTo(a.percent));
  return MyTriviaStats(
    points: progress.fold(0, (s, p) => s + n(p['points'])),
    answered: progress.fold(0, (s, p) => s + n(p['done'])),
    right: progress.fold(0, (s, p) => s + n(p['right'])),
    streak: streak,
    bestStreak: best < streak ? streak : best,
    weekRank: weekRank,
    weekPoints: weekPoints,
    lastDays: [for (var i = 6; i >= 0; i--) finished.contains(_shift(today, -i))],
    parts: parts,
  );
}
