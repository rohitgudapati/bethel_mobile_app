import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/church_settings.dart';
import '../app/calendar.dart';
import '../app/clock.dart';
import '../app/config.dart';
import '../app/theme.dart';
import '../data/models.dart';
import '../events/event_screen.dart';
import '../events/rsvp_card.dart';
import '../home/schedule.dart';
import '../widgets/bethel_ui.dart';
import 'church_screens.dart' show ServiceDetailScreen;
import '../widgets/common.dart';
import '../widgets/bethel_app_bar.dart';

/// More › Calendar (replaces Services and Events, Dec 24): what happens on which day for the
/// next three weeks (regular services, one-time services such as Christmas, and events), then
/// the services that repeat. One place, so nothing is listed twice.
class EventsScreen extends StatefulWidget {
  const EventsScreen({super.key});

  @override
  State<EventsScreen> createState() => _EventsScreenState();
}

/// One line of the calendar: a service's time or an event's day(s).
typedef _Entry = ({DateTime at, bool hasTime, ChurchService? service, ChurchEvent? event});

class _EventsScreenState extends State<EventsScreen> {
  String _filter = 'All';
  static const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  Future<(List<ChurchService>, List<ChurchEvent>)> _load(AppState state) async {
    final services = await state.repo.services().catchError((Object _) => <ChurchService>[]);
    final events = await state.repo.events();
    return (services, events);
  }

  static List<_Entry> entries(List<ChurchService> services, List<ChurchEvent> events, DateTime now, {int days = 21}) {
    final today = DateTime(now.year, now.month, now.day);
    final out = <_Entry>[];
    for (final s in services) {
      for (final at in upcomingStarts(s.schedule, today, days: days)) {
        if (!at.isBefore(now.subtract(const Duration(hours: 2)))) out.add((at: at, hasTime: true, service: s, event: null));
      }
    }
    // An event with a service's own name is that service (older calendars listed both).
    final names = {for (final s in services) s.name.toLowerCase()};
    for (final e in events) {
      if (e.draft || e.lastDay.isBefore(today) || names.contains(e.title.toLowerCase())) continue;
      final start = e.firstDay.isBefore(today) ? today : e.firstDay;
      if (start.isAfter(today.add(Duration(days: days + 60)))) continue;
      out.add((at: start, hasTime: false, service: null, event: e));
    }
    out.sort((a, b) {
      final d = DateTime(a.at.year, a.at.month, a.at.day).compareTo(DateTime(b.at.year, b.at.month, b.at.day));
      if (d != 0) return d;
      // Events lead their day, then services by time.
      if ((a.event == null) != (b.event == null)) return a.event != null ? -1 : 1;
      return a.at.compareTo(b.at);
    });
    return out;
  }

  String _day(DateTime d, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final x = DateTime(d.year, d.month, d.day);
    final diff = x.difference(today).inDays;
    final label = '${_weekdays[x.weekday - 1]}, ${_months[x.month - 1]} ${x.day}';
    return diff == 0 ? 'Today · $label' : diff == 1 ? 'Tomorrow · $label' : label;
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final t = Theme.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Calendar')),
      body: AsyncView<(List<ChurchService>, List<ChurchEvent>)>(
        load: () => _load(state),
        builder: (context, data) {
          final (services, events) = data;
          final now = appNow();
          final all = entries(services, events, now);
          final shown = switch (_filter) {
            'Services' => all.where((e) => e.service != null).toList(),
            'Events' => all.where((e) => e.event != null).toList(),
            _ => all,
          };
          final repeating = [for (final s in services) if (!(scheduleRules[s.schedule]?.once ?? false)) s];
          if (all.isEmpty && repeating.isEmpty) {
            return const BethelEmptyState(
              icon: Icons.event_outlined,
              title: 'No upcoming events',
              message: 'Services, special services and church events show up here when they’re planned',
            );
          }
          final rows = <Widget>[];
          DateTime? last;
          for (final e in shown) {
            final d = DateTime(e.at.year, e.at.month, e.at.day);
            if (last != d) {
              rows.add(Padding(
                padding: const EdgeInsets.only(top: 18, bottom: 6),
                child: Text(_day(d, now).toUpperCase(), style: t.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: 1.2)),
              ));
              last = d;
            }
            if (e.event case final ev?) {
              rows.add(Padding(padding: const EdgeInsets.only(bottom: 8), child: EventRow(event: ev)));
            } else {
              final s = e.service!;
              final once = scheduleRules[s.schedule]?.once ?? false;
              rows.add(HairlineRow(
                key: ValueKey('cal-${s.id}-${e.at.toIso8601String()}'),
                leading: RowIcon(once ? Icons.star_outline_rounded : Icons.church_outlined),
                title: s.name,
                subtitle: '${clockTime(e.at)}${once ? ' · Special service' : ''}',
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ServiceDetailScreen(service: s))),
              ));
            }
          }
          return ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 32), children: [
            Wrap(spacing: 8, children: [
              for (final c in const ['All', 'Services', 'Events'])
                ChoiceChip(label: Text(c), selected: _filter == c, showCheckmark: false, onSelected: (_) => setState(() => _filter = c)),
            ]),
            if (_filter != 'Services' && !all.any((e) => e.event != null))
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('No upcoming events', style: t.textTheme.titleSmall),
                  Text('Special meetings, retreats and church events show here when they’re planned.', style: t.textTheme.bodySmall),
                ]),
              ),
            ...rows,
            if (_filter != 'Events' && repeating.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.only(top: 26, bottom: 6),
                child: Text('EVERY WEEK AND MONTH', style: t.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: 1.2)),
              ),
              for (final s in repeating)
                HairlineRow(
                  leading: const RowIcon(Icons.schedule_rounded),
                  title: s.name,
                  subtitle: s.schedule.isEmpty ? null : s.schedule,
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ServiceDetailScreen(service: s))),
                ),
            ],
          ]);
        },
      ),
    );
  }
}

