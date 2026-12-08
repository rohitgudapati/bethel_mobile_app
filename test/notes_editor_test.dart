import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/notes/note.dart';
import 'package:bethelprayerhouse/notes/rich_note.dart';
import 'package:bethelprayerhouse/screens/notes_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

TextEditingController _c(String text, int at, [int? end]) =>
    TextEditingController(text: text)..selection = TextSelection(baseOffset: at, extentOffset: end ?? at);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('formatting marks', () {
    test('bold wraps the selection, and again removes it', () {
      final c = _c('peace be with you', 0, 5);
      toggleWrap(c, '**');
      expect(c.text, '**peace** be with you');
      expect(c.selection.textInside(c.text), 'peace');
      toggleWrap(c, '**');
      expect(c.text, 'peace be with you');
    });
    test('italic with nothing selected puts the cursor between the marks', () {
      final c = _c('Grace ', 6);
      toggleWrap(c, '*');
      expect(c.text, 'Grace **');
      expect(c.selection.baseOffset, 7);
    });
    test('bullets and numbers on the selected lines, and back', () {
      final c = _c('Confess\nFellowship', 0, 18);
      toggleList(c, numbered: false);
      expect(c.text, '- Confess\n- Fellowship');
      toggleList(c..selection = const TextSelection(baseOffset: 0, extentOffset: 22), numbered: false);
      expect(c.text, 'Confess\nFellowship');
      toggleList(c..selection = const TextSelection(baseOffset: 0, extentOffset: 18), numbered: true);
      expect(c.text, '1. Confess\n2. Fellowship');
    });
    test('Enter continues a list; Enter on an empty item ends it', () {
      final c = _c('- Confess\n', 10);
      expect(continueList(c, '- Confess'), isTrue);
      expect(c.text, '- Confess\n- ');
      final n = _c('1. Pray\n', 8);
      continueList(n, '1. Pray');
      expect(n.text, '1. Pray\n2. ');
      final end = _c('- Confess\n- \n', 13);
      continueList(end, '- Confess\n- ');
      expect(end.text, '- Confess\n');
    });
    test('previews drop the marks', () {
      expect(plainNote('**God is light**\n- *honest*'), 'God is light\n• honest');
    });
  });

  group('verse links', () {
    test('real references are found; other numbers are not', () {
      final refs = findRefs('Read John 3:16 and 1 John 4:4–6. Room 3:30 at Hope 2:1.');
      expect([for (final r in refs) r.text], ['John 3:16', '1 John 4:4–6']);
      expect(refs.first.ref.chapter, 3);
      expect(refAt('Read John 3:16 today', 9)?.text, 'John 3:16');
      expect(refAt('Read John 3:16 today', 2), isNull);
    });
  });

  group('editor', () {
    Widget app(AppState s, Widget home) => AppScope(state: s, child: MaterialApp(theme: BethelTheme.light(), home: home));
    void phone(WidgetTester tester) {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
    }

    testWidgets('saves by itself while typing: no Save button', (tester) async {
      phone(tester);
      final s = AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Ruth', email: 'r@example.com'));
      await tester.pumpWidget(app(s, const NoteEditScreen()));
      await tester.pump();
      expect(find.text('Save'), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('note-body')), 'God is light');
      await tester.pump(const Duration(seconds: 1));
      expect(s.notes.single.body, 'God is light');
      expect(find.text('Saved'), findsOneWidget);
    });

    testWidgets('a typed verse shows an Open chip at the cursor', (tester) async {
      phone(tester);
      final s = AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Ruth', email: 'r@example.com'));
      await tester.pumpWidget(app(s, const NoteEditScreen()));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('note-body')));
      await tester.enterText(find.byKey(const ValueKey('note-body')), 'Read John 3:16');
      await tester.pump();
      expect(find.byKey(const ValueKey('verse-here')), findsOneWidget);
      expect(find.text('John 3:16 · Open'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('groups: a retreat lists Day 1, Day 2, Day 3 in date order; other notes below', (tester) async {
      phone(tester);
      final s = AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Ruth', email: 'r@example.com'));
      final g = s.addNoteGroup('Youth Retreat 2026');
      Note n(String id, String title, int day, {String? group}) =>
          Note(id: id, title: title, body: 'x', date: DateTime(2026, 11, day), groupId: group, updated: DateTime(2026, 11, day));
      s
        ..saveNote(n('3', 'Day 3 · Sent out', 22, group: g.id))
        ..saveNote(n('1', 'Day 1 · Called by name', 20, group: g.id))
        ..saveNote(n('2', 'Day 2 · Walking in the light', 21, group: g.id))
        ..saveNote(n('p', 'Prayer list for December', 3));
      await tester.pumpWidget(app(s, const NotesScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Youth Retreat 2026'), findsOneWidget);
      expect(find.text('3 notes'), findsOneWidget);
      expect(find.text('Prayer list for December'), findsOneWidget);
      expect(find.text('Day 1 · Called by name'), findsNothing, reason: 'closed until tapped');
      await tester.tap(find.text('Youth Retreat 2026'));
      await tester.pumpAndSettle();
      final y1 = tester.getTopLeft(find.text('Day 1 · Called by name')).dy;
      final y2 = tester.getTopLeft(find.text('Day 2 · Walking in the light')).dy;
      final y3 = tester.getTopLeft(find.text('Day 3 · Sent out')).dy;
      expect(y1 < y2 && y2 < y3, isTrue);

      s.deleteNoteGroup(g.id);
      await tester.pumpAndSettle();
      expect(s.notes, hasLength(4), reason: 'removing a group keeps its notes');
      expect(s.notes.where((x) => x.groupId != null), isEmpty);
    });
  });
}
