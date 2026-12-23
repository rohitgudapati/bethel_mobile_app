import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../app/app_state.dart';
import '../widgets/profile_photo.dart';
import '../app/calendar.dart';
import '../app/clock.dart';
import '../app/config.dart';
import '../app/theme.dart';
import '../data/models.dart';
import '../notifications/notification_service.dart';
import '../screens/events_screen.dart';
import '../screens/reading_plan_screen.dart' show longDate;
import '../screens/shell.dart';
import '../widgets/common.dart';
import 'home_sections.dart';
import 'schedule.dart';
import 'trivia.dart' show LeaderboardScreen;

/// Version 6 · Premium building blocks for Home: flat warm colour blocks, one type scale,
/// one button pair (filled + outlined, 48 px, 14 px radius), small line icons, no icon boxes.

const _ivoryMuted = Color(0xC7F5F2EB); // ivory at 78%, secondary text on dark blocks
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _shortDays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// Primary button on a dark block: ivory fill, forest text.
class _IvoryButton extends StatelessWidget {
  const _IvoryButton({required this.label, required this.onPressed, this.icon});
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final style = FilledButton.styleFrom(
      backgroundColor: BethelColors.ivory,
      foregroundColor: BethelColors.forest,
      disabledBackgroundColor: BethelColors.ivory.withValues(alpha: 0.7),
      disabledForegroundColor: BethelColors.forest,
      minimumSize: const Size(0, 48),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
    );
    return icon == null
        ? FilledButton(style: style, onPressed: onPressed, child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1)))
        : FilledButton.icon(style: style, onPressed: onPressed, icon: Icon(icon, size: 18), label: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1)));
  }
}

/// Secondary button on a dark block: ivory outline.
class _IvoryOutlineButton extends StatelessWidget {
  const _IvoryOutlineButton({required this.label, required this.onPressed, this.icon});
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final style = OutlinedButton.styleFrom(
      foregroundColor: BethelColors.ivory,
      side: const BorderSide(color: Color(0x73F5F2EB), width: 1.5),
      minimumSize: const Size(0, 48),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
    );
    return icon == null
        ? OutlinedButton(style: style, onPressed: onPressed, child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1)))
        : OutlinedButton.icon(style: style, onPressed: onPressed, icon: Icon(icon, size: 18), label: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1)));
  }
}

/// Fades the top card in once, when Home first shows it.
class FadeInOnce extends StatefulWidget {
  const FadeInOnce({super.key, required this.child});
  final Widget child;

  @override
  State<FadeInOnce> createState() => _FadeInOnceState();
}

class _FadeInOnceState extends State<FadeInOnce> {
  static bool _shown = false;
  late double _opacity = _shown ? 1 : 0;

  @override
  void initState() {
    super.initState();
    if (!_shown) {
      _shown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _opacity = 1);
      });
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
        opacity: _opacity,
        duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 400),
        curve: Curves.easeOut,
        child: widget.child,
      );
}

/// The rounded forest top card for the next service: "TOMORROW · 7:30 PM", the name, and
/// Remind me + Add to calendar. For an online meeting it says when the Zoom button goes live.
class TopServiceCard extends StatefulWidget {
  const TopServiceCard({super.key, required this.service, required this.when});
  final ChurchService service;
  final Occurrence when;

  @override
  State<TopServiceCard> createState() => _TopServiceCardState();
}

class _TopServiceCardState extends State<TopServiceCard> {
  Timer? _tick;
  bool _reminded = false;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  ChurchService get _s => widget.service;

  /// Joined from the app (online or by phone), not at the church.
  bool get _online => _s.isRemote;

