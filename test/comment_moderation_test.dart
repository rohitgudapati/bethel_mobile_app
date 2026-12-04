import 'package:bethelprayerhouse/admin/comments_admin.dart';
import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/screens/watch_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Video comments: members report, admins hide, put back or delete (Google Play's
/// user-generated content policy).
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  AppState member() => AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Sam', email: 's@example.com'));

  /// Lets the demo's short delays (Future.delayed) run, then draws the result.
  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await tester.pumpAndSettle();
  }

  /// A signed-in member; in debug the demo makes everyone an admin, so take that back.
  Future<AppState> plainMember(WidgetTester tester) async {
    final state = member();
    await tester.runAsync(() => state.refreshAdmin());
    state.isAdmin = false;
    return state;
  }

  Widget app(AppState state, Widget home) => AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: home));
  final sermon = Sermon(id: 1, title: 'Walking in the light', preacher: 'Pastor', date: DateTime(2026, 11, 29), image: 'assets/sermon-hero.png');

  test('a report waits for an admin, and two reports hide the comment for everyone', () async {
    final repo = MockRepository();
    final comments = await repo.sermonComments(1);
    expect(comments.map((c) => c.id), containsAll(['c-grace', 'c-daniel']));
    expect(comments.any((c) => c.isMine), isFalse);

    await repo.reportSermonComment(1, 'c-daniel');
    var reported = await repo.admin.listGroup('comments', where: {'needsReview': true});
    expect(reported.single.id, 'c-daniel');
    expect(reported.single.str('_collection'), 'videos/s1/comments');
    expect((await repo.sermonComments(1)).map((c) => c.id), contains('c-daniel'));

    await repo.reportSermonComment(1, 'c-daniel');
    expect((await repo.sermonComments(1)).map((c) => c.id), isNot(contains('c-daniel')));
    reported = await repo.admin.listGroup('comments', where: {'hidden': true});
    expect(reported.single.str('hiddenReason'), 'Hidden after 2 reports');
  });

  test('own comments are marked as yours; admins can hide and delete', () async {
    final state = member();
    final repo = state.repo as MockRepository;
    await repo.addSermonComment(1, 'Amen');
    final mine = (await repo.sermonComments(1)).firstWhere((c) => c.text == 'Amen');
    expect(mine.isMine, isTrue);

    final grace = (await repo.sermonComments(1)).firstWhere((c) => c.id == 'c-grace');
    await repo.hideSermonComment(1, grace);
    expect((await repo.sermonComments(1)).map((c) => c.id), isNot(contains('c-grace')));
    await repo.deleteSermonComment(1, mine);
    expect((await repo.sermonComments(1)).map((c) => c.text), isNot(contains('Amen')));
    expect((await repo.admin.deleted()).first.str('collection'), 'videos/s1/comments');
  });

  testWidgets('a member reports a comment from its menu and it disappears for them', (tester) async {
    phone(tester);
    final state = await plainMember(tester);
    await tester.pumpWidget(app(state, SermonDetailScreen(sermon: sermon)));
    await settle(tester);

    final daniel = find.text('Sharing this with my small group.');
    await tester.scrollUntilVisible(daniel, 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('Hide (admin)'), findsNothing);
    await tester.tap(find.byTooltip('More for Daniel’s comment'));
    await tester.pumpAndSettle();
    expect(find.text('Hide (admin)'), findsNothing);
    await tester.tap(find.text('Report'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Report'));
    await settle(tester);

    expect(daniel, findsNothing);
    expect(state.reportedComments, contains('c-daniel'));
    final waiting = (await tester.runAsync(() => state.repo.admin.listGroup('comments', where: {'needsReview': true})))!;
    expect(waiting.single.id, 'c-daniel');
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('admins see Hide and Delete on comments', (tester) async {
    phone(tester);
    final state = member()..isAdmin = true;
    await tester.pumpWidget(app(state, SermonDetailScreen(sermon: sermon)));
    await settle(tester);
    final grace = find.textContaining('exactly what I needed');
    await tester.scrollUntilVisible(grace, 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More for Grace’s comment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hide (admin)'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Hide'));
    await settle(tester);
    expect(grace, findsNothing);
    final hidden = (await tester.runAsync(() => state.repo.admin.listGroup('comments', where: {'hidden': true})))!;
    expect(hidden.single.id, 'c-grace');
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Church admin › Video comments: keep a reported comment, or hide and put it back', (tester) async {
    phone(tester);
    final state = member()..isAdmin = true;
    final repo = state.repo as MockRepository;
    await tester.runAsync(() async {
      await repo.sermonComments(1);
      await repo.reportSermonComment(1, 'c-grace');
      await repo.reportSermonComment(1, 'c-daniel');
    });
    Future<List<String>> visible() async => (await tester.runAsync(() => repo.sermonComments(1)))!.map((c) => c.id).toList();

    await tester.pumpWidget(app(state, const CommentsAdminScreen()));
    await settle(tester);
    expect(find.text('Reported once'), findsNWidgets(2));

    // Hide Daniel's: it moves to Hidden.
    final danielCard = find.ancestor(of: find.text('Sharing this with my small group.'), matching: find.byType(Column)).first;
    await tester.tap(find.descendant(of: danielCard, matching: find.text('Hide')));
    await settle(tester);
    expect(find.text('Sharing this with my small group.'), findsNothing);
    expect(await visible(), isNot(contains('c-daniel')));

    // Keep Grace's: it leaves the list and stays visible.
    await tester.tap(find.text('Keep it'));
    await settle(tester);
    expect(find.text('Nothing reported. Comments members report come here.'), findsOneWidget);
    expect(await visible(), contains('c-grace'));

    await tester.tap(find.text('Hidden'));
    await settle(tester);
    expect(find.text('Hidden by an admin'), findsOneWidget);
    await tester.tap(find.text('Put it back'));
    await settle(tester);
    expect(find.text('Nothing hidden.'), findsOneWidget);
    expect(await visible(), contains('c-daniel'));
  });
}
