import 'dart:async';

import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/clock.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/data/repository.dart';
import 'package:bethelprayerhouse/main.dart';
import 'package:bethelprayerhouse/screens/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

DailyVerse _verse(String ref, String text) => DailyVerse(id: ref.hashCode & 0x7fffffff, date: DateTime(2026, 12, 9), reference: ref, text: text);

/// The copy on the phone: answers at once, with yesterday's leaderboard etc.
class _PhoneCopy extends MockRepository {
  @override
  Future<DailyVerse> todayVerse() async => _verse('Psalm 23:1', 'The LORD is my shepherd; I shall not want.');
}

/// The server: the verse waits for [verseGate], the leaderboard for [boardGate].
class _Live extends MockRepository {
  _Live({this.withPhone = true});
  final bool withPhone;
  final verseGate = Completer<void>();
  final boardGate = Completer<void>();
  final _phone = _PhoneCopy();

  @override
  BethelRepository? get phoneCopy => withPhone ? _phone : null;

  @override
  Future<DailyVerse> todayVerse() async {
    await verseGate.future;
    return _verse('John 3:16', 'For God so loved the world, that he gave his only begotten Son.');
  }

  @override
  Future<Leaderboard> leaderboard({int limit = 10, bool lastWeek = false, BoardPeriod period = BoardPeriod.week}) async {
    await boardGate.future;
    return super.leaderboard(limit: limit, lastWeek: lastWeek);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => setTestNow(null));

  Widget app(AppState state) => AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: const Scaffold(body: HomeScreen())));

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  testWidgets('Home opens with the copy on the phone, then shows the fresh verse', (tester) async {
    phone(tester);
    setTestNow(DateTime(2026, 12, 9, 9));
    final repo = _Live();
    await tester.pumpWidget(app(AppState(repository: repo)));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Psalm 23:1'), findsWidgets, reason: 'shown before the server answers');

    repo.verseGate.complete();
    repo.boardGate.complete();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('John 3:16'), findsWidgets);
    expect(find.textContaining('Psalm 23:1'), findsNothing, reason: 'the fresh verse replaced the saved one');
  });

  testWidgets('one slow part (the leaderboard) no longer holds back the rest of Home', (tester) async {
    phone(tester);
    setTestNow(DateTime(2026, 12, 9, 9));
    final repo = _Live(withPhone: false);
    repo.verseGate.complete();
    await tester.pumpWidget(app(AppState(repository: repo)));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('John 3:16'), findsWidgets, reason: 'the verse shows while the leaderboard still loads');
    repo.boardGate.complete();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a slider step redraws only what uses it, not the whole app', (tester) async {
    phone(tester);
    final state = AppState(repository: MockRepository());
    await tester.pumpWidget(BethelApp(state: state));
    final before = tester.widget<MaterialApp>(find.byType(MaterialApp));
    state.setLyricsScale(1.4, save: false);
    await tester.pump();
    expect(identical(tester.widget<MaterialApp>(find.byType(MaterialApp)), before), isTrue, reason: 'MaterialApp not rebuilt');
    state.setTextSize(1.15);
    await tester.pump();
    expect(identical(tester.widget<MaterialApp>(find.byType(MaterialApp)), before), isFalse, reason: 'text size does redraw the app');
  });
}
