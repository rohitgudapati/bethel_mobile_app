import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';

import '../app/church_settings.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/app_state.dart';
import '../app/calendar.dart';
import 'appearance_screen.dart';
import '../app/config.dart';
import '../app/theme.dart';
import '../data/church_content.dart';
import '../data/models.dart';
import '../admin/admin_hub.dart' deferred as admin_hub;
import '../give/give_card.dart';
import 'gallery_screen.dart';
import '../widgets/common.dart';
import 'prayer_screen.dart' show openPrayerRequest;
import 'church_screens.dart';
import 'events_screen.dart';
import '../widgets/bethel_app_bar.dart';
import '../app/log.dart';

/// More tab: Give first, then the church (prayer, services, ministries…) and settings.
/// Personal things (profile, giving history, reading plan, notes, sign out) live in You.
class MoreScreen extends StatefulWidget {
  const MoreScreen({super.key});

  @override
  State<MoreScreen> createState() => _MoreScreenState();
}

class _MoreScreenState extends State<MoreScreen> {
  // If the elders don't load, the rest of More still works; the elders row just hides.
  late final Future<List<Elder>> _elders =
      AppScope.read(context).repo.elders().catchError((Object _) => const <Elder>[]);

  @override
  void initState() {
    super.initState();
    // Picks up an admin role given since the app started (make-admin), without signing out.
    AppScope.read(context).refreshAdmin();
  }

