import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/church_settings.dart';
import '../app/config.dart';
import '../app/theme.dart';
import '../home/home_layout.dart';
import '../widgets/bethel_app_bar.dart';
import '../widgets/common.dart';
import 'admin_ui.dart';
import 'services_admin.dart';

/// Saves fields of `church/info` and reloads them, so the admin's own phone shows the change.
Future<bool> _saveChurch(BuildContext context, Map<String, Object?> fields, String summary) async {
  final state = AppScope.read(context);
  try {
    await state.repo.admin.save('church', 'info', fields, summary: summary);
    await state.refreshChurch();
    return true;
  } catch (e) {
    if (context.mounted) showToast(context, adminError(e));
    return false;
  }
}

/// Church admin › Home layout (wireframe AE1): the order of Home's tiles and which are hidden.
/// What is happening now (live, starting soon) always stays on top.
class HomeLayoutScreen extends StatefulWidget {
  const HomeLayoutScreen({super.key});

  @override
  State<HomeLayoutScreen> createState() => _HomeLayoutScreenState();
}

class _HomeLayoutScreenState extends State<HomeLayoutScreen> {
  late final List<HomeTile> _tiles = () {
    final c = ChurchSettings.current;
    final named = c.homeOrder.map(HomeTile.byName).whereType<HomeTile>().toList();
    return [...named.toSet(), for (final t in HomeTile.values) if (!named.contains(t)) t];
  }();
  late final Set<String> _hidden = {...ChurchSettings.current.homeHidden};
  bool _busy = false;

  Future<void> _publish() async {
    setState(() => _busy = true);
    final ok = await _saveChurch(
      context,
      {
        'homeLayout': {'order': [for (final t in _tiles) t.name], 'hidden': _hidden.toList()..sort()},
      },
      'Changed the Home layout',
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) showToast(context, 'Published. Members see it the next time they open Home.');
  }

  void _reset() => setState(() {
        _tiles
          ..clear()
          ..addAll(HomeTile.values);
        _hidden.clear();
      });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Home layout')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
        Text(
          'Drag to reorder. Tap the eye to hide. What is happening now (live, starting soon) always stays on top.',
          style: t.textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          onReorder: (a, b) => setState(() {
            final x = _tiles.removeAt(a);
            _tiles.insert(b > a ? b - 1 : b, x);
          }),
          children: [
            for (final (i, tile) in _tiles.indexed)
              Material(
                key: ValueKey('tile-${tile.name}'),
                color: tk.card,
                shape: Border(bottom: BorderSide(color: tk.hairline)),
                child: ListTile(
                  contentPadding: const EdgeInsets.only(left: 4),
                  leading: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_indicator_rounded)),
                  title: Text(
                    tile.label,
                    style: _hidden.contains(tile.name) ? TextStyle(color: t.disabledColor, decoration: TextDecoration.lineThrough) : null,
                  ),
                  subtitle: Text(_hidden.contains(tile.name) ? 'Hidden on Home' : tile.when),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    // Arrows too: dragging is hard with a mouse on the web admin and for some people.
                    IconButton(
                      tooltip: 'Move ${tile.label} up',
                      icon: const Icon(Icons.arrow_upward_rounded, size: 20),
                      onPressed: i == 0 ? null : () => setState(() => _tiles.insert(i - 1, _tiles.removeAt(i))),
                    ),
                    IconButton(
                      key: ValueKey('eye-${tile.name}'),
                      tooltip: _hidden.contains(tile.name) ? 'Show ${tile.label}' : 'Hide ${tile.label}',
                      icon: Icon(_hidden.contains(tile.name) ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                      onPressed: () => setState(() => _hidden.contains(tile.name) ? _hidden.remove(tile.name) : _hidden.add(tile.name)),
                    ),
                  ]),
                ),
              ),
          ],
        ),
        AdminSaveButton(label: 'Publish', busy: _busy, onPressed: _publish),
        TextButton(onPressed: _busy ? null : _reset, child: const Text('Back to the app’s own order')),
      ]),
    );
  }
}

/// Church admin › Features (wireframe AE2): turn a part of the app off for everyone (nothing
/// is deleted), the lowest app version, and a maintenance message.
class FeaturesScreen extends StatefulWidget {
  const FeaturesScreen({super.key});

  @override
  State<FeaturesScreen> createState() => _FeaturesScreenState();
}

class _FeaturesScreenState extends State<FeaturesScreen> {
  late final Set<String> _off = {...ChurchSettings.current.featuresOff};
  late final _version = TextEditingController(text: ChurchSettings.current.minVersion);
  late final _message = TextEditingController(text: ChurchSettings.current.maintenance);
  bool _busy = false;

