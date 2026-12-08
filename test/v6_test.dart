import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/calendar.dart';
import 'package:bethelprayerhouse/app/clock.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/data/church_content.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/give/give_screen.dart';
import 'package:bethelprayerhouse/home/home_sections.dart';
import 'package:bethelprayerhouse/home/trivia.dart';
import 'package:bethelprayerhouse/home/v6_home.dart';
import 'package:bethelprayerhouse/main.dart';
import 'package:bethelprayerhouse/screens/church_screens.dart';
import 'package:bethelprayerhouse/screens/songs_screen.dart';
import 'package:bethelprayerhouse/songs/catalog.dart';
import 'package:bethelprayerhouse/songs/topics.dart';
import 'package:bethelprayerhouse/widgets/bethel_ui.dart';
import 'package:bethelprayerhouse/screens/profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Version 6 · Premium: the pieces added in the redesign.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => setTestNow(null));

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  Widget host(AppState state, Widget child) => AppScope(
        state: state,
        child: MaterialApp(theme: BethelTheme.light(), home: Scaffold(body: ListView(padding: const EdgeInsets.all(20), children: [child]))),
      );

  test('Songs of Zion has all 24 topics, back to back from song 1', () {
    final topics = draftTopics['Songs of Zion']!;
    expect(topics, hasLength(24));
    expect(topics.first.from, 1);
    for (var i = 1; i < topics.length; i++) {
      expect(topics[i].from, topics[i - 1].to + 1, reason: '${topics[i].en} starts right after ${topics[i - 1].en}');
    }
    expect(topics[12].en, 'Church');
    expect(topics.last.en, 'Additional Songs');
    expect(topics.last.to, 867);
  });

  test('the demo schedule is the real one', () {
    expect(churchServices.map((s) => s.name), ['Sunday Worship Service', 'Bible Study', 'Sister’s Meeting', 'Church Prayer Meeting']);
    expect(churchServices.firstWhere((s) => s.name == 'Bible Study').isOnline, isTrue);
  });

  test('Add to calendar: a Google Calendar link pinned to Central time', () {
    final url = Uri.parse(calendarUrl(title: 'Bible Study', start: DateTime(2026, 12, 9, 19, 30), length: const Duration(minutes: 90)));
    expect(url.host, 'calendar.google.com');
    expect(url.queryParameters['text'], 'Bible Study');
    expect(url.queryParameters['dates'], '20261209T193000/20261209T210000');
    expect(url.queryParameters['ctz'], 'America/Chicago');
  });

  group('song books size to how many there are', () {
    SongBook book(int id, String title) =>
        SongBook(album: Album(id: id, title: title, image: '', isSongBook: true, language: 'Telugu'), songs: const [], topics: const []);

    testWidgets('one book: one wide card', (tester) async {
      phone(tester);
      await tester.pumpWidget(host(AppState(repository: MockRepository()), SongBookCovers(books: [book(1, 'Songs of Zion')], onOpen: (_) {})));
      expect(find.text('TELUGU'), findsOneWidget);
      expect(find.text('SONGS'), findsOneWidget);
      expect(find.text('సీయోను గీతములు'), findsOneWidget, reason: 'Telugu title on the tile');
      expect(find.byType(ListView), findsOneWidget, reason: 'no sideways row inside the page');
      expect(tester.getSize(find.byType(Pressable)).width, greaterThan(300), reason: 'one wide tile');
    });

    testWidgets('two books: two large covers side by side', (tester) async {
      phone(tester);
      await tester.pumpWidget(host(
          AppState(repository: MockRepository()), SongBookCovers(books: [book(1, 'Songs of Zion'), book(2, 'Bethel English Songs')], onOpen: (_) {})));
      final tiles = find.byType(Pressable);
      expect(tiles, findsNWidgets(2));
      final a = tester.getTopLeft(tiles.at(0)), b = tester.getTopLeft(tiles.at(1));
      expect(a.dy, b.dy, reason: 'same row');
      expect(b.dx, greaterThan(a.dx + 100));
      expect(find.text('Open the book'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('three or more: smaller covers in a row you swipe', (tester) async {
      phone(tester);
      final opened = <String>[];
      await tester.pumpWidget(host(
        AppState(repository: MockRepository()),
        SongBookCovers(
          books: [book(1, 'Songs of Zion'), book(2, 'Bethel English Songs'), book(3, 'Hindi Songs'), book(4, 'Choruses')],
          onOpen: (b) => opened.add(b.album.title),
        ),
      ));
      expect(find.byType(ListView), findsNWidgets(2), reason: 'a sideways row of covers');
      expect(tester.getSize(find.byType(Pressable).first).width, 140);
      await tester.tap(find.text('Songs of Zion'));
      expect(opened, ['Songs of Zion']);
    });
  });

  testWidgets('leaderboard podium: 2 · 1 · 3 in the warm colours, then your row', (tester) async {
    phone(tester);
    const board = Leaderboard(week: '2026-11-30', top: [
      LeaderboardEntry(uid: 'a', name: 'Grace Polugari', points: 72),
      LeaderboardEntry(uid: 'b', name: 'Samuel Somepalli', points: 58),
      LeaderboardEntry(uid: 'c', name: 'Ruth Kumar', points: 44),
    ], me: LeaderboardEntry(uid: 'me', name: 'Samuel Raju', points: 40), myRank: 6);
    await tester.pumpWidget(host(AppState(repository: MockRepository()), const LeaderboardList(board: board)));
    expect(find.text('This week · resets Monday'), findsOneWidget);
    final first = tester.getCenter(find.text('Grace Polugari')).dx;
    expect(tester.getCenter(find.text('Samuel Somepalli')).dx, lessThan(first), reason: '2nd stands on the left');
    expect(tester.getCenter(find.text('Ruth Kumar')).dx, greaterThan(first), reason: '3rd on the right');
    expect(find.text('You · Samuel Raju'), findsOneWidget);
    expect(find.text('#6'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('This week tiles: TODAY and ZOOM pills, weekday, and the event date block', (tester) async {
    phone(tester);
    setTestNow(DateTime(2026, 12, 2, 9)); // Wednesday
    final items = [
      WeekItem(start: DateTime(2026, 12, 2, 19, 30), hasTime: true, title: 'Bible Study', icon: Icons.videocam_outlined, isOnline: true),
      WeekItem(start: DateTime(2026, 12, 4, 22), hasTime: true, title: 'All Night Prayer', icon: Icons.event_outlined, isEvent: true),
    ];
    await tester.pumpWidget(host(AppState(repository: MockRepository()), WeekTiles(items: items)));
    expect(find.text('TODAY · ZOOM'), findsOneWidget);
    expect(find.text('WEDNESDAY'), findsOneWidget);
    expect(find.text('7:30 PM'), findsOneWidget);
    expect(find.text('UPCOMING'), findsOneWidget);
    expect(find.text('04'), findsOneWidget);
    expect(find.text('DEC'), findsOneWidget);
    expect(find.text('10:00 PM'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('trivia: after answering, Report this question sends a report once', (tester) async {
    phone(tester);
    // Pinned to a day whose first demo question is a plain one-answer question (some days
    // start with pick-all, where a tap only ticks a box): the test failed from Dec 4 on.
    setTestNow(DateTime(2026, 12, 3, 10));
    addTearDown(() => setTestNow(null));
    final repo = MockRepository();
    final state = AppState(repository: repo)..signInAs(const UserProfile(name: 'Ruth Kumar', email: 'ruth@example.com'));
    late DailyQuiz quiz;
    await tester.runAsync(() async => quiz = (await repo.dailyQuiz())!);
    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: TriviaScreen(quiz: quiz))));
    await tester.pumpAndSettle();
    expect(find.text('Report this question'), findsNothing, reason: 'only after answering');
    await tester.tap(find.text(quiz.items.first.choices.first));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Report this question'));
    await tester.tap(find.text('Report this question'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('The answer looks wrong'));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(repo.reports, ['${quiz.date}#0: The answer looks wrong']);
    expect(find.text('Reported'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('trivia: true or false and pick all that apply', (tester) async {
    phone(tester);
    // Dec 1, 2026: the demo's true-or-false is about Ruth (true), its pick-all about Noah's sons.
    setTestNow(DateTime(2026, 12, 1, 10));
    final repo = MockRepository();
    final state = AppState(repository: repo)..signInAs(const UserProfile(name: 'Ruth Kumar', email: 'ruth@example.com'));
    late DailyQuiz quiz;
    await tester.runAsync(() async => quiz = (await repo.dailyQuiz())!);
    expect(quiz.items.map((i) => i.type), [QuizType.one, QuizType.trueFalse, QuizType.one, QuizType.pickAll, QuizType.one]);
    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: TriviaScreen(quiz: quiz))));
    await tester.pumpAndSettle();

    Future<void> settle() async {
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
    }

    Future<void> next() async {
      await tester.ensureVisible(find.text('Next question'));
      await tester.tap(find.text('Next question'));
      await tester.pumpAndSettle();
    }

    expect(find.text('ONE ANSWER'), findsOneWidget);
    await tester.tap(find.text(quiz.items[0].choices.first));
    await settle();
    await next();

    expect(find.text('TRUE OR FALSE'), findsOneWidget);
    expect(find.text('Ruth was one of the women of Moab.'), findsOneWidget);
    await tester.tap(find.text('True'));
    await settle();
    expect(find.text('Right! +10 points'), findsOneWidget);
    await next();

    await tester.tap(find.text(quiz.items[2].choices.first));
    await settle();
    await next();

    expect(find.text('PICK ALL THAT APPLY'), findsOneWidget);
    final check = find.widgetWithText(FilledButton, 'Check answer');
    expect(tester.widget<FilledButton>(check).onPressed, isNull, reason: 'nothing ticked yet');
    await tester.tap(find.text('Shem'));
    await tester.tap(find.text('Ham'));
    await tester.pump();
    expect(find.text('2 ticked'), findsOneWidget);
    await tester.ensureVisible(check);
    await tester.tap(check);
    await settle();
    expect(find.text('Almost. You found 2 of 3.'), findsOneWidget);
    expect(find.textContaining('you missed this'), findsOneWidget);
    expect(quiz.items[3].choices.length, 4);
    expect(tester.takeException(), isNull);
  });

  test('pick-all answers travel as bitmasks', () {
    expect(quizMask({0, 2, 3}), 13);
    expect(quizPicks(13), {0, 2, 3});
    expect(QuizType.parse('pickall'), QuizType.pickAll);
    expect(QuizType.parse('truefalse'), QuizType.trueFalse);
    expect(QuizType.parse(null), QuizType.one);
  });

  testWidgets('Songs of Zion: text-only topic tiles, all 24, and search inside the book', (tester) async {
    phone(tester);
    final state = AppState(repository: MockRepository())..continueAsGuest();
    await tester.pumpWidget(BethelApp(state: state));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Songs').last);
    await tester.pumpAndSettle();
    expect(find.text('Browse by topic'), findsOneWidget);
    expect(find.text('All 24'), findsOneWidget);
    await tester.tap(find.text('All 24'));
    await tester.pumpAndSettle();
    expect(find.text('సీయోను గీతములు'), findsOneWidget);
    expect(find.textContaining('24 topics'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '9999');
    await tester.pumpAndSettle();
    expect(find.text('No song number 9999 in this book'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pumpAndSettle();
    final page = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;
    await tester.scrollUntilVisible(find.text('Additional Songs'), 400, scrollable: page);
    expect(find.text('839–867'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('service page: next time, Remind me, Add to calendar; no request form', (tester) async {
    phone(tester);
    setTestNow(DateTime(2026, 12, 3, 10)); // Thursday
    final state = AppState(repository: MockRepository())..continueAsGuest();
    await tester.pumpWidget(AppScope(
      state: state,
      child: MaterialApp(theme: BethelTheme.light(), home: ServiceDetailScreen(service: churchServices.first)),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Sunday Worship Service'), findsWidgets);
    expect(find.text('Sunday, Dec 6 · 3:00 PM'), findsOneWidget);
    expect(find.text('Remind me'), findsOneWidget);
    expect(find.text('Add to calendar'), findsOneWidget);
    expect(find.text('At church'), findsOneWidget);
    expect(find.text('Live on YouTube'), findsOneWidget);
    expect(find.text('Request this service'), findsNothing);
    expect(find.text('Send request'), findsNothing);
    await tester.tap(find.text('Remind me'));
    await tester.pumpAndSettle();
    expect(find.text('Reminder on'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('online service page: Join on Zoom, no directions', (tester) async {
    phone(tester);
    setTestNow(DateTime(2026, 12, 7, 10));
    final state = AppState(repository: MockRepository())..continueAsGuest();
    final study = churchServices.firstWhere((s) => s.isOnline);
    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: ServiceDetailScreen(service: study))));
    await tester.pump(const Duration(seconds: 1)); // the other services and events load
    await tester.pumpAndSettle();
    expect(find.text('Wednesday, Dec 9 · 7:30 PM'), findsOneWidget);
    expect(find.text('Join on Zoom'), findsOneWidget);
    expect(find.text('At church'), findsNothing);
  });

  testWidgets('Profile icon opens You: profile card, then Edit profile saves the name and leaderboard choice', (tester) async {
    phone(tester);
    final repo = MockRepository();
    final state = AppState(repository: repo)..signInAs(const UserProfile(name: 'Samuel Raju', email: '', phone: '+16305550123'));
    await tester.pumpWidget(BethelApp(state: state));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SR').first);
    await tester.pumpAndSettle();
    expect(find.text('You'), findsWidgets);
    expect(find.text('My giving'), findsOneWidget);
    expect(find.text('Samuel Raju'), findsOneWidget);
    expect(find.text('+1 (630) 555-0123'), findsOneWidget);
    expect(find.text('day streak'), findsOneWidget);
    await tester.tap(find.text('Edit profile'));
    await tester.pumpAndSettle();
    expect(find.text('Verified'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Samuel Raju'), 'Samuel K. Raju');
    final page = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;
    await tester.scrollUntilVisible(find.text('Show me on the leaderboard'), 200, scrollable: page);
    await tester.tap(find.text('Show me on the leaderboard'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Delete my account'), 200, scrollable: page);
    expect(find.text('Save changes'), findsOneWidget);
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(state.user?.name, 'Samuel K. Raju');
    // The demo repository answers after a short (fake) delay: move the test clock past it.
    final details = repo.profileDetails();
    await tester.pump(const Duration(seconds: 2));
    expect((await details).showOnLeaderboard, isFalse);
    expect(find.text('Samuel K. Raju'), findsOneWidget, reason: 'back on You with the new name');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Edit profile: Delete my account asks first, then signs out', (tester) async {
    phone(tester);
    final state = AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Ruth Kumar', email: 'ruth@example.com'));
    await tester.pumpWidget(BethelApp(state: state));
    await tester.pumpAndSettle();
    await tester.tap(find.text('RK').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit profile'));
    await tester.pumpAndSettle();
    // The You page behind it has the same button; this is Edit profile's (the top route).
    final edit = find.byType(EditProfileScreen);
    final button = find.descendant(of: edit, matching: find.text('Delete my account'));
    await tester.scrollUntilVisible(button, 200,
        scrollable: find.descendant(of: edit, matching: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down)).first);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Delete your account?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Delete account'));
    await tester.pump(const Duration(seconds: 1)); // the demo takes a moment to delete
    await tester.pumpAndSettle();
    expect(state.user, isNull);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('Give: More card, amount, demo payment, thank you, then My giving', (tester) async {
    phone(tester);
    final repo = MockRepository();
    final state = AppState(repository: repo)..signInAs(const UserProfile(name: 'Samuel Raju', email: 'samuel@example.com'));
    await tester.pumpWidget(BethelApp(state: state));
    await tester.pumpAndSettle();
    await tester.tap(find.text('More').last);
    await tester.pumpAndSettle();
    expect(find.text('Give to Bethel'), findsOneWidget);
    expect(find.text('day streak'), findsNothing, reason: 'the profile card moved to You');
    expect(find.text('Sign out'), findsNothing, reason: 'sign out moved to You');

    await tester.tap(find.byKey(const Key('give-now')));
    await tester.pumpAndSettle();
    expect(find.text('Give \$100'), findsOneWidget);
    await tester.tap(find.text('\$50'));
    await tester.pumpAndSettle();
    expect(find.text('Give \$50'), findsOneWidget);
    await tester.tap(find.text('Missions'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('give-button')));
    await tester.tap(find.byKey(const Key('give-button')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Donate with Apple Pay'), findsOneWidget);
    expect(find.text('Demo: no real payment is made.'), findsOneWidget);
    await tester.tap(find.text('Give \$50').last);
    await tester.pumpAndSettle();
    expect(find.text('Thank you, Samuel'), findsOneWidget);
    expect(find.text('\$50 to Missions'), findsOneWidget);

    await tester.tap(find.text('See my giving'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('EVERY MONTH'), findsOneWidget);
    expect(find.text('\$100 to Tithe'), findsOneWidget);
    expect(find.text('Missions'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Guest: the profile icon offers sign in; monthly giving needs an account', (tester) async {
    phone(tester);
    final state = AppState(repository: MockRepository())..continueAsGuest();
    await tester.pumpWidget(BethelApp(state: state));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Sign in').first);
    await tester.pumpAndSettle();
    expect(find.text('Sign in to Bethel'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();

    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: const GiveScreen())));
    await tester.pumpAndSettle();
    expect(find.text('My giving'), findsNothing);
    await tester.tap(find.text('Every month'));
    await tester.pumpAndSettle();
    expect(find.text('Sign in to give every month'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('service page: on the first Friday, Next skips to the following Friday and says why', (tester) async {
    phone(tester);
    setTestNow(DateTime(2026, 12, 31, 10)); // Thu; Fri Jan 1 is the first Friday
    final state = AppState(repository: MockRepository())..continueAsGuest();
    final prayer = churchServices.firstWhere((s) => s.name.toLowerCase().contains('prayer meeting'));
    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: ServiceDetailScreen(service: prayer))));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.textContaining('Jan 8'), findsWidgets);
    expect(find.byKey(const ValueKey('service-replaced')), findsOneWidget);
  });
}

