import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../app/app_state.dart';
import '../app/clock.dart';
import '../app/config.dart';
import '../app/theme.dart';
import '../data/church_content.dart';
import '../data/models.dart';
import '../widgets/common.dart';
import 'notes_screen.dart';
import 'prayer_screen.dart' show openPrayerRequest;
import 'profile_screen.dart';
import 'reading_plan_screen.dart';
import 'church_screens.dart';
import 'events_screen.dart';

/// More tab: who's signed in, the elders, then everything else as a plain list.
class MoreScreen extends StatefulWidget {
  const MoreScreen({super.key});

  @override
  State<MoreScreen> createState() => _MoreScreenState();
}

class _MoreScreenState extends State<MoreScreen> {
  // If the elders don't load, the rest of More still works; the elders row just hides.
  late final Future<List<Elder>> _elders =
      AppScope.read(context).repo.elders().catchError((Object _) => const <Elder>[]);

  /// For the profile card's trivia rank and streak.
  late Future<Leaderboard?> _board = _loadBoard();

  Future<Leaderboard?> _loadBoard() =>
      AppScope.read(context).repo.leaderboard(limit: 3).then<Leaderboard?>((b) => b).catchError((Object _) => null);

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
          title: 'Email info@bethelph.com',
          showChevron: false,
          onTap: () {
            Navigator.pop(ctx);
            openLink(context, 'mailto:info@bethelph.com');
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

  Future<void> _appearance(BuildContext context) {
    final state = AppScope.read(context);
    final t = Theme.of(context);
    const options = [(ThemeMode.system, 'Match iPhone setting'), (ThemeMode.light, 'Light'), (ThemeMode.dark, 'Dark')];
    return showBethelSheet<void>(
      context,
      builder: (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Appearance', style: t.textTheme.titleLarge),
        const SizedBox(height: 8),
        for (final (mode, label) in options)
          HairlineRow(
            title: label,
            showChevron: false,
            trailing: state.themeMode == mode ? Icon(Icons.check_rounded, color: t.colorScheme.primary) : null,
            onTap: () {
              state.setThemeMode(mode);
              Navigator.pop(ctx);
            },
          ),
        const SizedBox(height: 8),
      ]),
    );
  }

