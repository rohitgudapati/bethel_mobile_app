import 'package:bethelprayerhouse/app/clock.dart';
import 'package:bethelprayerhouse/home/schedule.dart';
import 'package:bethelprayerhouse/plan/reading_plan.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the day the clocks change in March (23 hours) still counts as a day', () {
    // Sunday, March 14, 2027.
    expect(daysBetween(DateTime(2027, 3, 14), DateTime(2027, 3, 15)), 1);
    expect(daysBetween(DateTime(2027, 3, 14, 9), DateTime(2027, 4, 2, 22)), 19);
    expect(daysBetween(DateTime(2027, 11, 7), DateTime(2027, 11, 8)), 1);
    expect(dayLabel(DateTime(2027, 3, 15, 19), DateTime(2027, 3, 14, 9)), 'Tomorrow');
  });

  test('every 2 weeks keeps its rhythm after the clocks change', () {
    final rule = ScheduleRule(kind: 'biweekly', weekday: DateTime.saturday, hour: 18, start: DateTime(2027, 2, 27));
    // Feb 27, Mar 13, Mar 27, Apr 10…
    expect(rule.next(DateTime(2027, 3, 24), Duration.zero)?.start, DateTime(2027, 3, 27, 18));
    expect(rule.next(DateTime(2027, 6, 1), Duration.zero)?.start, DateTime(2027, 6, 5, 18));
  });

  test('a reading plan stays on its day after the clocks change', () {
    final plan = ReadingPlan(scope: PlanScope.values.first, length: PlanLength.values.first, start: DateTime(2027, 3, 1));
    expect(plan.dayFor(DateTime(2027, 3, 14)), 14);
    expect(plan.dayFor(DateTime(2027, 3, 15)), 15);
  });

  // Saturday, Nov 28, 2026, 2:00 PM
  final sat = DateTime(2026, 11, 28, 14);

  test('weekly services with a time', () {
    final sun = nextOccurrence('Every Sunday · 3:00 PM', sat)!;
    expect(sun.start, DateTime(2026, 11, 29, 15));
    expect(sun.hasTime, isTrue);
    expect(nextOccurrence('Every Friday · 7:30 PM', sat)!.start, DateTime(2026, 12, 4, 19, 30));
    expect(nextOccurrence('Sundays at 6:30pm', sat)!.start, DateTime(2026, 11, 29, 18, 30));
  });

  test('a service that started less than two hours ago is still next', () {
    final during = DateTime(2026, 11, 29, 16);
    expect(nextOccurrence('Every Sunday · 3:00 PM', during)!.start, DateTime(2026, 11, 29, 15));
    final after = DateTime(2026, 11, 29, 18);
    expect(nextOccurrence('Every Sunday · 3:00 PM', after)!.start, DateTime(2026, 12, 6, 15));
  });

  test('nth weekday of the month, without a time', () {
    final first = nextOccurrence('First Friday of the month', sat)!;
    expect(first.start, DateTime(2026, 12, 4));
    expect(first.hasTime, isFalse);
    expect(nextOccurrence('Last Sunday of the month', sat)!.start, DateTime(2026, 11, 29));
  });

  test('schedules that cannot be placed', () {
    expect(nextOccurrence('Every other Sunday', sat), isNull);
    expect(nextOccurrence('By appointment', sat), isNull);
  });

  test('labels', () {
    expect(dayLabel(DateTime(2026, 11, 28, 19, 30), sat), 'Tonight');
    expect(dayLabel(DateTime(2026, 11, 29, 15), sat), 'Tomorrow');
    expect(dayLabel(DateTime(2026, 12, 2, 15), sat), 'Wednesday');
    expect(dayLabel(DateTime(2026, 12, 11, 19), sat), 'Fri, Dec 11');
    expect(countdown(DateTime(2026, 11, 28, 17, 20), sat), 'in 3 h 20 min');
    expect(countdown(DateTime(2026, 11, 28, 14, 12), sat), 'in 12 min');
    expect(countdown(DateTime(2026, 11, 28, 13), sat), 'Happening now');
    expect(clockTime(DateTime(2026, 1, 1, 19, 30)), '7:30 PM');
  });
}
