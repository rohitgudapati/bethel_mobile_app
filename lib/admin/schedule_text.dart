/// A service's schedule as picked in Church admin › Services, and the sentence the app shows
/// ("Every Wednesday · 12:00 PM"). The app writes the sentence itself, so it is always in the
/// form Home's "next up" logic reads (see home/schedule.dart).
library;

import '../home/schedule.dart' show ScheduleRule;

/// Once (one date: Good Friday, Christmas, the watch night service), every week, every 2 weeks
/// (from a start date), or once a month (wireframes AD2, AD3).
enum Repeat { once, weekly, biweekly, monthly }

const weekdayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _ordinalNames = {1: 'First', 2: 'Second', 3: 'Third', 4: 'Fourth', -1: 'Last'};

class ScheduleSpec {
  const ScheduleSpec({
    this.repeat = Repeat.weekly,
    this.weekday = DateTime.sunday,
    this.nth = 1,
    this.hour = 19,
    this.minute = 0,
    this.endHour,
    this.endMinute,
    this.byDayOfMonth = false,
    this.dayOfMonth = 1,
    this.start,
    this.skips = const {},
    this.moves = const {},
    this.onDate,
  });

  final Repeat repeat;
  final int weekday; // DateTime.monday..sunday
  /// Which week of the month for [Repeat.monthly]: 1–4, or -1 for the last.
  final int nth;
  final int hour;
  final int minute;
  final int? endHour;
  final int? endMinute;

  /// Monthly: on a day of the month ([dayOfMonth], "Day 14") rather than the [nth] [weekday].
  final bool byDayOfMonth;
  final int dayOfMonth;

  /// Every 2 weeks: a date it happens on (its first).
  final DateTime? start;

  /// Single dates ("2027-01-17") skipped, and dates moved to another day.
  final Set<String> skips;
  final Map<String, String> moves;

  /// Once: its date.
  final DateTime? onDate;

  /// Once: the date, or (not chosen yet) a week from today.
  DateTime get date {
    final n = DateTime.now();
    return onDate ?? DateTime(n.year, n.month, n.day + 7);
  }

  /// An end earlier than the start is the next day (a watch night service, 10 PM – 12:30 AM).
  bool get endsNextDay => endHour != null && (endHour! * 60 + (endMinute ?? 0)) < hour * 60 + minute;

  ScheduleSpec copyWith({
    Repeat? repeat,
    int? weekday,
    int? nth,
    int? hour,
    int? minute,
    int? endHour,
    int? endMinute,
    bool clearEnd = false,
    bool? byDayOfMonth,
    int? dayOfMonth,
    DateTime? start,
    Set<String>? skips,
    Map<String, String>? moves,
    DateTime? onDate,
  }) =>
      ScheduleSpec(
        repeat: repeat ?? this.repeat,
        weekday: weekday ?? this.weekday,
        nth: nth ?? this.nth,
        hour: hour ?? this.hour,
        minute: minute ?? this.minute,
        endHour: clearEnd ? null : (endHour ?? this.endHour),
        endMinute: clearEnd ? null : (endMinute ?? this.endMinute),
        byDayOfMonth: byDayOfMonth ?? this.byDayOfMonth,
        dayOfMonth: dayOfMonth ?? this.dayOfMonth,
        start: start ?? this.start,
        skips: skips ?? this.skips,
        moves: moves ?? this.moves,
        onDate: onDate ?? this.onDate,
      );

  /// The rule Home and the reminders follow.
  ScheduleRule get rule => ScheduleRule(
        kind: switch (repeat) {
          Repeat.once => 'once',
          Repeat.weekly => 'weekly',
          Repeat.biweekly => 'biweekly',
          Repeat.monthly => byDayOfMonth ? 'monthlyDay' : 'monthly',
        },
        weekday: weekday,
        nth: nth,
        dayOfMonth: dayOfMonth,
        start: repeat == Repeat.once ? date : repeat == Repeat.biweekly ? (start ?? _firstOnOrAfter(DateTime.now(), weekday)) : null,
        hour: hour,
        minute: minute,
        skips: skips,
        moves: moves,
      );

  static DateTime _firstOnOrAfter(DateTime d, int weekday) {
    var x = DateTime(d.year, d.month, d.day);
    while (x.weekday != weekday) {
      x = DateTime(x.year, x.month, x.day + 1);
    }
    return x;
  }

  static String clock(int hour, int minute) {
    final h = hour % 12 == 0 ? 12 : hour % 12;
    return '$h:${minute.toString().padLeft(2, '0')} ${hour < 12 ? 'AM' : 'PM'}';
  }

  /// Ends after it starts.
  /// The end can't be the start itself; an earlier end is the next day.
  bool get endIsValid => endHour == null || (endHour! * 60 + (endMinute ?? 0)) != hour * 60 + minute;

