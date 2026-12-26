/// Reads service schedules written for people ("Every Sunday · 3:00 PM",
/// "First Friday of the month") and works out when each one next happens.
library;

import '../app/clock.dart' show daysBetween;

const _days = {
  'monday': DateTime.monday,
  'tuesday': DateTime.tuesday,
  'wednesday': DateTime.wednesday,
  'thursday': DateTime.thursday,
  'friday': DateTime.friday,
  'saturday': DateTime.saturday,
  'sunday': DateTime.sunday,
};

const _ordinals = {'first': 1, '1st': 1, 'second': 2, '2nd': 2, 'third': 3, '3rd': 3, 'fourth': 4, '4th': 4, 'last': -1};

/// When a service next happens. [hasTime] is false for schedules without a clock time
/// ("First Friday of the month"): then only the day is known.
class Occurrence {
  const Occurrence(this.start, {required this.hasTime});
  final DateTime start;
  final bool hasTime;
}

/// A service's repeat rule as set in Church admin › Services (wireframes AD2, AD3): every week,
/// every 2 weeks from a start date, a weekday of the month ("2nd Saturday", "last Saturday") or a
/// day of the month, with single dates skipped or moved. Past dates never change.
class ScheduleRule {
  const ScheduleRule({
    required this.kind,
    this.weekday = DateTime.sunday,
    this.nth = 1,
    this.dayOfMonth = 1,
    this.start,
    this.hour,
    this.minute = 0,
    this.skips = const {},
    this.moves = const {},
  });

  /// 'once' (on [start]), 'weekly', 'biweekly', 'monthly' (the [nth] [weekday]) or
  /// 'monthlyDay' ([dayOfMonth]).
  final String kind;
  final int weekday;
  final int nth;
  final int dayOfMonth;

  /// Every 2 weeks: a date it happens on. Once: its date.
  final DateTime? start;

  /// Null: no clock time.
  final int? hour;
  final int minute;

  /// Dates ("2027-01-17") that don't happen, and dates moved to another day.
  final Set<String> skips;
  final Map<String, String> moves;

  bool get monthly => kind == 'monthly' || kind == 'monthlyDay';
  bool get once => kind == 'once';

  /// Once, and over (more than [grace] after it started): it leaves the app.
  bool isOver(DateTime now, {Duration grace = const Duration(hours: 3)}) => once && next(now, grace) == null;

