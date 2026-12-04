import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'notification_service.dart';

/// Real notifications on a phone:
/// - reminders the app schedules itself (services, events, reading plan, trivia), shown by
///   flutter_local_notifications at the right moment even when the app is closed;
/// - pushes from the church through Firebase Cloud Messaging (We're live, events,
///   announcements, prayer), by topic or to this phone's token.
///
/// Used only on Android and iOS with the Firebase backend; elsewhere the app keeps
/// [RecordingNotificationService].
class DeviceNotificationService implements NotificationService {
  final _local = FlutterLocalNotificationsPlugin();
  final _messaging = FirebaseMessaging.instance;
  void Function(String route)? _onOpen;

  static const _channel = AndroidNotificationDetails(
    'bethel',
    'Bethel Prayer House',
    channelDescription: 'Services, events, prayer and reminders',
    importance: Importance.high,
    priority: Priority.high,
  );
  static const _details = NotificationDetails(android: _channel, iOS: DarwinNotificationDetails());

  @override
  Future<void> init({void Function(String route)? onOpen}) async {
    _onOpen = onOpen;
    tzdata.initializeTimeZones();
    await _local.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        // Permission is asked at a good moment (requestPermission), not at launch.
        iOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
      ),
      onDidReceiveNotificationResponse: (r) => _open(r.payload),
    );
    // A push that arrives while the app is open: show it the same way.
    FirebaseMessaging.onMessage.listen((m) {
      final n = m.notification;
      if (n != null) _local.show(m.messageId.hashCode & 0x7fffffff, n.title, n.body, _details, payload: m.data['route'] as String?);
    });
    FirebaseMessaging.onMessageOpenedApp.listen((m) => _open(m.data['route'] as String?));
    final first = await _messaging.getInitialMessage();
    if (first != null) _open(first.data['route'] as String?);
  }

  void _open(String? route) {
    if (route != null && route.isNotEmpty) _onOpen?.call(route);
  }

  @override
  Future<bool> requestPermission() async {
    final s = await _messaging.requestPermission();
    await _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
    return s.authorizationStatus == AuthorizationStatus.authorized || s.authorizationStatus == AuthorizationStatus.provisional;
  }

  @override
  Future<bool?> permissionStatus() async {
    try {
      final s = (await _messaging.getNotificationSettings()).authorizationStatus;
      if (s == AuthorizationStatus.authorized || s == AuthorizationStatus.provisional) return true;
      if (s == AuthorizationStatus.denied) return false;
      return null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String?> pushToken() async {
    // Right after the app starts, an iPhone can take a moment to get its token from Apple:
    // ask once more before giving up. Still none: the church's APNs key isn't in Firebase
    // yet, notifications aren't allowed, or there's no network (tried again next open).
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final t = await _messaging.getToken();
        if (t != null) return t;
      } catch (_) {}
      if (attempt == 0) await Future<void>.delayed(const Duration(seconds: 3));
    }
    return null;
  }

  @override
  Future<void> setTopic(String topic, bool on) async {
    try {
      on ? await _messaging.subscribeToTopic(topic) : await _messaging.unsubscribeFromTopic(topic);
    } catch (_) {
      // Tried again the next time the app opens.
    }
  }

  /// Each group gets its own range of 10,000 ids, so replacing one group never touches another.
  static int _base(String group) => (group.codeUnits.fold<int>(7, (h, c) => (h * 31 + c) & 0x3fff) + 1) * 10000;

  @override
  Future<void> replaceGroup(String group, List<PlannedNotification> items) async {
    final base = _base(group);
    for (final p in await _local.pendingNotificationRequests()) {
      if (p.id >= base && p.id < base + 10000) await _local.cancel(p.id);
    }
    final now = DateTime.now();
    var i = 0;
    for (final n in items) {
      if (!n.when.isAfter(now) || i >= 9999) continue;
      await _local.zonedSchedule(
        base + i++,
        n.title,
        n.body,
        tz.TZDateTime.from(n.when.toUtc(), tz.UTC),
        _details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: n.route,
      );
    }
  }
}
