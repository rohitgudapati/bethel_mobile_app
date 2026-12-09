import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/calendar.dart';
import '../app/clock.dart';
import '../app/config.dart';
import '../app/theme.dart';
import '../bible/bible_text.dart';
import '../data/models.dart';
import '../home/meetings.dart';
import '../home/schedule.dart';
import '../notifications/notification_service.dart';
import '../widgets/common.dart';
import 'home_screen.dart' show shareVerse;
import 'video_screen.dart' show playVideo;
import '../widgets/bethel_app_bar.dart';
import '../app/log.dart';

IconData serviceIcon(IconDataRef ref) => switch (ref) {
      IconDataRef.prayer => Icons.volunteer_activism_rounded,
      IconDataRef.worship => Icons.church_rounded,
      IconDataRef.bible => Icons.menu_book_rounded,
      IconDataRef.family => Icons.family_restroom_rounded,
      IconDataRef.fasting => Icons.self_improvement_rounded,
    };

// ------------------------------------------------------------------ services

/// Compact card for the Home "Services" row.
class ServiceChipCard extends StatelessWidget {
  const ServiceChipCard({super.key, required this.service});
  final ChurchService service;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return SizedBox(
      width: 168,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () =>
              Navigator.push(context, MaterialPageRoute(builder: (_) => ServiceDetailScreen(service: service))),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: t.brightness == Brightness.dark ? t.colorScheme.surfaceContainer : BethelColors.brassSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(serviceIcon(service.icon), size: 20, color: t.colorScheme.primary),
              ),
              const Spacer(),
              Text(service.name,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(service.schedule,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: t.colorScheme.onSurfaceVariant)),
            ]),
          ),
        ),
      ),
    );
  }
}

class ServicesScreen extends StatelessWidget {
  const ServicesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Services')),
      body: AsyncView<List<ChurchService>>(
        load: state.repo.services,
        builder: (context, list) => list.isEmpty
            ? const BethelEmptyState(
                icon: Icons.church_outlined, title: 'No services listed', message: 'Service times appear here once they’re added')
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
                itemCount: list.length,
                itemBuilder: (_, i) {
                  final s = list[i];
                  return HairlineRow(
                    leading: const RowIcon(Icons.church_outlined),
                    title: s.name,
                    subtitle: s.schedule.isEmpty ? null : s.schedule,
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ServiceDetailScreen(service: s))),
                  );
                },
              ),
      ),
    );
  }
}

/// A service's page (Version 6), opened from "This week" or More › Services: photo header,
/// the next time with Remind me and Add to calendar, where it happens, about, and recent
/// recordings. It replaced the old "Request this service" form, which nobody received.
class ServiceDetailScreen extends StatefulWidget {
  const ServiceDetailScreen({super.key, required this.service});
  final ChurchService service;

  @override
  State<ServiceDetailScreen> createState() => _ServiceDetailScreenState();
}

class _ServiceDetailScreenState extends State<ServiceDetailScreen> {
  static const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  bool _reminded = false;

  ChurchService get _s => widget.service;

  /// Only the Sunday service is streamed and recorded on YouTube.
  bool get _streamed => !_s.isOnline && _s.name.toLowerCase().contains('sunday');

  late final Future<List<ChannelVideo>> _recordings =
      _streamed ? AppScope.read(context).repo.liveRecordings(limit: 3).catchError((_) => <ChannelVideo>[]) : Future.value(const <ChannelVideo>[]);

  Duration get _length => _s.isOnline ? const Duration(hours: 1, minutes: 30) : const Duration(hours: 2);

  /// The other services and events, so "Next" skips a day another meeting takes (the first
  /// Friday's All Night Prayer replaces the Church Prayer Meeting). The phone's copy answers first.
  List<ChurchService>? _services;
  List<ChurchEvent>? _events;

