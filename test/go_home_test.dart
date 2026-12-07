import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/clock.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/main.dart';
import 'package:bethelprayerhouse/widgets/bethel_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Widget page(String title) => Scaffold(appBar: BethelAppBar(title: Text(title)), body: Center(child: Text('$title body')));

  Future<void> open(WidgetTester tester, String title) async {
    tester.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute(builder: (_) => page(title)));
    await tester.pumpAndSettle();
  }

  Future<void> start(WidgetTester tester) async {
    // A plain Thursday morning, so Home opens with the verse on screen (the demo's Special
    // Meetings banner, Dec 5–8, goes above it and failed this test on those days).
    setTestNow(DateTime(2026, 12, 3, 12));
    addTearDown(() => setTestNow(null));
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final state = AppState(repository: MockRepository())..continueAsGuest();
    await tester.pumpWidget(BethelApp(state: state));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('More').last);
    await tester.pumpAndSettle();
  }

  testWidgets('Home button shows three screens deep and closes every screen', (tester) async {
    await start(tester);
    await open(tester, 'Church admin');
    await open(tester, 'Song books');
    expect(find.byKey(const ValueKey('go-home')), findsNothing, reason: 'two deep: back is enough');
    await open(tester, 'Special Meetings 2026');
    expect(find.byKey(const ValueKey('go-home')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('go-home')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Special Meetings 2026 body'), findsNothing);
    expect(find.text('Church admin body'), findsNothing);
    expect(find.text('Verse of the day'), findsOneWidget, reason: 'on the Home tab');
  });

  testWidgets('holding back lists the screens on the way, and a form asks before leaving', (tester) async {
    await start(tester);
    await open(tester, 'Church admin');
    await open(tester, 'Song books');
    await open(tester, 'Edit song');
    await tester.longPress(find.byKey(const ValueKey('trail-back')));
    await tester.pumpAndSettle();
    expect(find.text('Go back to'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Song books'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Church admin'), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, 'Church admin'));
    await tester.pumpAndSettle();
    expect(find.text('Leave without saving?'), findsOneWidget);
    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();
    expect(find.text('Church admin body'), findsOneWidget);
    expect(find.text('Edit song body'), findsNothing);
    expect(find.text('Song books body'), findsNothing);
  });
}