  /// "Every Wednesday · 12:00 PM", "Every Wednesday · 12:00 PM – 1:30 PM",
  /// "First Friday of the month · 7:30 PM".
  String get text {
    final day = weekdayNames[weekday - 1];
    // "Every other" and "Day 14" aren't read as weekly by older apps (they show no next date
    // rather than a wrong one).
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    // Once: "Dec 31, 2026": it doesn't start with a day name, so older apps (2.1) never read
    // it as weekly.
    final when = switch (repeat) {
      Repeat.once => '${months[date.month - 1]} ${date.day}, ${date.year}',
      Repeat.weekly => 'Every $day',
      Repeat.biweekly => 'Every other $day',
      Repeat.monthly => byDayOfMonth ? 'Day $dayOfMonth of each month' : '${_ordinalNames[nth] ?? 'First'} $day of the month',
    };
    final end = endHour == null || !endIsValid ? '' : ' – ${clock(endHour!, endMinute ?? 0)}${endsNextDay ? ' (next day)' : ''}';
    return '$when · ${clock(hour, minute)}$end';
  }

  Map<String, Object?> toMap() => {
        'repeat': repeat.name,
        'weekday': repeat == Repeat.once ? date.weekday : weekday,
        'nth': nth,
        'hour': hour,
        'minute': minute,
        'endHour': endHour,
        'endMinute': endMinute,
        'byDayOfMonth': byDayOfMonth,
        'dayOfMonth': dayOfMonth,
        'start': repeat == Repeat.biweekly ? ScheduleRule.key(rule.start!) : null,
        'onDate': repeat == Repeat.once ? ScheduleRule.key(date) : null,
        'skips': skips.toList()..sort(),
        // A list, not a map: a saved map keeps keys that were taken out (Firestore merges maps).
        'moves': ScheduleRule.movesList(moves),
        // Once is kept under its own name: build 18 reads any rule it doesn't know as weekly.
        'rule': repeat == Repeat.once ? null : rule.toMap(),
        'onceRule': repeat == Repeat.once ? rule.toMap() : null,
      };

  /// From the saved fields, else read back from the sentence (services set up before
  /// Church admin only have the sentence). Null when neither can be read.
  static ScheduleSpec? from(Map<String, dynamic> data) {
    final w = data['weekday'];
    if (w is num && w >= 1 && w <= 7) {
      return ScheduleSpec(
        repeat: Repeat.values.firstWhere((r) => r.name == data['repeat'], orElse: () => Repeat.weekly),
        weekday: w.toInt(),
        nth: (data['nth'] as num?)?.toInt() ?? 1,
        hour: (data['hour'] as num?)?.toInt() ?? 19,
        minute: (data['minute'] as num?)?.toInt() ?? 0,
        endHour: (data['endHour'] as num?)?.toInt(),
        endMinute: (data['endMinute'] as num?)?.toInt(),
        byDayOfMonth: data['byDayOfMonth'] == true,
        dayOfMonth: (data['dayOfMonth'] as num?)?.toInt() ?? 1,
        start: DateTime.tryParse('${data['start'] ?? ''}'),
        skips: {for (final x in (data['skips'] is List ? data['skips'] as List : const [])) '$x'},
        moves: ScheduleRule.readMoves(data['moves']),
        onDate: DateTime.tryParse('${data['onDate'] ?? ''}'),
      );
    }
    return parse('${data['schedule'] ?? ''}');
  }

  static ScheduleSpec? parse(String schedule) {
    final s = schedule.toLowerCase();
    var weekday = 0;
    for (var i = 0; i < 7; i++) {
      if (RegExp('\\b${weekdayNames[i].toLowerCase()}s?\\b').hasMatch(s)) {
        weekday = i + 1;
        break;
      }
    }
    if (weekday == 0) return null;
    final times = RegExp(r'(\d{1,2})(?::(\d{2}))?\s*([ap])\.?\s*m\b').allMatches(s).toList();
    int h(RegExpMatch m) => int.parse(m.group(1)!) % 12 + (m.group(3) == 'p' ? 12 : 0);
    int mi(RegExpMatch m) => int.tryParse(m.group(2) ?? '0') ?? 0;
    var nth = 0;
    for (final e in {'first': 1, 'second': 2, 'third': 3, 'fourth': 4, 'last': -1}.entries) {
      if (RegExp('\\b${e.key}\\b').hasMatch(s)) {
        nth = e.value;
        break;
      }
    }
    final monthly = nth != 0 && s.contains('month');
    final other = s.contains('every other') || s.contains('alternate') || s.contains('biweekly');
    return ScheduleSpec(
      repeat: monthly ? Repeat.monthly : other ? Repeat.biweekly : Repeat.weekly,
      weekday: weekday,
      nth: monthly ? nth : 1,
      hour: times.isEmpty ? 19 : h(times.first),
      minute: times.isEmpty ? 0 : mi(times.first),
      endHour: times.length > 1 ? h(times[1]) : null,
      endMinute: times.length > 1 ? mi(times[1]) : null,
    );
  }
}