  @override
  void initState() {
    super.initState();
    final repo = AppScope.read(context).repo;
    for (final r in [if (repo.phoneCopy != null) repo.phoneCopy!, repo]) {
      Future.wait([r.services(), r.events()]).then((v) {
        if (!mounted) return;
        setState(() {
          _services = v[0] as List<ChurchService>;
          _events = v[1] as List<ChurchEvent>;
        });
      }, onError: (Object _) {});
    }
  }

  /// Replaced on the next date by: e.g. All Night Prayer on the first Friday (shown under Next).
  NextMeeting? _replacedBy(DateTime now) {
    final plain = nextOccurrence(_s.schedule, now, grace: Duration.zero);
    if (plain == null || _services == null || _events == null) return null;
    return replacementOn(_s, plain.start, _services!, _events!);
  }

  Future<void> _remind(Occurrence o) async {
    final state = AppScope.read(context);
    final lead = _s.isOnline ? const Duration(minutes: 10) : const Duration(minutes: 30);
    final when = o.hasTime ? o.start.subtract(lead) : DateTime(o.start.year, o.start.month, o.start.day, 9);
    await state.notifications.requestPermission();
    await state.notifications.replaceGroup('service-${_s.id}', [
      if (when.isAfter(appNow()))
        PlannedNotification(
          id: 4400 + _s.id % 100,
          when: when,
          title: o.hasTime ? '${_s.name} at ${clockTime(o.start)}' : '${_s.name} today',
          body: _s.isRemote ? (_s.canJoin ? 'Tap to ${_s.isPhone ? 'call in' : 'join on ${_s.platformName}'}' : _s.placeLabel) : AppConfig.churchName,
          route: 'home',
        ),
    ]);
    if (!mounted) return;
    setState(() => _reminded = true);
    showBethelToast(
      context,
      !o.hasTime ? 'We’ll remind you that morning' : (_s.isOnline ? 'We’ll remind you 10 minutes before' : 'We’ll remind you 30 minutes before'),
      icon: Icons.notifications_active_outlined,
    );
  }

