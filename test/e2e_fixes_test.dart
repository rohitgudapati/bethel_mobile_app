import 'package:bethelprayerhouse/admin/admins_admin.dart';
import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/clock.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/home/home_order.dart';
import 'package:bethelprayerhouse/screens/notes_screen.dart';
import 'package:bethelprayerhouse/screens/prayer_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Fixes from the end-to-end test report (Dec 1, 2026).
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => setTestNow(null));

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  Widget app(AppState state, Widget home) => AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: home));
  AppState member() => AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Samuel Raju', email: 's@example.com'));

  testWidgets('a request with a phone number says it waits for a check, not that it is on the wall', (tester) async {
    phone(tester);
    await tester.pumpWidget(app(member(), const PrayerRequestScreen()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Please pray, call me at 630-555-1212');
    await tester.ensureVisible(find.text('Send prayer request'));
    await tester.tap(find.text('Send prayer request'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.textContaining('after a quick check'), findsOneWidget);
    expect(find.textContaining('It’s on the wall as'), findsNothing);
  });

  testWidgets('guests see a sign-in page for notes and the prayer wall', (tester) async {
    phone(tester);
    final guest = AppState(repository: MockRepository())..continueAsGuest();
    await tester.pumpWidget(app(guest, const NotesScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Sign in to keep notes'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    await tester.pumpWidget(app(guest, const PrayerWallScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Sign in to see the prayer wall'), findsOneWidget);
  });

  test('guests never get the leaderboard or last week’s winners on Home', () {
    for (final day in [DateTime(2026, 12, 1, 10), DateTime(2026, 12, 6, 10), DateTime(2026, 12, 7, 10)]) {
      final order = orderHome(HomeSignals(now: day, guest: true, triviaTotal: 5));
      expect(order, isNot(contains(HomeSection.leaderboard)), reason: '$day');
      expect(order, isNot(contains(HomeSection.lastWeekWinners)), reason: '$day');
    }
  });

  testWidgets('after Make admin, the emptied field shows no error', (tester) async {
    phone(tester);
    await tester.pumpWidget(app(member(), const AdminsScreen()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '+91 98765 43210');
    await tester.tap(find.text('Make admin'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Enter their email or phone number.'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  test('admin phone numbers: any country with its code', () {
    // Reaches the validator through the screen's public behaviour in the widget test above;
    // here the rules on their own.
    expect(adminContactProblem('+61 412 345 678'), isNull);
    expect(adminContactProblem('6305550123'), isNull);
    expect(adminContactProblem('98765 43210 1'), isNotNull);
    expect(adminContactProblem('pastor@example.com'), isNull);
  });

  testWidgets('demo: a song an admin adds shows for members, and a deleted banner can be put back', (tester) async {
    final repo = MockRepository();
    late List<Song> before, after;
    await tester.runAsync(() async {
      before = await repo.songsForAlbum(10);
      await repo.admin.save('songs', 'songs-of-zion-900', {'bookId': 'songs-of-zion', 'number': 900, 'title': 'Zebra test', 'lyrics': {'English': 'Line'}},
          summary: 'Added Zebra test');
      after = await repo.songsForAlbum(10);
    });
    expect(after.length, before.length + 1);
    expect(after.any((s) => s.title == 'Zebra test'), isTrue);

    setTestNow(DateTime(2026, 12, 6, 10));
    late List<ChurchEvent> events;
    await tester.runAsync(() async {
      await repo.deleteEvent('special-meetings-2026');
      events = await repo.events();
    });
    expect(events.any((e) => e.docId == 'special-meetings-2026'), isFalse);
    await tester.runAsync(() async {
      final deleted = await repo.admin.deleted();
      expect(deleted.any((d) => d.str('summary').contains('Special Meetings 2026')), isTrue);
      await repo.admin.restore(deleted.first);
      events = await repo.events();
      final history = await repo.admin.history();
      expect(history.any((h) => h.str('summary').contains('Deleted the banner')), isTrue);
    });
    expect(events.any((e) => e.docId == 'special-meetings-2026'), isTrue);
  });

  testWidgets('demo: a sent announcement shows in members’ notifications', (tester) async {
    final repo = MockRepository();
    late List<NotificationItem> list;
    await tester.runAsync(() async {
      await repo.admin.save('announcements', '', {'title': 'Choir moved', 'body': '6 PM Saturday', 'route': 'home', 'createdAt': DateTime.now(), 'status': 'queued'},
          summary: 'Sent');
      list = await repo.notifications();
    });
    expect(list.first.title, 'Choir moved');
    expect(list.any((n) => n.title.contains('prayed for your request')), isFalse, reason: 'nothing personal for guests');
  });
}
