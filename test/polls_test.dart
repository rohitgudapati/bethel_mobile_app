import 'package:bethelprayerhouse/admin/admin_store.dart';
import 'package:bethelprayerhouse/admin/polls_admin.dart';
import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/clock.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/home/poll_card.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(AppState state, Widget child) => AppScope(
      state: state,
      child: MaterialApp(theme: BethelTheme.light(), home: Scaffold(body: SingleChildScrollView(padding: const EdgeInsets.all(20), child: child))),
    );

void main() {
  test('changing an answer moves the vote, it never counts twice', () {
    final p = Poll(id: 'p', question: 'Q', options: const ['A', 'B', 'C'], closesAt: DateTime(2030), counts: const [3, 1, 0]);
    final a = p.answered(1);
    expect(a.counts, [3, 2, 0]);
    expect(a.answered(2).counts, [3, 1, 1]);
    expect(a.answered(2).total, 5);
  });

  testWidgets('admin asks a poll; a member answers on Home, sees the bars, can change it', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final repo = MockRepository();
    final state = AppState(repository: repo)..signInAs(const UserProfile(name: 'Sam Lee', email: 'sam@example.com'));
    await tester.runAsync(() => repo.admin.save(
          'polls',
          'picnic',
          {
            'question': 'Which Saturday for the church picnic?',
            'options': ['Sat, Jan 10', 'Sat, Jan 17', 'Sat, Jan 24'],
            'closesAt': appNow().add(const Duration(days: 3)),
            'counts': [5, 3, 1],
            'createdAt': appNow(),
          },
          summary: 'Asked the poll',
        ));
    late Poll? poll;
    await tester.runAsync(() async => poll = await repo.openPoll());
    expect(poll?.question, 'Which Saturday for the church picnic?');
    expect(poll?.myChoice, isNull);

    await tester.pumpWidget(_app(state, PollCard(poll: poll!)));
    await tester.pumpAndSettle();
    expect(find.text('Tap one · anonymous · results show after you answer'), findsOneWidget);
    expect(find.textContaining('%'), findsNothing, reason: 'no results before answering');

    await tester.tap(find.text('Sat, Jan 10'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.text('60%'), findsOneWidget, reason: '6 of 10');
    expect(find.text('10 answers · you chose Sat, Jan 10 · tap to change'), findsOneWidget);

    await tester.tap(find.text('Sat, Jan 24'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.text('10 answers · you chose Sat, Jan 24 · tap to change'), findsOneWidget);
    await tester.runAsync(() async => poll = await repo.openPoll());
    expect(poll!.counts, [5, 3, 2]);
    expect(poll!.myChoice, 2);
  });

  testWidgets('Church admin › Quick polls: results, and Close now takes it off Home', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final repo = MockRepository();
    final state = AppState(repository: repo)..signInAs(const UserProfile(name: 'Sam Lee', email: 'sam@example.com'));
    await tester.runAsync(() => repo.admin.save(
          'polls',
          'picnic',
          {
            'question': 'Picnic day?',
            'options': ['Jan 10', 'Jan 17'],
            'closesAt': appNow().add(const Duration(days: 3)),
            'counts': [3, 1],
            'createdAt': appNow(),
          },
          summary: 'Asked the poll',
        ));
    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: const PollsAdminScreen())));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.text('Picnic day?'), findsOneWidget);
    expect(find.text('3 · 75%'), findsOneWidget);
    await tester.tap(find.text('Close now'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close poll'));
    // The save, then the list loading again: let each finish.
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 500));
    }
    await tester.pumpAndSettle();
    late Poll? open;
    await tester.runAsync(() async => open = await repo.openPoll());
    expect(open, isNull, reason: 'closed: off Home');
    // Opened again, the poll shows as closed with its results.
    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: PollsAdminScreen(key: UniqueKey()))));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.text('Closed'), findsOneWidget);
    expect(find.text('Close now'), findsNothing);
  });

  testWidgets('edit before and after answers (votes kept), and delete', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final repo = MockRepository();
    final state = AppState(repository: repo)..signInAs(const UserProfile(name: 'Sam Lee', email: 'sam@example.com'));
    Future<void> poll(String id, List<int> counts) => repo.admin.save(
          'polls',
          id,
          {
            'question': 'Picnic $id?',
            'options': ['Jan 10', 'Jan 17'],
            'closesAt': appNow().add(const Duration(days: 3)),
            'counts': counts,
            'createdAt': appNow(),
          },
          summary: 'Asked the poll',
        );
    await tester.runAsync(() => poll('fresh', [0, 0]));
    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: const PollsAdminScreen())));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsOneWidget);
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(find.text('Edit poll'), findsOneWidget);
    expect(find.text('Jan 17'), findsOneWidget, reason: 'answers filled in');

    // Answered: still editable. The answers stay (no remove button), the votes are kept, and a
    // new answer can be added.
    await tester.runAsync(() => poll('fresh', [3, 1]));
    // A new app (the Edit screen is still open in the old one).
    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(key: UniqueKey(), theme: BethelTheme.light(), home: PollsAdminScreen(key: UniqueKey()))));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(find.textContaining('4 people have answered'), findsOneWidget);
    expect(find.byTooltip('Remove answer 1'), findsNothing);
    await tester.enterText(find.widgetWithText(TextFormField, 'Jan 17'), 'Jan 17 (Sat)');
    await tester.tap(find.text('Add an answer'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, 'Jan 24');
    await tester.scrollUntilVisible(find.text('Save changes'), 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump(const Duration(milliseconds: 300));
    }
    late AdminDoc? saved;
    await tester.runAsync(() async => saved = await repo.admin.get('polls', 'fresh'));
    expect(saved!.strings('options'), ['Jan 10', 'Jan 17 (Sat)', 'Jan 24']);
    expect(pollCountsOf(saved!), [3, 1, 0], reason: 'the votes stay');
    expect(saved!.integer('total'), 4);
    await tester.pumpAndSettle();

    // Delete: asks first, then it goes to Recently deleted.
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.textContaining('with its 4 answers'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Delete').last);
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.runAsync(() async => saved = await repo.admin.get('polls', 'fresh'));
    expect(saved, isNull);
    late List<AdminDoc> deleted;
    await tester.runAsync(() async => deleted = await repo.admin.deleted());
    expect(deleted.any((d) => d.str('docId') == 'fresh'), isTrue, reason: 'can be put back');
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });
}
