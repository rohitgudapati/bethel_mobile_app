import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/theme.dart';
import '../data/models.dart';
import '../home/schedule.dart';
import '../widgets/common.dart';
import '../widgets/motion.dart';
import 'event_poster.dart';
import 'event_screen.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "Dec 5–8" or "Dec 30 – Jan 2".
String eventDates(ChurchEvent e) {
  final a = e.firstDay, b = e.lastDay;
  if (a == b) return '${_months[a.month - 1]} ${a.day}';
  if (a.month == b.month) return '${_months[a.month - 1]} ${a.day}–${b.day}';
  return '${_months[a.month - 1]} ${a.day} – ${_months[b.month - 1]} ${b.day}';
}

/// "Man of God · Bro. David Aravindam", or just the speaker.
String speakerLine(ChurchEvent e) {
  if (e.speakers.isEmpty) return '';
  final who = e.speakers.join(', ');
  return e.speakerTitle.isEmpty ? who : '${e.speakerTitle} · $who';
}

/// The event's banner on Home (wireframes 11a, 11b): the church's own poster, then a line
/// about when. Before the event it sits under the verse with Remind me; on the event's days
/// it leads Home, and while the session is streaming it becomes the live card.
class EventBannerCard extends StatelessWidget {
  const EventBannerCard({super.key, required this.event, required this.now, this.live, this.onWatch});

  final ChurchEvent event;
  final DateTime now;

  /// The live stream, when the event is streaming right now.
  final LiveStream? live;
  final VoidCallback? onWatch;

  void _open(BuildContext context) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => EventScreen(event: event, live: live, onWatch: onWatch)));

  @override
  Widget build(BuildContext context) {
    final during = event.isOn(now);
    return during ? _during(context) : _before(context);
  }

  Widget _poster({required double radius}) => ClipRRect(
        borderRadius: BorderRadius.vertical(top: Radius.circular(radius)),
        // Flies up into the event page's header when opened.
        child: Hero(tag: 'event-banner-${event.id}', child: AspectRatio(aspectRatio: 16 / 9, child: EventPoster(event: event, dates: eventDates(event)))),
      );

  Widget _before(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final state = AppScope.of(context);
    final on = state.eventReminders.contains(AppState.eventKey(event));
    final days = event.firstDay.difference(DateTime(now.year, now.month, now.day)).inDays;
    final when = days <= 0 ? 'TODAY' : days == 1 ? 'TOMORROW' : 'IN $days DAYS';
    final speaker = speakerLine(event);
    return Semantics(
      container: true,
      label: '${event.title}, ${eventDates(event)}',
      child: Material(
        color: tk.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: tk.hairline)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _open(context),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _poster(radius: 22),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 16),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('$when · ${eventDates(event).toUpperCase()}',
                        style: t.textTheme.labelSmall?.copyWith(color: tk.brassText, letterSpacing: 1.6, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(event.title, style: t.textTheme.titleMedium),
                    if (speaker.isNotEmpty) Text(speaker, style: t.textTheme.bodySmall),
                  ]),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: () => state.setEventReminder(event, !on),
                  icon: Icon(on ? Icons.notifications_active_rounded : Icons.notifications_none_rounded, size: 18),
                  label: Text(on ? 'Reminding' : 'Remind me'),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _during(BuildContext context) {
    final t = Theme.of(context);
    final session = event.sessionOn(now);
    final n = session == null ? 0 : event.sessions.indexOf(session) + 1;
    final of = event.sessions.isEmpty ? '' : ' OF ${event.sessions.length}';
    final label = live != null
        ? 'LIVE NOW${n > 0 ? ' · SESSION $n$of' : ''}'
        : session != null
            ? 'TODAY · SESSION $n$of · ${clockTime(session.start)}'
            : 'TODAY · ${event.title.toUpperCase()}';
    final speaker = speakerLine(event);
    return Semantics(
      container: true,
      label: live != null ? '${event.title}, live now' : '${event.title}, today',
      child: Material(
        color: BethelColors.forest,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _open(context),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _poster(radius: 24),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  if (live != null) ...[
                    const PulseDot(),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(label,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 1.2, color: BethelColors.brassLight)),
                  ),
                ]),
                const SizedBox(height: 8),
                Text(event.title, style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 26, height: 1.15, color: BethelColors.ivory)),
                if (speaker.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(speaker, style: const TextStyle(fontSize: 14, color: Color(0xCCF5F2EB))),
                  ),
                const SizedBox(height: 14),
                Row(children: [
                  if (live != null) ...[
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: BethelColors.ivory, foregroundColor: BethelColors.forest),
                        onPressed: onWatch,
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('Watch live'),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  live != null
                      ? OutlinedButton(
                          style: OutlinedButton.styleFrom(foregroundColor: BethelColors.ivory, side: const BorderSide(color: Color(0x4DF5F2EB))),
                          onPressed: () => _open(context),
                          child: const Text('Schedule'),
                        )
                      : Expanded(
                          child: FilledButton(
                            style: FilledButton.styleFrom(backgroundColor: BethelColors.ivory, foregroundColor: BethelColors.forest),
                            onPressed: () => _open(context),
                            child: const Text('Schedule and details'),
                          ),
                        ),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// The banner to show now, if any: the soonest event whose banner window includes [now].
ChurchEvent? bannerEvent(List<ChurchEvent> events, DateTime now) {
  final shown = events.where((e) => e.bannerVisible(now)).toList()..sort((a, b) => a.date.compareTo(b.date));
  // An event already under way comes before one still to come.
  return shown.where((e) => e.isOn(now)).firstOrNull ?? shown.firstOrNull;
}