class DateBlock extends StatelessWidget {
  const DateBlock({super.key, required this.date, this.light = false});
  final DateTime date;
  final bool light;

  @override
  Widget build(BuildContext context) => Container(
        width: 52,
        padding: const EdgeInsets.symmetric(vertical: 7),
        decoration: BoxDecoration(
          color: light ? Colors.white : BethelColors.brassSoft,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(children: [
          Text(fmtMonth(date),
              style: const TextStyle(
                  fontSize: 11, fontWeight: FontWeight.w700, color: BethelColors.rose, letterSpacing: 0.6)),
          Text('${date.day}',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: BethelColors.ink, height: 1.15)),
        ]),
      );
}

/// Horizontal card used on Home.
class EventCard extends StatelessWidget {
  const EventCard({super.key, required this.event});
  final ChurchEvent event;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return SizedBox(
      width: 250,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => EventScreen(event: event))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Stack(children: [
              BethelImage(event.image, height: 130, width: double.infinity),
              Positioned(left: 12, top: 12, child: DateBlock(date: event.date, light: true)),
            ]),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(event.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleMedium),
                const SizedBox(height: 4),
                Row(children: [
                  Icon(Icons.schedule_rounded, size: 15, color: t.colorScheme.onSurfaceVariant),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text('${event.time} · ${event.venue}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: t.colorScheme.onSurfaceVariant)),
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

/// List row used on the Events screen.
class EventRow extends StatelessWidget {
  const EventRow({super.key, required this.event});
  final ChurchEvent event;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => EventScreen(event: event))),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            BethelImage(event.image, width: 84, height: 84, radius: 14),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(fmtShort(event.date).toUpperCase(),
                    style: const TextStyle(
                        fontSize: 11.5, fontWeight: FontWeight.w700, color: BethelColors.rose, letterSpacing: 0.5)),
                const SizedBox(height: 2),
                Text(event.title, style: t.textTheme.titleMedium),
                const SizedBox(height: 2),
                Text('${event.time} · ${event.venue}',
                    style: TextStyle(fontSize: 12.5, color: t.colorScheme.onSurfaceVariant)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class EventDetailScreen extends StatelessWidget {
  const EventDetailScreen({super.key, required this.event});
  final ChurchEvent event;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final now = appNow();
    final open = event.rsvp && !event.lastDay.isBefore(DateTime(now.year, now.month, now.day));
    return Scaffold(
      body: CustomScrollView(slivers: [
        SliverAppBar(
          expandedHeight: 280,
          pinned: true,
          foregroundColor: Colors.white,
          backgroundColor: BethelColors.forestDeep,
          flexibleSpace: FlexibleSpaceBar(background: BethelImage(event.image)),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 120),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Pill(event.category),
              const SizedBox(height: 10),
              Text(event.title, style: t.textTheme.headlineSmall),
              const SizedBox(height: 16),
              _InfoRow(icon: Icons.calendar_today_rounded, text: fmtShort(event.date)),
              _InfoRow(icon: Icons.schedule_rounded, text: event.time),
              _InfoRow(icon: Icons.place_outlined, text: event.venue.isEmpty || event.venue == AppConfig.churchName ? AppConfig.churchName : '${event.venue} · ${AppConfig.churchName}'),
              if (event.speakers.isNotEmpty) _InfoRow(icon: Icons.mic_none_rounded, text: event.speakers.join(', ')),
              const SizedBox(height: 16),
              Text(event.description, style: const TextStyle(fontSize: 15, height: 1.6)),
              if (open && ChurchSettings.current.featureOn('rsvp')) ...[const SizedBox(height: 24), RsvpCard(event: event)],
            ]),
          ),
        ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: OutlinedButton.icon(
            onPressed: () => addToCalendar(
              context,
              title: event.title,
              start: event.date,
              hasTime: event.date.hour != 0 || event.date.minute != 0,
              details: event.description,
              location: AppConfig.churchAddress,
            ),
            icon: const Icon(Icons.event_available_rounded),
            label: const Text('Add to calendar'),
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: const TextStyle(fontWeight: FontWeight.w500))),
        ]),
      );
}
