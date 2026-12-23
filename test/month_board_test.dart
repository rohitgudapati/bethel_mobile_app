import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/clock.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/home/champion_card.dart';
import 'package:bethelprayerhouse/home/home_order.dart';
import 'package:bethelprayerhouse/home/trivia.dart';
import 'package:bethelprayerhouse/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the champion opens Home on the 1st, unless something is happening now', () {
    final quiet = orderHome(HomeSignals(now: DateTime(2027, 1, 1, 9), champion: true));
    expect(quiet.indexOf(HomeSection.champion), lessThan(quiet.indexOf(HomeSection.verse)));
    final live = orderHome(HomeSignals(now: DateTime(2027, 1, 1, 9), champion: true, live: true));
    expect(live.indexOf(HomeSection.champion), greaterThan(live.indexOf(HomeSection.verse)));
    expect(orderHome(HomeSignals(now: DateTime(2027, 1, 3, 9))).contains(HomeSection.champion), isFalse);
  });

  test('champion initials', () {
    expect(const Champion(month: '2026-12', monthName: 'December', name: 'Anil Kumar', points: 455).initials, 'AK');
    expect(const Champion(month: '2026-12', monthName: 'December', name: 'Esther', points: 1).initials, 'E');
  });

  testWidgets('Home on Jan 1 shows December’s champion', (tester) async {
    setTestNow(DateTime(2027, 1, 1, 9));
    addTearDown(() => setTestNow(null));
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final state = AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Sam Lee', email: 'sam@example.com'));
    await tester.pumpWidget(BethelApp(state: state));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.byType(ChampionCard), findsOneWidget);
    expect(find.text('CHAMPION OF DECEMBER'), findsOneWidget);
    expect(find.text('455 points · 29 days played'), findsOneWidget);
  });

  testWidgets('Leaderboard: This week, the month, All time', (tester) async {
    setTestNow(DateTime(2026, 12, 24, 9));
    addTearDown(() => setTestNow(null));
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final state = AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Sam Lee', email: 'sam@example.com'));
    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: const LeaderboardScreen())));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Starts over every Monday'), findsOneWidget);
    await tester.tap(find.text('December'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.textContaining('Month ends Dec 31 at midnight'), findsOneWidget);
    expect(find.text('Anil Kumar'), findsOneWidget);
    await tester.tap(find.text('All time'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Every point since the monthly board began'), findsOneWidget);
  });
}