  Future<void> _remind() async {
    final state = AppScope.read(context);
    final w = widget.when;
    final start = w.start;
    final lead = _online ? const Duration(minutes: 10) : const Duration(minutes: 30);
    var when = w.hasTime ? start.subtract(lead) : DateTime(start.year, start.month, start.day, 9);
    var message = w.hasTime
        ? (_online ? 'We’ll remind you 10 minutes before' : 'We’ll remind you 30 minutes before')
        : 'We’ll remind you that morning';
    if (!when.isAfter(appNow())) {
      when = start;
      message = 'We’ll remind you when it starts';
    }
    await state.notifications.requestPermission();
    await state.notifications.replaceGroup('nextup', [
      if (when.isAfter(appNow()))
        PlannedNotification(
          id: 4100,
          when: when,
          title: w.hasTime ? '${widget.service.name} at ${clockTime(start)}' : '${widget.service.name} today',
          body: _online ? (_s.canJoin ? 'Tap to ${_s.isPhone ? 'call in' : 'join'}' : _s.placeLabel) : AppConfig.churchName,
          route: 'home',
        ),
    ]);
    if (!mounted) return;
    setState(() => _reminded = true);
    showBethelToast(context, message, icon: Icons.notifications_active_outlined);
  }

  void _calendar() => addToCalendar(
        context,
        title: widget.service.name,
        start: widget.when.start,
        hasTime: widget.when.hasTime,
        length: _online ? const Duration(hours: 1, minutes: 30) : const Duration(hours: 2),
        details: _online ? _s.joinDetails : widget.service.description,
        location: _s.isPhone ? 'Phone call' : (_online ? _s.platformName : AppConfig.churchAddress),
      );

  @override
  Widget build(BuildContext context) {
    final now = appNow();
    final w = widget.when;
    final happening = w.hasTime && !w.start.isAfter(now);
    final soon = w.hasTime && !happening && w.start.difference(now).inMinutes <= 60;
    final label = happening
        ? 'HAPPENING NOW'
        : soon
            ? 'STARTING SOON · ${countdown(w.start, now).toUpperCase()}'
            : [dayLabel(w.start, now, hasTime: w.hasTime).toUpperCase(), if (w.hasTime) clockTime(w.start)].join(' · ');
    final title = _online && !_s.isPhone && _s.platform != 'other' ? '${widget.service.name} on ${_s.platformName}' : widget.service.name;
    final sub = _online
        ? (_s.canJoin ? 'The ${_s.isPhone ? 'call' : 'join'} button goes live 30 minutes before' : (_s.isPhone ? 'By phone' : 'Online · link shared before it starts'))
        : happening
            ? 'Live on YouTube'
            : (w.hasTime ? 'At ${AppConfig.churchName}' : widget.service.schedule);
    return FadeInOnce(
      child: Container(
        padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
        decoration: BoxDecoration(color: BethelColors.forest, borderRadius: BorderRadius.circular(24)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(label,
              style: const TextStyle(fontSize: 12, letterSpacing: 1.2, fontWeight: FontWeight.w600, color: BethelColors.brassLight)),
          const SizedBox(height: 18),
          Text(title,
              style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 28, height: 1.18, color: BethelColors.ivory)),
          const SizedBox(height: 6),
          Text(sub, style: const TextStyle(fontSize: 15, color: _ivoryMuted)),
          const SizedBox(height: 18),
          Row(children: [
            Expanded(
              child: happening
                  ? _IvoryButton(
                      label: _online ? (_s.canJoin ? _s.joinLabel : 'Link shared before it starts') : 'Watch',
                      icon: _s.isPhone ? Icons.call_outlined : (_online ? Icons.videocam_outlined : Icons.play_arrow_rounded),
                      onPressed: _online && !_s.canJoin ? null : () => _online ? openLink(context, _s.joinTarget) : AppShell.goToTab(context, AppShell.watch),
                    )
                  : _IvoryButton(
                      label: _reminded ? 'Reminder on' : 'Remind me',
                      icon: _reminded ? Icons.notifications_active_outlined : Icons.notifications_none_rounded,
                      onPressed: _reminded ? null : _remind,
                    ),
            ),
            const SizedBox(width: 10),
            Expanded(child: _IvoryOutlineButton(label: 'Add to calendar', icon: Icons.calendar_today_outlined, onPressed: _calendar)),
          ]),
        ]),
      ),
    );
  }
}