  void _push(BuildContext context, Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  Future<void> _contact(BuildContext context, List<Elder> elders) {
    final t = Theme.of(context);
    return showBethelSheet<void>(
      context,
      builder: (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Contact ${AppConfig.churchName}', style: t.textTheme.titleLarge),
        const SizedBox(height: 8),
        HairlineRow(
          leading: const RowIcon(Icons.mail_outline_rounded),
          title: 'Email ${AppConfig.churchEmail}',
          showChevron: false,
          onTap: () {
            Navigator.pop(ctx);
            openLink(context, 'mailto:${AppConfig.churchEmail}');
          },
        ),
        for (final e in elders.where((e) => e.phone.isNotEmpty))
          HairlineRow(
            leading: const RowIcon(Icons.call_outlined),
            title: 'Call ${e.name}',
            subtitle: e.phone,
            showChevron: false,
            onTap: () {
              Navigator.pop(ctx);
              openLink(context, 'tel:${e.phone.replaceAll(RegExp(r'[^0-9+]'), '')}');
            },
          ),
        const SizedBox(height: 12),
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final user = state.user;
    final mode = [
      AppState.textSizeNames[AppState.textSizes.indexOf(state.textSize).clamp(0, 3)],
      if (state.boldText) 'Bold',
      switch (state.themeMode) { ThemeMode.light => 'Light', ThemeMode.dark => 'Dark', _ => 'Automatic' },
    ].join(', ');
    return SafeArea(
      bottom: false,
      child: FutureBuilder<List<Elder>>(
        future: _elders,
        builder: (context, snap) {
          final elders = snap.data ?? const <Elder>[];
          final guest = user == null;
          return ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 32), children: [
          const ScreenTitle('More'),
          const SizedBox(height: 16),
          // Give is the first thing in More, the same for guests and members (wireframe 10a).
          if (ChurchSettings.current.featureOn('give')) const GiveCard(),
          if (guest) ...[const SizedBox(height: 16), const _GuestCard()],
          // Guests are usually visitors: where we are and when we meet comes first.
          if (guest) ...[
            const SizedBox(height: 28),
            Text('NEW HERE? YOU’RE WELCOME', style: t.textTheme.labelSmall?.copyWith(color: tk.brassText, letterSpacing: 1, fontWeight: FontWeight.w700)),
            Text('Come as you are. Services are in Telugu and English.', style: t.textTheme.bodySmall),
            const SizedBox(height: 16),
            const V6SectionTitle('Visit us'),
            const SizedBox(height: 10),
            const FindUsCard(mapHeight: 170),
          ],
          if (guest && elders.isNotEmpty) ...[
            const SizedBox(height: 32),
            V6SectionTitle('Our elders', action: 'About', onAction: () => _push(context, EldersScreen(intro: eldersIntro))),
            const SizedBox(height: 16),
            EldersRow(elders: elders.take(2).toList()),
          ],
          const SizedBox(height: 32),
          const V6SectionTitle('Church'),
          const SizedBox(height: 4),
          _V6Row(
              icon: Icons.volunteer_activism_outlined,
              title: 'Prayer',
              subtitle: 'Request prayer · see the prayer wall',
              onTap: () => openPrayerRequest(context)),
          // One calendar: services, special services and events (it was Services and Events).
          _V6Row(icon: Icons.event_outlined, title: 'Calendar', onTap: () => _push(context, const EventsScreen())),
          _V6Row(icon: Icons.groups_outlined, title: 'Ministries', onTap: () => _push(context, const MinistriesScreen())),
          if (!guest && elders.isNotEmpty)
            _V6Row(icon: Icons.people_outline_rounded, title: 'Our elders', onTap: () => _push(context, EldersScreen(intro: eldersIntro))),
          if (ChurchSettings.current.featureOn('gallery'))
            _V6Row(icon: Icons.photo_library_outlined, title: 'Photo gallery', onTap: () => _push(context, const GalleryScreen())),
          _V6Row(icon: Icons.auto_stories_outlined, title: 'Books', onTap: () => _push(context, const BooksScreen())),
          if (!guest) ...[
            const SizedBox(height: 32),
            const V6SectionTitle('Find us'),
            const SizedBox(height: 10),
            const FindUsCard(mapHeight: 120),
            const SizedBox(height: 8),
          ],
          _V6Row(icon: Icons.mail_outline_rounded, title: 'Contact us', onTap: () => _contact(context, elders)),
          const SizedBox(height: 32),
          const V6SectionTitle('Settings'),
          const SizedBox(height: 4),
          _V6Row(
              icon: Icons.notifications_none_rounded,
              title: 'Notifications',
              onTap: () => _push(context, const NotificationSettingsScreen())),
          _V6Row(
            icon: Icons.dark_mode_outlined,
            title: 'Appearance',
            subtitle: 'Text size, bold text, light or dark · $mode',
            onTap: () => _push(context, const AppearanceScreen()),
          ),
          // Only iPhones get the Apple / Google choice; Android uses its own calendar app.
          if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS)
            _V6Row(
              icon: Icons.calendar_month_outlined,
              title: 'Calendar',
              subtitle: 'Add to calendar: ${calendarSettingLabel(state.calendarChoice)}',
              onTap: () => pickCalendarSetting(context),
            ),
          // Church admins only (custom claim `admin`). Firestore and Storage rules check it too.
          if (state.isAdmin && !guest) ...[
            const SizedBox(height: 32),
            const V6SectionTitle('Admin'),
            const SizedBox(height: 4),
            _V6Row(
              icon: Icons.admin_panel_settings_outlined,
              title: 'Church admin',
              subtitle: 'Songs, services, prayer wall, gallery, admins and more',
              onTap: () async {
                // Loaded only when an admin opens it, so members never pay for it.
                await admin_hub.loadLibrary();
                if (context.mounted) _push(context, admin_hub.AdminHubScreen());
              },
            ),
          ],
          const SizedBox(height: 24),
          Center(
            child: Text(
              [
                'Version 2.1',
                if (AppConfig.isDemo) 'Demo data',
                if (AppConfig.buildStamp.isNotEmpty) AppConfig.buildStamp,
              ].join(' · '),
              key: const Key('build-stamp'),
              textAlign: TextAlign.center,
              style: t.textTheme.bodySmall,
            ),
          ),
        ]);
        },
      ),
    );
  }
}

