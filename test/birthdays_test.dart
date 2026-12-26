import 'package:bethelprayerhouse/admin/admin_store.dart';
import 'package:bethelprayerhouse/admin/birthdays_admin.dart';
import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/clock.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/birthdays/birthday_parse.dart';
import 'package:bethelprayerhouse/birthdays/my_promises.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/home/home_order.dart';
import 'package:bethelprayerhouse/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  linkTests();

  group('reading birthdays', () {
    test('the ways people write a birthday', () {
      expect(parseBirthday('Dec 25'), (month: 12, day: 25, year: null));
      expect(parseBirthday('25 December 1990'), (month: 12, day: 25, year: 1990));
      expect(parseBirthday('12/25'), (month: 12, day: 25, year: null));
      expect(parseBirthday('25/12/1990'), (month: 12, day: 25, year: 1990), reason: '25 can only be the day');
      expect(parseBirthday('03/04', monthFirst: false), (month: 4, day: 3, year: null));
      expect(parseBirthday('1990-12-25'), (month: 12, day: 25, year: 1990));
      expect(parseBirthday('Feb 31'), (month: 2, day: 31, year: null), reason: 'the server says it isn’t real');
      expect(parseBirthday('sometime'), isNull);
    });

    test('CSV with a header, quotes and the columns found', () {
      final r = birthdaysFromLines([
        (1, 'Name,Birthday,Phone,Email,Parent'),
        (2, '"Raju, Samuel",Dec 25,+1 630 555 0101,sam@example.com,'),
        (3, 'Joel Kumari,Dec 27,,,grace@example.com'),
      ]);
      expect(r.columns, ['Name', 'Birthday', 'Phone', 'Email', 'Parent']);
      expect(r.rows.first.name, 'Raju, Samuel');
      expect((r.rows.first.month, r.rows.first.day, r.rows.first.line), (12, 25, 2));
      expect(r.rows.last.parent, 'grace@example.com');
    });

    test('JSON and XML', () {
      expect(birthdaysFromJson('[{"name":"Samuel","birthday":"Dec 25"},{"name":"Grace","month":12,"day":26}]').map((r) => (r.name, r.month, r.day)),
          [('Samuel', 12, 25), ('Grace', 12, 26)]);
      expect(birthdaysFromXml('<list>\n<person name="Samuel" birthday="Dec 25"/>\n</list>').single.line, 2);
    });

    test('the next birthday; Feb 29 on Feb 28', () {
      expect(nextBirthday(12, 25, DateTime(2026, 12, 24)), DateTime(2026, 12, 25));
      expect(nextBirthday(1, 3, DateTime(2026, 12, 24)), DateTime(2027, 1, 3));
      expect(nextBirthday(2, 29, DateTime(2027, 1, 10)), DateTime(2027, 2, 28));
    });

    test('a promise is on its day, and Feb 29 on Feb 28 in other years', () {
      const p = BirthdayPromise(year: 2027, month: 2, day: 29);
      expect(p.isOn(DateTime(2027, 2, 28)), isTrue);
      expect(p.isOn(DateTime(2028, 2, 28)), isFalse);
    });
  });

  test('the birthday card goes on top of Home', () {
    expect(orderHome(HomeSignals(now: DateTime(2026, 12, 25, 9), birthday: true)).first, HomeSection.birthday);
  });

  testWidgets('on the birthday: the welcome once, then Home with the promise', (tester) async {
    setTestNow(DateTime(2026, 12, 25, 9));
    addTearDown(() => setTestNow(null));
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    // Signed in to the demo repository too: only its own member has the Dec 25 birthday.
    final repo = MockRepository();
    await tester.runAsync(() => repo.signIn('sam@example.com', 'secret1'));
    final state = AppState(repository: repo)..signInAs(const UserProfile(name: 'Samuel Raju', email: 'sam@example.com'));
    await tester.pumpWidget(BethelApp(state: state));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(find.byType(BirthdayWelcomeScreen), findsOneWidget);
    expect(find.text('Happy birthday, Samuel'), findsOneWidget);
    // The demo's birthday and wedding anniversary are both on Dec 25: one welcome for the day.
    expect(find.textContaining('Today: your birthday and your anniversary'), findsOneWidget);
    await tester.tap(find.text('Open the promises'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(find.byType(BirthdayWelcomeScreen), findsNothing);
    expect(find.byType(BirthdayHomeCard), findsNWidgets(2));
    expect(find.text('A PROMISE FOR YOU · FROM THE ELDERS'), findsOneWidget);
    expect(find.text('A PROMISE FOR YOU BOTH · FROM THE ELDERS'), findsOneWidget);
    expect(find.text('20 years today'), findsOneWidget);
    expect(state.firstCelebrationOpen(DateTime(2026, 12, 25)), isFalse, reason: 'once that day');
  });

  testWidgets('a child without a phone: the welcome on the parent’s phone; a child with a phone: the card only', (tester) async {
    setTestNow(DateTime(2026, 12, 27, 9));
    addTearDown(() => setTestNow(null));
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final repo = MockRepository();
    await tester.runAsync(() => repo.signIn('sam@example.com', 'secret1'));
    final state = AppState(repository: repo)..signInAs(const UserProfile(name: 'Samuel Raju', email: 'sam@example.com'));
    await tester.pumpWidget(BethelApp(state: state));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
    // Jessie (10, no phone) and Sharon (14, her own phone) on the same day.
    expect(find.text('Happy birthday, Jessie!'), findsOneWidget);
    expect(find.textContaining('JESSIE TURNS 10'), findsOneWidget);
    expect(find.textContaining('Today: Jessie’s birthday and Sharon’s birthday'), findsOneWidget);
    await tester.tap(find.text('Go to Home'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(find.text('Jessie turns 10 today'), findsOneWidget);
    expect(find.text('Read it to Jessie today.'), findsOneWidget);
    expect(find.text('Sharon turns 14 today'), findsOneWidget);
    expect(find.text('Sharon got this promise on their phone too.'), findsOneWidget);
  });

  testWidgets('a parent who turned “My children’s birthdays” off gets nothing for them', (tester) async {
    setTestNow(DateTime(2026, 12, 27, 9));
    addTearDown(() => setTestNow(null));
    final repo = MockRepository();
    await tester.runAsync(() async {
      await repo.signIn('sam@example.com', 'secret1');
      await repo.setCelebration('celebrateChildren', false);
    });
    late List<BirthdayPromise> today;
    await tester.runAsync(() async => today = await repo.celebrationsToday());
    expect(today, isEmpty);
  });

  test('Promises: the order on Home, and keys', () {
    const mine = BirthdayPromise(year: 2026, month: 12, day: 25, key: '2026');
    const ours = BirthdayPromise(year: 2026, month: 12, day: 25, key: '2026-a-x', kind: 'anniversary', forName: 'Samuel & Grace', years: 20);
    const kid = BirthdayPromise(year: 2026, month: 12, day: 25, key: '2026-c-y', kind: 'child', forName: 'Jessie', age: 10, hasApp: false);
    expect(([kid, ours, mine]..sort((a, b) => a.order.compareTo(b.order))).map((p) => p.kind), ['birthday', 'anniversary', 'child']);
    expect(celebrationTitle(kid, 'Samuel'), 'Jessie turns 10 today');
    expect(celebrationTitle(ours, 'Samuel'), '20 years today');
    expect(celebrationTitle(mine, 'Samuel'), 'Happy birthday, Samuel');
  });

  group('reading a family file', () {
    test('the template: a family with parents, a couple and their anniversary', () {
      final lines = [for (final (i, l) in birthdayTemplateText.trim().split('\n').indexed) (i + 1, l)];
      final r = birthdaysFromLines(lines);
      expect(r.columns, ['Name', 'Birthday', 'Phone', 'Email', 'Child', 'Parent 1', 'Parent 2', 'Spouse', 'Anniversary']);
      final jessie = r.rows.firstWhere((x) => x.name == 'Jessie Kumar');
      expect((jessie.month, jessie.day, jessie.year, jessie.child), (12, 30, 2016, true));
      expect((jessie.parent, jessie.parent2), ('Vinod Kumar', 'Madhavi Kumar'));
      final vinod = r.rows.firstWhere((x) => x.name == 'Vinod Kumar');
      expect(vinod.spouse, 'Madhavi Kumar');
      expect(vinod.anniversary, (month: 1, day: 2, year: 2001));
      expect(vinod.toJson()['anniversaryMonth'], 1);
    });

    test('a “Wedding date” column is never read as the birthday', () {
      final r = birthdaysFromLines([(1, 'Name,Wedding date,Birthday'), (2, 'Grace,June 14 2001,Dec 26')]);
      expect((r.rows.single.month, r.rows.single.day), (12, 26));
      expect(r.rows.single.anniversary, (month: 6, day: 14, year: 2001));
    });

    test('JSON and XML with families', () {
      final j = birthdaysFromJson('[{"name":"Jessie","birthday":"Dec 30","child":true,"parent":"Vinod","parent2":"Madhavi"}]').single;
      expect((j.child, j.parent, j.parent2), (true, 'Vinod', 'Madhavi'));
      final x = birthdaysFromXml('<list><person name="Vinod" spouse="Madhavi" anniversary="Jan 2 2001"/></list>').single;
      expect((x.spouse, x.anniversary), ('Madhavi', (month: 1, day: 2, year: 2001)));
    });
  });

  testWidgets('the demo upload links children to parents and makes couples', (tester) async {
    final repo = MockRepository();
    final lines = [for (final (i, l) in birthdayTemplateText.trim().split('\n').indexed) (i + 1, l)];
    final rows = [for (final r in birthdaysFromLines(lines).rows) r.toJson()];
    late Map<String, dynamic> r;
    await tester.runAsync(() async => r = await repo.admin.importBirthdays(rows, save: true));
    expect(r['families'], 3, reason: 'Jessie, Sharon and Nathan');
    expect(r['couples'], 1, reason: 'Vinod and Madhavi, once');
    expect(r['problems'], isEmpty);
  });

  testWidgets('admin: the Anniversaries tab', (tester) async {
    setTestNow(DateTime(2026, 12, 24, 9));
    addTearDown(() => setTestNow(null));
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final state = AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Pastor John', email: 'p@example.com'));
    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: const BirthdaysAdminScreen())));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.tap(find.text('Anniversaries'));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Samuel & Grace'), findsOneWidget);
    expect(find.textContaining('20 years'), findsOneWidget);
    expect(find.text('Vinod & Madhavi'), findsOneWidget, reason: 'Jan 2 is within 30 days');
  });

  testWidgets('admin: the phone has no file upload, only the web admin does', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final state = AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Pastor John', email: 'p@example.com'));
    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: const BirthdayListScreen())));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Upload file'), findsNothing);
    expect(find.text('Download the template'), findsNothing);
    expect(find.text('Upload files in the web admin (on a computer).'), findsOneWidget);
    expect(find.text('Add a couple'), findsOneWidget);
    expect(find.text('Add person'), findsOneWidget);
  });

  testWidgets('admin: a person with a photo slot, parents and a spouse', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final repo = MockRepository();
    final state = AppState(repository: repo)..signInAs(const UserProfile(name: 'Pastor John', email: 'p@example.com'));
    late AdminDoc jessie;
    await tester.runAsync(() async => jessie = (await repo.admin.get('birthdays', 'b-jessie'))!);
    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: BirthdayPersonScreen(existing: jessie))));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Add a photo'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Madhavi Kumar'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Vinod Kumar'), findsOneWidget);
    expect(find.text('Madhavi Kumar'), findsOneWidget);
    // Take Madhavi off, save: only Vinod is her parent now.
    await tester.scrollUntilVisible(find.byTooltip('Remove Madhavi Kumar as a parent'), 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove Madhavi Kumar as a parent'));
    await tester.pump();
    final save = find.text('Save');
    await tester.scrollUntilVisible(save, 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(save);
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump(const Duration(milliseconds: 300));
    }
    late AdminDoc after;
    await tester.runAsync(() async => after = (await repo.admin.get('birthdays', 'b-jessie'))!);
    expect(after.strings('parentIds'), ['b-vinod']);
    expect(after.integer('year'), 2016);
  });

  testWidgets('admin: a couple can’t be saved without choosing the wedding date', (tester) async {
    _phone(tester);
    final repo = MockRepository();
    final state = AppState(repository: repo)..signInAs(const UserProfile(name: 'Pastor John', email: 'p@example.com'));
    late AdminDoc c;
    late int before;
    await tester.runAsync(() async {
      final all = await repo.admin.list('anniversaries');
      c = all.first;
      before = all.length;
    });
    // A new couple with the people chosen and no date: an existing one without its id or date.
    final undated = AdminDoc(c.id, {...c.data, 'month': 0, 'day': 0});
    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: CoupleScreen(existing: undated))));
    await _settle(tester);
    expect(find.text('Month'), findsOneWidget);
    expect(find.text('Day'), findsOneWidget);
    final save = find.text('Save');
    await tester.scrollUntilVisible(save, 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Choose the wedding date: the month and the day.'), findsOneWidget);
    await tester.runAsync(() async {
      final all = await repo.admin.list('anniversaries');
      expect(all.length, before);
      expect(all.firstWhere((x) => x.id == c.id).integer('month'), greaterThan(0), reason: 'nothing was saved');
    });
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('admin: a new person starts with no birthday, never today', (tester) async {
    _phone(tester);
    final state = AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Pastor John', email: 'p@example.com'));
    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: const BirthdayPersonScreen())));
    await _settle(tester);
    expect(find.text('No birthday'), findsOneWidget);
  });

  testWidgets('admin: the next birthdays with cake and promise', (tester) async {
    setTestNow(DateTime(2026, 12, 24, 9));
    addTearDown(() => setTestNow(null));
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final state = AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Pastor John', email: 'p@example.com'));
    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: const BirthdaysAdminScreen())));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('TOMORROW'), findsOneWidget);
    expect(find.text('Samuel Raju'), findsOneWidget);
    expect(find.textContaining('cake planned'), findsOneWidget);
    expect(find.text('No promise'), findsWidgets);
    expect(find.text('David Paul'), findsNothing, reason: 'celebrations off');
  });
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void linkTests() {
  test('names match without titles or spacing; only an admin links', () {
    expect(normName('Bro.  Vinod  Kumar'), 'vinod kumar');
    expect(normName('Sis. Grace Kumari'), normName('grace kumari'));
    final ruth = const AdminDoc('b-ruth', {'name': 'Ruth Kumari'});
    final accounts = [
      {'uid': 'r1', 'name': 'Ruth Kumari', 'contact': ''},
      {'uid': 'x', 'name': 'Ruth K', 'contact': ''},
    ];
    expect(nameMatches(ruth, accounts, {}).map((a) => a['uid']), ['r1']);
    expect(nameMatches(ruth, accounts, {'r1'}), isEmpty, reason: 'already linked to someone else');
    expect(nameMatches(const AdminDoc('b', {'name': 'Ruth Kumari', 'notUids': ['r1']}), accounts, {}), isEmpty, reason: 'Not them');
    // Two Johns on the list and one John in the app: no suggestion for either.
    final f = FamilyList([const AdminDoc('j1', {'name': 'John Paul'}), const AdminDoc('j2', {'name': 'John Paul'})], const [], [
      {'uid': 'u', 'name': 'John Paul', 'contact': ''},
    ]);
    expect(f.possibleMatches, isEmpty);
  });

  test('a first name in the family matches its surname, not another family', () {
    expect(namesAgree('nathan', 'nathan somepalli', {'somepalli'}), isTrue);
    expect(namesAgree('nathan', 'nathan paul', {'somepalli'}), isFalse);
    expect(namesAgree('nathan somepalli', 'nathan', {}), isTrue);
    final f = FamilyList([
      const AdminDoc('v', {'name': 'Vinod Somepalli'}),
      const AdminDoc('n', {'name': 'Nathan', 'parentIds': ['v']}),
    ], const [], [
      {'uid': 'u1', 'name': 'Nathan Somepalli', 'contact': ''},
      {'uid': 'u2', 'name': 'Nathan Paul', 'contact': ''},
    ]);
    expect(f.surnamesOf(f.byId['n']!), {'somepalli'});
    expect(f.possibleMatches.map((m) => m.$2['uid']), ['u1']);
  });

  testWidgets('possible matches: link Ruth to her app account', (tester) async {
    _phone(tester);
    final repo = MockRepository();
    final state = AppState(repository: repo)..signInAs(const UserProfile(name: 'Pastor John', email: 'p@example.com'));
    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: const BirthdayListScreen())));
    await _settle(tester);
    expect(find.text('1 person may already be in the app'), findsOneWidget);
    await tester.tap(find.text('1 person may already be in the app'));
    await tester.pumpAndSettle();
    expect(find.textContaining('App: Ruth Kumari'), findsOneWidget);
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Link'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Link'));
    await _settle(tester);
    expect(find.text('Linked'), findsOneWidget);
    late AdminDoc ruth;
    await tester.runAsync(() async => ruth = (await repo.admin.get('birthdays', 'b-ruth'))!);
    expect(ruth.str('uid'), 'p-ruth');
  });

  testWidgets('a person: unlink stops linking by phone again', (tester) async {
    _phone(tester);
    final repo = MockRepository();
    final state = AppState(repository: repo)..signInAs(const UserProfile(name: 'Pastor John', email: 'p@example.com'));
    late AdminDoc sharon;
    await tester.runAsync(() async => sharon = (await repo.admin.get('birthdays', 'b-sharon'))!);
    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: BirthdayPersonScreen(existing: sharon))));
    await _settle(tester);
    await tester.scrollUntilVisible(find.text('Unlink'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Linked to Sharon Kumar'), findsOneWidget);
    await tester.ensureVisible(find.text('Unlink'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unlink'));
    await tester.pump();
    expect(find.text('Find their account'), findsOneWidget);
    final save = find.text('Save');
    await tester.scrollUntilVisible(save, 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(save);
    await _settle(tester);
    late AdminDoc after;
    await tester.runAsync(() async => after = (await repo.admin.get('birthdays', 'b-sharon'))!);
    expect(after.str('uid'), '');
    expect(after.flag('noAutoLink'), isTrue);
  });
}