/// Sunday while the service streams: a rounded photo card with the LIVE badge and a play button.
class LiveVideoCard extends StatelessWidget {
  const LiveVideoCard({super.key, required this.stream, required this.onTap, this.startedAt});
  final LiveStream stream;
  final VoidCallback onTap;
  final DateTime? startedAt;

  @override
  Widget build(BuildContext context) {
    final image = stream.image.isNotEmpty
        ? stream.image
        : (stream.youtubeId != null ? 'https://i.ytimg.com/vi/${stream.youtubeId}/hqdefault_live.jpg' : '');
    return FadeInOnce(
      child: Pressable(
        semanticLabel: 'Watch ${stream.title} live',
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: SizedBox(
            height: 320,
            child: Stack(fit: StackFit.expand, children: [
              Container(color: const Color(0xFF2A2F2D)),
              if (image.isNotEmpty) BethelImage(image, alignment: const Alignment(0, -0.4)),
              // The only gradient in the design: a dark fade so the title stays readable.
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.35, 1],
                    colors: [Color(0x00000000), Color(0xC7000000)],
                  ),
                ),
              ),
              const Positioned(left: 20, top: 18, child: LiveBadge()),
              Positioned(
                left: 20,
                right: 20,
                bottom: 22,
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(stream.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 28, height: 1.18, color: Colors.white)),
                      const SizedBox(height: 4),
                      Text(startedAt != null ? 'Started ${clockTime(startedAt!)} · Live on YouTube' : 'Live on YouTube',
                          style: const TextStyle(fontSize: 13, color: Color(0xD9FFFFFF))),
                    ]),
                  ),
                  const SizedBox(width: 14),
                  Container(
                    width: 56,
                    height: 56,
                    decoration: const BoxDecoration(color: BethelColors.ivory, shape: BoxShape.circle),
                    child: const Icon(Icons.play_arrow_rounded, size: 30, color: BethelColors.forest),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Red LIVE badge with a pulsing dot.
class LiveBadge extends StatefulWidget {
  const LiveBadge({super.key});

  @override
  State<LiveBadge> createState() => _LiveBadgeState();
}

class _LiveBadgeState extends State<LiveBadge> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

  /// Widget tests wait for animations to finish, so the dot holds still there.
  static final bool _inTest = WidgetsBinding.instance.runtimeType.toString().contains('TestWidgetsFlutterBinding');

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context) || _inTest) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(color: BethelColors.liveRed, borderRadius: BorderRadius.circular(8)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        AnimatedBuilder(
          animation: _c,
          builder: (_, __) => Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: Colors.white.withValues(alpha: 0.35 * (1 - _c.value)), spreadRadius: 4 * _c.value)],
            ),
          ),
        ),
        const SizedBox(width: 7),
        const Text('LIVE', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1, color: Colors.white)),
      ]),
    );
  }
}

/// "This week at Bethel": tall tiles you swipe. Services are forest (with faint rings in the
/// corner), events brown with a big date. A pill marks today and Zoom meetings; the bottom
/// row has the time and a round arrow.
class WeekTiles extends StatelessWidget {
  const WeekTiles({super.key, required this.items});
  final List<WeekItem> items;

