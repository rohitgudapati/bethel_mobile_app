import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../app/app_state.dart';
import '../app/church_settings.dart';
import '../app/calendar.dart';
import '../app/clock.dart';
import '../app/config.dart';
import '../app/theme.dart';
import '../data/models.dart';
import '../home/schedule.dart';
import '../screens/songs_screen.dart';
import '../screens/gallery_screen.dart';
import '../widgets/common.dart';
import '../widgets/bethel_app_bar.dart';
import 'event_banner.dart';
import 'event_poster.dart';
import '../app/log.dart';
import 'rsvp_card.dart';

const _short = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// An event's page (wireframe 11c): poster, dates, theme, speaker, Add to calendar /
/// Directions / Share, its song book, each session (live one marked), and reminders.
class EventScreen extends StatefulWidget {
  const EventScreen({super.key, required this.event, this.live, this.onWatch});
  final ChurchEvent event;
  final LiveStream? live;
  final VoidCallback? onWatch;

  @override
  State<EventScreen> createState() => _EventScreenState();
}

class _EventScreenState extends State<EventScreen> {
  late final Future<Album?> _album = _findAlbum();

  /// A gallery album linked to this event ("Photos from these meetings").
  late final Future<GalleryAlbum?> _photos = widget.event.docId.isEmpty
      ? Future.value(null)
      : AppScope.read(context).repo.galleryAlbums().then((l) => l.where((a) => a.eventId == widget.event.docId).firstOrNull, onError: (_) => null);

  Future<Album?> _findAlbum() async {
    final id = widget.event.albumId;
    if (id.isEmpty) return null;
    try {
      final repo = AppScope.read(context).repo;
      final album = (await repo.albums()).where((a) => a.docId == id).firstOrNull;
      if (album == null) return null;
      // Count the songs that actually open (a deleted song stays listed until it's put back or removed).
      final songs = await repo.songsForAlbum(album.id).catchError((_) => <Song>[]);
      return album.withSongCount(songs.length);
    } catch (err, st) {
      logQuietly('event_screen:50', err, st);
      return null;
    }
  }

  ChurchEvent get e => widget.event;

  String get _range {
    final a = e.firstDay, b = e.lastDay;
    final y = b.year;
    if (a == b) return '${_months[a.month - 1].toUpperCase()} ${a.day}, $y';
    return '${_months[a.month - 1].toUpperCase()} ${a.day} – ${_months[b.month - 1].toUpperCase()} ${b.day}, $y';
  }

  void _share() => SharePlus.instance.share(ShareParams(
        text: [
          '${e.title} · ${eventDates(e)}',
          if (speakerLine(e).isNotEmpty) speakerLine(e),
          '${AppConfig.churchName}, ${AppConfig.churchAddress}',
        ].join('\n'),
      ));

  void _calendar() {
    final first = e.sessions.isNotEmpty ? e.sessions.first.start : e.date;
    final details = [
      if (e.theme.isNotEmpty) 'Theme: ${e.theme}',
      if (speakerLine(e).isNotEmpty) speakerLine(e),
      for (final s in e.sessions) '${s.title}: ${_short[s.start.weekday - 1]} ${_months[s.start.month - 1]} ${s.start.day}, ${clockTime(s.start)}',
    ].join('\n');
    addToCalendar(context, title: e.title, start: first, hasTime: e.sessions.isNotEmpty, details: details);
  }

