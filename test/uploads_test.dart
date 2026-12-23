import 'package:bethelprayerhouse/admin/upload_parse.dart';
import 'package:bethelprayerhouse/admin/uploads_admin.dart';
import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('reading trivia files', () {
    test('the template: levels and types carry on, * marks right, Answer: works too', () {
      final qs = triviaFromLines(textLines(triviaTemplateText));
      expect(qs.length, 3);
      expect([qs[0].level, qs[0].type, qs[0].right, qs[0].ref, qs[0].line], ['easy', 'one', [1], 'Genesis 6:14', 3]);
      expect([qs[1].type, qs[1].choices, qs[1].right], ['truefalse', ['True', 'False'], [0]]);
      expect([qs[2].level, qs[2].type, qs[2].right], ['hard', 'pickall', [0, 1, 2]]);
      expect(qs.every((q) => q.readProblems.isEmpty), isTrue);
    });

    test('Answer: with a letter that isn’t there is reported', () {
      final qs = triviaFromLines(textLines('Level: Easy\nQ: Who?\nA) One\nB) Two\nAnswer: E\nRef: John 1:1'));
      expect(qs.single.right, [4], reason: 'the server says it is not one of the answers');
      final qs2 = triviaFromLines(textLines('Level: Easy\nQ: Who?\nA) One\nB) Two\nAnswer: Three\nRef: John 1:1'));
      expect(qs2.single.readProblems.single, contains('Three'));
    });

    test('JSON with letters or words for the answer', () {
      final qs = triviaFromJson('[{"level":"Medium","type":"Pick all","question":"Sons of Noah?","choices":["Shem","Ham","Japheth","Abel"],'
          '"answers":["A","Ham","C"],"ref":"Genesis 6:10"},{"level":"easy","type":"true or false","q":"Noah built an ark.","answer":"True","ref":"Genesis 6:14"}]');
      expect([qs[0].level, qs[0].type, qs[0].right], ['medium', 'pickall', [0, 1, 2]]);
      expect([qs[1].type, qs[1].right], ['truefalse', [0]]);
    });

    test('XML', () {
      final qs = triviaFromXml('<questions>\n<question level="easy" type="one" ref="Genesis 6:14">\n<q>Who built the ark?</q>'
          '<choice>Moses</choice><choice right="true">Noah</choice><choice>Abraham</choice></question>\n</questions>');
      expect([qs.single.q, qs.single.choices.length, qs.single.right, qs.single.line], ['Who built the ark?', 3, [1], 2]);
    });

    test('references: verses, ranges, whole chapters; out of range says why', () {
      expect(refProblem('Genesis 6:14'), isNull);
      expect(refProblem('Acts 9:36-37'), isNull);
      expect(refProblem('1 Samuel 17'), isNull);
      expect(refProblem('Ruth 5:2'), contains('not in the Bible'));
      expect(refProblem('John 3:99'), contains('John 3 has 36 verses'));
      expect(refProblem('Hezekiah 1:1'), contains('no book'));
      expect(refProblem(''), 'Add a Bible reference');
    });
  });

  group('reading verse files', () {
    test('text, JSON and XML give the references with their lines', () {
      expect(verseLinesOf('v.txt', 'Psalm 23:1\n\nJohn 3:16').map((l) => (l.line, l.text)), [(1, 'Psalm 23:1'), (3, 'John 3:16')]);
      expect(verseLinesOf('v.json', '["Psalm 23:1", {"ref": "John 3:16"}]').map((l) => l.text), ['Psalm 23:1', 'John 3:16']);
      expect(verseLinesOf('v.xml', '<list>\n<verse ref="Psalm 23:1"/>\n<verse>John 3:16</verse>\n</list>').map((l) => (l.line, l.text)),
          [(2, 'Psalm 23:1'), (3, 'John 3:16')]);
    });
  });

  /// The check reads the Bible (a spinner meanwhile, so no pumpAndSettle): real time for it, then frames.
  Future<void> wait(WidgetTester tester) async {
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 200));
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty && i > 2) break;
    }
  }

  Future<MockRepository> pump(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final repo = MockRepository();
    final state = AppState(repository: repo)..signInAs(const UserProfile(name: 'Sam Lee', email: 'sam@example.com'));
    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: page)));
    await wait(tester);
    return repo;
  }

  testWidgets('verse report: new, repeats and problems with their lines', (tester) async {
    await pump(
      tester,
      VerseUploadReport(
        fileName: 'verses-2027.txt',
        lines: verseLinesOf('verses-2027.txt', 'Psalm 23:1\nJohn 3:99\nPhilippians 4:13\nPsalm 23:1\nA heading'),
        replace: false,
      ),
    );
    expect(find.text('Check before saving'), findsOneWidget);
    expect(find.text('Line 2'), findsOneWidget);
    expect(find.text('John 3 has 36 verses.'), findsOneWidget);
    expect(find.text('Line 4'), findsOneWidget);
    expect(find.text('Same verse on line 1'), findsOneWidget);
    expect(find.text('Save 2 verses'), findsOneWidget);
    expect(find.textContaining('1 line without a reference skipped'), findsOneWidget);
  });

  testWidgets('trivia report: ready, already in, problems; Save adds them', (tester) async {
    final file = '$triviaTemplateText\nLevel: Easy\nType: One\nQ: Who was swallowed by a fish?\nA) Jonah *\nB) Peter *\nC) Paul\nRef: Jonah 1:17\n'
        '\nQ: Who wrote Ruth?\nA) Boaz *\nB) Naomi\nC) Ruth\nRef: Ruth 5:2\n';
    final repo = await pump(tester, TriviaUploadReport(fileName: 'questions-jan.txt', questions: triviaFromLines(textLines(file))));
    expect(find.text('Save 3 questions'), findsOneWidget);
    expect(find.textContaining('2 answers marked right'), findsOneWidget);
    expect(find.textContaining('Ruth 5:2 is not in the Bible'), findsOneWidget);
    await tester.tap(find.text('Save 3 questions'));
    await wait(tester);
    late Map<String, dynamic> stock;
    await tester.runAsync(() async => stock = await repo.admin.uploadStock());
    expect((stock['trivia'] as Map)['easy'], greaterThanOrEqualTo(1));
  });
}
