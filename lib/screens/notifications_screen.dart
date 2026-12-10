import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/theme.dart';
import '../data/models.dart';
import '../widgets/common.dart';
import '../widgets/bethel_app_bar.dart';

/// Notifications from the bell on Home: Today and Earlier, a gold dot on unread ones, the last
/// [notificationDays] days. Swipe one left to remove it; Clear all empties the bell.
/// Tapping an announcement opens its full message; anything else closes this screen and hands
/// the notification to [onOpen].
class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key, required this.items, required this.onOpen});

  final List<NotificationItem> items;
  final ValueChanged<NotificationItem> onOpen;

  static IconData _icon(String kind) => switch (kind) {
        'announcement' => Icons.campaign_outlined,
        'sermon' => Icons.play_circle_outline_rounded,
        'prayer' => Icons.favorite_border_rounded,
        'reading' => Icons.menu_book_outlined,
        'service' => Icons.church_outlined,
        _ => Icons.calendar_today_outlined,
      };

  /// What the "Open" button in an announcement says, or null when it doesn't need one.
  static String? openLabel(String route) => switch (route) {
        'watch' => 'Open Watch',
        'prayer' => 'Open the Prayer wall',
        _ => null,
      };

  Future<void> _showAnnouncement(BuildContext context, NotificationItem n) async {
    final t = Theme.of(context);
    final label = openLabel(n.route);
    final open = await showBethelSheet<bool>(
      context,
      builder: (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 8),
        Text('ANNOUNCEMENT · ${timeAgo(n.at).toUpperCase()}', style: t.textTheme.labelSmall?.copyWith(letterSpacing: 1.2)),
        const SizedBox(height: 8),
        Text(n.title, key: const Key('notice-title'), style: t.textTheme.titleLarge),
        if (n.detail.trim().isNotEmpty) ...[
          const SizedBox(height: 12),
          Flexible(child: SingleChildScrollView(child: Text(n.detail, key: const Key('notice-body'), style: t.textTheme.bodyLarge))),
        ],
        const SizedBox(height: 24),
        if (label != null)
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(label))
        else
          FilledButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Done')),
      ]),
    );
    if (open == true && context.mounted) {
      Navigator.pop(context);
      onOpen(n);
    }
  }

  Future<void> _clearAll(BuildContext context, AppState state) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear all notifications?'),
        content: const Text('They leave your bell on all your phones. New ones still show up here.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Clear all')),
        ],
      ),
    );
    if (ok == true) state.clearNotifications();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final shown = state.visibleNotifications(items);
    final unread = shown.where((n) => !state.readNotifications.contains(n.id)).toList();
    final now = DateTime.now();
    bool isToday(DateTime d) => d.year == now.year && d.month == now.month && d.day == now.day;
    final today = shown.where((n) => isToday(n.at)).toList();
    final earlier = shown.where((n) => !isToday(n.at)).toList();

    Widget tile(NotificationItem n) {
      final isUnread = !state.readNotifications.contains(n.id);
      return Dismissible(
        key: ValueKey('notice-${n.id}'),
        direction: DismissDirection.endToStart,
        onDismissed: (_) => state.hideNotification(n.id),
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 20),
          color: t.colorScheme.errorContainer,
          child: Icon(Icons.delete_outline_rounded, color: t.colorScheme.onErrorContainer, semanticLabel: 'Remove'),
        ),
        child: HairlineRow(
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: tk.raised, shape: BoxShape.circle),
            child: Icon(_icon(n.kind), size: 20, color: t.colorScheme.primary),
          ),
          title: n.title,
          titleStyle: t.textTheme.bodyMedium?.copyWith(fontWeight: isUnread ? FontWeight.w500 : FontWeight.w400),
          subtitle: '${n.detail.isEmpty ? '' : '${n.detail} · '}${timeAgo(n.at)}',
          trailing: Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: isUnread ? BethelColors.brass : Colors.transparent, shape: BoxShape.circle),
          ),
          onTap: () {
            state.markNotificationsRead([n.id]);
            if (n.kind == 'announcement') {
              _showAnnouncement(context, n);
            } else {
              Navigator.pop(context);
              onOpen(n);
            }
          },
        ),
      );
    }

    return Scaffold(
      appBar: BethelAppBar(
        title: const Text('Notifications'),
        actions: [
          if (unread.isNotEmpty)
            TextButton(
              onPressed: () => state.markNotificationsRead(unread.map((n) => n.id)),
              child: const Text('Mark all read'),
            ),
          if (shown.isNotEmpty)
            IconButton(
              key: const Key('notices-clear'),
              tooltip: 'Clear all',
              onPressed: () => _clearAll(context, state),
              icon: const Icon(Icons.clear_all_rounded),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: shown.isEmpty
          ? const BethelEmptyState(
              icon: Icons.notifications_none_rounded,
              title: 'You’re all caught up',
              message: 'Announcements, service reminders and prayer updates from the last $notificationDays days show up here',
            )
          : ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 32), children: [
              if (today.isNotEmpty) ...[const BethelSectionTitle('Today'), ...today.map(tile), const SizedBox(height: 20)],
              if (earlier.isNotEmpty) ...[const BethelSectionTitle('Earlier'), ...earlier.map(tile)],
              const SizedBox(height: 16),
              Text('Swipe left to remove one', textAlign: TextAlign.center, style: t.textTheme.bodySmall),
            ]),
    );
  }
}
