import 'package:bethelprayerhouse/admin/admin_hub.dart';
import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/clock.dart';
import 'package:bethelprayerhouse/app/local_store.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/give/give_screen.dart';
import 'package:bethelprayerhouse/main.dart';
import 'package:bethelprayerhouse/screens/appearance_screen.dart';
import 'package:bethelprayerhouse/screens/church_screens.dart';
import 'package:bethelprayerhouse/screens/events_screen.dart';
import 'package:bethelprayerhouse/screens/gallery_screen.dart';
import 'package:bethelprayerhouse/screens/notifications_screen.dart';
import 'package:bethelprayerhouse/screens/profile_screen.dart';
import 'package:bethelprayerhouse/screens/you_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Text size and bold (Appearance), and every main screen at the largest size with bold on:
/// nothing may overflow or be cut off.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => setTestNow(null));

  /// Layout errors seen while a check runs, in full (which widget, which file and line).
  final reports = <String>[];

  /// Collects layout errors instead of stopping at the first one.
  FlutterExceptionHandler? before;
  void watchErrors() {
    before = FlutterError.onError;
    FlutterError.onError = (d) => reports.add(d.toString());
  }

  void noOverflow(WidgetTester tester, String where) {
    if (reports.isEmpty) return;
    final all = reports.join('\n\n');
    reports.clear();
    FlutterError.onError = before;
    fail('$where\n$all');
  }

  void done() => FlutterError.onError = before;

  /// Lets the screen load without waiting for endless animations (a spinner) to stop.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  AppState member() => AppState(repository: MockRepository())
    ..signInAs(const UserProfile(name: 'Samuel Raju', email: 's@example.com'))
    ..dismissTextSizeTip();

  testWidgets('Appearance: Largest and Bold change the whole app, and are remembered', (tester) async {
    phone(tester);
    final state = AppState(repository: MockRepository());
    await state.restore(await LocalStore.open());
    state
      ..signInAs(const UserProfile(name: 'Samuel Raju', email: 's@example.com'))
      ..dismissTextSizeTip();
    await tester.pumpWidget(BethelApp(state: state));
    await tester.pumpAndSettle();
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(MaterialPageRoute(builder: (_) => const AppearanceScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Largest'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('bold-text')));
    await tester.pumpAndSettle();
    expect(state.textSize, 1.5);
    expect(state.boldText, isTrue);
    final ctx = tester.element(find.text('Psalm 23:1'));
    expect(MediaQuery.textScalerOf(ctx).scale(10), closeTo(15, 0.01));
    expect(MediaQuery.boldTextOf(ctx), isTrue);
    expect(tester.takeException(), isNull);

    // A fresh start (the member is still signed in) reads them back.
    final again = AppState(repository: _StillSignedIn());
    await again.restore(await LocalStore.open());
    expect(again.textSize, 1.5);
    expect(again.boldText, isTrue);
  });

  testWidgets('Home offers bigger text once', (tester) async {
    phone(tester);
    final state = AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Samuel Raju', email: 's@example.com'));
    await tester.pumpWidget(BethelApp(state: state));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Need bigger text?'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('Need bigger text?'), findsOneWidget);
    await tester.ensureVisible(find.text('No thanks'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No thanks'));
    await tester.pumpAndSettle();
    expect(find.text('Need bigger text?', skipOffstage: false), findsNothing);
    expect(state.askedTextSize, isTrue);
  });

  for (final tab in ['Home', 'Songs', 'Watch', 'Bible', 'More']) {
    testWidgets('$tab at Largest + Bold: nothing overflows', (tester) async {
      phone(tester);
      setTestNow(DateTime(2026, 12, 2, 9));
      final state = member()
        ..setTextSize(1.5)
        ..setBoldText(true);
      watchErrors();
      await tester.pumpWidget(BethelApp(state: state));
      await settle(tester);
      await tester.tap(find.text(tab).last);
      await settle(tester);
      noOverflow(tester, 'first screen');
      // Down the whole screen.
      final list = find.byType(Scrollable);
      if (list.evaluate().isNotEmpty) {
        for (var i = 0; i < 8; i++) {
          await tester.drag(list.first, const Offset(0, -500), warnIfMissed: false);
          await settle(tester);
          noOverflow(tester, 'after scrolling $i');
        }
      }
      done();
    });
  }

  final screens = <String, Widget Function()>{
    'Appearance': () => const AppearanceScreen(),
    'You': () => const YouScreen(),
    'Edit profile': () => const EditProfileScreen(),
    'Give': () => const GiveScreen(),
    'My giving': () => const MyGivingScreen(),
    'Events': () => const EventsScreen(),
    'Services': () => const ServicesScreen(),
    'Photo gallery': () => const GalleryScreen(),
    'Notifications': () => NotificationsScreen(items: const [], onOpen: (_) {}),
    'Church admin': () => const AdminHubScreen(),
  };
  screens.forEach((name, build) {
    testWidgets('$name at Largest + Bold: nothing overflows', (tester) async {
      phone(tester);
      setTestNow(DateTime(2026, 12, 2, 9));
      final state = member()
        ..setTextSize(1.5)
        ..setBoldText(true);
      watchErrors();
      await tester.pumpWidget(BethelApp(state: state));
      await settle(tester);
      tester.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute(builder: (_) => build()));
      await settle(tester);
      noOverflow(tester, 'first screen');
      final list = find.byType(Scrollable);
      if (list.evaluate().isNotEmpty) {
        for (var i = 0; i < 5; i++) {
          await tester.drag(list.first, const Offset(0, -500), warnIfMissed: false);
          await settle(tester);
          noOverflow(tester, 'after scrolling $i');
        }
      }
      done();
    });
  });
}

/// The sign-in service still has Samuel signed in from last time.
class _StillSignedIn extends MockRepository {
  @override
  Future<UserProfile?> currentUser() async => const UserProfile(name: 'Samuel Raju', email: 's@example.com');
}