  static const _weekdays = ['MONDAY', 'TUESDAY', 'WEDNESDAY', 'THURSDAY', 'FRIDAY', 'SATURDAY', 'SUNDAY'];
  static const _caps = TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 2.4, color: BethelColors.brassLight);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final now = appNow();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      V6SectionTitle('This week at Bethel',
          action: 'Calendar', onAction: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const EventsScreen()))),
      const SizedBox(height: 10),
      if (items.isEmpty)
        Text('Nothing else on the calendar this week.', style: t.textTheme.bodyMedium)
      else
        SizedBox(
          height: 220,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (_, i) => _tile(context, items[i], now),
          ),
        ),
    ]);
  }

  Widget _tile(BuildContext context, WeekItem it, DateTime now) {
    final today = it.start.year == now.year && it.start.month == now.month && it.start.day == now.day;
    final event = it.isEvent;
    final pill = [if (it.isOn(now)) 'NOW' else if (today) 'TODAY', if (it.isOnline) it.tag.toUpperCase()].join(' · ');
    // Next week's on the same weekday as today: say so, so it isn't read as today.
    final nextWeek = !today && it.start.weekday == now.weekday && it.start.isAfter(now);
    final weekday = '${nextWeek ? 'NEXT ' : ''}${_weekdays[it.start.weekday - 1]}';
    final day = _weekdays[it.start.weekday - 1];
    final when = it.hasTime ? clockTime(it.start) : (event ? day[0] + day.substring(1).toLowerCase() : 'All day');
    Widget pillChip(String text) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
          decoration: BoxDecoration(color: BethelColors.brassLight, borderRadius: BorderRadius.circular(20)),
          child: Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: BethelColors.forest)),
        );
    return Pressable(
      semanticLabel: it.isOn(now)
          ? '${it.title}, happening now'
          : '${it.title}, ${today ? 'today' : dayLabel(it.start, now, hasTime: it.hasTime)}${it.hasTime ? ' at ${clockTime(it.start)}' : ''}',
      onTap: it.onTap,
      child: Container(
        width: 196,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: event ? BethelColors.brown : BethelColors.forest, borderRadius: BorderRadius.circular(24)),
        child: Stack(children: [
          if (!event) const Positioned(right: -40, top: -30, child: CustomPaint(size: Size(150, 150), painter: RingsPainter())),
          if (event)
            Positioned(
              right: 18,
              top: 16,
              child: ExcludeSemantics(
                child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(it.start.day.toString().padLeft(2, '0'),
                      style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 40, height: 1, color: BethelColors.brassLight)),
                  const SizedBox(height: 2),
                  Text(_months[it.start.month - 1].toUpperCase(), style: _caps),
                ]),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: ExcludeSemantics(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (pill.isNotEmpty) pillChip(pill) else if (event) const Text('UPCOMING', style: _caps),
                if (!event) ...[
                  if (pill.isNotEmpty) const SizedBox(height: 14),
                  Text(weekday, style: _caps),
                ],
                // The title takes the space that's left and sits on the divider; long names end in "…".
                Expanded(
                  child: Align(
                    alignment: Alignment.bottomLeft,
                    child: Text(it.title,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 22, height: 1.2, color: BethelColors.ivory)),
                  ),
                ),
                Container(height: 1, margin: const EdgeInsets.only(top: 14, bottom: 10), color: const Color(0x2EF5F2EB)),
                Row(children: [
                  if (it.hasTime) ...[
                    const Icon(Icons.schedule_rounded, size: 16, color: BethelColors.brassLight),
                    const SizedBox(width: 7),
                  ],
                  Expanded(
                    child: Text(when, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, color: BethelColors.ivory)),
                  ),
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(color: Color(event ? 0x29F5F2EB : 0x1FF5F2EB), shape: BoxShape.circle),
                    child: const Icon(Icons.arrow_forward_rounded, size: 18, color: BethelColors.ivory),
                  ),
                ]),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Faint concentric rings in the corner of a forest tile (Home's This week tiles, song books).
class RingsPainter extends CustomPainter {
  const RingsPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0x17F5F2EB);
    final c = Offset(size.width * 95 / 150, size.height * 55 / 150);
    for (final r in [34.0, 48.0, 62.0, 76.0]) {
      canvas.drawCircle(c, r * size.width / 150, p);
    }
  }

  @override
  bool shouldRepaint(RingsPainter old) => false;
}

/// The first event after this week's 7 days, for "Coming up". Regular services are left out.
ChurchEvent? comingUpEvent(List<ChurchService> services, List<ChurchEvent> events, DateTime now) {
  final names = services.map((s) => s.name.toLowerCase()).toSet();
  final from = DateTime(now.year, now.month, now.day + 7);
  final later = [
    for (final e in events)
      if (!names.contains(e.title.toLowerCase()) && !DateTime(e.date.year, e.date.month, e.date.day).isBefore(from)) e,
  ]..sort((a, b) => a.date.compareTo(b.date));
  return later.firstOrNull;
}

