import 'dart:async';

import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/clock.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/home/trivia.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The demo repository, but each answer waits until the test lets it through (or fails it),
/// like the real answerQuiz call on a slow signal.
class _GatedRepo extends MockRepository {
  final List<Completer<void>> gates = [];
  final List<int> choices = [];
  Object? failWith;

  @override
  Future<QuizAnswer> answerQuiz(DailyQuiz quiz, int index, int choice) async {
    choices.add(choice);
    final gate = Completer<void>();
    gates.add(gate);
    await gate.future;
    final fail = failWith;
    if (fail != null) {
      failWith = null;
      throw fail;
    }
    return super.answerQuiz(quiz, index, choice);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => setTestNow(null));

  Future<(DailyQuiz, _GatedRepo)> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    // Dec 3, 2026: the demo's first question is a plain one-answer question.
    setTestNow(DateTime(2026, 12, 3, 10));
    final repo = _GatedRepo();
    final state = AppState(repository: repo)..signInAs(const UserProfile(name: 'Ruth Kumar', email: 'ruth@example.com'));
    late DailyQuiz quiz;
    await tester.runAsync(() async => quiz = (await repo.dailyQuiz())!);
    expect(quiz.items.first.type, QuizType.one);
    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: TriviaScreen(quiz: quiz))));
    await tester.pumpAndSettle();
    return (quiz, repo);
  }

  final verdict = find.textContaining(RegExp(r'^(Right!|Not quite)'));

  testWidgets('trivia: the tapped answer says Checking… at once, then the one reply shows the result', (tester) async {
    final (quiz, repo) = await open(tester);
    final choices = quiz.items.first.choices;

    await tester.tap(find.text(choices[1]));
    await tester.pump();
    expect(find.text('Checking…'), findsOneWidget, reason: 'shown straight away, before any reply');
    expect(verdict, findsNothing);

    // Other choices can't be tapped while it is being checked.
    await tester.tap(find.text(choices[2]));
    await tester.pump();
    expect(repo.choices, [1]);

    repo.gates.single.complete();
    await tester.pump();
    expect(find.text('Checking…'), findsNothing);
    expect(verdict, findsOneWidget);
    expect(find.textContaining('of the church got this right'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Next question'), findsOneWidget);
    expect(repo.choices, [1], reason: 'one call, nothing read again afterwards');
    expect(tester.takeException(), isNull);
  });

  testWidgets('trivia: a failed answer shows a friendly message and Try again, never a stuck spinner', (tester) async {
    final (quiz, repo) = await open(tester);
    final choices = quiz.items.first.choices;

    repo.failWith = Exception('socket closed');
    await tester.tap(find.text(choices[0]));
    await tester.pump();
    expect(find.text('Checking…'), findsOneWidget);
    repo.gates.last.complete();
    await tester.pump();

    expect(find.text('Checking…'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Couldn’t check your answer. Check your connection and try again.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(verdict, findsNothing);

    // The server's own message is shown as it is.
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(find.text('Checking…'), findsOneWidget);
    repo.failWith = 'These questions have closed. New ones are up every day.';
    repo.gates.last.complete();
    await tester.pump();
    expect(find.text('These questions have closed. New ones are up every day.'), findsOneWidget);

    // Try again sends the same answer, and this time it gets through.
    await tester.tap(find.text('Try again'));
    await tester.pump();
    repo.gates.last.complete();
    await tester.pump();
    expect(repo.choices, [0, 0, 0]);
    expect(find.text('Try again'), findsNothing);
    expect(verdict, findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('trivia demo: the answer comes back at once', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    setTestNow(DateTime(2026, 12, 3, 10));
    final repo = MockRepository();
    final state = AppState(repository: repo)..signInAs(const UserProfile(name: 'Ruth Kumar', email: 'ruth@example.com'));
    late DailyQuiz quiz;
    await tester.runAsync(() async => quiz = (await repo.dailyQuiz())!);
    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: TriviaScreen(quiz: quiz))));
    await tester.pumpAndSettle();
    await tester.tap(find.text(quiz.items.first.choices.first));
    await tester.pump();
    await tester.pump();
    expect(verdict, findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  test('answerQuiz reply: right or wrong, the answer, the verse, points and the church’s percent', () {
    final a = quizReply({
      'index': 3,
      'choice': 5,
      'correct': true,
      'answer': 5,
      'ref': 'Genesis 10:1',
      'points': 20,
      'stats': {'answered': 4, 'right': 2, 'rightPercent': 50},
    });
    expect(a.choice, 5);
    expect(a.correct, isTrue);
    expect(a.answer, 5);
    expect(a.ref, 'Genesis 10:1');
    expect(a.points, 20);
    expect(a.rightPercent, 50);
    final first = quizReply({'choice': 1, 'correct': false, 'answer': 2, 'ref': 'John 2:1', 'points': 0, 'stats': {'answered': 1, 'right': 0, 'rightPercent': 0}});
    expect(first.correct, isFalse);
    expect(first.rightPercent, 0);
    expect(quizReply({'choice': 0, 'correct': true, 'answer': 0}).rightPercent, isNull);
  });
}