  static String key(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// The plain dates the rule gives on or after [from] (before skips and moves), for up to a year.
  Iterable<DateTime> _plain(DateTime from) sync* {
    final f = _day(from);
    switch (kind) {
      case 'once':
        if (start != null && !_day(start!).isBefore(f)) yield _day(start!);
      case 'monthly' || 'monthlyDay':
        for (var i = 0; i < 13; i++) {
          final m = DateTime(f.year, f.month + i);
          final DateTime? d;
          if (kind == 'monthly') {
            d = _nthWeekday(m.year, m.month, weekday, nth);
          } else {
            final last = DateTime(m.year, m.month + 1, 0).day;
            d = dayOfMonth <= last ? DateTime(m.year, m.month, dayOfMonth) : null; // months without it are skipped
          }
          if (d != null && !d.isBefore(f)) yield d;
        }
      default:
        var d = f;
        while (d.weekday != weekday) {
          d = DateTime(d.year, d.month, d.day + 1);
        }
        final step = kind == 'biweekly' ? 14 : 7;
        if (kind == 'biweekly' && start != null && d.isBefore(_day(start!))) {
          d = _day(start!); // nothing before the first date
        } else if (kind == 'biweekly' && start != null) {
          // On the 2-week rhythm of the start date.
          final off = daysBetween(start!, d) % 14;
          if (off != 0) d = DateTime(d.year, d.month, d.day + (14 - off) % 14);
        }
        for (var i = 0; i < 60; i++) {
          yield DateTime(d.year, d.month, d.day + step * i);
        }
    }
  }

  /// The next dates on or after [from], with skipped ones marked and moved ones at their new day:
  /// (the date it now happens, the plain date, skipped).
  List<(DateTime, DateTime, bool)> upcoming(DateTime from, {int count = 6}) {
    final out = <(DateTime, DateTime, bool)>[];
    for (final d in _plain(from)) {
      final k = key(d);
      final moved = DateTime.tryParse(moves[k] ?? '');
      out.add((moved ?? d, d, skips.contains(k)));
      if (out.length >= count) break;
    }
    return out;
  }

  Occurrence? next(DateTime now, Duration grace) {
    DateTime at(DateTime day) => DateTime(day.year, day.month, day.day, hour ?? 0, minute);
    bool notOver(DateTime start) => hour != null ? start.isAfter(now.subtract(grace)) : !_day(start).isBefore(_day(now));
    // From a week back, so a date moved later into this week still counts.
    final dates = [
      for (final (on, _, skipped) in upcoming(_day(now).subtract(const Duration(days: 7)), count: 30))
        if (!skipped) at(on),
    ]..sort();
    for (final d in dates) {
      if (notOver(d)) return Occurrence(d, hasTime: hour != null);
    }
    return null;
  }

  Map<String, Object?> toMap() => {
        'kind': kind,
        'weekday': weekday,
        'nth': nth,
        'dayOfMonth': dayOfMonth,
        if (start != null) 'start': key(start!),
        'hour': hour,
        'minute': minute,
        'skips': skips.toList()..sort(),
        'moves': movesList(moves),
      };

  /// {"2027-02-14": "2027-02-15"} ⇄ ["2027-02-14>2027-02-15"].
  static List<String> movesList(Map<String, String> moves) => [for (final e in moves.entries) '${e.key}>${e.value}']..sort();

  static Map<String, String> readMoves(Object? v) => {
        if (v is List)
          for (final x in v)
            if ('$x'.contains('>')) '$x'.split('>').first: '$x'.split('>').last,
        if (v is Map)
          for (final e in v.entries) '${e.key}': '${e.value}',
      };

  /// A service's rule: 'onceRule' for a one-time service (hidden from build 18), else 'rule'.
  static ScheduleRule? ofService(Map<String, dynamic> data) => fromMap(data['onceRule'] ?? data['rule']);

  static ScheduleRule? fromMap(Object? m) {
    if (m is! Map || m['kind'] is! String) return null;
    return ScheduleRule(
      kind: m['kind'] as String,
      weekday: (m['weekday'] as num?)?.toInt() ?? DateTime.sunday,
      nth: (m['nth'] as num?)?.toInt() ?? 1,
      dayOfMonth: (m['dayOfMonth'] as num?)?.toInt() ?? 1,
      start: DateTime.tryParse('${m['start'] ?? ''}'),
      hour: (m['hour'] as num?)?.toInt(),
      minute: (m['minute'] as num?)?.toInt() ?? 0,
      skips: {for (final x in (m['skips'] is List ? m['skips'] as List : const [])) '$x'},
      moves: readMoves(m['moves']),
    );
  }
}

/// Rules for the schedules the app has loaded, by their sentence: Home's "next up" and the
/// reminders use the rule (skips, moves, every 2 weeks) where there is one.
final scheduleRules = <String, ScheduleRule>{};

/// The next time [schedule] happens at or after [now] (a service that started less than
/// [grace] ago still counts, so "happening now" shows). Null when the schedule can't be
/// read, or for "every other" week schedules, where the week can't be known from the text.
Occurrence? nextOccurrence(String schedule, DateTime now, {Duration grace = const Duration(hours: 2)}) {
  final rule = scheduleRules[schedule];
  if (rule != null) return rule.next(now, grace);
  final s = schedule.toLowerCase();
  if (s.contains('every other') || s.contains('alternate') || s.contains('biweekly')) return null;
  int? weekday;
  for (final e in _days.entries) {
    if (RegExp('\\b${e.key}s?\\b').hasMatch(s)) {
      weekday = e.value;
      break;
    }
  }
  if (weekday == null) return null;

  final m = RegExp(r'(\d{1,2})(?::(\d{2}))?\s*([ap])\.?\s*m\b').firstMatch(s);
  final hasTime = m != null;
  var hour = 0, minute = 0;
  if (m != null) {
    hour = int.parse(m.group(1)!) % 12 + (m.group(3) == 'p' ? 12 : 0);
    minute = int.tryParse(m.group(2) ?? '0') ?? 0;
  }

  int? nth;
  for (final e in _ordinals.entries) {
    if (RegExp('\\b${e.key}\\b').hasMatch(s)) {
      nth = e.value;
      break;
    }
  }

  DateTime at(DateTime day) => DateTime(day.year, day.month, day.day, hour, minute);
  bool notOver(DateTime start) => hasTime ? start.isAfter(now.subtract(grace)) : !_day(start).isBefore(_day(now));

  if (nth != null && s.contains('month')) {
    for (var i = 0; i < 3; i++) {
      final month = DateTime(now.year, now.month + i);
      final day = _nthWeekday(month.year, month.month, weekday, nth);
      if (day != null && notOver(at(day))) return Occurrence(at(day), hasTime: hasTime);
    }
    return null;
  }

  for (var i = 0; i < 8; i++) {
    final day = DateTime(now.year, now.month, now.day + i);
    if (day.weekday == weekday && notOver(at(day))) return Occurrence(at(day), hasTime: hasTime);
  }
  return null;
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

DateTime? _nthWeekday(int year, int month, int weekday, int nth) {
  if (nth == -1) {
    var d = DateTime(year, month + 1, 0);
    while (d.weekday != weekday) {
      d = DateTime(d.year, d.month, d.day - 1);
    }
    return d;
  }
  var d = DateTime(year, month, 1);
  while (d.weekday != weekday) {
    d = DateTime(d.year, d.month, d.day + 1);
  }
  d = DateTime(d.year, d.month, d.day + 7 * (nth - 1));
  return d.month == month ? d : null;
}

/// "Tonight", "Today", "Tomorrow", or the weekday ("Sunday") within a week, else "Fri, Dec 4".
String dayLabel(DateTime start, DateTime now, {bool hasTime = true}) {
  final days = daysBetween(now, start);
  if (days == 0) return hasTime && start.hour >= 17 ? 'Tonight' : 'Today';
  if (days == 1) return 'Tomorrow';
  const names = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  if (days < 7) return names[start.weekday - 1];
  const short = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${short[start.weekday - 1]}, ${months[start.month - 1]} ${start.day}';
}

String clockTime(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
}

/// "in 3 h 20 min", "in 12 min", "Happening now".
String countdown(DateTime start, DateTime now) {
  final diff = start.difference(now);
  if (diff.isNegative) return 'Happening now';
  final mins = diff.inMinutes;
  if (mins < 1) return 'Starting now';
  if (mins < 60) return 'in $mins min';
  final h = diff.inHours;
  if (h < 24) {
    final m = mins - h * 60;
    return m == 0 ? 'in $h h' : 'in $h h $m min';
  }
  final d = (diff.inHours / 24).round();
  return d == 1 ? 'in 1 day' : 'in $d days';
}

/// Every start of [schedule] (with a clock time) from [now] through the next [days] days,
/// for service reminders.
List<DateTime> upcomingStarts(String schedule, DateTime now, {int days = 7}) {
  final out = <DateTime>[];
  var from = now;
  final end = now.add(Duration(days: days));
  while (out.length < days + 1) {
    final o = nextOccurrence(schedule, from, grace: Duration.zero);
    if (o == null || !o.hasTime || o.start.isAfter(end)) break;
    out.add(o.start);
    from = o.start.add(const Duration(minutes: 1));
  }
  return out;
}
