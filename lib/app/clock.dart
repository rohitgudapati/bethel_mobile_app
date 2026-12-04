import 'config.dart';
import 'launch.dart';

/// The app's idea of "now". In the demo it can be moved, so every Home situation can be
/// tried without waiting for Sunday: `?now=2026-12-06T15:10` on the web demo, or
/// `--dart-define=DEMO_NOW=2026-12-06T15:10`. With live data it is always the real time.
DateTime appNow() {
  final o = _testNow ?? _override;
  if (o == null) return DateTime.now();
  return o.add(DateTime.now().difference(_startedAt));
}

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
DateTime chicagoNow() => toChicago(appNow());

/// The moment a Chicago calendar day starts (midnight in Chicago), as an exact instant.
DateTime chicagoDayStart(int year, int month, int day) {
  final noon = DateTime.utc(year, month, day, 12);
  return DateTime.utc(year, month, day).subtract(centralOffset(noon));
}