/// A More row (Version 6): small line icon in forest, 17 px title, optional subtitle, chevron, hairline below.
class _V6Row extends StatelessWidget {
  const _V6Row({required this.icon, required this.title, this.subtitle, this.onTap});
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        highlightColor: tk.raised,
        child: Container(
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tk.hairline))),
          child: Row(children: [
            Icon(icon, size: 22, color: t.colorScheme.primary),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500)),
                if (subtitle != null) Text(subtitle!, style: t.textTheme.bodySmall),
              ]),
            ),
            Icon(Icons.chevron_right_rounded, size: 18, color: t.colorScheme.onSurfaceVariant),
          ]),
        ),
      ),
    );
  }
}

/// Settings › Notifications (wireframe 11d). Pushes from the church, and reminders this phone
/// sets itself. The reading plan has its own reminder settings on its screen.
class NotificationSettingsScreen extends StatefulWidget {
  const NotificationSettingsScreen({super.key});

  static const _fromBethel = {
    'live': ('We’re live', 'When a service starts on YouTube'),
    'events': ('Special events', 'When a new event is announced, and on its days'),
    'announcements': ('Announcements', 'Short news from the church'),
    'verse': ('Verse of the day', 'Every morning at 6:00 AM'),
    'morningTrivia': ('Daily trivia', 'When the 5 new questions are ready, 7:00 AM'),
    'prayer': ('Prayer', 'When people pray for your request'),
  };
  static const _onPhone = {
    'services': ('Services', '30 minutes before each service'),
    'trivia': ('Trivia streak reminder', 'At 7:00 PM if you haven’t played yet'),
  };

  @override
  State<NotificationSettingsScreen> createState() => _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState extends State<NotificationSettingsScreen> with WidgetsBindingObserver {
  static const _fromBethel = NotificationSettingsScreen._fromBethel;
  static const _onPhone = NotificationSettingsScreen._onPhone;

  /// Allowed (true), turned off in the phone's Settings (false), never asked (null).
  bool? _allowed = true;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Back from the phone's Settings: look again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final a = await AppScope.read(context).notifications.permissionStatus();
    if (mounted) setState(() => _allowed = a);
  }

  Future<void> _turnOn() async {
    final ok = await AppScope.read(context).turnOnNotifications();
    if (!mounted) return;
    await _check();
    if (!mounted) return;
    if (!ok) showToast(context, 'Notifications are still off. You can allow them in your phone’s Settings › Bethel.');
  }

  Future<void> _openSettings() async {
    if (!await launchUrl(Uri.parse('app-settings:')) && mounted) {
      showToast(context, 'Open Settings › Bethel › Notifications.');
    }
  }

