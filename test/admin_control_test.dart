import 'dart:io';

import 'package:bethelprayerhouse/admin/admin_hub.dart';
import 'package:bethelprayerhouse/admin/admin_store.dart';
import 'package:bethelprayerhouse/admin/app_control_admin.dart';
import 'package:bethelprayerhouse/admin/schedule_text.dart';
import 'package:bethelprayerhouse/admin/notify_phones.dart';
import 'package:bethelprayerhouse/admin/services_admin.dart';
import 'package:bethelprayerhouse/home/meetings.dart';
import 'package:bethelprayerhouse/screens/events_screen.dart';
import 'package:bethelprayerhouse/app/clock.dart';
import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/church_settings.dart';
import 'package:bethelprayerhouse/app/config.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/home/home_layout.dart';
import 'package:bethelprayerhouse/home/home_order.dart';
import 'package:bethelprayerhouse/home/schedule.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Church admin control (wireframes AD1–AD5, AE1, AE2, AE4): repeats with skips and moves,
/// per-service reminders, the notification centre, Home layout and feature switches.
void main() {
  build20Tests();
  calendarTests();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() {
    ChurchSettings.current = const ChurchSettings();
    scheduleRules.clear();
  });

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  AppState admin() => AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Pastor', email: 'p@example.com'));
  Widget app(AppState state, Widget home) => AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: home));
  Finder scrollable() => find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)).first;
  /// Lets the demo repository's short waits finish (they run on real and fake time).
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> reveal(WidgetTester tester, Finder f) async {
    await tester.scrollUntilVisible(f, 200, scrollable: scrollable());
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
  }

  group('repeat rules', () {
    test('every 2 weeks follows its start date; a skipped date is passed over, a moved one counts on its new day', () {
      final rule = ScheduleRule(
        kind: 'biweekly',
        weekday: DateTime.saturday,
        start: DateTime(2027, 1, 2),
        hour: 18,
        skips: const {'2027-01-16'},
        moves: const {'2027-02-13': '2027-02-14'},
      );
      final dates = rule.upcoming(DateTime(2026, 12, 20), count: 5);
      expect([for (final d in dates) ScheduleRule.key(d.$2)], ['2027-01-02', '2027-01-16', '2027-01-30', '2027-02-13', '2027-02-27'],
          reason: 'nothing before the first date, then every 14 days');
      expect(dates[1].$3, isTrue, reason: 'skipped');
      expect(ScheduleRule.key(dates[3].$1), '2027-02-14', reason: 'moved');

      expect(rule.next(DateTime(2027, 1, 3), Duration.zero)!.start, DateTime(2027, 1, 30, 18), reason: 'Jan 16 is skipped');
      expect(rule.next(DateTime(2027, 2, 1), Duration.zero)!.start, DateTime(2027, 2, 14, 18), reason: 'moved to Sunday');
    });

    test('monthly: the 2nd Saturday, the last Saturday, and day 31 (months without it are skipped)', () {
      const second = ScheduleRule(kind: 'monthly', weekday: DateTime.saturday, nth: 2, hour: 11);
      expect(second.next(DateTime(2027, 1, 1), Duration.zero)!.start, DateTime(2027, 1, 9, 11));
      const last = ScheduleRule(kind: 'monthly', weekday: DateTime.saturday, nth: -1, hour: 11);
      expect(last.next(DateTime(2027, 1, 1), Duration.zero)!.start, DateTime(2027, 1, 30, 11));
      const day31 = ScheduleRule(kind: 'monthlyDay', dayOfMonth: 31, hour: 11);
      expect(day31.next(DateTime(2027, 2, 1), Duration.zero)!.start, DateTime(2027, 3, 31, 11), reason: 'February has no 31st');
    });

    test('Home reads a saved rule by its sentence: "every other" needs one, and a skip wins over the sentence', () {
      const spec = ScheduleSpec(repeat: Repeat.biweekly, weekday: DateTime.saturday, hour: 18);
      expect(spec.copyWith(start: DateTime(2027, 1, 2)).text, 'Every other Saturday · 6:00 PM');
      expect(nextOccurrence('Every other Saturday · 6:00 PM', DateTime(2027, 1, 3)), isNull, reason: 'no rule: the week can’t be known');

      final saved = spec.copyWith(start: DateTime(2027, 1, 2), skips: {'2027-01-16'}).toMap();
      final read = ScheduleSpec.from(saved)!;
      expect(read.repeat, Repeat.biweekly);
      expect(read.skips, {'2027-01-16'});
      scheduleRules['Every other Saturday · 6:00 PM'] = ScheduleRule.fromMap(saved['rule'])!;
      expect(nextOccurrence('Every other Saturday · 6:00 PM', DateTime(2027, 1, 3), grace: Duration.zero)!.start, DateTime(2027, 1, 30, 18));
    });

    test('once: a dated sentence older apps can’t read as weekly; next day; over after it ends', () {
      final spec = ScheduleSpec(repeat: Repeat.once, onDate: DateTime(2026, 12, 31), hour: 22, endHour: 0, endMinute: 30);
      expect(spec.text, 'Dec 31, 2026 · 10:00 PM – 12:30 AM (next day)');
      expect(spec.endsNextDay, isTrue);
      expect(spec.endIsValid, isTrue);
      expect(ScheduleSpec(repeat: Repeat.once, onDate: DateTime(2026, 12, 31), hour: 22, endHour: 22).endIsValid, isFalse);
      expect(nextOccurrence(spec.text, DateTime(2026, 12, 1)), isNull, reason: 'no rule (an older app): no next date at all');

      final saved = spec.toMap();
      expect(saved['weekday'], DateTime.thursday);
      expect(saved['onDate'], '2026-12-31');
      final read = ScheduleSpec.from(saved)!;
      expect(read.repeat, Repeat.once);
      expect(read.date, DateTime(2026, 12, 31));
      expect(saved['rule'], isNull, reason: 'build 18 reads an unknown rule as weekly');
      final rule = ScheduleRule.fromMap(saved['onceRule'])!;
      expect(rule.next(DateTime(2026, 12, 24), Duration.zero)!.start, DateTime(2026, 12, 31, 22));
      expect(rule.isOver(DateTime(2026, 12, 31, 23)), isFalse, reason: 'happening now');
      expect(rule.isOver(DateTime(2027, 1, 1, 2)), isTrue);
    });

    test('moves are saved as a list, so taking one out really takes it out', () {
      final m = ScheduleSpec(weekday: DateTime.sunday, hour: 15, moves: const {'2027-01-03': '2027-01-04'}).toMap();
      expect(m['moves'], ['2027-01-03>2027-01-04']);
      expect(ScheduleSpec.from(m)!.moves, {'2027-01-03': '2027-01-04'});
      expect(const ScheduleSpec(repeat: Repeat.monthly, byDayOfMonth: true, dayOfMonth: 14, hour: 11).text, 'Day 14 of each month · 11:00 AM');
    });
  });

  test('reminders: each kind at its time, 30 minutes before by default', () {
    final start = DateTime(2027, 1, 9, 18);
    const plain = ChurchService(id: 1, name: 'Youth meeting', description: '', image: '');
    expect(AppState.serviceReminders(plain, start).single.when, DateTime(2027, 1, 9, 17, 30));
    const all = ChurchService(id: 1, name: 'Youth meeting', description: '', image: '', reminders: ['dayBefore', 'twoHours', 'start']);
    final r = AppState.serviceReminders(all, start);
    expect([for (final x in r) x.when], [DateTime(2027, 1, 8, 18), DateTime(2027, 1, 9, 16), start]);
    expect(r.first.body, 'Youth meeting tomorrow, 6:00 PM at Bethel. See you there!');
    expect(ChurchService.readReminders(['start', 'nonsense', 'dayBefore']), ['dayBefore', 'start']);
    expect(ChurchService.readReminders(null), ['30min']);
  });

  group('Home layout', () {
    const day = [
      HomeSection.live,
      HomeSection.verse,
      HomeSection.todaysSongs,
      HomeSection.nextUp,
      HomeSection.trivia,
      HomeSection.thisWeek,
      HomeSection.playlists,
      HomeSection.needPrayer,
      HomeSection.leaderboard,
    ];

    test('the admin’s order moves the tiles from the verse down; what is live stays on top', () {
      final out = applyHomeLayout(day, order: ['thisWeek', 'trivia', 'verse']);
      expect(out.first, HomeSection.live);
      expect(out.sublist(1, 4), [HomeSection.thisWeek, HomeSection.trivia, HomeSection.verse]);
      expect(out.toSet(), day.toSet(), reason: 'nothing lost');
    });

    test('hidden tiles and switched-off features leave Home', () {
      final out = applyHomeLayout(day, hidden: {'videos'}, featuresOff: {'trivia', 'prayerWall'});
      expect(out, [HomeSection.live, HomeSection.verse, HomeSection.todaysSongs, HomeSection.nextUp, HomeSection.thisWeek]);
      expect(applyHomeLayout(day), day, reason: 'no layout: Home’s own order');
    });
  });

  test('versions: older than the lowest version asks for an update', () {
    expect(versionBelow('2.1.0', ''), isFalse);
    expect(versionBelow('2.1.0', '2.1'), isFalse);
    expect(versionBelow('2.1.0', '2.1.1'), isTrue);
    expect(versionBelow('2.1.0', '2.0.9'), isFalse);
    expect(versionBelow('2.10.0', '2.9'), isFalse);
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(RegExp(r'^version:\s*([\d.]+)\+', multiLine: true).firstMatch(pubspec)!.group(1), appVersion,
        reason: 'config.dart’s appVersion follows pubspec.yaml');
  });

  testWidgets('the hub has the App rows', (tester) async {
    phone(tester);
    await tester.pumpWidget(app(admin(), const AdminHubScreen()));
    await tester.pumpAndSettle();
    for (final t in ['Home layout', 'Notifications', 'Features']) {
      await reveal(tester, find.text(t));
      expect(find.text(t), findsOneWidget, reason: t);
    }
  });

  testWidgets('services: every 2 weeks, skip a date, 2-hour reminder; saved with its rule', (tester) async {
    phone(tester);
    final state = admin();
    await tester.pumpWidget(app(state, const ServicesAdminScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sunday Worship Service'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2 weeks'));
    await tester.pumpAndSettle();
    expect(find.text('Starting'), findsOneWidget);

    final first = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('date-')).first;
    final key = ((tester.widget(first).key as ValueKey<String>).value).substring(5);
    await reveal(tester, first);
    await tester.tap(first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip this date'));
    await tester.pumpAndSettle();
    expect(find.text('Skipped'), findsOneWidget);

    await reveal(tester, find.text('30 minutes before'));
    await tester.tap(find.text('30 minutes before'));
    await tester.pumpAndSettle();
    expect(find.textContaining('In 2 hours.'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('reminder-twoHours')));
    await tester.pump();
    expect(find.textContaining('In 2 hours.'), findsOneWidget, reason: 'the preview shows the earliest one');
    await tester.tap(find.byKey(const ValueKey('reminder-30min')));
    await tester.pump();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('2 hours before'), findsOneWidget);

    await reveal(tester, find.text('Save service'));
    await tester.tap(find.text('Save service'));
    await settle(tester);
    late List<AdminDoc> all;
    await tester.runAsync(() async => all = await state.repo.admin.list('services'));
    final saved = all.firstWhere((d) => d.str('name') == 'Sunday Worship Service');
    expect(saved.str('repeat'), 'biweekly');
    expect(saved.strings('skips'), [key]);
    expect(saved.strings('reminders'), ['twoHours']);
    expect((saved.data['rule'] as Map)['kind'], 'biweekly');

    late List<ChurchService> services;
    await tester.runAsync(() async => services = await state.repo.services());
    final s = services.firstWhere((s) => s.name == 'Sunday Worship Service');
    expect(s.reminders, ['twoHours']);
    expect(scheduleRules[s.schedule]?.skips, {key}, reason: 'Home follows the skip');
  });

  testWidgets('services: Once asks for a date instead of a day, and has no next dates', (tester) async {
    phone(tester);
    await tester.pumpWidget(app(admin(), const ServiceEditScreen()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Watch Night Service');
    await tester.tap(find.text('Once'));
    await tester.pumpAndSettle();
    expect(find.text('Choose a date'), findsOneWidget);
    expect(find.text('Sun'), findsNothing, reason: 'no day choice: the date says it');
    expect(find.textContaining('leaves by itself'), findsOneWidget);
    await reveal(tester, find.text('Add service'));
    await tester.tap(find.text('Add service'));
    await tester.pump();
    expect(find.text('Choose the date.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('Home layout: hide a tile and move one up, then publish', (tester) async {
    phone(tester);
    final state = admin();
    await tester.pumpWidget(app(state, const HomeLayoutScreen()));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('eye-videos')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('eye-videos')));
    await tester.pump();
    expect(find.text('Hidden on Home'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Move This week up'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Move This week up'));
    await tester.pump();
    await reveal(tester, find.text('Publish'));
    await tester.tap(find.text('Publish'));
    await settle(tester);
    expect(ChurchSettings.current.homeHidden, {'videos'});
    final order = ChurchSettings.current.homeOrder;
    expect(order.indexOf('thisWeek'), lessThan(order.indexOf('trivia')));
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('Features: turn the gallery off, a maintenance line; a newer version than this app is refused', (tester) async {
    phone(tester);
    final state = admin();
    await tester.pumpWidget(app(state, const FeaturesScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('feature-gallery')));
    await tester.pump();
    final fields = find.byType(TextFormField);
    await tester.dragUntilVisible(find.text('Save'), scrollable(), const Offset(0, -200));
    await tester.ensureVisible(fields.first);
    await tester.pumpAndSettle();
    await tester.enterText(fields.first, '2.0.0');
    await tester.enterText(fields.last, 'Giving is paused until 3 PM.');
    await reveal(tester, find.text('Save'));
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(ChurchSettings.current.featureOn('gallery'), isFalse);
    expect(ChurchSettings.current.featureOn('trivia'), isTrue);
    expect(ChurchSettings.current.minVersion, '2.0.0');
    expect(ChurchSettings.current.maintenance, 'Giving is paused until 3 PM.');
    expect(state.updateNeeded.value, isFalse);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle(); // the "Saved" note goes away

    await tester.enterText(fields.first, '9.0.0');
    await reveal(tester, find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.textContaining('Update this phone first'), findsOneWidget);
    expect(ChurchSettings.current.minVersion, '2.0.0', reason: 'not saved');
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('Notifications: the daily pushes, quiet hours and last week', (tester) async {
    phone(tester);
    final state = admin();
    await tester.pumpWidget(app(state, const NotificationCentreScreen()));
    await settle(tester);
    expect(find.text('Verse of the day'), findsOneWidget);
    expect(find.text('No pushes 9 PM – 7 AM'), findsOneWidget);
    expect(find.text('pushes sent'), findsOneWidget);
    expect(find.text('24'), findsOneWidget, reason: '3+4+3+4+3+4+3 in the demo');
    await tester.tap(find.byKey(const ValueKey('push-trivia')));
    await settle(tester);
    expect(ChurchSettings.current.pushesOff, {'trivia'});
  });

  test('church details never reset the other screens’ fields', () {
    final m = const ChurchSettings(featuresOff: {'gallery'}).toMap()..removeWhere((k, _) => ChurchSettings.otherScreensKeys.contains(k));
    expect(m.containsKey('features'), isFalse);
    expect(ChurchSettings.fromMap(const ChurchSettings(featuresOff: {'gallery'}, homeHidden: {'videos'}).toMap()).featuresOff, {'gallery'});
  });
}

void build20Tests() {
  test('Instead of, explicit: a monthly meeting replaces only what was ticked', () {
    const weekly = ChurchService(id: 1, name: 'Church Prayer Meeting', description: '', image: '', schedule: 'Every Friday · 7:30 PM');
    const youth = ChurchService(id: 2, name: 'Youth Prayer', description: '', image: '', schedule: 'Every Friday · 6:00 PM');
    const monthly = ChurchService(id: 3, name: 'All Night Prayer', description: '', image: '', schedule: 'First Friday of the month · 10:00 PM', insteadOf: ['Church Prayer Meeting']);
    final firstFriday = DateTime(2027, 1, 1);
    expect(replacementOn(weekly, firstFriday, [weekly, youth, monthly], const [])?.service.name, 'All Night Prayer');
    expect(replacementOn(youth, firstFriday, [weekly, youth, monthly], const []), isNull, reason: 'not ticked: no guessing');
    const nothing = ChurchService(id: 3, name: 'All Night Prayer', description: '', image: '', schedule: 'First Friday of the month · 10:00 PM', insteadOf: []);
    expect(replacementOn(weekly, firstFriday, [weekly, nothing], const []), isNull, reason: 'saved with nothing ticked');
    const legacy = ChurchService(id: 3, name: 'All Night Prayer', description: '', image: '', schedule: 'First Friday of the month · 10:00 PM');
    expect(replacementOn(weekly, firstFriday, [weekly, legacy], const [])?.service.name, 'All Night Prayer', reason: 'saved before build 19: as before');
  });

  test('Home layout hides the birthday, champion and year cards; Features turn off polls and the year', () {
    const sections = [HomeSection.birthday, HomeSection.champion, HomeSection.yearRecap, HomeSection.verse, HomeSection.poll];
    expect(applyHomeLayout(sections, hidden: {'birthday', 'champion', 'yearRecap'}), [HomeSection.verse, HomeSection.poll]);
    expect(applyHomeLayout(sections, featuresOff: {'polls', 'yearRecap'}), [HomeSection.birthday, HomeSection.champion, HomeSection.verse]);
  });

  test('Notify phones: the saved choice and what is sent with the item', () {
    expect(PushChoice.from({'notify': true}).appears, isTrue, reason: 'older banners: when it shows and the evening before');
    expect(PushChoice.from({'notify': false}).to, 'none');
    final c = PushChoice.from({'push': {'to': 'bethel', 'now': true}});
    expect(c.to, 'bethel');
    expect(c.sends, isTrue);
    expect(c.scheduled, isFalse);
    expect(c.fields()['notify'], isFalse, reason: 'nothing for the hourly check');
    expect(c.fields(sendAgain: true)['notices'], {'now': false});
  });
}

void calendarTests() {
  testWidgets('Calendar: services and events by day, nothing twice', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    setTestNow(DateTime(2026, 12, 24, 10));
    addTearDown(() => setTestNow(null));
    final state = AppState(repository: MockRepository());
    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: const EventsScreen())));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Calendar'), findsOneWidget);
    expect(find.textContaining('TOMORROW'), findsOneWidget);
    expect(find.descendant(of: find.byType(EventRow), matching: find.text('Church Prayer Meeting')), findsNothing, reason: 'the service, not also an event of the same name');
    expect(find.text('Church Prayer Meeting'), findsWidgets);
    expect(find.text('Christmas Service'), findsOneWidget);
  });
}