  @override
  void dispose() {
    _version.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final v = _version.text.trim();
    if (v.isNotEmpty && !RegExp(r'^\d+(\.\d+){0,2}$').hasMatch(v)) {
      showToast(context, 'Write the version like 2.1.0.');
      return;
    }
    // Asking for a newer app than this one would lock everyone (and this admin) out.
    if (versionBelow(appVersion, v)) {
      showToast(context, 'That is newer than this app ($appVersion). Update this phone first.');
      return;
    }
    setState(() => _busy = true);
    final ok = await _saveChurch(
      context,
      {
        'features': {for (final f in Feature.values) f.name: !_off.contains(f.name)},
        'minVersion': v,
        'maintenance': _message.text.trim(),
      },
      'Changed the app’s features',
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) showToast(context, 'Saved. Everyone sees it the next time they open the app.');
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Features')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
        Text('Turn a feature off for everyone. Nothing is deleted: turn it back on and it’s all there.', style: t.textTheme.bodySmall),
        const SizedBox(height: 8),
        AdminCard(children: [
          for (final f in Feature.values)
            SwitchListTile(
              key: ValueKey('feature-${f.name}'),
              contentPadding: EdgeInsets.zero,
              title: Text(f.label),
              subtitle: Text(f.about),
              value: !_off.contains(f.name),
              onChanged: (on) => setState(() => on ? _off.remove(f.name) : _off.add(f.name)),
            ),
        ]),
        const AdminEyebrow('App'),
        AdminField(
          label: 'Lowest app version (optional)',
          controller: _version,
          hint: 'e.g. 2.1.0',
          keyboardType: TextInputType.number,
          capitalization: TextCapitalization.none,
          help: 'Older apps see “Please update”. This phone has $appVersion. Leave empty for none.',
        ),
        AdminField(
          label: 'Maintenance message (optional)',
          controller: _message,
          maxLines: 2,
          hint: 'Giving is paused until 3 PM while we fix it.',
          help: 'Shown at the top of Home. Leave empty when everything works.',
        ),
        AdminSaveButton(label: 'Save', busy: _busy, onPressed: _save),
      ]),
    );
  }
}

/// Church admin › Notifications (wireframe AD5): every push the church sends, in one place.
class NotificationCentreScreen extends StatefulWidget {
  const NotificationCentreScreen({super.key});

  @override
  State<NotificationCentreScreen> createState() => _NotificationCentreScreenState();
}

/// The daily pushes an admin can turn off: key in `church/info.pushes`, label, time.
const dailyPushes = [
  ('verse', 'Verse of the day', '6:00 AM'),
  ('trivia', 'Morning trivia', '7:00 AM'),
  ('birthdays', 'Birthday wishes', '8:00 AM'),
  ('eldersBirthdays', 'Elders: birthdays ahead', '9:00 AM · Mondays the week'),
];

class _NotificationCentreScreenState extends State<NotificationCentreScreen> {
  late final Set<String> _off = {...ChurchSettings.current.pushesOff};
  late final Future<({int sent, int phones})> _week = _lastWeek();

  Future<({int sent, int phones})> _lastWeek() async {
    final docs = await AppScope.read(context).repo.admin.list('pushStats');
    final now = DateTime.now();
    final from = DateTime(now.year, now.month, now.day - 6);
    var sent = 0, phones = 0;
    for (final d in docs) {
      final day = DateTime.tryParse(d.id);
      if (day == null || day.isBefore(from)) continue;
      sent += d.integer('sent');
      phones += d.integer('phones');
    }
    return (sent: sent, phones: phones);
  }

  Future<void> _toggle(String key, bool on) async {
    setState(() => on ? _off.remove(key) : _off.add(key));
    final ok = await _saveChurch(context, {'pushes': {for (final p in dailyPushes) p.$1: !_off.contains(p.$1)}}, '${on ? 'Turned on' : 'Turned off'} the $key push');
    if (!ok && mounted) setState(() => on ? _off.add(key) : _off.remove(key));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Notifications')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
        Text('Every push the church sends, in one place. Times are Central.', style: t.textTheme.bodySmall),
        const SizedBox(height: 8),
        AdminCard(children: [
          for (final (key, label, time) in dailyPushes)
            SwitchListTile(
              key: ValueKey('push-$key'),
              contentPadding: EdgeInsets.zero,
              title: Text(label),
              subtitle: Text(time),
              value: !_off.contains(key),
              onChanged: (on) => _toggle(key, on),
            ),
          AdminRow(
            icon: Icons.schedule_rounded,
            title: 'Service reminders',
            subtitle: 'Per service: day before, 2 hours, 30 minutes or when it starts',
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ServicesAdminScreen())),
            last: true,
          ),
        ]),
        const AdminEyebrow('Quiet hours'),
        AdminCard(children: [
          const AdminRow(icon: Icons.bedtime_outlined, title: 'No pushes 9 PM – 7 AM', subtitle: 'They wait until 7 AM. The 6 AM verse and “We’re live” still go out.', last: true),
        ]),
        const AdminEyebrow('Last 7 days'),
        FutureBuilder<({int sent, int phones})>(
          future: _week,
          builder: (context, s) {
            final w = s.data;
            Widget stat(String n, String label) => Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(n, style: t.textTheme.headlineSmall),
                    Text(label, style: t.textTheme.bodySmall),
                  ]),
                );
            return AdminCard(padding: const EdgeInsets.all(16), children: [
              Row(children: [
                stat(w == null ? '–' : '${w.sent}', 'pushes sent'),
                stat(w == null ? '–' : '${w.phones}', 'phones reached by name'),
              ]),
            ]);
          },
        ),
        const AdminHint('Pushes to everyone (verse, trivia, announcements) go through Apple and Google, which don’t say how many phones got them.'),
      ]),
    );
  }
}