/// "Coming up": the next big event, with a date block and a bell.
class ComingUpCard extends StatefulWidget {
  const ComingUpCard({super.key, required this.event});
  final ChurchEvent event;

  @override
  State<ComingUpCard> createState() => _ComingUpCardState();
}

class _ComingUpCardState extends State<ComingUpCard> {
  bool _reminded = false;

  DateTime get _start => eventStart(widget.event);
  bool get _hasTime => _start != DateTime(widget.event.date.year, widget.event.date.month, widget.event.date.day);

  Future<void> _remind() async {
    final state = AppScope.read(context);
    final e = widget.event;
    final day = DateTime(e.date.year, e.date.month, e.date.day);
    final when = _hasTime ? _start.subtract(const Duration(hours: 2)) : day.add(const Duration(hours: 9));
    await state.notifications.requestPermission();
    await state.notifications.replaceGroup('comingup-${e.id}', [
      if (when.isAfter(appNow()))
        PlannedNotification(
          id: 4300 + e.id % 100,
          when: when,
          title: _hasTime ? '${e.title} at ${clockTime(_start)}' : '${e.title} today',
          body: AppConfig.churchName,
          route: 'home',
        ),
    ]);
    if (!mounted) return;
    setState(() => _reminded = true);
    showBethelToast(context, _hasTime ? 'We’ll remind you 2 hours before' : 'We’ll remind you that morning',
        icon: Icons.notifications_active_outlined);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final e = widget.event;
    final now = appNow();
    final days = DateTime(e.date.year, e.date.month, e.date.day).difference(DateTime(now.year, now.month, now.day)).inDays;
    final sub = [_shortDays[e.date.weekday - 1], if (_hasTime) clockTime(_start), 'in $days days'].join(' · ');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      V6SectionTitle('Coming up',
          action: 'All events', onAction: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const EventsScreen()))),
      const SizedBox(height: 10),
      Pressable(
        semanticLabel: '${e.title}, $sub',
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => EventDetailScreen(event: e))),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: tk.card, borderRadius: BorderRadius.circular(22), border: Border.all(color: tk.hairline)),
          child: Row(children: [
            Container(
              width: 64,
              padding: const EdgeInsets.only(right: 14),
              decoration: BoxDecoration(border: Border(right: BorderSide(color: tk.hairline))),
              child: Column(children: [
                Text(_months[e.date.month - 1].toUpperCase(),
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: tk.brassText)),
                Text('${e.date.day}',
                    style: TextStyle(fontFamily: BethelFonts.display, fontSize: 34, height: 1, color: t.colorScheme.onSurface)),
              ]),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(e.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                Text(sub, style: t.textTheme.bodySmall),
              ]),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 44,
              height: 44,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(44, 44),
                  side: BorderSide(color: tk.hairline, width: 1.5),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _reminded ? null : _remind,
                child: Icon(_reminded ? Icons.notifications_active_outlined : Icons.notifications_none_rounded,
                    size: 18, semanticLabel: _reminded ? 'Reminder on' : 'Remind me'),
              ),
            ),
          ]),
        ),
      ),
    ]);
  }
}

