import 'package:bethelprayerhouse/app/clock.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Chicago is UTC-6 in winter and UTC-5 in summer', () {
    expect(centralOffset(DateTime.utc(2026, 12, 4, 12)), const Duration(hours: -6));
    expect(centralOffset(DateTime.utc(2026, 7, 1, 12)), const Duration(hours: -5));
  });

  test('daylight saving switches at 2 AM on the right Sundays (2026: Mar 8, Nov 1)', () {
    expect(centralOffset(DateTime.utc(2026, 3, 8, 7, 59)), const Duration(hours: -6));
    expect(centralOffset(DateTime.utc(2026, 3, 8, 8)), const Duration(hours: -5));
    expect(centralOffset(DateTime.utc(2026, 11, 1, 6, 59)), const Duration(hours: -5));
    expect(centralOffset(DateTime.utc(2026, 11, 1, 7)), const Duration(hours: -6));
  });

  test('a member in India at 9 AM Saturday is still on Friday in Chicago', () {
    // Sat Dec 5, 9:00 AM IST = Fri Dec 4, 21:30 Chicago.
    final c = toChicago(DateTime.utc(2026, 12, 5, 3, 30));
    expect([c.year, c.month, c.day, c.hour, c.minute], [2026, 12, 4, 21, 30]);
  });

  test('a Chicago day starts at local midnight', () {
    expect(chicagoDayStart(2026, 12, 4), DateTime.utc(2026, 12, 4, 6));
    expect(chicagoDayStart(2026, 7, 1), DateTime.utc(2026, 7, 1, 5));
    expect(chicagoDayStart(2026, 12, 32), DateTime.utc(2027, 1, 1, 6)); // day overflow rolls over
  });
}
