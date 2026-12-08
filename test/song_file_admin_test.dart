import 'dart:convert';

import 'package:bethelprayerhouse/admin/admin_store.dart';
import 'package:bethelprayerhouse/admin/song_file_admin.dart';
import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Songs › a book › Update from a file: check the changes, publish, undo.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('update from a file: new and changed songs, publish, then undo', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final state = AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Pastor', email: 'p@example.com'));
    final store = state.repo.admin;
    late AdminDoc book;
    late Map<String, dynamic> read;
    await tester.runAsync(() async {
      await store.save('songBooks', 'hymns', {'title': 'Test Hymns', 'language': 'English', 'order': 9, 'songCount': 2}, summary: 'test');
      await store.save('songs', 'hymns-1', {'bookId': 'hymns', 'number': 1, 'title': 'Old One', 'lyrics': {'English': 'old words'}}, summary: 'test');
      await store.save('songs', 'hymns-2', {'bookId': 'hymns', 'number': 2, 'title': 'Two', 'lyrics': {'English': 'two words'}}, summary: 'test');
      book = (await store.get('songBooks', 'hymns'))!;
      read = await store.readSongBook([('hymns.txt', utf8.encode('1. Old One\nnew words\n2. Two\ntwo words\n3. Three\nthree words\n'))], bookId: 'hymns');
    });
    expect((read['plan'] as Map)['create'], [3]);

    Future<void> settle() async {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(AppScope(
      state: state,
      child: MaterialApp(
        theme: BethelTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => SongFileReviewScreen(result: read, book: book, replace: false, newTitle: '', newLanguage: 'English', fileNames: const ['hymns.txt']),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await settle();
    expect(find.text('Changed'), findsOneWidget);
    expect(find.text('1. Old One'), findsOneWidget, reason: 'opens on the changed songs');
    expect(find.text('Publish 2 changes'), findsOneWidget);

    await tester.tap(find.text('1. Old One'));
    await tester.pumpAndSettle();
    expect(find.text('IN THE APP NOW'), findsOneWidget);
    expect(find.text('new words'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Publish 2 changes'));
    await settle();
    expect(find.text('Test Hymns is updated'), findsOneWidget);
    late List<AdminDoc> songs;
    await tester.runAsync(() async => songs = await store.list('songs', where: {'bookId': 'hymns'}, orderBy: 'number'));
    expect(songs.map((s) => s.str('title')), ['Old One', 'Two', 'Three']);

    await tester.tap(find.text('Undo this update'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo'));
    await settle();
    await tester.runAsync(() async => songs = await store.list('songs', where: {'bookId': 'hymns'}, orderBy: 'number'));
    expect(songs.length, 2);
    expect((songs.first.data['lyrics'] as Map)['English'], 'old words');
  });
}
