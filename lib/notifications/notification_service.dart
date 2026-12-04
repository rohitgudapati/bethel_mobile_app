/// One notification to show at a time on this phone.
class PlannedNotification {
  const PlannedNotification({required this.id, required this.when, required this.title, required this.body, this.route});
  final int id;
  final DateTime when;
  final String title;
  final String body;

  /// Where tapping it should go, e.g. "plan".
  final String? route;

  @override
  String toString() => '$id @ $when: $title — $body';
}

/// Notifications on this phone. The reading plan schedules its reminders through this.
///
/// Two kinds will plug in here:
/// - Local notifications the app schedules itself (reading-plan reminders). They need no server.
/// - Push messages the church sends through Firebase Cloud Messaging (new sermon, prayer updates).
///
/// Until those packages are added (see docs/firebase-setup.md), the app uses
/// [RecordingNotificationService], which keeps the schedule so it can be shown and tested.
abstract class NotificationService {
  /// Asks the person for permission. Returns whether notifications are allowed.
  Future<bool> requestPermission();

  /// Whether notifications are allowed for this app: true (allowed), false (turned off in the
  /// phone's Settings), or null (never asked yet, or unknown).
  Future<bool?> permissionStatus() async => null;

  /// Replaces every notification in [group] with [items].
  Future<void> replaceGroup(String group, List<PlannedNotification> items);

  /// The push token for this phone, once Firebase Cloud Messaging is set up.
  Future<String?> pushToken() async => null;

  /// Starts listening for pushes. [onOpen] gets a notification's route when it is tapped.
  Future<void> init({void Function(String route)? onOpen}) async {}

  /// Subscribes this phone to a push topic from the church (`live`, `events`,
  /// `announcements`), or unsubscribes it.
  Future<void> setTopic(String topic, bool on) async {}
}

/// Keeps the planned notifications in memory and shows none. Used until the notification
/// packages are added, and in tests.
class RecordingNotificationService implements NotificationService {
  final Map<String, List<PlannedNotification>> groups = {};
  bool permission = false;

  /// What [requestPermission] answers (tests can set false to act like "Don't Allow").
  bool grant = true;

  /// Whether the person was asked yet (null until then).
  bool? asked;

  @override
  Future<bool> requestPermission() async {
    asked = true;
    return permission = grant;
  }

  @override
  Future<bool?> permissionStatus() async => asked == null ? null : permission;

  @override
  Future<void> replaceGroup(String group, List<PlannedNotification> items) async {
    groups[group] = List.unmodifiable(items);
  }

  @override
  Future<String?> pushToken() async => null;

  /// Topics this phone is subscribed to.
  final Set<String> topics = {};

  @override
  Future<void> init({void Function(String route)? onOpen}) async {}

  @override
  Future<void> setTopic(String topic, bool on) async => on ? topics.add(topic) : topics.remove(topic);

  List<PlannedNotification> get all => [for (final g in groups.values) ...g]..sort((a, b) => a.when.compareTo(b.when));
}