  String _hoursLabel() {
    final m = _length.inMinutes;
    return m % 60 == 0 ? 'about ${m ~/ 60} hours' : 'about ${m / 60} hours';
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final now = appNow();
    final next = _services == null || _events == null
        ? nextOccurrence(_s.schedule, now, grace: Duration.zero)
        : nextOwnOccurrence(_s, now, _services!, _events!, grace: Duration.zero);
    final replaced = _replacedBy(now);
    final online = _s.isRemote;
    Widget row({required IconData icon, required String title, required String sub, String? action, VoidCallback? onTap}) => Material(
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
                    Text(sub, style: t.textTheme.bodySmall),
                  ]),
                ),
                if (action != null) Text(action, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: t.colorScheme.primary)),
              ]),
            ),
          ),
        );
    return Scaffold(
      body: FutureBuilder<List<ChannelVideo>>(
        future: _recordings,
        builder: (context, snap) {
          final videos = snap.data ?? const <ChannelVideo>[];
          final photo = videos.isNotEmpty ? videos.first.thumbnail : '';
          return ListView(padding: EdgeInsets.zero, children: [
            _ServiceHeader(service: _s, photo: photo),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 28, 20, 40),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (next != null) ...[
                  Text('Next', style: t.textTheme.bodySmall),
                  Text(
                    '${_weekdays[next.start.weekday - 1]}, ${_months[next.start.month - 1]} ${next.start.day}${next.hasTime ? ' · ${clockTime(next.start)}' : ''}',
                    style: TextStyle(fontFamily: BethelFonts.display, fontSize: 22, height: 1.25, color: t.colorScheme.onSurface),
                  ),
                  Text(
                    [
                      () {
                        final c = countdown(next.start, now);
                        return c.isEmpty ? c : c[0].toUpperCase() + c.substring(1);
                      }(),
                      if (next.hasTime) _hoursLabel(),
                    ].join(' · '),
                    style: t.textTheme.bodySmall,
                  ),
                  if (replaced != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      '${_weekdays[replaced.when.start.weekday - 1]}, ${_months[replaced.when.start.month - 1]} ${replaced.when.start.day}: '
                      '${replaced.service.name} instead',
                      key: const ValueKey('service-replaced'),
                      style: t.textTheme.bodySmall?.copyWith(color: tk.brassText),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Row(children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _reminded ? null : () => _remind(next),
                        icon: Icon(_reminded ? Icons.notifications_active_outlined : Icons.notifications_none_rounded, size: 18),
                        label: FittedBox(fit: BoxFit.scaleDown, child: Text(_reminded ? 'Reminder on' : 'Remind me', maxLines: 1)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => addToCalendar(
                          context,
                          title: _s.name,
                          start: next.start,
                          hasTime: next.hasTime,
                          length: _length,
                          details: online ? _s.joinDetails : _s.description,
                          location: _s.isPhone ? 'Phone call' : (online ? _s.platformName : AppConfig.churchAddress),
                        ),
                        icon: const Icon(Icons.calendar_today_outlined, size: 18),
                        label: const FittedBox(fit: BoxFit.scaleDown, child: Text('Add to calendar', maxLines: 1)),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 28),
                ],
                DecoratedBox(
                  decoration: BoxDecoration(border: Border(top: BorderSide(color: tk.hairline))),
                  child: Column(children: [
                    if (_s.isPhone)
                      row(
                        icon: Icons.call_outlined,
                        title: 'By phone',
                        sub: _s.phone.isEmpty ? 'The leader will call you' : '${_s.phone}${_s.pin.isEmpty ? '' : ' · code ${_s.pin}'}',
                        action: _s.canJoin ? 'Call' : null,
                        onTap: _s.canJoin ? () => openLink(context, _s.joinTarget) : null,
                      ),
                    if (_s.isOnline)
                      row(
                        icon: Icons.videocam_outlined,
                        title: _s.platform == 'other' ? 'Online' : 'On ${_s.platformName}',
                        sub: _s.canJoin
                            ? [
                                if (_s.meetingId.isNotEmpty) 'Meeting ID ${_s.meetingId}',
                                if (_s.passcode.isNotEmpty) 'Passcode ${_s.passcode}',
                                if (_s.meetingId.isEmpty && _s.passcode.isEmpty) 'Opens ${_s.platform == 'other' ? 'the meeting' : _s.platformName}',
                              ].join(' · ')
                            : 'Link coming soon',
                        action: _s.canJoin ? 'Join' : null,
                        onTap: _s.canJoin ? () => openLink(context, _s.joinTarget) : null,
                      ),
                    if (!_s.isRemote || _s.where == 'both')
                      row(
                        icon: Icons.place_outlined,
                        title: 'At church',
                        sub: AppConfig.churchAddress.replaceAll(', IL 60540', ''),
                        action: 'Directions',
                        onTap: () => openLink(context, AppConfig.mapsUrl),
                      ),
                    if (_streamed) ...[
                      row(
                        icon: Icons.live_tv_outlined,
                        title: 'Live on YouTube',
                        sub: 'Watch from home when we go live',
                        action: 'Watch',
                        onTap: () => openLink(context, AppConfig.youtubeLiveUrl),
                      ),
                      row(icon: Icons.child_care_outlined, title: 'Sunday School', sub: 'Children’s classes at the same time'),
                    ],
                    // No Give row here: the church never asks anyone to give. Giving lives only in More.
                  ]),
                ),
                if (_s.description.isNotEmpty) ...[
                  const SizedBox(height: 28),
                  const V6SectionTitle('About'),
                  const SizedBox(height: 8),
                  Text(_s.description, style: t.textTheme.bodyMedium?.copyWith(height: 1.65)),
                ],
                if (online && _s.canJoin) ...[
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: () => openLink(context, _s.joinTarget),
                    icon: Icon(_s.isPhone ? Icons.call_outlined : Icons.videocam_outlined, size: 20),
                    label: Text(_s.joinLabel),
                  ),
                  if (!_s.isPhone) ...[
                    const SizedBox(height: 6),
                    Text('The meeting opens 30 minutes before it starts.', textAlign: TextAlign.center, style: t.textTheme.bodySmall),
                  ],
                ],
                if (videos.isNotEmpty) ...[
                  const SizedBox(height: 28),
                  const V6SectionTitle('Recent services'),
                  const SizedBox(height: 10),
                  for (final v in videos)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Pressable(
                        semanticLabel: v.title,
                        onTap: () => playVideo(context,
                            youtubeId: v.embeddable ? v.id : null,
                            url: 'https://www.youtube.com/watch?v=${v.id}',
                            title: v.title,
                            subtitle: v.preacher),
                        child: Row(children: [
                          BethelImage(v.thumbnail, width: 132, height: 74, radius: 12),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(v.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                              Text(
                                ['${_months[v.published.month - 1]} ${v.published.day}', if (v.preacher.isNotEmpty) v.preacher].join(' · '),
                                style: t.textTheme.bodySmall,
                              ),
                            ]),
                          ),
                        ]),
                      ),
                    ),
                ],
              ]),
            ),
          ]);
        },
      ),
    );
  }
}

