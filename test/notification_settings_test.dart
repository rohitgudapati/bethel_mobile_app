import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/data/repository.dart';
import 'package:bethelprayerhouse/notifications/notification_service.dart';
import 'package:bethelprayerhouse/screens/more_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Repo extends MockRepository {
  _Repo(this.result);
  final TestPushResult result;
  int calls = 0;

  @override
  Future<TestPushResult> sendTestPush() async {
    calls++;
    return result;
  }
}

void main() {
  const ruth = UserProfile(name: 'Ruth Kumar', email: 'ruth@example.com');

  Future<AppState> open(WidgetTester tester, {NotificationService? n, bool admin = false, TestPushResult result = const TestPushResult(sent: 1)}) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final state = AppState(repository: _Repo(result), notifications: n ?? RecordingNotificationService())..signInAs(ruth);
    await tester.pump();
    state.isAdmin = admin;
    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: const NotificationSettingsScreen())));
    await tester.pumpAndSettle();
    return state;
  }

  testWidgets('never asked: a "Turn on notifications" card; allowing hides it', (tester) async {
    final n = RecordingNotificationService();
    await open(tester, n: n);
    expect(find.text('Turn on notifications'), findsOneWidget);
    await tester.tap(find.text('Turn on'));
    await tester.pumpAndSettle();
    expect(n.permission, isTrue);
    expect(find.byKey(const ValueKey('notifications-off')), findsNothing);
  });

  testWidgets('"Don\'t Allow": the card says notifications are off for Bethel', (tester) async {
    final n = RecordingNotificationService()..grant = false;
    await open(tester, n: n);
    await tester.tap(find.text('Turn on'));
    await tester.pumpAndSettle();
    expect(find.text('Notifications are off for Bethel'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4)); // the toast goes away
    await tester.pumpAndSettle();
  });

  testWidgets('allowed: no card', (tester) async {
    final n = RecordingNotificationService()
      ..asked = true
      ..permission = true;
    await open(tester, n: n);
    expect(find.byKey(const ValueKey('notifications-off')), findsNothing);
  });

  testWidgets('only admins see "Send me a test notification"; it reports what happened', (tester) async {
    await open(tester);
    expect(find.byKey(const ValueKey('send-test-notification')), findsNothing);

    final state = await open(tester, admin: true);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('send-test-notification')), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byKey(const ValueKey('send-test-notification')));
    await tester.pumpAndSettle();
    expect(find.text('Sent'), findsOneWidget);
    expect((state.repo as _Repo).calls, 1);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  });

  testWidgets('test notification with no token explains the Apple push key', (tester) async {
    await open(tester, admin: true, result: const TestPushResult(sent: 0, problem: 'no-token'));
    await tester.scrollUntilVisible(find.byKey(const ValueKey('send-test-notification')), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byKey(const ValueKey('send-test-notification')));
    await tester.pumpAndSettle();
    expect(find.text('This phone isn’t registered yet'), findsOneWidget);
    expect(find.textContaining('APNs'), findsOneWidget);
  });
}