/// Reading plan: a progress ring, today's portion and the streak. With no plan, an invitation.
class PlanCard extends StatelessWidget {
  const PlanCard({super.key, required this.onOpen});
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final plan = state.plan;
    final now = appNow();
    String label;
    String title;
    String? accent;
    double progress;
    if (plan == null) {
      label = 'Reading plan';
      title = 'Read the whole Bible';
      accent = 'In 1, 3 or 6 months, or a year';
      progress = 0;
    } else {
      final day = plan.dayFor(now);
      final readings = plan.readingsFor(day);
      final streak = state.planProgress.streak(now);
      progress = (day.clamp(0, plan.days)) / plan.days;
      if (day < 1) {
        label = 'Reading plan';
        title = 'Starts ${longDate(plan.start)}';
        progress = 0;
      } else if (day > plan.days) {
        label = 'Reading plan';
        title = 'You finished your plan';
        progress = 1;
      } else {
        label = 'Reading plan · day $day of ${plan.days}';
        title = readings.isEmpty
            ? 'Rest day'
            : readings.length == 1
                ? readings.first.label
                : '${readings.first.label} – ${readings.last.label}';
      }
      accent = streak > 0 ? '$streak-day streak' : null;
    }
    final pct = (progress * 100).round();
    return Pressable(
      semanticLabel: '$label. $title',
      onTap: onOpen,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: tk.card, borderRadius: BorderRadius.circular(22), border: Border.all(color: tk.hairline)),
        child: Row(children: [
          SizedBox(
            width: 56,
            height: 56,
            child: Stack(alignment: Alignment.center, children: [
              SizedBox(
                width: 56,
                height: 56,
                child: CircularProgressIndicator(
                  value: progress,
                  strokeWidth: 5,
                  color: t.colorScheme.primary,
                  backgroundColor: tk.raised,
                ),
              ),
              plan == null
                  ? Icon(Icons.menu_book_outlined, size: 22, color: t.colorScheme.primary)
                  : Text('$pct%', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            ]),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: t.textTheme.bodySmall),
              Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
              if (accent != null) Text(accent, style: TextStyle(fontSize: 13, color: tk.brassText)),
            ]),
          ),
          Icon(Icons.chevron_right_rounded, size: 20, color: t.colorScheme.onSurfaceVariant),
        ]),
      ),
    );
  }
}

/// "From our YouTube": one wide thumbnail per playlist.
class YouTubeShelf extends StatelessWidget {
  const YouTubeShelf({super.key, required this.playlists, required this.onOpen, required this.onSeeAll});
  final List<VideoPlaylist> playlists;
  final ValueChanged<VideoPlaylist> onOpen;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      V6SectionTitle('From our YouTube', action: 'See all', onAction: onSeeAll),
      const SizedBox(height: 10),
      SizedBox(
        height: 153 + 10 + 26 * textScaleOf(context),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          itemCount: playlists.length,
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: (_, i) {
            final p = playlists[i];
            return Pressable(
              semanticLabel: '${p.title}, ${p.count} videos',
              onTap: () => onOpen(p),
              child: SizedBox(
                width: 272,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: SizedBox(
                      height: 153,
                      width: 272,
                      child: Stack(fit: StackFit.expand, children: [
                        Container(color: const Color(0xFF2A2F2D)),
                        BethelImage(p.thumbnail),
                        Positioned(
                          right: 10,
                          bottom: 10,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(color: const Color(0xA6000000), borderRadius: BorderRadius.circular(6)),
                            child: Text(p.count == 1 ? '1 video' : '${p.count} videos',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white)),
                          ),
                        ),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(p.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600, fontFamilyFallback: const [BethelFonts.telugu])),
                ]),
              ),
            );
          },
        ),
      ),
    ]);
  }
}

/// "Need prayer?" as one row between hairlines.
class NeedPrayerRow extends StatelessWidget {
  const NeedPrayerRow({super.key, required this.onTap});
  final VoidCallback onTap;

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
          decoration: BoxDecoration(border: Border.symmetric(horizontal: BorderSide(color: tk.hairline))),
          child: Row(children: [
            Icon(Icons.volunteer_activism_outlined, size: 22, color: t.colorScheme.primary),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Need prayer?', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w500)),
                Text('Send a request to the church', style: t.textTheme.bodySmall),
              ]),
            ),
            Icon(Icons.chevron_right_rounded, size: 18, color: t.colorScheme.onSurfaceVariant),
          ]),
        ),
      ),
    );
  }
}

