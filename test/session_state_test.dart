import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/local_store.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/main.dart';
import 'package:bethelprayerhouse/notes/note.dart';
import 'package:bethelprayerhouse/screens/church_screens.dart';
import 'package:bethelprayerhouse/screens/welcome_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The sign-in service as seen by the app: who is signed in, and whether sign-out reached it.
class _Auth extends MockRepository {
  _Auth({this.remembered});
  UserProfile? remembered;
  String? uid;
  int signOuts = 0;
  String? lastToken;

  @override
  String? currentAccountId() => uid;

  @override
  Future<UserProfile?> currentUser() async => remembered;

  @override
  Future<void> signOut({String? pushToken}) async {
    signOuts++;
    lastToken = pushToken;
    remembered = null;
    uid = null;
  }
}

const ruth = UserProfile(name: 'Ruth Kumar', email: 'ruth@example.com');
const john = UserProfile(name: 'John Paul', email: '', phone: '+919876543210');

Future<AppState> fresh(_Auth repo) async {
  final s = AppState(repository: repo);
  await s.restore(await LocalStore.open());
  return s;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('signing out puts every personal setting back to the default', () async {
    final repo = _Auth();
    final s = await fresh(repo);
    s.signInAs(ruth);
    s
      ..setTextSize(1.5)
      ..setBoldText(true)
      ..setThemeMode(ThemeMode.dark)
      ..toggleHighlights(['42:3:16'])
      ..toggleSavedSong(7)
      ..openBible(18, 23)
      ..saveNote(Note(id: 'n1', title: 'Psalm 23', body: 'The Lord is my shepherd', date: DateTime(2026, 12, 2), updated: DateTime(2026, 12, 2)));
    await s.signOut();

    expect(s.user, isNull);
    expect(s.guest, isFalse);
    expect(s.signedIn, isFalse);
    expect(s.textSize, 1.0);
    expect(s.boldText, isFalse);
    expect(s.themeMode, ThemeMode.system);
    expect(s.highlights, isEmpty);
    expect(s.savedSongs, isEmpty);
    expect(s.notes, isEmpty);
    expect(s.bibleBook, 42);
    expect(s.isAdmin, isFalse);
    // The sign-in itself ended (nothing more is read or written as Ruth).
    expect(repo.signOuts, 1);
  });

  test('each person on a shared phone gets back only their own settings', () async {
    final s = await fresh(_Auth());
    s.signInAs(ruth);
    s
      ..setTextSize(1.5)
      ..setBoldText(true)
      ..toggleHighlights(['42:3:16']);
    await s.signOut();

    s.signInAs(john);
    expect(s.textSize, 1.0, reason: 'John must not inherit Ruth’s text size');
    expect(s.boldText, isFalse);
    expect(s.highlights, isEmpty);
    s.setTextSize(1.15);
    await s.signOut();

    s.signInAs(ruth);
    expect(s.textSize, 1.5);
    expect(s.boldText, isTrue);
    expect(s.highlights, contains('42:3:16'));
  });

  test('a member still signed in comes back after a restart; a signed-out one does not', () async {
    final repo = _Auth();
    final s = await fresh(repo);
    s.signInAs(ruth);
    s.setBoldText(true);

    final restarted = await fresh(_Auth(remembered: ruth));
    expect(restarted.user?.name, 'Ruth Kumar');
    expect(restarted.boldText, isTrue);

    await restarted.signOut();
    final again = await fresh(_Auth());
    expect(again.signedIn, isFalse);
    expect(again.boldText, isFalse);
  });

  test('the phone alone never decides who is signed in', () async {
    // A "member" session saved on the phone, but the sign-in service has nobody.
    SharedPreferences.setMockInitialValues({'session': '{"member":true}'});
    final s = await fresh(_Auth());
    expect(s.user, isNull);
    expect(s.signedIn, isFalse);
  });

  test('a guest’s settings last while they are a guest and are deleted when they leave', () async {
    final s = await fresh(_Auth());
    s.continueAsGuest();
    s.setTextSize(1.3);

    final restarted = await fresh(_Auth());
    expect(restarted.guest, isTrue);
    expect(restarted.textSize, 1.3);

    await restarted.signOut();
    expect(restarted.textSize, 1.0);
    final store = await LocalStore.open();
    expect(store.keysStartingWith('u/guest/'), isEmpty);
    restarted.continueAsGuest();
    expect(restarted.textSize, 1.0, reason: 'a new guest starts fresh');
  });

  test('settings saved before this update move to the first member, then nowhere else', () async {
    SharedPreferences.setMockInitialValues({
      'appearance': '{"theme":"dark","textSize":1.3,"bold":true,"askedTextSize":true}',
      'highlights': '["19:23:1"]',
    });
    final s = await fresh(_Auth());
    s.signInAs(ruth);
    expect(s.textSize, 1.3);
    expect(s.boldText, isTrue);
    expect(s.highlights, contains('19:23:1'));
    await s.signOut();
    s.signInAs(john);
    expect(s.textSize, 1.0);
    expect(s.highlights, isEmpty);
    final store = await LocalStore.open();
    expect(store.read('appearance'), isNull);
  });

  test('delete account forgets everything this person kept on the phone', () async {
    final s = await fresh(_Auth());
    s.signInAs(ruth);
    s.setBoldText(true);
    s.forgetPersonalData();
    await s.signOut();
    s.signInAs(ruth);
    expect(s.boldText, isFalse);
  });

  testWidgets('after signing out, Welcome is in normal text, not the last person’s bold', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    late AppState s;
    await tester.runAsync(() async => s = await fresh(_Auth()));
    s.signInAs(ruth);
    s
      ..dismissTextSizeTip()
      ..setTextSize(1.5)
      ..setBoldText(true);
    await tester.pumpWidget(BethelApp(state: s));
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() => s.signOut());
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(WelcomeScreen), findsOneWidget);
    final ctx = tester.element(find.byType(WelcomeScreen));
    expect(MediaQuery.boldTextOf(ctx), isFalse);
    expect(MediaQuery.textScalerOf(ctx).scale(10), closeTo(10, 0.01));
  });

  testWidgets('a service page never asks anyone to give', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final s = AppState(repository: MockRepository())..signInAs(ruth);
    final services = await tester.runAsync(() => s.repo.services()) ?? const <ChurchService>[];
    expect(services, isNotEmpty);
    s.dismissTextSizeTip();
    await tester.pumpWidget(BethelApp(state: s));
    await tester.pump(const Duration(seconds: 1));
    tester.state<NavigatorState>(find.byType(Navigator).first)
        .push(MaterialPageRoute(builder: (_) => ServiceDetailScreen(service: services.first)));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    for (var i = 0; i < 6; i++) {
      expect(find.descendant(of: find.byType(ServiceDetailScreen), matching: find.text('Give')), findsNothing);
      expect(find.descendant(of: find.byType(ServiceDetailScreen), matching: find.textContaining('Tithes')), findsNothing);
      await tester.drag(find.descendant(of: find.byType(ServiceDetailScreen), matching: find.byType(Scrollable)).first, const Offset(0, -500));
      await tester.pump(const Duration(milliseconds: 300));
    }
  });
}
