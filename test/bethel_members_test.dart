import 'package:bethelprayerhouse/admin/admin_store.dart';
import 'package:bethelprayerhouse/admin/bethel_admin.dart';
import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/screens/gallery_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<(MockRepository, AppState)> pump(WidgetTester tester, Widget page, {MockRepository? repo}) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final r = repo ?? MockRepository();
    final state = AppState(repository: r)..signInAs(const UserProfile(name: 'Samuel Raju', email: 'sam@example.com', phone: '+15125550142'));
    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(key: UniqueKey(), theme: BethelTheme.light(), home: page)));
    await settle(tester);
    return (r, state);
  }

  testWidgets('photos for Bethel members only: ask to join, then the request is waiting', (tester) async {
    // The demo's person is an admin, and admins always see the photos: be a member here.
    final repo = MockRepository()..adminsAreBethel = false;
    await tester.runAsync(() => repo.admin.save('church', 'bethelOnly', {'photos': true}, summary: 'on'));
    await pump(tester, const GalleryScreen(), repo: repo);
    expect(find.text('For Bethel members'), findsOneWidget);
    await tester.tap(find.text('I attend Bethel · Ask to join'));
    await settle(tester);
    expect(find.text('Samuel Raju'), findsOneWidget, reason: 'name filled in');
    await tester.tap(find.text('I come on Sundays'));
    await tester.tap(find.text('Send request'));
    await settle(tester);
    expect(find.text('Request sent · usually within a day'), findsWidgets);
    late BethelStatus s;
    await tester.runAsync(() async => s = await repo.bethelStatus());
    expect((s.asked, s.member, s.galleryLocked), (true, false, true));
  });

  testWidgets('admin: Add moves a request onto the list, and the gallery opens', (tester) async {
    final repo = MockRepository();
    await tester.runAsync(() async {
      await repo.admin.save('church', 'bethelOnly', {'photos': true}, summary: 'on');
      await repo.askToJoin(name: 'Samuel Raju', phone: '', reason: 'I come on Sundays');
    });
    await pump(tester, const BethelMembersScreen(), repo: repo);
    expect(find.text('ASKING TO JOIN'), findsOneWidget);
    expect(find.text('Grace Paul'), findsOneWidget);
    expect(find.text('Samuel Raju'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Add').last);
    await settle(tester);
    late BethelStatus s;
    await tester.runAsync(() async => s = await repo.bethelStatus());
    expect((s.member, s.galleryLocked), (true, false));
  });

  testWidgets('Bethel only: the switches and the counts', (tester) async {
    await pump(tester, const BethelOnlyScreen());
    expect(find.text('Photos for Bethel members only'), findsOneWidget);
    expect(find.text('3'), findsWidgets, reason: 'three people on the demo list');
  });

  test('list lines: visitor, role, since', () {
    expect(bethelLine(const AdminDoc('a', {'visitorUntil': '2027-03-01'})), 'Visitor until Mar 1');
    expect(bethelLine(const AdminDoc('b', {'role': 'Elder'})), 'Elder');
    expect(bethelLine(AdminDoc('c', {'source': 'list', 'since': DateTime(2024, 1, 7)})), 'Since Jan 2024 · from church list');
  });
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pump(const Duration(milliseconds: 300));
  }
}
