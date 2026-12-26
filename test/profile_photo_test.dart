import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/birthdays/photo_sheet.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/widgets/profile_photo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<AppState> pump(WidgetTester tester, {required bool photo}) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final state = AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Sam Lee', email: 'sam@example.com'));
    await tester.runAsync(() => state.setPhoto(photo ? [1, 2, 3] : null));
    await tester.pumpWidget(AppScope(
      state: state,
      child: MaterialApp(
        theme: BethelTheme.light(),
        home: Builder(builder: (context) => Scaffold(body: TextButton(onPressed: () => openProfilePhoto(context), child: const Text('photo')))),
      ),
    ));
    await tester.tap(find.text('photo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    return state;
  }

  testWidgets('tapping your photo shows it full size, and Remove takes it off', (tester) async {
    final state = await pump(tester, photo: true);
    expect(find.byType(ProfilePhotoScreen), findsOneWidget);
    expect(tester.getSize(find.byType(ProfilePhoto)).width, 320);
    expect(find.text('Sam Lee'), findsOneWidget);
    await tester.tap(find.text('Change photo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Choose from Photos'), findsOneWidget);
    await tester.tapAt(const Offset(200, 20));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Remove photo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500)); // The screen has slid away.
    expect(state.photoUrl, isEmpty);
    expect(find.byType(ProfilePhotoScreen), findsNothing);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('with no photo yet, tapping offers to add one', (tester) async {
    await pump(tester, photo: false);
    expect(find.byType(ProfilePhotoScreen), findsNothing);
    expect(find.text('Choose from Photos'), findsOneWidget);
    expect(find.text('Remove photo'), findsNothing);
  });
}
