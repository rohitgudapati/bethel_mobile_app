import 'package:bethelprayerhouse/app/account_sync.dart';
import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/local_store.dart';
import 'package:bethelprayerhouse/bible/bible_text.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/notes/note.dart';
import 'package:bethelprayerhouse/plan/reading_plan.dart';
import 'package:bethelprayerhouse/plan/reminder_planner.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _samuel = UserProfile(name: 'Samuel Raju', email: 's@example.com');

Note _note(String id, String title, DateTime at, {String? group}) =>
    Note(id: id, title: title, body: 'text', date: DateTime(2026, 11, 20), groupId: group, updated: at);

Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// A second phone: its own storage, the same account (the same repository = the same "cloud").
Future<AppState> _phone(MockRepository cloud) async {
  SharedPreferences.setMockInitialValues({});
  final s = AppState(repository: cloud);
  await s.restore(LocalStore.memory());
  return s;
}

void main() {
  group('merge rules', () {
    test('first time on a phone: both copies are kept', () {
      expect(libraryStep(phoneStamp: 5, seenStamp: null, accountStamp: 9), LibraryStep.merge);
    });
    test('changed only on the other phone (a favourite removed there): take the account', () {
      expect(libraryStep(phoneStamp: 5, seenStamp: 5, accountStamp: 9), LibraryStep.takeAccount);
    });
    test('changed only here: push; changed on both: merge; nothing new: keep', () {
      expect(libraryStep(phoneStamp: 9, seenStamp: 5, accountStamp: 5), LibraryStep.pushPhone);
      expect(libraryStep(phoneStamp: 9, seenStamp: 5, accountStamp: 7), LibraryStep.merge);
      expect(libraryStep(phoneStamp: 5, seenStamp: 5, accountStamp: 5), LibraryStep.keepPhone);
      expect(libraryStep(phoneStamp: 5, seenStamp: null, accountStamp: null), LibraryStep.pushPhone);
    });
    test('libraries merge without repeats; a saved verse keeps its latest time', () {
      final m = mergeLibraries(
        {'saved': [1, 2], 'savedVerses': {'42:3:16': 10}, 'recent': [{'id': 1}], 'noteGroups': [{'id': 'g1', 'name': 'Retreat'}]},
        {'saved': [2, 3], 'savedVerses': {'42:3:16': 20, '18:23:1': 5}, 'recent': [{'id': 1}, {'id': 4}], 'noteGroups': [{'id': 'g1', 'name': 'Retreat'}]},
      );
      expect(m['saved'], [1, 2, 3]);
      expect(m['savedVerses'], {'42:3:16': 20, '18:23:1': 5});
      expect([for (final r in m['recent'] as List) (r as Map)['id']], [1, 4]);
      expect(m['noteGroups'], hasLength(1));
    });
    test('notes: the newer version wins, and a newer deleted marker removes the note', () {
      final r = mergeNotes(
        [
          {'id': 'a', 'title': 'phone newer', 'updated': '2026-12-02T00:00:00.000'},
          {'id': 'b', 'title': 'deleted elsewhere', 'updated': '2026-12-01T00:00:00.000'},
          {'id': 'c', 'title': 'only here', 'updated': '2026-12-01T00:00:00.000'},
        ],
        [
          {'id': 'a', 'title': 'account older', 'updated': '2026-12-01T00:00:00.000'},
          {'id': 'b', 'deleted': true, 'updated': '2026-12-03T00:00:00.000'},
        ],
      );
      expect([for (final n in r.keep) n['title']]..sort(), ['only here', 'phone newer']);
      expect([for (final n in r.upload) n['id']]..sort(), ['a', 'c']);
    });
  });

  group('two phones, one account', () {
    test('notes, favourites, highlights and saved verses written on one phone appear on the other', () async {
      final cloud = MockRepository();
      final a = await _phone(cloud);
      a.signInAs(_samuel);
      await _settle();
      a
        ..toggleSavedSong(101)
        ..toggleHighlights(['42:3:16'])
        ..toggleSavedVerses(['42:3:16'])
        ..saveNote(_note('n1', 'Day 1 · Called by name', DateTime(2026, 11, 20)));
      await _settle();

      final b = await _phone(cloud);
      b.signInAs(_samuel);
      await _settle();
      expect(b.savedSongs, {101});
      expect(b.highlights, {'42:3:16'});
      expect(b.savedVerses.keys, ['42:3:16']);
      expect(b.notes.map((n) => n.title), ['Day 1 · Called by name']);
    });

    test('settings follow the member: theme, text size, bold, Bible version, lyrics size', () async {
      final cloud = MockRepository();
      final a = await _phone(cloud);
      a.signInAs(_samuel);
      await _settle();
      a
        ..setThemeMode(ThemeMode.dark)
        ..setTextSize(1.3)
        ..setBoldText(true)
        ..setBibleVersion(BibleVersion.te)
        ..setLyricsScale(1.4);
      await _settle();

      final b = await _phone(cloud);
      b.signInAs(_samuel);
      await _settle();
      expect(b.themeMode, ThemeMode.dark);
      expect(b.textSize, 1.3);
      expect(b.boldText, isTrue);
      expect(b.bibleVersion, BibleVersion.te);
      expect(b.lyricsScale, 1.4);

      // Changed on the second phone: the first takes it at its next start.
      b.setTextSize(1.0);
      await _settle();
      await a.syncAccount();
      expect(a.textSize, 1.0);
      expect(a.themeMode, ThemeMode.dark);
    });

    test('a note deleted on one phone disappears from the other', () async {
      final cloud = MockRepository();
      final a = await _phone(cloud);
      a.signInAs(_samuel);
      await _settle();
      a.saveNote(_note('n1', 'Old note', DateTime(2026, 11, 20)));
      await _settle();
      final b = await _phone(cloud);
      b.signInAs(_samuel);
      await _settle();
      expect(b.notes, hasLength(1));

      a.deleteNote('n1');
      await _settle();
      await b.syncAccount();
      expect(b.notes, isEmpty);
    });

    test('a favourite removed on one phone stays removed on the other', () async {
      final cloud = MockRepository();
      final a = await _phone(cloud);
      a.signInAs(_samuel);
      await _settle();
      a
        ..toggleSavedSong(101)
        ..toggleSavedSong(202);
      await _settle();
      final b = await _phone(cloud);
      b.signInAs(_samuel);
      await _settle();
      expect(b.savedSongs, {101, 202});

      await Future<void>.delayed(const Duration(milliseconds: 5)); // a later stamp
      a.toggleSavedSong(101); // removed on phone A
      await _settle();
      await b.syncAccount();
      expect(b.savedSongs, {202});
    });

    test('the reading plan and ticked days follow the member to the other phone', () async {
      final cloud = MockRepository();
      final a = await _phone(cloud);
      a.signInAs(_samuel);
      await _settle();
      await a.startPlan(ReadingPlan(scope: PlanScope.bible, length: PlanLength.quarter, start: DateTime(2026, 12, 1)), const ReminderPrefs());
      a.setReading(1, 0, true, now: DateTime(2026, 12, 1));
      await _settle();

      final b = await _phone(cloud);
      b.signInAs(_samuel);
      await _settle();
      expect(b.plan?.length, PlanLength.quarter);
      expect(b.planProgress.done, contains(PlanProgress.key(1, 0)));
    });

    test('an account copy saved before plans were synced keeps the phone\'s plan', () async {
      final cloud = MockRepository();
      final a = await _phone(cloud);
      a.signInAs(_samuel);
      await _settle();
      await a.startPlan(ReadingPlan(scope: PlanScope.newTestament, length: PlanLength.month, start: DateTime(2026, 12, 1)), const ReminderPrefs());
      await _settle();
      // Another phone on build 8 saved the library without a plan.
      await cloud.saveAccountLibrary('s@example.com', {'saved': [9], 'stamp': 9999999999999});
      await a.syncAccount();
      expect(a.savedSongs, contains(9));
      expect(a.plan?.scope, PlanScope.newTestament);
    });

    test('guests keep everything on the phone only', () async {
      final cloud = MockRepository();
      final g = await _phone(cloud);
      g.continueAsGuest();
      g.toggleSavedSong(5);
      await _settle();
      expect(await cloud.loadAccountData('guest'), isNull);
    });
  });

  test('Save in the Bible: saves the verses, again removes them', () async {
    final s = await _phone(MockRepository());
    s.signInAs(_samuel);
    s.toggleSavedVerses(['42:3:16', '42:3:17']);
    expect(s.savedVerses.keys.toSet(), {'42:3:16', '42:3:17'});
    s.toggleSavedVerses(['42:3:16', '42:3:17']);
    expect(s.savedVerses, isEmpty);
    s.toggleSavedVerses(['42:3:16']);
    s.removeSavedVerse('42:3:16');
    expect(s.savedVerses, isEmpty);
  });
}