  @override
  Widget build(BuildContext context) {
    RouteTrail.name(context, widget.event.title);
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final state = AppScope.of(context);
    final now = appNow();
    final remind = state.eventReminders.contains(AppState.eventKey(e));
    final today = e.sessionOn(now);
    return Scaffold(
      body: CustomScrollView(slivers: [
        SliverAppBar(
          pinned: true,
          expandedHeight: MediaQuery.sizeOf(context).width * 9 / 16,
          backgroundColor: BethelColors.forestDeep,
          foregroundColor: Colors.white,
          flexibleSpace: FlexibleSpaceBar(
            background: Hero(tag: 'event-banner-${e.id}', child: e.banner.isEmpty && (e.image.isEmpty || e.onHome) ? EventPoster(event: e, dates: eventDates(e)) : BethelImage(e.banner.isNotEmpty ? e.banner : e.image)),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
          sliver: SliverList.list(children: [
            Text(_range, style: t.textTheme.labelSmall?.copyWith(color: tk.brassText, letterSpacing: 1.6, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(e.title, style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 32, height: 1.15)),
            if (e.theme.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text.rich(TextSpan(children: [
                const TextSpan(text: 'Theme: '),
                TextSpan(text: e.theme, style: const TextStyle(fontStyle: FontStyle.italic)),
              ]), style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
            ],
            if (e.description.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(e.description, style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
            ],
            if (e.speakers.isNotEmpty) ...[
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: tk.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: tk.hairline)),
                child: Row(children: [
                  CircleAvatar(
                    radius: 26,
                    backgroundColor: BethelColors.brassSoft,
                    child: Text(_initials(e.speakers.first), style: const TextStyle(fontWeight: FontWeight.w600, color: BethelColors.forest)),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text((e.speakerTitle.isEmpty ? 'Speaker' : e.speakerTitle).toUpperCase(),
                          style: t.textTheme.labelSmall?.copyWith(color: tk.brassText, letterSpacing: 1.6, fontWeight: FontWeight.w700)),
                      Text(e.speakers.join(', '), style: t.textTheme.titleMedium),
                    ]),
                  ),
                ]),
              ),
            ],
            const SizedBox(height: 14),
            Row(children: [
              _Action(icon: Icons.calendar_month_outlined, label: 'Add to calendar', onTap: _calendar),
              const SizedBox(width: 10),
              _Action(icon: Icons.place_outlined, label: 'Directions', onTap: () => openLink(context, AppConfig.mapsUrl)),
              const SizedBox(width: 10),
              _Action(icon: Icons.ios_share_rounded, label: 'Share', onTap: _share),
            ]),
            if (e.rsvp && ChurchSettings.current.featureOn('rsvp') && !e.lastDay.isBefore(DateTime(now.year, now.month, now.day))) ...[
              const SizedBox(height: 20),
              RsvpCard(event: e),
            ],
            FutureBuilder<Album?>(
              future: _album,
              builder: (context, snap) {
                final album = snap.data;
                if (album == null) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: _SongsCard(
                    album: album,
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => AlbumScreen(album: album))),
                  ),
                );
              },
            ),
            FutureBuilder<GalleryAlbum?>(
              future: _photos,
              builder: (context, snap) {
                final g = snap.data;
                if (g == null) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Material(
                    color: tk.card,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: tk.hairline)),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => GalleryAlbumScreen(album: g))),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(children: [
                          BethelImage(g.cover, width: 56, height: 56, radius: 12),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('Photos from these meetings', style: t.textTheme.titleSmall),
                              Text('${g.photoCount} photos', style: t.textTheme.bodySmall),
                            ]),
                          ),
                          const Icon(Icons.chevron_right_rounded),
                        ]),
                      ),
                    ),
                  ),
                );
              },
            ),
            if (e.sessions.isNotEmpty) ...[
              const SizedBox(height: 24),
              Text('Schedule', style: t.textTheme.labelLarge?.copyWith(color: t.colorScheme.onSurfaceVariant)),
              const SizedBox(height: 4),
              for (final s in e.sessions) _SessionRow(session: s, now: now, live: widget.live != null && identical(s, today), onWatch: widget.onWatch),
            ],
            const SizedBox(height: 20),
            Material(
              color: tk.card,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: tk.hairline)),
              clipBehavior: Clip.antiAlias,
              child: SwitchListTile(
                contentPadding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                title: Text(e.sessions.isEmpty ? 'Remind me' : 'Remind me before each session', style: t.textTheme.titleSmall),
                subtitle: const Text('30 minutes before'),
                value: remind,
                onChanged: (v) => state.setEventReminder(e, v),
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  static String _initials(String name) {
    final parts = name.replaceAll(RegExp(r'^(Bro|Sis|Rev|Pastor|Dr)\.?\s+', caseSensitive: false), '').split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    return parts.take(2).map((p) => p[0].toUpperCase()).join();
  }
}

class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    return Expanded(
      child: Material(
        color: tk.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: tk.hairline)),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: SizedBox(
            height: 68,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, color: t.colorScheme.primary),
              const SizedBox(height: 4),
              Text(label, style: t.textTheme.labelMedium, textAlign: TextAlign.center),
            ]),
          ),
        ),
      ),
    );
  }
}

class _SongsCard extends StatelessWidget {
  const _SongsCard({required this.album, required this.onTap});
  final Album album;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF6B4E32),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(color: const Color(0x24F5F2EB), borderRadius: BorderRadius.circular(14)),
              child: const Icon(Icons.library_music_outlined, color: BethelColors.brassLight),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('SING ALONG',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.6, color: BethelColors.brassLight)),
                const Text('Songs for these meetings',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: BethelColors.ivory)),
                Text([album.title, if (album.songCount > 0) '${album.songCount} songs'].join(' · '),
                    style: const TextStyle(fontSize: 13, color: Color(0xCCF5F2EB))),
              ]),
            ),
            const Icon(Icons.chevron_right_rounded, color: BethelColors.ivory),
          ]),
        ),
      ),
    );
  }
}

class _SessionRow extends StatelessWidget {
  const _SessionRow({required this.session, required this.now, required this.live, this.onWatch});
  final EventSession session;
  final DateTime now;
  final bool live;
  final VoidCallback? onWatch;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final s = session.start;
    final past = s.add(const Duration(hours: 3)).isBefore(now);
    return Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tk.hairline))),
      child: Row(children: [
        SizedBox(
          width: 48,
          child: Column(children: [
            Text(_short[s.weekday - 1], style: t.textTheme.labelSmall?.copyWith(color: tk.brassText, letterSpacing: 1.4, fontWeight: FontWeight.w700)),
            Text('${s.day}', style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 24, height: 1)),
          ]),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(session.title, style: t.textTheme.titleSmall?.copyWith(color: past ? t.colorScheme.onSurfaceVariant : null)),
            Text('${clockTime(s)} · at Bethel and on YouTube', style: t.textTheme.bodySmall),
          ]),
        ),
        if (live)
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFC8333A), foregroundColor: Colors.white, minimumSize: const Size(0, 36)),
            onPressed: onWatch,
            child: const Text('● Live · Watch'),
          )
        else if (past)
          TextButton(
            onPressed: () {
              // Replays live in Watch.
              AppScope.read(context).openRoute.value = 'watch';
              Navigator.of(context).popUntil((r) => r.isFirst);
            },
            child: const Text('Watch replay'),
          ),
      ]),
    );
  }
}