/// "Follow us" at the bottom of Home: Facebook, Instagram, YouTube and the website,
/// as four round line icons in the church's green, each opening the page outside the app.
class FollowUsSection extends StatelessWidget {
  const FollowUsSection({super.key});

  // Simple one-colour line marks, drawn to match the app's other line icons.
  static const _instagram = '<svg viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8">'
      '<rect x="3.5" y="3.5" width="17" height="17" rx="5"/><circle cx="12" cy="12" r="4"/>'
      '<circle cx="17.2" cy="6.8" r="1" fill="#000" stroke="none"/></svg>';
  static const _youtube = '<svg viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8">'
      '<rect x="2.5" y="5.5" width="19" height="13" rx="4"/>'
      '<path d="M10 9.2v5.6l4.8-2.8z" fill="#000" stroke="none"/></svg>';

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final green = t.colorScheme.primary;
    Widget svg(String data) =>
        SvgPicture.string(data, width: 24, height: 24, colorFilter: ColorFilter.mode(green, BlendMode.srcIn));
    final links = [
      ('Facebook', Icon(Icons.facebook_outlined, size: 24, color: green), AppConfig.facebookUrl),
      ('Instagram', svg(_instagram), AppConfig.instagramUrl),
      ('YouTube', svg(_youtube), AppConfig.youtubeChannelUrl),
      ('Website', Icon(Icons.language_rounded, size: 24, color: green), AppConfig.websiteUrl),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const V6SectionTitle('Follow us'),
      const SizedBox(height: 2),
      Text('Sermons, photos and church news', style: t.textTheme.bodySmall),
      const SizedBox(height: 14),
      Row(children: [
        for (final (label, icon, url) in links)
          Expanded(child: _FollowLink(label: label, icon: icon, onTap: () => openLink(context, url))),
      ]),
    ]);
  }
}

class _FollowLink extends StatelessWidget {
  const _FollowLink({required this.label, required this.icon, required this.onTap});
  final String label;
  final Widget icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    return Semantics(
      link: true,
      label: '${AppConfig.churchName} on $label',
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: Column(children: [
          Container(
            width: 52,
            height: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: tk.raised, shape: BoxShape.circle, border: Border.all(color: tk.hairline)),
            child: icon,
          ),
          const SizedBox(height: 6),
          Text(label, maxLines: 1, style: t.textTheme.bodySmall),
        ]),
      ),
    );
  }
}

/// The weekly leaderboard as a podium in the warm colours (brass 1st, brown 2nd, forest 3rd,
/// standing 2 · 1 · 3), then your own row.
class LeaderboardList extends StatelessWidget {
  const LeaderboardList({super.key, required this.board});
  final Leaderboard board;

