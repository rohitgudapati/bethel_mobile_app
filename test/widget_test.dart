import 'dart:io';

import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/clock.dart';
import 'package:bethelprayerhouse/bible/bible_text.dart';
import 'package:bethelprayerhouse/data/daily_verses.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/main.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/screens/live_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  // The welcome screen remembers the last sign-in method.
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('guest can reach every tab', (tester) async {
    // A plain Thursday morning: no event banner or live card above the verse (the demo's
    // Special Meetings banner, Dec 5–8, pushed it off screen and failed this test on those days).
    setTestNow(DateTime(2026, 12, 3, 12));
    addTearDown(() => setTestNow(null));
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    // The Bible tab reads the bundled text: load it outside the fake clock, before the app starts.
    await tester.runAsync(() async {
      await BibleText.load(BibleVersion.kjv);
      await BibleText.load(BibleVersion.te);
    });

    await tester.pumpWidget(BethelApp(state: AppState(repository: MockRepository())));
    expect(find.text('Continue as guest'), findsOneWidget);

    await tester.ensureVisible(find.text('Continue as guest'));
    await tester.tap(find.text('Continue as guest'));
    await tester.pumpAndSettle();
    // Home's data arrives after a short (fake) delay.
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Verse of the day'), findsOneWidget);
    expect(find.textContaining(builtInVerse(appNow()).reference!), findsWidgets, reason: "today's verse is shown");
    expect(find.textContaining('Good '), findsOneWidget, reason: 'greeting');
    expect(find.textContaining('friend'), findsWidgets, reason: 'guests are greeted as friend');
    expect(find.text('Sign in to save songs and notes'), findsOneWidget);
    expect(find.text('Give'), findsNothing);
    expect(find.text('Meet our elders'), findsNothing, reason: 'elders moved to More');

    for (final tab in ['Songs', 'Watch', 'Bible', 'More']) {
      await tester.tap(find.text(tab).last);
      if (tab == 'Bible') {
        await tester.pump();
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('John 3'), findsWidgets, reason: 'the Bible tab opens at John 3');
      } else {
        await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 20));
      }
    }
    // Guests see where the church is first; prayer lives in More now.
    expect(find.text('Visit us'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Prayer'), 300, scrollable: find.byType(Scrollable).last);
    await tester.scrollUntilVisible(find.text('Visit us'), -300, scrollable: find.byType(Scrollable).last);
    // More: Our elders
    await tester.scrollUntilVisible(find.text('Bro. Moses Polugari'), 300, scrollable: find.byType(Scrollable).last);
    expect(find.text('Our elders'), findsOneWidget);
    expect(find.text('Bro. Vinod Somepalli'), findsOneWidget);
    await tester.tap(find.text('Home').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('submitting a prayer request adds it to the wall', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final state = AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Sam Lee', email: 'sam@example.com'));
    await tester.pumpWidget(BethelApp(state: state));
    await tester.pumpAndSettle();
    // Prayer is a row in More (and a card on Home), not a tab.
    expect(find.text('Bible'), findsWidgets);
    await tester.tap(find.text('More').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Prayer'), 300, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Prayer'));
    await tester.pumpAndSettle();

    expect(find.text('How can we pray for you?'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Please pray for our exams this week.');
    await tester.ensureVisible(find.text('Send prayer request'));
    await tester.tap(find.text('Send prayer request'));
    await tester.pumpAndSettle();
    expect(find.text('We’re praying with you'), findsOneWidget);
    expect(find.textContaining('on the wall as Sam.'), findsOneWidget);
    await tester.tap(find.text('See the prayer wall'));
    await tester.pumpAndSettle();
    expect(find.text('Prayer wall'), findsOneWidget);

    expect(find.text('Please pray for our exams this week.'), findsOneWidget);
    expect(find.textContaining('Your request'), findsOneWidget);

    // The person who asked marks it answered, with a line of thanks; it moves to Answered.
    await tester.tap(find.text('Mark as answered'));
    await tester.pumpAndSettle();
    expect(find.text('How did God answer?'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Call me at 555-201-3344');
    await tester.tap(find.widgetWithText(FilledButton, 'Mark as answered'));
    await tester.pumpAndSettle();
    expect(find.text('Please leave out links, phone numbers and emails.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Passed every exam. Thank you all!');
    await tester.tap(find.widgetWithText(FilledButton, 'Mark as answered'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 600)));
    await tester.pumpAndSettle();
    expect(find.text('Please pray for our exams this week.'), findsNothing, reason: 'Praying shows only unanswered requests');
    await tester.tap(find.text('Answered'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 600)));
    await tester.pumpAndSettle();
    expect(find.text('Please pray for our exams this week.'), findsOneWidget);
    expect(find.textContaining('Passed every exam. Thank you all!'), findsOneWidget);
    expect(find.text('Mark as answered'), findsNothing);
  });

  testWidgets('song book: search by number, open lyrics, save', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    // Saving needs an account (guests get a sign-in prompt).
    final state = AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Sam Lee', email: 'sam@example.com'));
    await tester.pumpWidget(BethelApp(state: state));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Songs').last);
    await tester.pumpAndSettle();

    expect(find.text('Songs of Zion'), findsWidgets);
    expect(find.text('Special Meetings 2026'), findsWidgets, reason: 'the newest album leads');

    expect(find.text('Hymns of Faith'), findsNothing, reason: 'replaced by Bethel English Songs');

    // Search by number, then open song 2 of Songs of Zion and save it.
    await tester.enterText(find.byType(TextField).first, '2');
    await tester.pumpAndSettle();
    // Sample title without the bundled book file; the real song 2 with it.
    await tester.tap(find.textContaining(RegExp('Aagi Mandimchu|Anyajanulela')).first);
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Save'));
    await tester.pumpAndSettle();
    expect(state.savedSongs, hasLength(1));
    expect(find.text('Saved to your songs'), findsOneWidget);
    expect(state.recentSongs.first.number, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Songs of Zion: find song 500 by number and read it in Telugu and English',
    (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final state = AppState(repository: MockRepository())..continueAsGuest();
      await tester.pumpWidget(BethelApp(state: state));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Songs').last);
      await tester.pumpAndSettle();
      expect(find.text('866'), findsOneWidget, reason: 'song count on the Songs of Zion tile');

      await tester.enterText(find.byType(TextField).first, '500');
      await tester.pumpAndSettle();
      // Rows show the Telugu title with the transliteration underneath.
      await tester.tap(find.textContaining('Ne Yesuni velugulo nadichedanu').first);
      await tester.pumpAndSettle();

      expect(find.text('నే యేసుని వెలుగులో నడిచెదను'), findsOneWidget, reason: 'Telugu title');
      expect(find.textContaining('John 8:12'), findsOneWidget, reason: 'Bible reference');
      expect(find.textContaining('రాత్రింబగలాయనతో నడిచెదను'), findsOneWidget, reason: 'Telugu lyrics first');

      await tester.tap(find.text('English'));
      await tester.pumpAndSettle();
      expect(find.textContaining('ratrimabagalaayanato nadichedanu'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    skip: !File('assets/songs/songs_of_zion.json').existsSync(),
  );

  testWidgets('sign up with a phone number and a texted code', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final state = AppState(repository: MockRepository());
    await tester.pumpWidget(BethelApp(state: state));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue with phone'));
    await tester.pumpAndSettle();
    expect(find.text('Your phone number'), findsOneWidget, reason: 'floating card');

    await tester.enterText(find.byType(TextField), '6305550123');
    await tester.pump();
    expect(find.text('(630) 555-0123'), findsOneWidget, reason: 'formatted while typing');
    await tester.tap(find.text('Send code'));
    // The resend countdown ticks every second, so step the clock instead of pumpAndSettle.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Enter the code'), findsOneWidget, reason: 'its own step');
    expect(find.text('+1 (630) 555‑0123'), findsOneWidget);
    expect(find.text('Resend in 0:42'), findsOneWidget);
    expect(tester.getSize(find.byType(EditableText)).height, greaterThanOrEqualTo(44),
        reason: 'the real text box covers the tiles, so a tap in a phone browser opens the keypad');

    // A paste with letters and extra digits is trimmed to six digits, which submits by itself.
    await tester.enterText(find.byType(TextField), '12a3456789');
    await tester.pump();
    expect(find.text('6'), findsOneWidget, reason: 'only digits, at most six');
    expect(find.text('Checking'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Verified'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1000));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Shown on the prayer wall'), findsOneWidget, reason: 'new members give a name');
    await tester.enterText(find.byType(TextField), 'Grace Paul');
    await tester.tap(find.text('Continue'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(state.user?.name, 'Grace Paul');
    expect(state.user?.contact, '+16305550123');
    expect(find.text('Verse of the day'), findsOneWidget, reason: 'signed in and on Home');
    expect(find.textContaining('Grace'), findsWidgets, reason: 'greeted by first name');
  });

  test('the built-in verse changes every day and repeats the same verse for everyone', () {
    final a = builtInVerse(DateTime(2026, 11, 25, 6));
    final b = builtInVerse(DateTime(2026, 11, 25, 23, 59));
    final c = builtInVerse(DateTime(2026, 11, 26, 0, 1));
    expect(a.reference, b.reference, reason: 'same day, same verse');
    expect(a.id, b.id);
    expect(c.reference, isNot(a.reference), reason: 'next day, new verse');
    final month = {for (var d = 1; d <= 30; d++) builtInVerse(DateTime(2026, 11, d)).reference};
    expect(month.length, 30, reason: 'no repeats within a month');
  });

  test('next Sunday service is the coming Sunday at 3:00 PM', () {
    expect(nextSundayService(DateTime(2026, 11, 25, 10)), DateTime(2026, 11, 29, 15)); // Wednesday
    expect(nextSundayService(DateTime(2026, 11, 29, 9)), DateTime(2026, 11, 29, 15)); // Sunday morning
    expect(nextSundayService(DateTime(2026, 11, 29, 18)), DateTime(2026, 12, 6, 15)); // Sunday evening
  });

  testWidgets('banner says LIVE only while streaming', (tester) async {
    Future<void> show(List<LiveStream> s) =>
        tester.pumpWidget(MaterialApp(home: Scaffold(body: LiveBanner(streams: s))));

    await show(const []);
    expect(find.text('Live now'), findsNothing);
    expect(find.text('Sunday Worship Service'), findsOneWidget);
    expect(find.textContaining('3:00 PM CT'), findsOneWidget);

    await show([
      LiveStream(
        id: 1,
        title: 'Good Friday Service',
        description: '',
        image: '',
        youtubeUrl: 'https://youtube.com',
        scheduledStart: DateTime(2027, 3, 26, 11),
      ),
    ]);
    expect(find.text('Live now'), findsNothing);
    expect(find.text('Good Friday Service'), findsOneWidget, reason: 'special events scheduled on YouTube');
    expect(find.textContaining('Next stream'), findsOneWidget);
    expect(find.textContaining('11:00 AM'), findsOneWidget);

    await show(const [
      LiveStream(id: 1, title: 'Sunday Worship Service', description: '', image: '', youtubeUrl: '', isLive: true),
    ]);
    expect(find.text('Live now'), findsOneWidget);
  });

  testWidgets('song book topics, A–Z, and an album with Present all', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final state = AppState(repository: MockRepository())..continueAsGuest();
    await tester.pumpWidget(BethelApp(state: state));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Songs').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Songs of Zion').first);
    await tester.pumpAndSettle();
    // A book opens By number first; the chips jump to a topic's range.
    expect(find.text('By number'), findsOneWidget);
    expect(find.text('76–201 Worship'), findsOneWidget);
    await tester.tap(find.text('Topics'));
    await tester.pumpAndSettle();
    expect(find.text('Worship'), findsOneWidget);
    expect(find.text('76–201'), findsOneWidget);
    await tester.tap(find.text('Psalms'));
    await tester.pumpAndSettle();
    expect(find.textContaining('songs 1–75'), findsOneWidget);
    expect(find.textContaining('Aadhaaram Naaku Aadhaaram').evaluate().isNotEmpty || find.textContaining('Dustula').evaluate().isNotEmpty, isTrue);
    await goBack(tester);
    await tester.pumpAndSettle();

    await tester.tap(find.text('A–Z'));
    await tester.pumpAndSettle();
    expect(find.text('Sorted by English spelling'), findsOneWidget);
    await goBack(tester);
    await tester.pumpAndSettle();

    // Version 6: the new album row sits at the end of the Songs tab.
    await tester.scrollUntilVisible(find.text('Special Meetings 2026'), 300,
        scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first);
    await tester.ensureVisible(find.text('Special Meetings 2026').first); // clear of the tab bar
    await tester.pumpAndSettle();
    await tester.tap(find.text('Special Meetings 2026').first);
    await tester.pumpAndSettle();
    expect(find.text('Album · Dec 5–8, 2026'), findsOneWidget);
    expect(find.text('Present all'), findsOneWidget);
    // The song list comes from the bundled song books, which load asynchronously in tests.
    expect(find.textContaining(' songs'), findsWidgets);

    // A number that isn't in any book says so.
    await goBack(tester);
    await tester.pumpAndSettle();
    // Back to the top of Songs, where the search field is.
    await tester.fling(find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first, const Offset(0, 3000), 4000);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '9999');
    await tester.pumpAndSettle();
    expect(find.text('No song number 9999'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Bethel English Songs: second song book, search by number, save',
    (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      // Saving needs an account (guests get a sign-in prompt).
      final state = AppState(repository: MockRepository())
        ..signInAs(const UserProfile(name: 'Sam Lee', email: 'sam@example.com'));
      await tester.pumpWidget(BethelApp(state: state));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Songs').last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Bethel English Songs').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('182 songs'), findsOneWidget);
      await tester.tap(find.text('By number'));
      await tester.pumpAndSettle();
      expect(find.text('Be still, for the presence of the Lord'), findsOneWidget);

      await tester.tap(find.text('Be still, for the presence of the Lord'));
      await tester.pumpAndSettle();
      expect(find.textContaining('The Holy one is here'), findsWidgets);
      await tester.tap(find.byTooltip('Save'));
      await tester.pumpAndSettle();
      expect(state.savedSongs, hasLength(1));

      // Search by number across both books.
      await goBack(tester);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '30');
      await tester.pumpAndSettle();
      expect(find.text('I will sing of the mercies'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    skip: !File('assets/songs/bethel_english.json').existsSync(),
  );
}

/// Back: deep screens use the app's own back arrow (it also opens "Go back to" when held).
Future<void> goBack(WidgetTester tester) async {
  final trail = find.byKey(const ValueKey('trail-back'));
  if (trail.evaluate().isNotEmpty) {
    await tester.tap(trail.last);
  } else {
    await tester.pageBack();
  }
}
