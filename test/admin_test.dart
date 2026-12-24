import 'package:bethelprayerhouse/admin/admin_hub.dart';
import 'package:bethelprayerhouse/admin/admin_store.dart';
import 'package:bethelprayerhouse/admin/admins_admin.dart';
import 'package:bethelprayerhouse/admin/announcements_admin.dart';
import 'package:bethelprayerhouse/admin/church_details_admin.dart';
import 'package:bethelprayerhouse/admin/schedule_text.dart';
import 'package:bethelprayerhouse/admin/services_admin.dart';
import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/church_settings.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/home/schedule.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Church admin, part 1: schedule sentences, church details, services, announcements,
/// admins, history and Recently deleted.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => ChurchSettings.current = const ChurchSettings());

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  AppState admin() => AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Pastor', email: 'p@example.com'));
  Widget app(AppState state, Widget home) => AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: home));
  // The page's own list (text fields have scrollables of their own).
  Finder scrollable() => find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)).first;

  /// Scrolls until [f] is on screen (not just built), ready to tap.
  Future<void> reveal(WidgetTester tester, Finder f, {double delta = 200}) async {
    await tester.scrollUntilVisible(f, delta, scrollable: scrollable());
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
  }


  group('schedule sentence', () {
    test('weekly, with an end time, and monthly', () {
      expect(const ScheduleSpec(weekday: DateTime.wednesday, hour: 12).text, 'Every Wednesday · 12:00 PM');
      expect(const ScheduleSpec(weekday: DateTime.wednesday, hour: 12, endHour: 13, endMinute: 30).text, 'Every Wednesday · 12:00 PM – 1:30 PM');
      expect(const ScheduleSpec(repeat: Repeat.monthly, nth: 1, weekday: DateTime.friday, hour: 19, minute: 30).text,
          'First Friday of the month · 7:30 PM');
      expect(const ScheduleSpec(weekday: DateTime.monday, hour: 10, endHour: 10).endIsValid, isFalse);
      expect(const ScheduleSpec(weekday: DateTime.monday, hour: 10, endHour: 9).endsNextDay, isTrue, reason: 'earlier end: the next day');
    });

    test('reads back the sentences services already have', () {
      final s = ScheduleSpec.parse('Every Sunday · 3:00 PM')!;
      expect((s.repeat, s.weekday, s.hour, s.minute), (Repeat.weekly, DateTime.sunday, 15, 0));
      final m = ScheduleSpec.parse('Last Saturday of the month · 6:30 PM')!;
      expect((m.repeat, m.nth, m.weekday, m.hour, m.minute), (Repeat.monthly, -1, DateTime.saturday, 18, 30));
      expect(ScheduleSpec.parse('Whenever we can'), isNull);
    });

    test('Home understands every sentence the editor writes', () {
      final now = DateTime(2026, 12, 1, 9); // a Tuesday
      for (final s in [
        const ScheduleSpec(weekday: DateTime.wednesday, hour: 12),
        const ScheduleSpec(weekday: DateTime.wednesday, hour: 12, endHour: 13, endMinute: 30),
        const ScheduleSpec(repeat: Repeat.monthly, nth: 2, weekday: DateTime.friday, hour: 19),
      ]) {
        final next = nextOccurrence(s.text, now);
        expect(next, isNotNull, reason: s.text);
        expect((next!.start.weekday, next.start.hour), (s.weekday, s.hour), reason: s.text);
      }
    });
  });

  test('church details: missing or bad values keep the defaults', () {
    final c = ChurchSettings.fromMap({'name': '  ', 'sundayHour': 99, 'giveFunds': ['', 'Tithe', 3], 'phone': '(630) 555-0100'});
    expect(c.name, 'Bethel Prayer House');
    expect(c.sundayHour, 15);
    expect(c.giveFunds, ['Tithe']);
    expect(c.phone, '(630) 555-0100');
    expect(ChurchSettings.fromMap({'giveFunds': []}).giveFunds, const ChurchSettings().giveFunds);
  });

  test('Recently deleted puts things back, and the history records it all', () async {
    final s = MemoryAdminStore(seeds: {
      'services': () => [const AdminDoc('a', {'name': 'Bible Study'})],
    });
    await s.remove('services', 'a', summary: 'Deleted Bible Study');
    expect(await s.list('services'), isEmpty);
    final gone = await s.deleted();
    expect(gone.single.str('summary'), 'Deleted Bible Study');
    await s.restore(gone.single);
    expect((await s.get('services', 'a'))?.str('name'), 'Bible Study');
    expect(await s.deleted(), isEmpty);
    expect([for (final h in await s.history()) h.str('action')], ['restore', 'delete']);
  });

  testWidgets('the hub lists every admin area', (tester) async {
    phone(tester);
    await tester.pumpWidget(app(admin(), const AdminHubScreen()));
    await tester.pumpAndSettle();
    for (final t in ['Banners and events', 'Song books and albums', 'Services', 'Verse of the day', 'Trivia', 'Prayer wall', 'Announcements', 'Admins', 'Church details', 'History', 'Recently deleted']) {
      await reveal(tester, find.text(t), delta: 120);
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('services: pick a new day; the app writes the sentence and Home sees it', (tester) async {
    phone(tester);
    final state = admin();
    await tester.pumpWidget(app(state, const ServicesAdminScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sunday Worship Service'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sat'));
    await tester.pump();
    await reveal(tester, find.byKey(const ValueKey('schedule-preview')), delta: 200);
    expect(find.text('Every Saturday · 3:00 PM'), findsOneWidget);
    await reveal(tester, find.text('Save service'), delta: 200);
    await tester.tap(find.text('Save service'));
    await tester.pumpAndSettle();
    expect(find.text('Every Saturday · 3:00 PM'), findsOneWidget, reason: 'the list shows the new schedule');
    late List<ChurchService> services;
    await tester.runAsync(() async => services = await state.repo.services());
    expect(services.firstWhere((s) => s.name == 'Sunday Worship Service').schedule, 'Every Saturday · 3:00 PM');
    late List<AdminDoc> log;
    await tester.runAsync(() async => log = await state.repo.admin.history());
    expect(log.first.str('summary'), 'Changed Sunday Worship Service');
  });

  testWidgets('services: a phone meeting saves without a number; an online one without a link', (tester) async {
    phone(tester);
    final state = admin();
    await tester.pumpWidget(app(state, const ServiceEditScreen()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Sister’s Prayer Call');
    await reveal(tester, find.text('Phone call'), delta: 200);
    await tester.tap(find.text('Phone call'));
    await tester.pumpAndSettle();
    expect(find.text('Phone number to call (optional)'), findsOneWidget);
    await reveal(tester, find.text('Add service'), delta: 200);
    await tester.tap(find.text('Add service'));
    await tester.pumpAndSettle();
    late List<AdminDoc> all;
    await tester.runAsync(() async => all = await state.repo.admin.list('services'));
    final saved = all.firstWhere((d) => d.str('name') == 'Sister’s Prayer Call');
    expect(saved.str('where'), 'phone');
    expect(saved.str('joinUrl'), '');
  });

  testWidgets('church details: removing a Give fund reaches the Give screen', (tester) async {
    phone(tester);
    final state = admin();
    await tester.pumpWidget(app(state, const ChurchDetailsScreen()));
    await tester.pumpAndSettle();
    await reveal(tester, find.byKey(const ValueKey('remove-fund-Missions')), delta: 200);
    await tester.tap(find.byKey(const ValueKey('remove-fund-Missions')));
    await tester.pump();
    await reveal(tester, find.text('Save'), delta: 200);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(giftFunds, ['Tithe', 'Offering', 'Building fund']);
    expect(ChurchSettings.current.giveFunds, isNot(contains('Missions')));
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('church details: a link must start with https://', (tester) async {
    phone(tester);
    await tester.pumpWidget(app(admin(), const ChurchDetailsScreen()));
    await tester.pumpAndSettle();
    final facebook = find.descendant(of: find.byKey(const ValueKey('link-Facebook')), matching: find.byType(TextFormField));
    await reveal(tester, facebook, delta: 200);
    await tester.enterText(facebook, 'facebook.com/bethel');
    await tester.pump();
    expect(find.text('Start with https:// (copy it from the browser).'), findsOneWidget);
  });

  testWidgets('announcements: preview, confirm, then it is listed', (tester) async {
    phone(tester);
    final state = admin();
    await tester.pumpWidget(app(state, const AnnouncementsScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New announcement'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Church picnic moved to 3 PM');
    await tester.enterText(find.byType(TextFormField).at(1), 'Bring a dish to share!');
    await tester.pump();
    // The message box is taller now (up to 1,000 characters): scroll to the preview.
    await reveal(tester, find.byKey(const ValueKey('announcement-preview')), delta: 200);
    expect(find.descendant(of: find.byKey(const ValueKey('announcement-preview')), matching: find.text('Church picnic moved to 3 PM')), findsOneWidget);
    await reveal(tester, find.text('Send to everyone'), delta: 200);
    await tester.tap(find.text('Send to everyone'));
    await tester.pumpAndSettle();
    expect(find.text('Send to everyone now?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Send'));
    await tester.pumpAndSettle();
    expect(find.text('Church picnic moved to 3 PM'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('admins: add someone, then remove them', (tester) async {
    phone(tester);
    await tester.pumpWidget(app(admin(), const AdminsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('You'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'pastor@example.com');
    await tester.tap(find.text('Make admin'));
    await tester.pumpAndSettle();
    expect(find.text('pastor@example.com'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4)); // let the toast go
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove').last); // the demo also lists two elders
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Remove').last);
    await tester.pumpAndSettle();
    expect(find.text('pastor@example.com'), findsNothing);
    await tester.pump(const Duration(seconds: 4));
  });
}
