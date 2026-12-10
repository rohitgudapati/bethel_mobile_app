import 'package:bethelprayerhouse/admin/admin_store.dart';
import 'package:bethelprayerhouse/admin/announcements_admin.dart';
import 'package:bethelprayerhouse/app/account_sync.dart';
import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/clock.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/moderation/content_filter.dart';
import 'package:bethelprayerhouse/screens/events_screen.dart';
import 'package:bethelprayerhouse/screens/notifications_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The bell (announcement message, swipe, Clear all, 30 days), removing announcements,
/// deleting a song book, and the word filter.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    setTestNow(DateTime(2026, 12, 9, 18));
  });
  tearDown(() => setTestNow(null));

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
  }

  AppState member() => AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Mary', email: 'm@example.com'));
  final now = DateTime.now();
  final items = [
    NotificationItem(id: stableNoticeId('a1'), title: 'Carol night moved to Saturday', detail: 'Same time, 6 PM, in the hall.', at: now.subtract(const Duration(hours: 1)), kind: 'announcement', route: 'watch'),
    NotificationItem(id: stableNoticeId('a2'), title: 'Welcome to the new app', detail: 'Tell your friends!', at: now.subtract(const Duration(days: 2)), kind: 'announcement', route: 'home'),
    NotificationItem(id: stableNoticeId('e1'), title: 'Youth retreat', detail: 'Sat · 10 AM', at: now.subtract(const Duration(days: 3)), kind: 'event'),
  ];

  test('notification ids stay the same on every launch and phone', () {
    expect(stableNoticeId('abc123'), stableNoticeId('abc123'));
    expect(stableNoticeId('abc123'), isNot(stableNoticeId('abc124')));
    expect(stableNoticeId('x'), greaterThanOrEqualTo(0));
  });

  testWidgets('tapping an announcement opens its full message, with an Open button for Watch', (tester) async {
    phone(tester);
    NotificationItem? opened;
    final state = member();
    await tester.pumpWidget(AppScope(
      state: state,
      child: MaterialApp(theme: BethelTheme.light(), home: Builder(builder: (context) {
        return Scaffold(body: Center(child: FilledButton(
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => NotificationsScreen(items: items, onOpen: (n) => opened = n))),
          child: const Text('bell'),
        )));
      })),
    ));
    await tester.tap(find.text('bell'));
    await settle(tester);
    await tester.tap(find.text('Carol night moved to Saturday'));
    await settle(tester);
    expect(find.byKey(const Key('notice-body')), findsOneWidget);
    expect(find.text('Same time, 6 PM, in the hall.'), findsWidgets);
    expect(state.readNotifications, contains(stableNoticeId('a1')));
    await tester.tap(find.text('Open Watch'));
    await settle(tester);
    expect(opened?.route, 'watch');

    // A Home announcement only needs Done: nothing else opens.
    opened = null;
    await tester.tap(find.text('bell'));
    await settle(tester);
    await tester.tap(find.text('Welcome to the new app'));
    await settle(tester);
    expect(find.text('Done'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await settle(tester);
    expect(opened, isNull);
    expect(find.text('Notifications'), findsOneWidget);
  });

  testWidgets('swipe removes one; Clear all empties the bell; new ones still show', (tester) async {
    phone(tester);
    final state = member();
    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: NotificationsScreen(items: items, onOpen: (_) {}))));
    await settle(tester);
    expect(find.text('Youth retreat'), findsOneWidget);
    await tester.drag(find.text('Youth retreat'), const Offset(-600, 0));
    await settle(tester);
    expect(find.text('Youth retreat'), findsNothing);
    expect(state.hiddenNotifications, contains(stableNoticeId('e1')));

    await tester.tap(find.byKey(const Key('notices-clear')));
    await settle(tester);
    await tester.tap(find.text('Clear all').last);
    await settle(tester);
    expect(find.text('You’re all caught up'), findsOneWidget);

    final later = NotificationItem(id: 99, title: 'New one', detail: '', at: DateTime.now().add(const Duration(minutes: 1)), kind: 'announcement');
    expect(state.visibleNotifications([...items, later]).map((n) => n.title), ['New one']);
  });

  test('swiped and cleared follow the member to their other phone', () {
    final m = mergeLibraries({'notesHidden': [1, 2], 'notesCleared': 100}, {'notesHidden': [2, 3], 'notesCleared': 500});
    expect((m['notesHidden'] as List).toSet(), {1, 2, 3});
    expect(m['notesCleared'], 500);
    expect(syncedLibraryKeys, containsAll(['notesHidden', 'notesCleared']));
  });

  testWidgets('Events with nothing planned says so instead of a blank page', (tester) async {
    phone(tester);
    final state = AppState(repository: _NoEvents());
    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: const EventsScreen())));
    await settle(tester);
    expect(find.text('No upcoming events'), findsOneWidget);
  });

  test('removing an announcement takes it out of the bell too (new and old entries)', () async {
    final store = MemoryAdminStore();
    final id = await store.save('announcements', '', {'title': 'Test', 'body': 'Hello', 'status': 'sent'}, summary: 'x');
    await store.save('notifications', id, {'title': 'Test', 'kind': 'announcement'}, summary: 'x');
    await store.save('notifications', 'old1', {'title': 'Test', 'kind': 'announcement'}, summary: 'x');
    await store.save('notifications', 'other', {'title': 'Other', 'kind': 'announcement'}, summary: 'x');
    await removeAnnouncement(store, (await store.get('announcements', id))!);
    expect(await store.get('announcements', id), isNull);
    expect(await store.get('notifications', id), isNull);
    expect(await store.get('notifications', 'old1'), isNull);
    expect(await store.get('notifications', 'other'), isNotNull);
    expect((await store.deleted()).map((d) => d.str('collection')), containsAll(['announcements', 'notifications']));
  });

  test('deleting a song book removes its songs and Recently deleted brings all of it back', () async {
    final store = MemoryAdminStore();
    await store.save('songBooks', 'hymns', {'title': 'Hymns', 'songCount': 2}, summary: 'x');
    await store.save('songs', 'hymns-1', {'bookId': 'hymns', 'title': 'One'}, summary: 'x');
    await store.save('songs', 'hymns-2', {'bookId': 'hymns', 'title': 'Two'}, summary: 'x');
    await store.save('songs', 'other-1', {'bookId': 'other', 'title': 'Stays'}, summary: 'x');
    final r = await store.deleteSongBook('hymns');
    expect(r['removed'], 2);
    expect(await store.get('songBooks', 'hymns'), isNull);
    expect(await store.get('songs', 'hymns-1'), isNull);
    expect(await store.get('songs', 'other-1'), isNotNull);
    final entry = (await store.deleted()).firstWhere((d) => d.str('collection') == 'songBooks');
    await store.restore(entry);
    expect((await store.get('songBooks', 'hymns'))?.str('title'), 'Hymns');
    expect(await store.get('songs', 'hymns-2'), isNotNull);
    expect((await store.deleted()).where((d) => d.str('collection') == 'songBooks'), isEmpty);
  });

  test('word filter: blocks rude words, not normal ones that contain them', () {
    expect(hasBlockedWords('This is sh1t'), isTrue);
    expect(hasBlockedWords('What the FUCK'), isTrue);
    expect(hasBlockedWords('Please pray for my grandmother in Scunthorpe'), isFalse);
    expect(hasBlockedWords('Assess the class passage in Essex'), isFalse);
    expect(hasBlockedWords('Praise God for healing!'), isFalse);
  });

  test('announcement Open button only where it goes somewhere', () {
    expect(NotificationsScreen.openLabel('watch'), 'Open Watch');
    expect(NotificationsScreen.openLabel('prayer'), 'Open the Prayer wall');
    expect(NotificationsScreen.openLabel('home'), isNull);
    expect(NotificationsScreen.openLabel(''), isNull);
  });
}

class _NoEvents extends MockRepository {
  @override
  Future<List<ChurchEvent>> events({bool drafts = false}) async => const [];
}
