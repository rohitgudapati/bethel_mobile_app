import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/home/home_sections.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// "This week at Bethel": the next 7 days, soonest first; a meeting stays while it's on
/// (NOW) and leaves once it's over, and a service's next date takes its place.
void main() {
  const sunday = ChurchService(id: 1, name: 'Sunday Worship Service', description: '', schedule: 'Every Sunday · 3:00 PM', image: '', icon: IconDataRef.worship);
  const study = ChurchService(
      id: 2, name: 'Bible Study', description: '', schedule: 'Every Wednesday · 7:30 PM', image: '', icon: IconDataRef.bible, joinUrl: 'https://zoom.us/j/1');
  const prayer = ChurchService(id: 3, name: 'Church Prayer Meeting', description: '', schedule: 'Every Friday · 7:30 PM', image: '', icon: IconDataRef.prayer);
  const services = [sunday, study, prayer];

  ChurchEvent event(int id, String title, DateTime date, String time, {DateTime? endDate}) =>
      ChurchEvent(id: id, title: title, date: date, time: time, venue: '', description: '', image: '', endDate: endDate);

  Future<List<WeekItem>> items(WidgetTester tester, DateTime now, {List<ChurchEvent> events = const []}) async {
    late List<WeekItem> out;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) {
      out = weekItems(context, services, events, now);
      return const SizedBox();
    })));
    return out;
  }

  // Dec 2026: Wed 9, Thu 10, Fri 11, Sun 13, Wed 16.
  testWidgets('on Thursday, Wednesday\'s Bible Study is gone and next Wednesday\'s is at the end', (tester) async {
    final list = await items(tester, DateTime(2026, 12, 10, 9));
    expect([for (final i in list) i.title], ['Church Prayer Meeting', 'Sunday Worship Service', 'Bible Study']);
    expect(list.last.start, DateTime(2026, 12, 16, 19, 30));
  });

  testWidgets('a Zoom Bible Study stays 90 minutes with NOW, then leaves', (tester) async {
    final during = await items(tester, DateTime(2026, 12, 9, 20, 30));
    final now = DateTime(2026, 12, 9, 20, 30);
    final bs = during.firstWhere((i) => i.title == 'Bible Study');
    expect(bs.start, DateTime(2026, 12, 9, 19, 30));
    expect(bs.isOn(now), isTrue);

    final after = await items(tester, DateTime(2026, 12, 9, 21, 1));
    expect(after.firstWhere((i) => i.title == 'Bible Study').start, DateTime(2026, 12, 16, 19, 30), reason: 'next week instead');
  });

  testWidgets('an event leaves 3 hours after it starts, not at midnight', (tester) async {
    final e = event(10, 'Christmas Carol Night Rehearsal', DateTime(2026, 12, 12), '10:00 AM');
    final at11 = DateTime(2026, 12, 12, 11);
    final on = await items(tester, at11, events: [e]);
    expect(on.firstWhere((i) => i.title == e.title).isOn(at11), isTrue);
    final later = await items(tester, DateTime(2026, 12, 12, 13, 1), events: [e]);
    expect(later.where((i) => i.title == e.title), isEmpty);
  });

  testWidgets('all-night prayer as an event stays until 6 AM the next morning', (tester) async {
    final e = event(11, 'All Night Prayer', DateTime(2027, 1, 1), '10:00 PM');
    final at3 = await items(tester, DateTime(2027, 1, 2, 3), events: [e]);
    expect(at3.where((i) => i.title == 'All Night Prayer'), hasLength(1));
    final at7 = await items(tester, DateTime(2027, 1, 2, 7), events: [e]);
    expect(at7.where((i) => i.title == 'All Night Prayer'), isEmpty);
  });

  testWidgets('a multi-day event already under way shows today, until its last day ends', (tester) async {
    final e = event(12, 'Special Meetings', DateTime(2026, 12, 5), '6:30 PM', endDate: DateTime(2026, 12, 8));
    final mon = DateTime(2026, 12, 7, 19);
    final list = await items(tester, mon, events: [e]);
    final m = list.firstWhere((i) => i.title == 'Special Meetings');
    expect(m.start, DateTime(2026, 12, 7, 18, 30));
    expect(m.isOn(mon), isTrue);
    final after = await items(tester, DateTime(2026, 12, 9, 0, 1), events: [e]);
    expect(after.where((i) => i.title == 'Special Meetings'), isEmpty);
  });

  testWidgets('on Wednesday night, next Wednesday\'s Bible Study is back at the end of the row', (tester) async {
    final list = await items(tester, DateTime(2026, 12, 9, 21, 30));
    expect(list.last.title, 'Bible Study');
    expect(list.last.start, DateTime(2026, 12, 16, 19, 30));
  });

  testWidgets('soonest first, and nothing past the next 7 days', (tester) async {
    final far = event(13, 'Youth Camp', DateTime(2026, 12, 25), '9:00 AM');
    final list = await items(tester, DateTime(2026, 12, 10, 9), events: [far]);
    final starts = [for (final i in list) i.start];
    expect(starts, [...starts]..sort());
    expect(list.where((i) => i.title == 'Youth Camp'), isEmpty);
  });
}