  Future<void> _sendTest() async {
    setState(() => _sending = true);
    String title, message;
    try {
      final r = await AppScope.read(context).sendTestNotification();
      if (r.sent > 0) {
        title = 'Sent';
        message = 'It should arrive on this phone in a few seconds. If it doesn’t, check the phone’s Settings › Bethel › Notifications.';
      } else if (r.problem == 'no-token') {
        title = 'This phone isn’t registered yet';
        message = 'Allow notifications for Bethel on this phone. On an iPhone, the church’s Apple push key (APNs) must also be uploaded in '
            'Firebase › Project settings › Cloud Messaging. Then close the app completely, open it again and try once more.';
      } else {
        title = 'Couldn’t send';
        message = 'Firebase answered: ${r.problem ?? 'unknown'}. On an iPhone this usually means the Apple push key in Firebase is missing or wrong.';
      }
    } catch (e) {
      title = 'Couldn’t send';
      message = '$e';
    }
    if (!mounted) return;
    setState(() => _sending = false);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    Widget row(String key, (String, String) label) => Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tk.hairline))),
          child: MergeSemantics(
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label.$1, style: t.textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(label.$2, style: t.textTheme.bodySmall),
                ]),
              ),
              const SizedBox(width: 16),
              Switch(
                value: state.notify[key] ?? false,
                onChanged: (v) {
                  state.setNotify(key, v);
                  if (v) state.askNotificationsOnce();
                },
              ),
            ]),
          ),
        );
    Widget heading(String s) => Padding(
          padding: const EdgeInsets.only(top: 20, bottom: 4),
          child: Text(s, style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant, letterSpacing: 1.2)),
        );
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Notifications')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 32), children: [
        if (_allowed != true && !state.guest)
          Container(
            key: const ValueKey('notifications-off'),
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            decoration: BoxDecoration(color: tk.raised, borderRadius: BorderRadius.circular(16)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(Icons.notifications_off_outlined, color: t.colorScheme.primary),
                const SizedBox(width: 10),
                Expanded(child: Text(_allowed == false ? 'Notifications are off for Bethel' : 'Turn on notifications', style: t.textTheme.titleSmall)),
              ]),
              const SizedBox(height: 6),
              Text(
                _allowed == false
                    ? 'Your phone is blocking them, so the switches below can’t work. Allow them in your phone’s Settings › Bethel › Notifications.'
                    : 'Get service reminders, “We’re live” and news from the church.',
                style: t.textTheme.bodySmall,
              ),
              Align(
                alignment: Alignment.centerRight,
                child: _allowed == false && !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS
                    ? TextButton(onPressed: _openSettings, child: const Text('Open Settings'))
                    : TextButton(onPressed: _turnOn, child: Text(_allowed == false ? 'Try again' : 'Turn on')),
              ),
            ]),
          ),
        heading('FROM BETHEL'),
        for (final e in _fromBethel.entries) row(e.key, e.value),
        heading('REMINDERS ON THIS PHONE'),
        for (final e in _onPhone.entries) ...[
          row(e.key, e.value),
          // One by one: no reminders for the youth meeting, say, and the rest as usual.
          if (e.key == 'services' && (state.notify['services'] ?? false))
            for (final s in state.knownServices)
              Padding(
                key: ValueKey('mute-${s.name}'),
                padding: const EdgeInsets.only(left: 16),
                child: SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(s.name),
                  value: !state.mutedServices.contains(s.name),
                  onChanged: (on) => state.setServiceMuted(s.name, !on),
                ),
              ),
        ],
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: tk.raised, borderRadius: BorderRadius.circular(16)),
          child: Text('Quiet hours: Bethel sends nothing between 9:00 PM and 7:00 AM, except when a service is live.',
              style: t.textTheme.bodySmall),
        ),
        const SizedBox(height: 12),
        Text('If these are on but nothing arrives, allow notifications for Bethel in your phone’s Settings.', style: t.textTheme.bodySmall),
        if (state.isAdmin && !state.guest) ...[
          const SizedBox(height: 20),
          OutlinedButton.icon(
            key: const ValueKey('send-test-notification'),
            onPressed: _sending ? null : _sendTest,
            icon: _sending
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.send_outlined),
            label: const Text('Send me a test notification'),
          ),
          const SizedBox(height: 6),
          Text('Admins: sends one notification to this phone only, to check that notifications work.', style: t.textTheme.bodySmall),
        ],
      ]),
    );
  }
}

class MinistriesScreen extends StatelessWidget {
  const MinistriesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Ministries')),
      body: AsyncView<List<Ministry>>(
        load: state.repo.ministries,
        builder: (context, list) => list.isEmpty
            ? const BethelEmptyState(icon: Icons.groups_outlined, title: 'No ministries listed', message: 'Ministries appear here once they’re added')
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
                itemCount: list.length,
                itemBuilder: (_, i) => HairlineRow(
                  leading: const RowIcon(Icons.groups_outlined),
                  title: list[i].name,
                  subtitle: list[i].meets.isEmpty ? null : list[i].meets,
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => MinistryDetailScreen(ministry: list[i]))),
                ),
              ),
      ),
    );
  }
}


