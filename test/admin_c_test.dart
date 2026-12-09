import 'package:bethelprayerhouse/bible/bible_text.dart';
import 'package:bethelprayerhouse/data/daily_verses.dart';
import 'package:bethelprayerhouse/admin/admin_store.dart';
import 'package:bethelprayerhouse/admin/prayer_admin.dart';
import 'package:bethelprayerhouse/admin/trivia_admin.dart';
import 'package:bethelprayerhouse/admin/verse_admin.dart';
import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/church_settings.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/data/trivia_stats.dart';
import 'package:bethelprayerhouse/prayer/prayer_safety.dart';
import 'package:bethelprayerhouse/screens/my_trivia_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Church admin, part 3: prayer wall safety, verse of the day, trivia, My trivia.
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
  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await tester.pumpAndSettle();
  }

  test('which prayer requests wait for a look', () {
    expect(prayerHoldReason('Please pray for my mother’s surgery on Thursday.'), isNull);
    expect(prayerHoldReason('Pray for healing, John 3:16 and Psalm 23'), isNull);
    expect(prayerHoldReason('Visit www.example.com for blessings'), 'Has a link');
    expect(prayerHoldReason('Call me at (630) 555-1234 please'), 'Has a phone number');
    expect(prayerHoldReason('email me at a@b.com'), 'Has an email address');
  });

  test('My trivia: streaks, the last seven days and parts of the Bible', () {
    final s = buildTriviaStats(
      progress: [
        for (final d in ['2026-11-20', '2026-11-21', '2026-11-22', '2026-11-28', '2026-11-30', '2026-12-01'])
          {'date': d, 'done': 5, 'right': 4, 'points': 42},
        {'date': '2026-11-29', 'done': 2, 'right': 1, 'points': 10},
      ],
      answers: [
        for (var i = 0; i < 4; i++) {'ref': 'John 3:16', 'correct': true},
        for (var i = 0; i < 4; i++) {'ref': 'Isaiah 40:31', 'correct': i == 0},
      ],
      streak: 2,
      today: '2026-12-01',
    );
    expect(s.points, 6 * 42 + 10);
    expect(s.answered, 32);
    expect(s.bestStreak, 3);
    expect(s.lastDays, [false, false, false, true, false, true, true], reason: 'Nov 25 … Dec 1; Nov 29 not finished');
    expect(s.parts.first.name, 'Gospels');
    expect(s.parts.last.name, 'Prophets');
    expect(s.parts.last.percent, 25);
  });

  testWidgets('a request with a phone number waits; an admin posts it', (tester) async {
    phone(tester);
    final state = admin();
    await tester.runAsync(() => state.repo.submitPrayer(
        name: 'Ruth K', email: '', phone: '', request: 'Please call me at (630) 555-1234 to pray', category: 'Healing', shareOnWall: true));
    late List<PrayerRequest> wall;
    await tester.runAsync(() async => wall = await state.repo.prayerWall());
    expect(wall.firstWhere((p) => p.isMine).held, isTrue);

    await tester.pumpWidget(app(state, const PrayerAdminScreen()));
    await settle(tester);
    expect(find.text('Has a phone number'), findsOneWidget);
    await tester.tap(find.text('Post it'));
    await settle(tester);
    await tester.runAsync(() async => wall = await state.repo.prayerWall());
    final mine = wall.firstWhere((p) => p.isMine);
    expect(mine.held, isFalse);
    late List<AdminDoc> onWall;
    await tester.runAsync(() async => onWall = await state.repo.admin.list('prayerRequests', where: {'public': true}));
    expect(onWall.any((d) => d.str('request').contains('(630) 555-1234')), isTrue);
  });

  testWidgets('approve every request first: new requests wait', (tester) async {
    final state = admin();
    ChurchSettings.current = const ChurchSettings(prayerApproval: true);
    await tester.runAsync(() => state.repo.submitPrayer(
        name: 'Sam', email: '', phone: '', request: 'Pray for my exams next week', category: 'Other', shareOnWall: true));
    late List<PrayerRequest> wall;
    await tester.runAsync(() async => wall = await state.repo.prayerWall());
    expect(wall.firstWhere((p) => p.isMine).held, isTrue);
  });

  testWidgets('verse of the day: pick one for a day', (tester) async {
    phone(tester);
    final state = admin();
    await tester.pumpWidget(app(state, const VerseAdminScreen()));
    await settle(tester);
    expect(find.text('Today, ${['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][DateTime.now().month - 1]} ${DateTime.now().day}'),
        findsOneWidget);
    await tester.tap(find.textContaining('Today,'));
    await settle(tester);
    await tester.tap(find.textContaining('Use for'));
    await settle(tester);
    expect(find.text('Set by hand'), findsOneWidget);
    final now = DateTime.now();
    late AdminDoc? doc;
    await tester.runAsync(() async => doc = await state.repo.admin.get('verses', verseDocId(now)));
    // The same verse, whichever way the book is spelled ("Psalm 104:31" in the list, "Psalms 104:31"
    // from the picker): compare book, chapter and verses. (It failed on days whose verse is a Psalm.)
    List<int>? at(String? r) => (parseBibleRef(r) == null) ? null : [parseBibleRef(r)!.book, parseBibleRef(r)!.chapter, parseBibleRef(r)!.from, parseBibleRef(r)!.to];
    expect(at(doc?.str('reference')), at(builtInVerse(now).reference), reason: 'the picker starts at the verse already set for that day');
    expect(at(doc?.str('reference')), isNotNull);
    expect(doc?.date('date'), DateTime(now.year, now.month, now.day));
  });

  testWidgets('trivia: a reported question can be retired', (tester) async {
    phone(tester);
    final state = admin();
    await tester.pumpWidget(app(state, const TriviaAdminScreen()));
    await settle(tester);
    expect(find.text('How many years did Solomon spend building the temple?'), findsOneWidget);
    await tester.tap(find.text('Retire'));
    await settle(tester);
    expect(find.text('How many years did Solomon spend building the temple?'), findsNothing);
    late AdminDoc? q;
    await tester.runAsync(() async => q = await state.repo.admin.get('questionBank', 'demo-q1'));
    expect(q?.str('status'), 'retired');
  });

  testWidgets('trivia: a new question needs a real verse', (tester) async {
    phone(tester);
    await tester.pumpWidget(app(admin(), const QuestionEditScreen()));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Who was thrown into the lions’ den?');
    await tester.enterText(fields.at(1), 'Daniel');
    await tester.enterText(fields.at(2), 'Joseph');
    await tester.enterText(fields.at(5), 'Nowhere 99:1');
    await tester.pump();
    expect(find.textContaining('That verse wasn’t found'), findsOneWidget);
  });

  testWidgets('My trivia shows the member’s own numbers', (tester) async {
    phone(tester);
    await tester.pumpWidget(app(admin(), const MyTriviaScreen()));
    await settle(tester);
    expect(find.text('1240'), findsOneWidget);
    expect(find.text('Show me on the leaderboard'), findsOneWidget);
    expect(find.text('Gospels'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 2));
  });
}
