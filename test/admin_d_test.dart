import 'package:bethelprayerhouse/admin/pages_admin.dart';
import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/clock.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/screens/gallery_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Church admin, part 4: ministries, elders, books, and the photo gallery with year folders.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    setTestNow(DateTime(2026, 12, 1, 10));
  });
  tearDown(() => setTestNow(null));

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  AppState admin() => AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Pastor', email: 'p@example.com'));
  Widget app(AppState state, Widget home) => AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: home));
  Finder vertical() => find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await tester.pumpAndSettle();
  }

  testWidgets('gallery: this year first, earlier years as folders', (tester) async {
    phone(tester);
    await tester.pumpWidget(app(admin(), const GalleryScreen()));
    await settle(tester);
    expect(find.text('2026'), findsOneWidget);
    expect(find.text('Church family photo'), findsOneWidget);
    expect(find.text('Night of worship'), findsNothing, reason: '2025 albums are inside the 2025 folder');
    await tester.scrollUntilVisible(find.text('2025'), 200, scrollable: vertical());
    await tester.tap(find.text('2025'));
    await settle(tester);
    expect(find.text('Night of worship'), findsOneWidget);
    expect(find.text('Christmas Service'), findsOneWidget);
    await tester.tap(find.text('Night of worship'));
    await settle(tester);
    expect(find.textContaining('2 photos'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an album made on Dec 24 stays in its own year when the year turns', (tester) async {
    setTestNow(DateTime(2027, 1, 3, 9));
    phone(tester);
    await tester.pumpWidget(app(admin(), const GalleryScreen()));
    await settle(tester);
    expect(find.text('2027'), findsOneWidget);
    expect(find.text('No albums yet this year.'), findsOneWidget);
    expect(find.text('2026'), findsOneWidget, reason: '2026 is now a folder');
  });

  testWidgets('pages: add a ministry and it shows in the app', (tester) async {
    phone(tester);
    final state = admin();
    await tester.pumpWidget(app(state, const PagesAdminScreen()));
    await settle(tester);
    await tester.scrollUntilVisible(find.text('Add a ministry'), 200, scrollable: vertical());
    await tester.tap(find.text('Add a ministry'));
    await settle(tester);
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Men’s Fellowship');
    await tester.enterText(fields.at(1), 'Saturdays · 8:00 AM');
    await tester.tap(find.text('Save'));
    await settle(tester);
    late List<Ministry> ministries;
    await tester.runAsync(() async => ministries = await state.repo.ministries());
    expect(ministries.last.name, 'Men’s Fellowship');
    expect(ministries.last.meets, 'Saturdays · 8:00 AM');
  });

  testWidgets('photos: a new album is saved with its date', (tester) async {
    phone(tester);
    final state = admin();
    await tester.pumpWidget(app(state, const GalleryAlbumEditScreen()));
    await settle(tester);
    await tester.enterText(find.byType(TextFormField).first, 'Youth retreat');
    await tester.scrollUntilVisible(find.text('Save album'), 200, scrollable: vertical());
    await tester.tap(find.text('Save album'));
    await settle(tester);
    late List<GalleryAlbum> albums;
    await tester.runAsync(() async => albums = await state.repo.galleryAlbums());
    final a = albums.firstWhere((a) => a.title == 'Youth retreat');
    expect(a.year, 2026);
  });
}
