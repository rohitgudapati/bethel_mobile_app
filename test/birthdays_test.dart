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
    await tester.tap(find.text('Open my promise'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(find.byType(BirthdayWelcomeScreen), findsNothing);
    expect(find.byType(BirthdayHomeCard), findsOneWidget);
    expect(find.text('A PROMISE FOR YOU · FROM THE ELDERS'), findsOneWidget);
    expect(state.firstBirthdayOpen(2026), isFalse, reason: 'once a year');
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