  Future<void> _signOut(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('Your saved songs and notes stay in your account'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: BethelTokens.of(ctx).error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (yes == true && context.mounted) AppScope.read(context).signOut();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final user = state.user;
    final mode = switch (state.themeMode) { ThemeMode.light => 'Light', ThemeMode.dark => 'Dark', _ => 'Automatic' };
    return SafeArea(
      bottom: false,
      child: FutureBuilder<List<Elder>>(
        future: _elders,
        builder: (context, snap) {
          final elders = snap.data ?? const <Elder>[];
          final guest = user == null;
          return ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 32), children: [
          const ScreenTitle('More'),
          // Guests are usually visitors: where we are and when we meet comes first.
          if (guest) ...[
            const SizedBox(height: 12),
            Text('NEW HERE? YOU’RE WELCOME', style: t.textTheme.labelSmall?.copyWith(color: tk.brassText, letterSpacing: 1, fontWeight: FontWeight.w700)),
            Text('Come as you are. Services are in Telugu and English.', style: t.textTheme.bodySmall),
            const SizedBox(height: 16),
            const V6SectionTitle('Visit us'),
            const SizedBox(height: 10),
            const FindUsCard(mapHeight: 170),
          ],
          const SizedBox(height: 20),
          if (guest)
            _Profile(user: user, onSignIn: state.signOut)
          else
            FutureBuilder<Leaderboard?>(
              future: _board,
              builder: (context, board) => ProfileCard(
                user: user,
                streak: board.data?.me?.streak ?? 0,
                rank: board.data?.myRank,
                saved: state.savedSongs.length,
                onEdit: () async {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => const EditProfileScreen()));
                  if (!mounted) return;
                  final board = _loadBoard();
                  setState(() {
                    _board = board;
                  });
                },
              ),
            ),
          if (guest && elders.isNotEmpty) ...[
            const SizedBox(height: 32),
            V6SectionTitle('Our elders', action: 'About', onAction: () => _push(context, const EldersScreen(intro: eldersIntro))),
            const SizedBox(height: 16),
            EldersRow(elders: elders.take(2).toList()),
          ],
          if (!guest) ...[
            const SizedBox(height: 32),
            const V6SectionTitle('Yours'),
            const SizedBox(height: 4),
            _V6Row(
                icon: Icons.event_note_outlined,
                title: 'Reading plan',
                subtitle: state.plan == null
                    ? 'Read the whole Bible'
                    : state.plan!.dayFor(appNow()) > state.plan!.days
                        ? 'Finished'
                        : 'Day ${state.plan!.dayFor(appNow()).clamp(1, state.plan!.days)} of ${state.plan!.days}',
                onTap: () => _push(context, const ReadingPlanScreen())),
            _V6Row(
                icon: Icons.edit_note_rounded,
                title: 'Notes',
                subtitle: state.notes.isEmpty ? null : '${state.notes.length} ${state.notes.length == 1 ? 'note' : 'notes'}',
                onTap: () => _push(context, const NotesScreen())),
          ],
          const SizedBox(height: 32),
          const V6SectionTitle('Church'),
          const SizedBox(height: 4),
          _V6Row(
              icon: Icons.volunteer_activism_outlined,
              title: 'Prayer',
              subtitle: 'Request prayer · see the prayer wall',
              onTap: () => openPrayerRequest(context)),
          _V6Row(icon: Icons.church_outlined, title: 'Services', onTap: () => _push(context, const ServicesScreen())),
          _V6Row(icon: Icons.event_outlined, title: 'Events', onTap: () => _push(context, const EventsScreen())),
          _V6Row(icon: Icons.groups_outlined, title: 'Ministries', onTap: () => _push(context, const MinistriesScreen())),
          if (!guest && elders.isNotEmpty)
            _V6Row(icon: Icons.people_outline_rounded, title: 'Our elders', onTap: () => _push(context, const EldersScreen(intro: eldersIntro))),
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
            subtitle: 'Light, dark or system · $mode',
            onTap: () => _appearance(context),
          ),
          if (user != null)
            HairlineRow(
              leading: RowIcon(Icons.logout_rounded, color: tk.error),
              title: 'Sign out',
              titleStyle: t.textTheme.titleSmall?.copyWith(color: tk.error),
              showChevron: false,
              onTap: () => _signOut(context),
            ),
          const SizedBox(height: 24),
          Center(child: Text(AppConfig.isDemo ? 'Version 2.0 · Demo data' : 'Version 2.0', style: t.textTheme.bodySmall)),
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

class _Profile extends StatelessWidget {
  const _Profile({required this.user, required this.onSignIn});
  final UserProfile? user;
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final u = user;
    return Row(children: [
      Container(
        width: 44,
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: u == null ? tk.raised : BethelColors.forest, shape: BoxShape.circle),
        child: u == null
            ? Icon(Icons.person_outline_rounded, color: t.colorScheme.onSurfaceVariant)
            : Text(u.name.trim().isEmpty ? '?' : u.name.trim().characters.first.toUpperCase(),
                style: const TextStyle(fontFamily: BethelFonts.display, fontSize: BethelType.title, color: BethelColors.ivory)),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(u == null ? 'Guest' : u.name, style: t.textTheme.titleSmall),
          Text(u == null ? 'Sign in to save songs, notes and comments' : u.contact, style: t.textTheme.bodySmall),
        ]),
      ),
      if (u == null) TextButton(onPressed: onSignIn, child: const Text('Sign in')),
    ]);
  }
}

class NotificationSettingsScreen extends StatelessWidget {
  const NotificationSettingsScreen({super.key});

  static const _details = {
    'Service reminders': 'An hour before Sunday worship and prayer meetings',
    'New messages': 'When a sermon or testimony is posted',
    'Prayer updates': 'When someone prays for your request',
    'Events': 'New events and changes to ones you’re going to',
  };

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 32), children: [
        for (final e in _details.entries)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tk.hairline))),
            child: MergeSemantics(
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(e.key, style: t.textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Text(e.value, style: t.textTheme.bodySmall),
                  ]),
                ),
                const SizedBox(width: 16),
                Switch(value: state.notificationPrefs[e.key] ?? false, onChanged: (v) => state.setNotificationPref(e.key, v)),
              ]),
            ),
          ),
        const SizedBox(height: 16),
        Text('If these are on but nothing arrives, allow notifications for Bethel in iPhone Settings.', style: t.textTheme.bodySmall),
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
      appBar: AppBar(title: const Text('Ministries')),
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

class GalleryScreen extends StatelessWidget {
  const GalleryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Gallery')),
      body: AsyncView<List<GalleryPicture>>(
        load: state.repo.pictures,
        builder: (context, pics) => pics.isEmpty
            ? const BethelEmptyState(icon: Icons.photo_library_outlined, title: 'No photos yet', message: 'Photos from church life appear here')
            : GridView.builder(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 12, crossAxisSpacing: 12),
                itemCount: pics.length,
                itemBuilder: (_, i) => Pressable(
                  semanticLabel: pics[i].caption,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => Scaffold(
                        backgroundColor: Colors.black,
                        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: Text(pics[i].caption)),
                        body: Center(child: InteractiveViewer(child: BethelImage(pics[i].image, fit: BoxFit.contain))),
                      ),
                    ),
                  ),
                  child: BethelImage(pics[i].image, radius: 12),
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
      appBar: AppBar(title: const Text('Books')),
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
    } catch (_) {}
    try {
      services = await repo.services();
    } catch (_) {}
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
