import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/calendar.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/notifications/notification_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Google Calendar link', () {
    test('a timed event in Central time', () {
      final u = Uri.parse(calendarUrl(title: 'Youth Night', start: DateTime(2027, 1, 8, 19), location: 'Hall'));
      expect(u.host, 'calendar.google.com');
      expect(u.queryParameters['dates'], '20270108T190000/20270108T210000');
      expect(u.queryParameters['ctz'], 'America/Chicago');
      expect(u.queryParameters['location'], 'Hall');
    });

    test('an all-day event', () {
      final u = Uri.parse(calendarUrl(title: 'Retreat', start: DateTime(2027, 1, 8), allDay: true));
      expect(u.queryParameters['dates'], '20270108/20270109');
    });
  });

  group('phone calendar event', () {
    test('timed: start, end and a reminder 30 minutes before', () {
      final e = phoneCalendarEvent(title: 'Sunday Worship Service', start: DateTime(2026, 12, 20, 15), length: const Duration(hours: 2));
      expect(e.title, 'Sunday Worship Service');
      expect(e.endDate.difference(e.startDate), const Duration(hours: 2));
      expect(e.allDay, isFalse);
      expect(e.iosParams.reminder, const Duration(minutes: 30));
    });

    test('all day: the whole day', () {
      final e = phoneCalendarEvent(title: 'Retreat', start: DateTime(2027, 1, 8, 9), allDay: true);
      expect(e.startDate, DateTime(2027, 1, 8));
      expect(e.endDate, DateTime(2027, 1, 9));
      expect(e.allDay, isTrue);
    });
  });

  group('choice sheet', () {
    Future<(AppState, Future<String?> Function())> open(WidgetTester tester) async {
      final state = AppState(repository: MockRepository(), notifications: RecordingNotificationService());
      late BuildContext ctx;
      await tester.pumpWidget(AppScope(
        state: state,
        child: MaterialApp(
          theme: BethelTheme.light(),
          home: Scaffold(body: Builder(builder: (c) {
            ctx = c;
            return const SizedBox.expand();
          })),
        ),
      ));
      return (state, () => chooseCalendar(ctx, title: 'Youth Night', when: DateTime(2027, 1, 8, 19), hasTime: true));
    }

    testWidgets('shows both calendars and the event; a choice is not kept unless asked', (tester) async {
      final (state, choose) = await open(tester);
      final result = choose();
      await tester.pumpAndSettle();
      expect(find.text('Add to which calendar?'), findsOneWidget);
      expect(find.text('Youth Night · Fri, Jan 8 · 7:00 PM'), findsOneWidget);
      expect(find.text('Apple Calendar'), findsOneWidget);
      expect(find.text('Google Calendar'), findsOneWidget);
      await tester.tap(find.text('Google Calendar'));
      await tester.pumpAndSettle();
      expect(await result, 'google');
      expect(state.calendarChoice, isNull);
    });

    testWidgets('"Remember my choice" keeps it', (tester) async {
      final (state, choose) = await open(tester);
      final result = choose();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remember my choice'));
      await tester.pump();
      await tester.tap(find.text('Apple Calendar'));
      await tester.pumpAndSettle();
      expect(await result, 'apple');
      expect(state.calendarChoice, 'apple');
    });
  });

  test('settings label', () {
    expect(calendarSettingLabel(null), 'Ask each time');
    expect(calendarSettingLabel('apple'), 'Apple Calendar');
    expect(calendarSettingLabel('google'), 'Google Calendar');
  });
}