/// Photo header with the schedule and title. Uses the latest YouTube thumbnail until the
/// church has its own photos; with no photo it is a flat forest block.
class _ServiceHeader extends StatelessWidget {
  const _ServiceHeader({required this.service, required this.photo});
  final ChurchService service;
  final String photo;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final hasPhoto = photo.isNotEmpty;
    return SizedBox(
      height: hasPhoto ? 360 : 240 + top,
      child: Stack(fit: StackFit.expand, children: [
        Container(color: hasPhoto ? const Color(0xFF2A2F2D) : BethelColors.forest),
        if (hasPhoto) ...[
          BethelImage(photo, alignment: const Alignment(0, -0.4)),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, 0.3, 1],
                colors: [Color(0x40000000), Color(0x00000000), Color(0xBF000000)],
              ),
            ),
          ),
        ],
        Positioned(
          left: 12,
          top: top + 6,
          child: Material(
            color: const Color(0x59000000),
            shape: const CircleBorder(),
            child: IconButton(
              tooltip: 'Back',
              onPressed: () => Navigator.maybePop(context),
              icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
            ),
          ),
        ),
        Positioned(
          left: 20,
          right: 20,
          bottom: 22,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (service.schedule.isNotEmpty)
              Text(service.schedule, style: const TextStyle(fontSize: 13, color: BethelColors.brassLight)),
            Text(service.name,
                style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 34, height: 1.12, color: Colors.white)),
          ]),
        ),
      ]),
    );
  }
}

// ------------------------------------------------------------------ verses

class VerseArchiveScreen extends StatelessWidget {
  const VerseArchiveScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Verse of the day')),
      body: AsyncView<List<DailyVerse>>(
        load: () => _loadVerses(state),
        builder: (context, verses) => verses.isEmpty
            ? const BethelEmptyState(
                icon: Icons.menu_book_outlined,
                title: 'No past verses yet',
                message: 'Each day’s verse is saved here after the day ends',
              )
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
                itemCount: verses.length,
                itemBuilder: (_, i) => _VerseRow(verse: verses[i], today: DateUtils.isSameDay(verses[i].date, DateTime.now())),
              ),
      ),
    );
  }

  /// Today's verse first (the one on Home), then past days. Either source failing still shows the other.
  static Future<List<DailyVerse>> _loadVerses(AppState state) async {
    DailyVerse? today;
    var past = <DailyVerse>[];
    try {
      today = await state.repo.todayVerse();
    } catch (err, st) {
      logQuietly('church_screens:457', err, st);
    }
    try {
      past = await state.repo.verseArchive();
    } catch (err, st) {
      logQuietly('church_screens:460', err, st);
      if (today == null) rethrow;
    }
    final hasToday = today != null && past.any((v) => DateUtils.isSameDay(v.date, today!.date));
    return [if (today != null && !hasToday) today, ...past];
  }
}