class BooksScreen extends StatelessWidget {
  const BooksScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Books')),
      body: AsyncView<List<Book>>(
        load: state.repo.books,
        builder: (context, books) => books.isEmpty
            ? const BethelEmptyState(icon: Icons.auto_stories_outlined, title: 'No books yet', message: 'Books from the church library appear here')
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
                itemCount: books.length,
                itemBuilder: (_, i) {
                  final b = books[i];
                  return Container(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tk.hairline))),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      BethelImage(b.image, width: 64, height: 88, radius: 8),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(b.title, style: t.textTheme.titleMedium),
                          Text(b.author, style: t.textTheme.bodySmall),
                          const SizedBox(height: 8),
                          Text(b.description, maxLines: 3, overflow: TextOverflow.ellipsis, style: t.textTheme.bodyMedium),
                        ]),
                      ),
                    ]),
                  );
                },
              ),
      ),
    );
  }
}

/// "Find us": a Google map of the church (a drawn map until a Maps key is set), the next
/// service times, the address, and Directions · Call · Share. Tapping the map opens Maps.
class FindUsCard extends StatefulWidget {
  const FindUsCard({super.key, this.mapHeight = 120});
  final double mapHeight;

  @override
  State<FindUsCard> createState() => _FindUsCardState();
}

class _FindUsCardState extends State<FindUsCard> {
  late final Future<(ChurchInfo?, List<ChurchService>)> _data = () async {
    final repo = AppScope.read(context).repo;
    ChurchInfo? info;
    var services = const <ChurchService>[];
    try {
      info = await repo.churchInfo();
    } catch (err, st) {
      logQuietly('more_screen:505', err, st);
    }
    try {
      services = await repo.services();
    } catch (err, st) {
      logQuietly('more_screen:508', err, st);
    }
    return (info, services);
  }();

  String _mapImage(String address, bool dark) {
    final where = Uri.encodeComponent('${AppConfig.churchName}, $address');
    final style = dark
        ? '&style=element:geometry%7Ccolor:0x1d2c2a&style=element:labels.text.fill%7Ccolor:0xc9c2b4&style=element:labels.text.stroke%7Ccolor:0x1d2c2a'
            '&style=feature:road%7Celement:geometry%7Ccolor:0x2f403d&style=feature:water%7Ccolor:0x0f1a19&style=feature:poi%7Cvisibility:off'
        : '&style=feature:poi%7Cvisibility:off';
    return 'https://maps.googleapis.com/maps/api/staticmap?center=$where&zoom=14&size=640x320&scale=2'
        '&markers=color:0x1F4D3F%7C$where$style&key=${AppConfig.mapsApiKey}';
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final dark = t.brightness == Brightness.dark;
    return FutureBuilder<(ChurchInfo?, List<ChurchService>)>(
      future: _data,
      builder: (context, snap) {
        final info = snap.data?.$1;
        final services = snap.data?.$2 ?? const <ChurchService>[];
        final address = (info?.address ?? '').isEmpty ? AppConfig.churchAddress : info!.address;
        final phone = (info?.phone ?? '').split(RegExp(r'[·,/]')).first.trim();
        final times = services.take(2).map((s) => '${s.name}: ${s.schedule}').toList();
        return Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: tk.raised, borderRadius: BorderRadius.circular(18)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Semantics(
              button: true,
              label: 'Open ${AppConfig.churchName} in Google Maps',
              child: GestureDetector(
                onTap: () => openLink(context, AppConfig.mapsUrl),
                child: SizedBox(
                  height: widget.mapHeight,
                  child: AppConfig.mapsApiKey.isEmpty
                      ? const MapSketch()
                      : Image.network(
                          _mapImage(address, dark),
                          fit: BoxFit.cover,
                          webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                          errorBuilder: (_, __, ___) => const MapSketch(),
                        ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(AppConfig.churchName, style: t.textTheme.titleMedium),
                for (final line in times) Text(line, style: t.textTheme.bodySmall),
                Text(address, style: t.textTheme.bodySmall),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              child: Wrap(children: [
                TextButton.icon(
                  onPressed: () => openLink(context, AppConfig.mapsUrl),
                  icon: const Icon(Icons.directions_rounded, size: 18),
                  label: const Text('Directions'),
                ),
                if (phone.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => openLink(context, 'tel:${phone.replaceAll(RegExp(r'[^0-9+]'), '')}'),
                    icon: const Icon(Icons.call_outlined, size: 18),
                    label: const Text('Call'),
                  ),
                TextButton.icon(
                  onPressed: () => SharePlus.instance.share(ShareParams(text: '${AppConfig.churchName}\n$address\n${AppConfig.mapsUrl}')),
                  icon: const Icon(Icons.ios_share_rounded, size: 18),
                  label: const Text('Share'),
                ),
              ]),
            ),
          ]),
        );
      },
    );
  }
}

