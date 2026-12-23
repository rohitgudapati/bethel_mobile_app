import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/clock.dart';
import 'package:bethelprayerhouse/app/resume_home.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/home/continue_card.dart';
import 'package:bethelprayerhouse/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('ContinuePlace', () {
    final at = DateTime(2026, 12, 28, 18);

    test('Bible: title, round trip, a day on Home', () {
      final p = ContinuePlace.bible(book: 42, chapter: 3, at: at);
      expect(p.title, 'Continue reading John 3');
      expect(p.subtitle(at.add(const Duration(hours: 2))), 'You were reading · 2 hours ago');
      final back = ContinuePlace.fromMap(p.toMap())!;
      expect((back.book, back.chapter, back.isBible), (42, 3, true));
      expect(p.fresh(at.add(const Duration(hours: 23))), isTrue);
      expect(p.fresh(at.add(const Duration(hours: 24))), isFalse);
    });

    test('Song: title and round trip', () {
      final p = ContinuePlace.song(song: const SetlistSong(songId: 7, albumId: 2, number: 47, title: 'Aadhaaram'), at: at);
      expect(p.title, 'Back to Song 47');
      final back = ContinuePlace.fromMap(p.toMap())!;
      expect(back.song!.songId, 7);
      expect(back.isBible, isFalse);
    });

    test('bad data reads as nothing', () {
      expect(ContinuePlace.fromMap(null), isNull);
      expect(ContinuePlace.fromMap({'book': 99, 'chapter': 1, 'at': 1}), isNull);
      expect(ContinuePlace.fromMap({'book': 1, 'chapter': 1}), isNull);
    });
  });

  /// The Bible tab shows a spinner while its text loads, so pumpAndSettle would never end:
  /// let real time pass for the loading, then pump a few frames.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  Future<AppState> start(WidgetTester tester, {required String tab}) async {
    setTestNow(DateTime(2026, 12, 3, 12));
    addTearDown(() => setTestNow(null));
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final state = AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Sam Lee', email: 'sam@example.com'));
    await tester.pumpWidget(BethelApp(state: state));
    await settle(tester);
    await tester.tap(find.text(tab).last);
    await settle(tester);
    return state;
  }

  Future<void> away(WidgetTester tester, Duration d) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    setTestNow(appNow().add(d));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
  }

  testWidgets('away 30 min in the Bible: Home with "Continue reading"; tap goes back', (tester) async {
    final state = await start(tester, tab: 'Bible');
    state.openBible(18, 23); // Psalms 23
    await settle(tester);

    await away(tester, const Duration(minutes: 10));
    expect(find.byType(ContinueCard), findsNothing, reason: 'a short break keeps the screen');
    expect(state.continuePlace, isNull);

    await away(tester, const Duration(minutes: 31));
    expect(state.continuePlace?.title, 'Continue reading Psalms 23');
    expect(find.text('Verse of the day'), findsOneWidget, reason: 'on Home');
    expect(find.text('Continue reading Psalms 23'), findsOneWidget);

    await tester.tap(find.text('Continue reading Psalms 23'));
    await settle(tester);
    expect(state.continuePlace, isNull, reason: 'used once');
    expect((state.bibleBook, state.bibleChapter), (18, 23));
  });

  testWidgets('a form or anything not marked stays open', (tester) async {
    final state = await start(tester, tab: 'More');
    tester.state<NavigatorState>(find.byType(Navigator).first).push(
      MaterialPageRoute(builder: (_) => const Scaffold(body: Center(child: TextField(key: ValueKey('note'))))),
    );
    await settle(tester);
    await away(tester, const Duration(hours: 2));
    expect(find.byKey(const ValueKey('note')), findsOneWidget, reason: 'writing is never closed');
    expect(state.continuePlace, isNull);
  });

  testWidgets('dismiss removes the chip', (tester) async {
    final state = await start(tester, tab: 'Home');
    state.setContinue(ContinuePlace.bible(book: 42, chapter: 3, at: appNow()));
    await settle(tester);
    expect(find.text('Continue reading John 3'), findsOneWidget);
    await tester.tap(find.byTooltip('Dismiss'));
    await settle(tester);
    expect(find.text('Continue reading John 3'), findsNothing);
    expect(state.continuePlace, isNull);
  });
}
