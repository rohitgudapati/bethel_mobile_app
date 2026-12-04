import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/home/meetings.dart';
import 'package:bethelprayerhouse/notifications/notification_service.dart';
import 'package:flutter_test/flutter_test.dart';

const _sunday = ChurchService(id: 1, name: 'Sunday Worship Service', schedule: 'Every Sunday · 3:00 PM', description: '', image: '');
const _bible = ChurchService(id: 6, name: 'Bible Study', schedule: 'Every Wednesday · 7:30 PM', description: '', image: '', joinUrl: 'https://zoom.us/j/1');
const _sisters = ChurchService(id: 7, name: 'Sister’s Meeting', schedule: 'Every Wednesday · 12:00 PM', description: '', image: '');
const _prayer = ChurchService(id: 2, name: 'Church Prayer Meeting', schedule: 'Every Friday · 7:30 PM', description: '', image: '');
const _allNightService = ChurchService(id: 9, name: 'All Night Prayer', schedule: 'First Friday of the month · 10:00 PM', description: '', image: '');

ChurchEvent _event(String title, DateTime date, {String time = '10:00 PM', String category = 'Prayer', int id = 4}) =>
    ChurchEvent(id: id, title: title, date: date, time: time, venue: 'Bethel Prayer House', description: '', image: '', category: category);

void main() {
  const weekly = [_sunday, _bible, _sisters, _prayer];

  // The church may keep All Night Prayer as a monthly service, or add it as an event each month.
  final setups = {
    'as a service': (services: [...weekly, _allNightService], events: <ChurchEvent>[]),
    'as an event': (services: weekly, events: [_event('All Night Prayer', DateTime(2026, 12, 4))]),
  };

  for (final e in setups.entries) {
    final services = e.value.services;
    final events = e.value.events;
    NextMeeting? at(DateTime now) => nextMeeting(services, events, now, grace: Duration.zero);

    group('All Night Prayer ${e.key}', () {
      test('Thursday before the first Friday: next up is All Night Prayer, 10 PM', () {
        final m = at(DateTime(2026, 12, 3, 10))!;
        expect(m.service.name, 'All Night Prayer');
        expect(m.when.start, DateTime(2026, 12, 4, 22));
        expect(m.when.hasTime, isTrue);
      });

      test('Wednesday after Bible Study: All Night Prayer', () {
        expect(at(DateTime(2026, 12, 2, 21))!.service.name, 'All Night Prayer');
      });

      test('first Friday evening, after 7:30 PM: still All Night Prayer tonight', () {
        final m = at(DateTime(2026, 12, 4, 20))!;
        expect(m.service.name, 'All Night Prayer');
        expect(m.when.start, DateTime(2026, 12, 4, 22));
      });

      test('the next Friday is an ordinary one: Church Prayer Meeting', () {
        final m = at(DateTime(2026, 12, 10, 10))!;
        expect(m.service.name, 'Church Prayer Meeting');
        expect(m.when.start, DateTime(2026, 12, 11, 19, 30));
      });

      test('"This week" skips the prayer meeting on the first Friday (its next is Dec 11)', () {
        expect(nextOwnOccurrence(_prayer, DateTime(2026, 12, 3, 10), services, events)!.start, DateTime(2026, 12, 11, 19, 30));
      });
    });
  }

  test('a monthly service keeps working in the next months (Jan 1, 2027 is a first Friday)', () {
    final m = nextMeeting([...weekly, _allNightService], const [], DateTime(2026, 12, 31, 12), grace: Duration.zero)!;
    expect(m.service.name, 'All Night Prayer');
    expect(m.when.start, DateTime(2027, 1, 1, 22));
  });

  test('an event of another kind on a Friday does not replace the prayer meeting', () {
    final m = nextMeeting(weekly, [_event('Youth Night', DateTime(2026, 12, 11), time: '6:00 PM', category: 'Youth')], DateTime(2026, 12, 10, 10),
        grace: Duration.zero)!;
    expect(m.service.name, 'Church Prayer Meeting');
  });

  test('an event with the same name as the weekly service is not a replacement', () {
    final m = nextMeeting(weekly, [_event('Church Prayer Meeting', DateTime(2026, 12, 11), time: '7:30 PM')], DateTime(2026, 12, 10, 10),
        grace: Duration.zero)!;
    expect(m.service.name, 'Church Prayer Meeting');
    expect(m.event, isNull);
  });

  test('the event shown in the top card is marked, so Home does not show it twice', () {
    final ev = _event('All Night Prayer', DateTime(2026, 12, 4));
    final m = nextMeeting(weekly, [ev], DateTime(2026, 12, 3, 10), grace: Duration.zero)!;
    expect(identical(m.event, ev), isTrue);
  });

  test('no "Church Prayer Meeting in 30 minutes" reminder on the first Friday', () async {
    final n = RecordingNotificationService();
    final state = AppState(repository: MockRepository(), notifications: n);
    await state.scheduleServiceReminders(weekly, events: [_event('All Night Prayer', DateTime(2026, 12, 4))], now: DateTime(2026, 12, 3, 10));
    final prayer = n.all.where((p) => p.title.startsWith('Church Prayer Meeting')).map((p) => p.when).toList();
    // The week ahead (Dec 3–10) has one Friday, the first: no prayer-meeting reminder at all;
    // the other services still get theirs.
    expect(prayer, isEmpty);
    expect(n.all.any((p) => p.title.startsWith('Sunday Worship Service')), isTrue);
  });
}