/// A drawn street map with the church's pin, used until the Google map image is available.
/// Tapping it opens the real map in Google Maps.
class MapSketch extends StatelessWidget {
  const MapSketch({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final dark = t.brightness == Brightness.dark;
    return Stack(fit: StackFit.expand, children: [
      CustomPaint(painter: _MapPainter(dark: dark)),
      Center(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Icon(Icons.location_on_rounded, size: 40, color: dark ? BethelColors.sage : BethelColors.forest),
        ),
      ),
      Positioned(
        right: 10,
        bottom: 8,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(color: (dark ? Colors.black : Colors.white).withValues(alpha: 0.75), borderRadius: BorderRadius.circular(6)),
          child: Text('Open in Google Maps', style: t.textTheme.labelSmall),
        ),
      ),
    ]);
  }
}

class _MapPainter extends CustomPainter {
  _MapPainter({required this.dark});
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.drawRect(Offset.zero & size, Paint()..color = dark ? const Color(0xFF1D2C2A) : const Color(0xFFE9E5DB));
    // A park and a pond.
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.64, h * 0.08, w * 0.30, h * 0.34), const Radius.circular(8)),
        Paint()..color = dark ? const Color(0xFF263B33) : const Color(0xFFD3E0CF));
    canvas.drawOval(Rect.fromLTWH(w * 0.04, h * 0.62, w * 0.26, h * 0.30), Paint()..color = dark ? const Color(0xFF0F1A19) : const Color(0xFFCADBE3));
    final road = Paint()
      ..color = dark ? const Color(0xFF2F403D) : Colors.white
      ..strokeCap = StrokeCap.round;
    // Main road, then side streets.
    canvas.drawLine(Offset(-10, h * 0.62), Offset(w + 10, h * 0.40), road..strokeWidth = 12);
    canvas.drawLine(Offset(w * 0.42, -10), Offset(w * 0.52, h + 10), road..strokeWidth = 9);
    road.strokeWidth = 5;
    canvas.drawLine(Offset(w * 0.12, -10), Offset(w * 0.20, h + 10), road);
    canvas.drawLine(Offset(w * 0.78, -10), Offset(w * 0.84, h + 10), road);
    canvas.drawLine(Offset(-10, h * 0.22), Offset(w + 10, h * 0.12), road);
    canvas.drawLine(Offset(-10, h * 0.92), Offset(w + 10, h * 0.78), road);
  }

  @override
  bool shouldRepaint(_MapPainter old) => old.dark != dark;
}

/// More for guests (wireframe 13c): what an account adds, and a way to sign in.
class _GuestCard extends StatelessWidget {
  const _GuestCard();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: BethelColors.forest, borderRadius: BorderRadius.circular(20)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('YOU’RE BROWSING AS A GUEST',
            style: t.textTheme.labelSmall?.copyWith(color: const Color(0xFFD8C08E), letterSpacing: 1.4, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text('Sign in to write notes, play trivia, send prayer requests and save songs.',
            style: t.textTheme.bodyMedium?.copyWith(color: const Color(0xFFF5F2EB))),
        const SizedBox(height: 12),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFF5F2EB), foregroundColor: BethelColors.forest),
          onPressed: () => AppScope.read(context).signOut(),
          child: const Text('Sign in'),
        ),
      ]),
    );
  }
}
