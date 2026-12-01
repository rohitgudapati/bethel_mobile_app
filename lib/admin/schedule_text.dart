/// A service's schedule as picked in Church admin › Services, and the sentence the app shows
/// ("Every Wednesday · 12:00 PM"). The app writes the sentence itself, so it is always in the
/// form Home's "next up" logic reads (see home/schedule.dart).
library;

enum Repeat { weekly, monthly }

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
  });

  final Repeat repeat;
  final int weekday; // DateTime.monday..sunday
  /// Which week of the month for [Repeat.monthly]: 1–4, or -1 for the last.
  final int nth;
  final int hour;
  final int minute;
  final int? endHour;
  final int? endMinute;

  ScheduleSpec copyWith({Repeat? repeat, int? weekday, int? nth, int? hour, int? minute, int? endHour, int? endMinute, bool clearEnd = false}) =>
      ScheduleSpec(
        repeat: repeat ?? this.repeat,
        weekday: weekday ?? this.weekday,
        nth: nth ?? this.nth,
        hour: hour ?? this.hour,
        minute: minute ?? this.minute,
        endHour: clearEnd ? null : (endHour ?? this.endHour),
        endMinute: clearEnd ? null : (endMinute ?? this.endMinute),
      );

  static String clock(int hour, int minute) {
    final h = hour % 12 == 0 ? 12 : hour % 12;
    return '$h:${minute.toString().padLeft(2, '0')} ${hour < 12 ? 'AM' : 'PM'}';
  }

  /// Ends after it starts.
  bool get endIsValid => endHour == null || (endHour! * 60 + (endMinute ?? 0)) > hour * 60 + minute;

  /// "Every Wednesday · 12:00 PM", "Every Wednesday · 12:00 PM – 1:30 PM",
  /// "First Friday of the month · 7:30 PM".
  String get text {
    final day = weekdayNames[weekday - 1];
    final when = repeat == Repeat.weekly ? 'Every $day' : '${_ordinalNames[nth] ?? 'First'} $day of the month';
    final end = endHour == null || !endIsValid ? '' : ' – ${clock(endHour!, endMinute ?? 0)}';
    return '$when · ${clock(hour, minute)}$end';
  }

  Map<String, Object?> toMap() => {
        'repeat': repeat.name,
        'weekday': weekday,
        'nth': nth,
        'hour': hour,
        'minute': minute,
        'endHour': endHour,
        'endMinute': endMinute,
      };

  /// From the saved fields, else read back from the sentence (services set up before
  /// Church admin only have the sentence). Null when neither can be read.
  static ScheduleSpec? from(Map<String, dynamic> data) {
    final w = data['weekday'];
    if (w is num && w >= 1 && w <= 7) {
      return ScheduleSpec(
        repeat: data['repeat'] == 'monthly' ? Repeat.monthly : Repeat.weekly,
        weekday: w.toInt(),
        nth: (data['nth'] as num?)?.toInt() ?? 1,
        hour: (data['hour'] as num?)?.toInt() ?? 19,
        minute: (data['minute'] as num?)?.toInt() ?? 0,
        endHour: (data['endHour'] as num?)?.toInt(),
        endMinute: (data['endMinute'] as num?)?.toInt(),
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
    return ScheduleSpec(
      repeat: monthly ? Repeat.monthly : Repeat.weekly,
      weekday: weekday,
      nth: monthly ? nth : 1,
      hour: times.isEmpty ? 19 : h(times.first),
      minute: times.isEmpty ? 0 : mi(times.first),
      endHour: times.length > 1 ? h(times[1]) : null,
      endMinute: times.length > 1 ? mi(times[1]) : null,
    );
  }
}
