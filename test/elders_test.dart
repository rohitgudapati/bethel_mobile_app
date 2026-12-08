import 'package:bethelprayerhouse/admin/admin_store.dart';
import 'package:bethelprayerhouse/admin/admins_admin.dart';
import 'package:bethelprayerhouse/admin/prayer_admin.dart';
import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/church_settings.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/prayer/private_prayer.dart';
import 'package:bethelprayerhouse/screens/prayer_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Private prayer requests go only to the elders (wireframes E1–E3).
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
  MemoryAdminStore store(AppState s) => s.repo.admin as MemoryAdminStore;

  /// The demo answers after 350 ms on the test clock.
  Future<void> wait(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
  }

  test('elder names read naturally', () {
    expect(joinNames([]), '');
    expect(joinNames(['Pastor John']), 'Pastor John');
    expect(joinNames(['Pastor John', 'Samuel Raju']), 'Pastor John and Samuel Raju');
    expect(joinNames(['A', 'B', ' ', 'C']), 'A, B and C');
  });

  testWidgets('the form names the elders, and a private request reaches only them', (tester) async {
    phone(tester);
    final state = admin();
    await tester.pumpWidget(app(state, const PrayerRequestScreen()));
    await wait(tester);
    expect(find.text('WHO SEES IT'), findsOneWidget);
    expect(find.text('Prayer wall'), findsOneWidget);
    expect(find.text('The church sees it and can pray. First name only.'), findsOneWidget);
    expect(find.text('Private: only the elders'), findsOneWidget);
    expect(find.text('Pastor John and Samuel Raju. Not on the wall, not other admins.'), findsOneWidget);
    expect(find.text('Send prayer request'), findsOneWidget, reason: 'the wall is still the default');

    await tester.enterText(find.byType(TextField).first, 'Please pray for my marriage.');
    await tester.ensureVisible(find.text('Private: only the elders'));
    await tester.tap(find.text('Private: only the elders'));
    await tester.pump();
    expect(find.text('Send to the elders'), findsOneWidget);
    expect(find.text('Post as Pastor'), findsNothing, reason: 'the elders see who sent it');
    await tester.ensureVisible(find.text('Send to the elders'));
    await tester.tap(find.text('Send to the elders'));
    await wait(tester);
    expect(find.textContaining('Only the elders see it.'), findsOneWidget);

    // Not on the wall.
    late List<PrayerRequest> wall;
    await tester.runAsync(() async => wall = await state.repo.prayerWall());
    expect(wall.where((p) => p.request == 'Please pray for my marriage.'), isEmpty);
    // An admin who isn't an elder can't see it; an elder can.
    late List<PrivatePrayer> list;
    await tester.runAsync(() async => list = await state.repo.privatePrayers());
    expect(list, isEmpty);
    await store(state).setElder('me', true);
    await tester.runAsync(() async => list = await state.repo.privatePrayers());
    expect(list.map((p) => p.request), contains('Please pray for my marriage.'));
    expect(list.firstWhere((p) => p.request == 'Please pray for my marriage.').name, 'Pastor');
  });

  testWidgets('with no elders, private requests go to the church admins and the form says so', (tester) async {
    phone(tester);
    final state = admin();
    await store(state).setElder('pastor-john', false);
    await store(state).setElder('samuel-raju', false);
    await tester.pumpWidget(app(state, const PrayerRequestScreen()));
    await wait(tester);
    expect(find.text('Private: only the church admins'), findsOneWidget);
    expect(find.text('No elders are set yet, so the church admins read it. Not on the wall.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Pray for my health please.');
    await tester.ensureVisible(find.text('Private: only the church admins'));
    await tester.tap(find.text('Private: only the church admins'));
    await tester.pump();
    await tester.ensureVisible(find.text('Send to the church admins'));
    await tester.tap(find.text('Send to the church admins'));
    await wait(tester);
    expect(find.textContaining('Only the church admins see it.'), findsOneWidget);
    late List<PrivatePrayer> list;
    await tester.runAsync(() async => list = await state.repo.privatePrayers());
    expect(list.single.audience, PrivateAudience.admins);
  });

  testWidgets('the private list is only for elders', (tester) async {
    phone(tester);
    final state = admin();
    await tester.pumpWidget(app(state, const PrayerAdminScreen()));
    await wait(tester);
    expect(state.isAdmin, isTrue);
    expect(state.isElder, isFalse);
    expect(find.text('Private'), findsNothing);

    await store(state).setElder('me', true);
    await state.refreshAdmin();
    await tester.pumpAndSettle();
    expect(state.isElder, isTrue);
    await tester.tap(find.text('Private'));
    await wait(tester);
    expect(find.text('Private requests'), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline_rounded), findsWidgets);
    expect(find.text('Only elders see this list · Church admin › Prayer › Private'), findsOneWidget);
    expect(find.text('Mary Thomas'), findsOneWidget);
    // Call only when there is a number, and the number is shown too.
    expect(find.text('Call'), findsOneWidget);
    expect(find.text('+1 630 555 0142'), findsOneWidget);

    // "I prayed" is a toggle.
    expect(find.text('Family'), findsOneWidget);
    await tester.tap(find.text('I prayed').first);
    await tester.pumpAndSettle();
    expect(find.text('Family · 1 prayed'), findsOneWidget);
    late List<PrivatePrayer> list;
    await tester.runAsync(() async => list = await state.repo.privatePrayers());
    expect(list.firstWhere((p) => p.name == 'Mary Thomas').prayedByMe, isTrue);
    await tester.tap(find.text('I prayed').first);
    await tester.pumpAndSettle();
    expect(find.text('Family'), findsOneWidget);
  });

  testWidgets('Church admin › Admins: the Elder switch calls setElder', (tester) async {
    phone(tester);
    final state = admin();
    await tester.pumpWidget(app(state, const AdminsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Elders see private prayer requests and get a notification for each one. Other admins don’t.'), findsOneWidget);
    expect(find.text('Elder'), findsNWidgets(3), reason: 'you and the two demo elders');
    expect(tester.widget<Switch>(find.byType(Switch).at(0)).value, isFalse, reason: 'you are not an elder yet');
    expect(tester.widget<Switch>(find.byType(Switch).at(1)).value, isTrue);

    await tester.tap(find.byType(Switch).at(0));
    await tester.pumpAndSettle();
    expect(store(state).isElder('me'), isTrue);
    expect(state.isElder, isTrue, reason: 'your own switch takes effect straight away');
    expect(find.text('You are now an elder.'), findsOneWidget);
    expect(tester.widget<Switch>(find.byType(Switch).at(0)).value, isTrue);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    // The last elder can be removed.
    await tester.tap(find.byType(Switch).at(1));
    await tester.pumpAndSettle();
    expect(store(state).isElder('pastor-john'), isFalse);
    expect(find.text('Pastor John is no longer an elder.'), findsOneWidget);
    final history = await store(state).history();
    expect(history.first.str('summary'), 'Pastor John is no longer an elder');
    await tester.pump(const Duration(seconds: 4));
  });
}