  static const _colors = [BethelColors.brassText, BethelColors.brown, BethelColors.forest];
  static const _heights = [100.0, 70.0, 50.0];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final b = board;
    final top = b.top.take(3).toList();
    final meInTop = b.me != null && top.any((e) => e.uid == b.me!.uid);
    Widget column(int i) {
      if (i >= top.length) return const Expanded(child: SizedBox());
      final e = top[i];
      final initials = e.name.split(' ').where((w) => w.isNotEmpty).take(2).map((w) => w[0].toUpperCase()).join();
      final me = e.uid == b.me?.uid;
      return Expanded(
        child: Semantics(
          label: '${i + 1}${['st', 'nd', 'rd'][i]} place, ${me ? 'you, ' : ''}${e.name}, ${e.points} points',
          child: ExcludeSemantics(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 60,
                height: 60,
                alignment: Alignment.center,
                decoration: BoxDecoration(shape: BoxShape.circle, color: tk.card, border: Border.all(color: _colors[i], width: 3)),
                child: Text(initials, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: t.colorScheme.onSurface)),
              ),
              const SizedBox(height: 8),
              Text(me ? 'You' : e.name,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, height: 1.25, fontWeight: FontWeight.w600)),
              Text('${e.points} pts', style: t.textTheme.bodySmall),
              const SizedBox(height: 10),
              Container(
                height: _heights[i],
                width: double.infinity,
                alignment: Alignment.topCenter,
                padding: const EdgeInsets.only(top: 10),
                decoration: BoxDecoration(color: _colors[i], borderRadius: const BorderRadius.vertical(top: Radius.circular(14))),
                child: Text('${i + 1}', style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 26, height: 1, color: BethelColors.ivory)),
              ),
            ]),
          ),
        ),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      V6SectionTitle('Leaderboard',
          action: 'See all', onAction: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LeaderboardScreen()))),
      Text('This week · resets Monday', style: t.textTheme.bodySmall),
      const SizedBox(height: 14),
      if (top.isEmpty)
        Text('No scores yet this week. Play today’s trivia to be first.', style: t.textTheme.bodyMedium)
      else
        Container(
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tk.hairline))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            column(1),
            const SizedBox(width: 10),
            column(0),
            const SizedBox(width: 10),
            column(2),
          ]),
        ),
      if (b.me != null && !meInTop) ...[
        const SizedBox(height: 14),
        Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(color: tk.raised, borderRadius: BorderRadius.circular(14)),
          child: Row(children: [
            Text(b.myRank == null ? '–' : '#${b.myRank}',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: t.colorScheme.onSurfaceVariant)),
            const SizedBox(width: 12),
            Expanded(
              child: Text('You · ${b.me!.name}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            ),
            Text('${b.me!.points} pts', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          ]),
        ),
      ],
    ]);
  }
}

/// Greeting row: date, "Good morning, Samuel", the bell and the avatar.
class V6Greeting extends StatelessWidget {
  const V6Greeting({super.key, required this.name, required this.initials, required this.unread, required this.onBell, required this.onAvatar, this.photoUrl = ''});

  /// The member's profile photo, shown in place of the initials.
  final String photoUrl;
  final String name;
  final String initials;
  final int unread;
  final VoidCallback onBell;
  final VoidCallback onAvatar;

  static const _weekdayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final now = appNow();
    final part = now.hour < 12 ? 'morning' : (now.hour < 17 ? 'afternoon' : 'evening');
    return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${_weekdayNames[now.weekday - 1]}, ${_months[now.month - 1]} ${now.day}', style: t.textTheme.bodySmall),
          const SizedBox(height: 4),
          Text('Good $part, $name',
              style: TextStyle(fontFamily: BethelFonts.display, fontSize: 34, height: 1.12, color: t.colorScheme.onSurface)),
        ]),
      ),
      const SizedBox(width: 8),
      Semantics(
        button: true,
        label: unread > 0 ? 'Notifications, $unread unread' : 'Notifications',
        child: InkResponse(
          onTap: onBell,
          radius: 24,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Stack(alignment: Alignment.center, children: [
              ExcludeSemantics(child: Icon(Icons.notifications_none_rounded, size: 24, color: t.colorScheme.onSurface)),
              if (unread > 0)
                Positioned(
                  top: 10,
                  right: 10,
                  child: Container(
                    width: 7,
                    height: 7,
                    decoration: const BoxDecoration(color: BethelColors.brassText, shape: BoxShape.circle),
                  ),
                ),
            ]),
          ),
        ),
      ),
      const SizedBox(width: 4),
      Pressable(
        semanticLabel: initials.isEmpty ? 'Sign in' : 'You',
        onTap: onAvatar,
        child: Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          // Guests get an outline: tapping it signs in. Members get their initials: tapping opens You.
          decoration: initials.isEmpty
              ? BoxDecoration(shape: BoxShape.circle, border: Border.all(color: t.colorScheme.primary, width: 1.5))
              : const BoxDecoration(color: BethelColors.forest, shape: BoxShape.circle),
          child: initials.isEmpty
              ? Icon(Icons.person_outline_rounded, size: 20, color: t.colorScheme.primary)
              : photoUrl.isNotEmpty
                  ? ProfilePhoto(url: photoUrl, initials: initials, size: 40)
                  : Text(initials, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: BethelColors.ivory)),
        ),
      ),
    ]);
  }
}
