import 'package:bethelprayerhouse/admin/admin_store.dart';
import 'package:bethelprayerhouse/admin/rsvp_admin.dart';
import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/events/rsvp_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('food is planned for everyone coming plus half of maybe', () {
    final s = rsvpSummary(const [
      AdminDoc('a', {'answer': 'yes', 'people': 4}),
      AdminDoc('b', {'answer': 'yes', 'people': 1}),
      AdminDoc('c', {'answer': 'maybe', 'people': 3}),
      AdminDoc('d', {'answer': 'no', 'people': 0}),
    ]);
    expect((s.coming, s.maybe, s.no, s.families, s.plan), (5, 3, 1, 2, 7));
  });

  testWidgets('Are you coming? Coming with the family, then change to Can’t come', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final repo = MockRepository();
    final state = AppState(repository: repo)..signInAs(const UserProfile(name: 'Sam Lee', email: 'sam@example.com'));
    late List<ChurchEvent> events;
    await tester.runAsync(() async => events = await repo.events());
    final christmas = events.firstWhere((e) => e.rsvp);
    expect(christmas.rsvpComing, 82);

    await tester.pumpWidget(AppScope(
      state: state,
      child: MaterialApp(theme: BethelTheme.light(), home: Scaffold(body: Padding(padding: const EdgeInsets.all(20), child: RsvpCard(event: christmas)))),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    await tester.pumpAndSettle();
    expect(find.text('ARE YOU COMING?'), findsOneWidget);
    expect(find.text('82 people coming so far. Your answer helps the church plan food and seats.'), findsOneWidget);

    await tester.tap(find.text('Coming'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('One more'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('One more'));
    await tester.pumpAndSettle();
    expect(find.text('from my family, me included'), findsOneWidget);
    expect(find.text('85 people coming so far. You can change this any time.'), findsOneWidget);
    late Rsvp? mine;
    await tester.runAsync(() async => mine = await repo.myRsvp(christmas));
    expect((mine!.answer, mine!.people), ('yes', 3));

    await tester.tap(find.text('Can’t come'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('One more'), findsNothing);
    expect(find.text('82 people coming so far. You can change this any time.'), findsOneWidget);
    await tester.runAsync(() async => mine = await repo.myRsvp(christmas));
    expect(mine!.answer, 'no');
  });
}
