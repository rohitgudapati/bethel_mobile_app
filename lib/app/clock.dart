import 'config.dart';
import 'launch.dart';

/// The app's idea of "now", as the church's wall clock: with live data it is the time in
/// Chicago, wherever the phone is, so "Wednesday 7:30 PM" means the church's Wednesday 7:30 PM
/// for a member in India too (and phone reminders fire at that moment: [fromChicago]).
/// Server dates are read the same way (firebase_repository.dart `_date`).
///
/// In the demo it can be moved, so every Home situation can be tried without waiting for
/// Sunday: `?now=2026-12-06T15:10` on the web demo, or `--dart-define=DEMO_NOW=2026-12-06T15:10`.
DateTime appNow() {
  final o = _testNow ?? _override;
  if (o == null) return churchClock ? toChicago(DateTime.now()) : DateTime.now();
  return o.add(DateTime.now().difference(_startedAt));
}

/// Whole days from [from]'s date to [to]'s date. Counted by the calendar, not in 24-hour steps: the
/// day the clocks change in March has 23 hours, and "difference().inDays" loses that day.
int daysBetween(DateTime from, DateTime to) =>
    DateTime.utc(to.year, to.month, to.day).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// True when [appNow] and server dates are Chicago wall-clock times (live data, clock not pinned).
bool get churchClock => AppConfig.isFirebase && _testNow == null && _override == null;

final DateTime _startedAt = DateTime.now();
DateTime? _testNow;

final DateTime? _override = () {
  if (!AppConfig.isDemo) return null;
  const fromDefine = String.fromEnvironment('DEMO_NOW');
  final raw = LaunchOptions.now ?? (fromDefine.isEmpty ? null : fromDefine);
  return raw == null ? null : DateTime.tryParse(raw);
}();

/// Tests: pin the clock (null to release it).
void setTestNow(DateTime? now) => _testNow = now;

// ------------------------------------------------------------------ Chicago time
// The church keeps Chicago time (US Central). The verse of the day and anything else that
// belongs to "the church's day" follows it, wherever the member's phone is (India, Australia…).

/// US Central offset from UTC at [utc]: -5 h (CDT) from the second Sunday of March 2:00 AM
/// to the first Sunday of November 2:00 AM, otherwise -6 h (CST).
Duration centralOffset(DateTime utc) {
  final u = utc.toUtc();
  DateTime nthSunday(int month, int nth) {
    var d = DateTime.utc(u.year, month, 1);
    while (d.weekday != DateTime.sunday) {
      d = d.add(const Duration(days: 1));
    }
    return d.add(Duration(days: 7 * (nth - 1)));
  }

  final dstStart = nthSunday(3, 2).add(const Duration(hours: 8)); // 2:00 AM CST = 08:00 UTC
  final dstEnd = nthSunday(11, 1).add(const Duration(hours: 7)); // 2:00 AM CDT = 07:00 UTC
  final dst = !u.isBefore(dstStart) && u.isBefore(dstEnd);
  return Duration(hours: dst ? -5 : -6);
}

/// The wall-clock time in Chicago at [t], as a plain (zone-less) DateTime.
DateTime toChicago(DateTime t) {
  final u = t.toUtc();
  final c = u.add(centralOffset(u));
  return DateTime(c.year, c.month, c.day, c.hour, c.minute, c.second, c.millisecond);
}

/// Now, in Chicago.
DateTime chicagoNow() => churchClock ? appNow() : toChicago(appNow());

/// A church wall-clock time (as [appNow] gives it) as a real moment on this phone, e.g. to
/// schedule a reminder. Without the church clock (demo, tests) it is already one.
DateTime fromChicago(DateTime wall) {
  if (!churchClock) return wall;
  final guess = DateTime.utc(wall.year, wall.month, wall.day, wall.hour, wall.minute, wall.second);
  // The offset at that moment (DST changes twice a year): check it once more at the result.
  var utc = guess.subtract(centralOffset(guess));
  utc = guess.subtract(centralOffset(utc));
  return utc.toLocal();
}

/// The moment a Chicago calendar day starts (midnight in Chicago), as an exact instant.
DateTime chicagoDayStart(int year, int month, int day) {
  final noon = DateTime.utc(year, month, day, 12);
  return DateTime.utc(year, month, day).subtract(centralOffset(noon));
}
