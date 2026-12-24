import 'package:bethelprayerhouse/admin/banner_admin.dart';
import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/clock.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/events/event_banner.dart';
import 'package:bethelprayerhouse/events/event_screen.dart';
import 'package:bethelprayerhouse/screens/home_screen.dart';
import 'package:bethelprayerhouse/screens/more_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Event banners (Special Meetings, Christmas…), the event page, Admin and notification settings.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => setTestNow(null));

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  Widget app(AppState state, Widget home) => AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: home));

  ChurchEvent meetings({DateTime? showFrom}) => ChurchEvent(
        id: 1,
        title: 'Special Meetings 2026',
        date: DateTime(2026, 12, 5),
        endDate: DateTime(2026, 12, 8),
        time: '7:00 PM',
        venue: 'Bethel',
        description: '',
        image: '',
        banner: 'assets/events/special_meetings_2026.jpg',
        showFrom: showFrom,
        speakers: const ['Bro. David Aravindam'],
        speakerTitle: 'Man of God',
      );

  test('a banner shows from its show-from date (default two weeks before) until its last day ends', () {
    final e = meetings();
    expect(e.bannerVisible(DateTime(2026, 11, 20, 23)), isFalse);
    expect(e.bannerVisible(DateTime(2026, 11, 21)), isTrue);
    expect(e.bannerVisible(DateTime(2026, 12, 8, 23, 59)), isTrue);
    expect(e.bannerVisible(DateTime(2026, 12, 9)), isFalse);
    expect(meetings(showFrom: DateTime(2026, 12, 1)).bannerVisible(DateTime(2026, 11, 25)), isFalse);
    expect(e.isOn(DateTime(2026, 12, 7, 10)), isTrue);
    expect(e.days, 4);
    expect(eventDates(e), 'Dec 5–8');
    expect(speakerLine(e), 'Man of God · Bro. David Aravindam');
  });

  test('bannerEvent: an event under way comes before one still to come', () {
    final christmas = ChurchEvent(
      id: 2,
      title: 'Christmas',
      date: DateTime(2026, 12, 25),
      time: '',
      venue: '',
      description: '',
      image: '',
      banner: 'x.jpg',
      showFrom: DateTime(2026, 12, 1),
    );
    expect(bannerEvent([christmas, meetings()], DateTime(2026, 12, 6))?.title, 'Special Meetings 2026');
    expect(bannerEvent([christmas, meetings()], DateTime(2026, 12, 10))?.title, 'Christmas');
    expect(bannerEvent([meetings()], DateTime(2026, 12, 10)), isNull);
  });

  testWidgets('event page: speaker, schedule and Songs for these meetings', (tester) async {
    phone(tester);
    setTestNow(DateTime(2026, 12, 6, 10));
    final repo = MockRepository();
    final state = AppState(repository: repo)..continueAsGuest();
    late ChurchEvent e;
    await tester.runAsync(() async => e = (await repo.events()).firstWhere((x) => x.hasBanner));
    await tester.pumpWidget(app(state, EventScreen(event: e)));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Special Meetings 2026'), findsWidgets);
    expect(find.textContaining('Bro. David Aravindam'), findsWidgets);
    await tester.scrollUntilVisible(find.text('Songs for these meetings'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Songs for these meetings'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Session 4'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Session 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Add an event: a picture is optional, Show on Home, and Notify phones', (tester) async {
    phone(tester);
    setTestNow(DateTime(2026, 12, 1, 10));
    final repo = MockRepository();
    final state = AppState(repository: repo)..signInAs(const UserProfile(name: 'Pastor', email: 'p@example.com'));
    await tester.pumpWidget(app(state, const AddBannerScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Choose a picture (optional)'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is TextField && w.controller?.text == 'Man of God'), findsOneWidget, reason: 'the speaker title starts filled in');
    await tester.enterText(find.byType(TextField).first, 'Christmas Service');
    await tester.pump();
    await tester.scrollUntilVisible(find.text('Notify phones'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('When it shows on Home'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('notify-now')), 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.byKey(const ValueKey('notify-now')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('notify-now')));
    await tester.pump();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('notify-preview')), 200, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Christmas Service · Dec 15'), findsOneWidget, reason: 'the preview says what phones will show');
    await tester.scrollUntilVisible(find.text('Before you publish'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('No picture'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Publish to Home'), 300, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Publish to Home'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Publish to Home'));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 300));
    }
    late List<ChurchEvent> events;
    await tester.runAsync(() async => events = await repo.events(drafts: true));
    final e = events.firstWhere((e) => e.title == 'Christmas Service');
    expect(e.banner, '');
    expect(e.onHome, isTrue, reason: 'no picture still shows on Home, as a card');
    late Map<String, dynamic> saved;
    await tester.runAsync(() async => saved = (await repo.admin.get('events', e.docId))!.data);
    expect((saved['push'] as Map)['now'], isTrue);
    expect(saved['notify'], isTrue, reason: 'when it shows and the evening before stay on');
    await tester.pump(const Duration(seconds: 4));
    expect(tester.takeException(), isNull);
  });

  testWidgets('notification settings: from Bethel and reminders on this phone', (tester) async {
    phone(tester);
    final state = AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Ruth Kumar', email: 'ruth@example.com'));
    await tester.pumpWidget(app(state, const NotificationSettingsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('FROM BETHEL'), findsOneWidget);
    expect(find.text('REMINDERS ON THIS PHONE'), findsOneWidget);
    expect(state.notify['trivia'], isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Events: take a banner off Home early, then show it again', (tester) async {
    phone(tester);
    setTestNow(DateTime(2026, 12, 6, 10));
    final repo = MockRepository();
    final state = AppState(repository: repo)..signInAs(const UserProfile(name: 'Pastor', email: 'p@example.com'));
    await tester.pumpWidget(app(state, const BannerListScreen()));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.textContaining('Showing on Home'), findsOneWidget);
    await tester.tap(find.text('Take off Home'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Take off Home').last);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.textContaining('Taken off Home'), findsWidgets);
    late List<ChurchEvent> events;
    await tester.runAsync(() async => events = await repo.events());
    expect(bannerEvent(events, DateTime(2026, 12, 6, 10)), isNull, reason: 'Home no longer shows it');
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show on Home again'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await tester.runAsync(() async => events = await repo.events());
    expect(bannerEvent(events, DateTime(2026, 12, 6, 10))?.title, 'Special Meetings 2026');
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('Home drops a banner as soon as an admin takes it off, with no pull to refresh', (tester) async {
    phone(tester);
    setTestNow(DateTime(2026, 12, 6, 10));
    final repo = MockRepository();
    final state = AppState(repository: repo)..signInAs(const UserProfile(name: 'Pastor', email: 'p@example.com'));
    await tester.pumpWidget(app(state, const Scaffold(body: HomeScreen())));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    expect(find.byType(EventBannerCard), findsOneWidget);
    repo.saveEvent('special-meetings-2026', {'bannerHidden': true}).ignore();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    expect(find.byType(EventBannerCard), findsNothing);
    // Off Home completely: not as a "today" card or a tile either.
    expect(find.textContaining('Special Meetings 2026'), findsNothing);
    // And it stays off after signing out and back in.
    await tester.runAsync(() => state.signOut());
    state.signInAs(const UserProfile(name: 'Grace Paul', email: 'g@example.com'));
    await tester.pumpWidget(app(state, Scaffold(key: UniqueKey(), body: const HomeScreen())));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    expect(find.byType(EventBannerCard), findsNothing);
    expect(find.textContaining('Special Meetings 2026'), findsNothing);
    repo.deleteEvent('special-meetings-2026').ignore();
    repo.saveEvent('special-meetings-2026', {'bannerHidden': false}).ignore();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    expect(find.byType(EventBannerCard), findsNothing, reason: 'deleted stays deleted');
  });
}