/// One past verse: its picture, the day and reference, the words, and a share button.
class _VerseRow extends StatelessWidget {
  const _VerseRow({required this.verse, required this.today});
  final DailyVerse verse;
  final bool today;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final day = today ? 'Today' : fmtShort(verse.date);
    final ref = verse.reference ?? '';
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tk.hairline))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if ((verse.image ?? '').isNotEmpty)
          BethelImage(verse.image!, width: 88, height: 88, radius: 12)
        else
          Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(color: BethelColors.forest, borderRadius: BorderRadius.circular(12)),
            child: const Icon(Icons.format_quote_rounded, color: BethelColors.brassLight, size: 32),
          ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(ref.isEmpty ? day : '$day · $ref', style: t.textTheme.bodySmall),
            // The list stores references only: the words come from the bundled KJV.
            FutureBuilder<String?>(
              future: (verse.text ?? '').trim().isNotEmpty
                  ? Future.value(verse.text!.trim())
                  : (parseBibleRef(ref) == null ? Future.value(null) : biblePassage(BibleVersion.kjv, parseBibleRef(ref)!).catchError((_) => null)),
              builder: (context, snap) => (snap.data ?? '').isEmpty
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(snap.data!,
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w400, height: 1.4)),
                    ),
            ),
          ]),
        ),
        IconButton(
          tooltip: 'Share verse',
          onPressed: () async {
            var text = verse.text;
            final r = parseBibleRef(ref);
            if ((text ?? '').trim().isEmpty && r != null) text = await biblePassage(BibleVersion.kjv, r);
            if (context.mounted) await shareVerse(context, verse, text: text);
          },
          icon: Icon(Icons.ios_share_rounded, size: 20, color: t.colorScheme.onSurfaceVariant),
        ),
      ]),
    );
  }
}

// ------------------------------------------------------------------ address

class ChurchAddressCard extends StatelessWidget {
  const ChurchAddressCard({super.key, required this.info});
  final ChurchInfo info;

  String get _mapUrl =>
      'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent('${info.name}, ${info.address}')}';

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Material(
        color: BethelColors.forest,
        child: InkWell(
          onTap: () => openLink(context, _mapUrl),
          child: Stack(children: [
            const Positioned.fill(child: Opacity(opacity: 0.25, child: BethelImage('assets/map.jpeg'))),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Row(children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                  child: const Icon(Icons.place_rounded, color: BethelColors.rose),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Visit us',
                        style: TextStyle(color: BethelColors.brassSoft, fontSize: 12.5, fontWeight: FontWeight.w600)),
                    Text(info.address,
                        style: const TextStyle(
                            color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600, height: 1.3)),
                    Text(info.country, style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 12.5)),
                  ]),
                ),
                const SizedBox(width: 8),
                const Text('View on map',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ ministries

/// Full-bleed photo with a round back button, for a ministry or an elder.
class _PhotoPage extends StatelessWidget {
  const _PhotoPage({required this.image, required this.height, required this.children});
  final String image;
  final double height;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListView(padding: EdgeInsets.zero, children: [
        SizedBox(
          height: height,
          child: Stack(fit: StackFit.expand, children: [
            BethelImage(image),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0, 0.3],
                  colors: [Color(0x59000000), Color(0x00000000)],
                ),
              ),
            ),
            Positioned(
              left: 12,
              top: MediaQuery.paddingOf(context).top + 8,
              child: Semantics(
                button: true,
                label: 'Back',
                child: Material(
                  color: const Color(0xD9FFFFFF),
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => Navigator.maybePop(context),
                    child: const SizedBox(
                        width: 44, height: 44, child: Icon(Icons.arrow_back_rounded, color: BethelColors.ink)),
                  ),
                ),
              ),
            ),
          ]),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(20, 24, 20, 32 + MediaQuery.paddingOf(context).bottom),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        ),
      ]),
    );
  }
}

