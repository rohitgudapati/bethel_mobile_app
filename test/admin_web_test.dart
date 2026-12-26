import 'package:bethelprayerhouse/admin_web/admin_web.dart';
import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/clock.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A signed-in member who isn't an admin.
class _NotAdmin extends MockRepository {
  @override
  Future<bool> isAdmin() async => false;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => setTestNow(null));

  void laptop(WidgetTester tester) {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('signed out: the sign-in page (Google, Apple, phone)', (tester) async {
    laptop(tester);
    await tester.pumpWidget(AdminWebApp(state: AppState(repository: MockRepository())));
    await tester.pump();
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Continue with Apple'), findsOneWidget);
    expect(find.text('Text me a code'), findsOneWidget);
    expect(find.textContaining('Publish once'), findsOneWidget);

    // Admins who signed up in the app with an email use it here too.
    await tester.tap(find.text('Email'));
    await tester.pump();
    expect(find.widgetWithText(TextField, 'Email'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Password'), findsOneWidget);
    expect(find.text('Forgot password?'), findsOneWidget);
  });

  testWidgets('a member who is not an admin is stopped politely', (tester) async {
    laptop(tester);
    final s = AppState(repository: _NotAdmin())..signInAs(const UserProfile(name: 'Ruth Kumar', email: 'ruth@example.com'));
    await tester.pumpWidget(AdminWebApp(state: s));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('This page is for church admins'), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);
  });

  testWidgets('an admin gets the side menu and the dashboard; menu opens each section', (tester) async {
    laptop(tester);
    setTestNow(DateTime(2026, 12, 7, 21));
    final s = AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Pastor John', email: 'john@example.com'));
    await tester.pumpWidget(AdminWebApp(state: s));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Bethel Admin'), findsWidgets);
    expect(find.text('Good evening, Pastor'), findsWidgets); // the dashboard and the phone beside it
    expect(find.text('Needs your attention'), findsOneWidget);
    expect(find.text('This week'), findsOneWidget);
    expect(find.text('What members see on Home now'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('menu-Songs')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('What members see on Home'), findsOneWidget, reason: 'the live phone beside each section');
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('signed out after 30 minutes without a click or key', (tester) async {
    laptop(tester);
    final s = AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Pastor John', email: 'john@example.com'));
    await tester.pumpWidget(AdminWebApp(state: s));
    await tester.pump(const Duration(seconds: 2));
    expect(s.user, isNotNull);
    await tester.pump(AdminShell.idleLimit + const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 2));
    expect(s.user, isNull);
  });
}