class MinistryDetailScreen extends StatelessWidget {
  const MinistryDetailScreen({super.key, required this.ministry});
  final Ministry ministry;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final subject = Uri.encodeComponent('Interest in ${ministry.name}');
    return _PhotoPage(image: ministry.image, height: 300, children: [
      if (ministry.meets.isNotEmpty) Text(ministry.meets, style: t.textTheme.bodySmall),
      const SizedBox(height: 4),
      Text(ministry.name, style: t.textTheme.headlineMedium),
      const SizedBox(height: 20),
      Text(ministry.info, style: t.textTheme.bodyLarge?.copyWith(height: 1.6)),
      const SizedBox(height: 24),
      // Opens an email to the church office, so the interest actually reaches someone.
      FilledButton(
        onPressed: () => openLink(context, 'mailto:info@bethelph.com?subject=$subject'),
        child: const Text('I’d like to get involved'),
      ),
    ]);
  }
}

/// The elders in a row: photo, name, role. Tapping one opens their page.
class EldersRow extends StatelessWidget {
  const EldersRow({super.key, required this.elders, this.padding = EdgeInsets.zero});
  final List<Elder> elders;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: padding,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (var i = 0; i < elders.length; i++) ...[
          if (i > 0) const SizedBox(width: 12),
          Expanded(
            child: Pressable(
              semanticLabel: '${elders[i].name}, ${elders[i].role}',
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ElderScreen(elder: elders[i]))),
              child: Row(children: [
                ClipOval(child: BethelImage(elders[i].image, width: 48, height: 48)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(elders[i].name, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.textTheme.titleSmall?.copyWith(height: 1.3)),
                    Text(elders[i].role, style: t.textTheme.bodySmall),
                  ]),
                ),
              ]),
            ),
          ),
        ],
      ]),
    );
  }
}

class EldersScreen extends StatelessWidget {
  const EldersScreen({super.key, required this.intro});
  final String intro;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final t = Theme.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Our elders')),
      body: AsyncView<List<Elder>>(
        load: state.repo.elders,
        builder: (context, list) => ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 32), children: [
          Text(intro, style: t.textTheme.bodyLarge?.copyWith(height: 1.6)),
          const SizedBox(height: 12),
          for (final e in list)
            HairlineRow(
              leading: ClipOval(child: BethelImage(e.image, width: 44, height: 44)),
              title: e.name,
              subtitle: e.role,
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ElderScreen(elder: e))),
            ),
        ]),
      ),
    );
  }
}

class ElderScreen extends StatelessWidget {
  const ElderScreen({super.key, required this.elder});
  final Elder elder;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tel = elder.phone.replaceAll(RegExp(r'[^0-9+]'), '');
    return _PhotoPage(image: elder.image, height: 340, children: [
      Text(elder.role, style: t.textTheme.bodySmall),
      const SizedBox(height: 4),
      Text(elder.name, style: t.textTheme.headlineMedium),
      const SizedBox(height: 20),
      Text(elder.bio, style: t.textTheme.bodyLarge?.copyWith(height: 1.6)),
      const SizedBox(height: 24),
      Row(children: [
        if (tel.isNotEmpty) ...[
          Expanded(
            child: FilledButton.icon(
              onPressed: () => openLink(context, 'tel:$tel'),
              icon: const Icon(Icons.call_outlined, size: 18),
              label: const Text('Call'),
            ),
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => openLink(context, 'mailto:info@bethelph.com?subject=${Uri.encodeComponent('For ${elder.name}')}'),
            icon: const Icon(Icons.mail_outline_rounded, size: 18),
            label: const Text('Email'),
          ),
        ),
      ]),
    ]);
  }
}
