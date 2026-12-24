import '../data/models.dart';
import 'schedule.dart';

/// When an event starts: its date plus the time written in [ChurchEvent.time] ("7:00 PM"), or midnight.
DateTime eventStart(ChurchEvent e) {
  final m = RegExp(r'(\d{1,2})(?::(\d{2}))?\s*([ap])\.?\s*m', caseSensitive: false).firstMatch(e.time);
  if (m == null) return DateTime(e.date.year, e.date.month, e.date.day);
  final h = int.parse(m.group(1)!) % 12 + (m.group(3)!.toLowerCase() == 'p' ? 12 : 0);
  return DateTime(e.date.year, e.date.month, e.date.day, h, int.tryParse(m.group(2) ?? '0') ?? 0);
}

// ------------------------------------------------------------ monthly meetings
// On the first Friday the All Night Prayer takes the Church Prayer Meeting's place. In general:
// on a day when a monthly meeting ("First Friday of the month") or a one-off event of the same
// kind (both about prayer, worship, …) falls on the same day as a weekly service, it replaces
// the weekly service that day: on Home's top card and in "This week". Works whether the
// church keeps All Night Prayer as a service or as an event.

/// The next meeting for Home's top card, with any replacement applied. [event] is set when the
/// meeting comes from an event (so Home doesn't show that event again below).
typedef NextMeeting = ({ChurchService service, Occurrence when, ChurchEvent? event});

/// What kind of meeting a name or category is about (prayer, worship…), or null.
String? meetingKind(String text) {
  final t = text.toLowerCase();
  for (final k in const ['prayer', 'worship', 'bible', 'sister', 'youth', 'fasting']) {
    if (t.contains(k)) return k;
  }
  return null;
}

bool isMonthlySchedule(String schedule) {
  final rule = scheduleRules[schedule];
  if (rule != null) return rule.monthly;
  final s = schedule.toLowerCase();
  return s.contains('month') && RegExp(r'\b(first|1st|second|2nd|third|3rd|fourth|4th|last)\b').hasMatch(s);
}

bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

bool _notOver(Occurrence o, DateTime now, Duration grace) => o.hasTime
    ? o.start.isAfter(now.subtract(grace))
    : !DateTime(o.start.year, o.start.month, o.start.day).isBefore(DateTime(now.year, now.month, now.day));

/// An event shown in a service's place (the top card takes a service).
ChurchService serviceFromEvent(ChurchEvent e) =>
    ChurchService(id: -1 - e.id, name: e.title, description: e.description, image: e.image, schedule: e.time, icon: IconDataRef.prayer);

/// The monthly service or same-kind event that takes weekly [service]'s place on [day], or null.
NextMeeting? replacementOn(ChurchService service, DateTime day, List<ChurchService> services, List<ChurchEvent> events) {
  if (isMonthlySchedule(service.schedule)) return null;
  final d0 = DateTime(day.year, day.month, day.day);
  // What an admin ticked under "Instead of" (build 20 on).
  for (final m in services) {
    if (identical(m, service) || !m.replaces(service)) continue;
    final o = nextOccurrence(m.schedule, d0, grace: Duration.zero);
    if (o != null && _sameDay(o.start, d0)) return (service: m, when: o, event: null);
  }
  for (final e in events) {
    if (e.draft || e.bannerHidden || !(e.insteadOf?.any((n) => n.toLowerCase() == service.name.toLowerCase()) ?? false)) continue;
    if (!_sameDay(e.date, d0)) continue;
    final start = eventStart(e);
    return (service: serviceFromEvent(e), when: Occurrence(start, hasTime: start != d0), event: e);
  }
  // Saved before build 20 (no "Instead of" yet): a same-kind monthly meeting or event.
  final kind = meetingKind(service.name);
  if (kind == null) return null;
  for (final m in services) {
    if (identical(m, service) || m.insteadOf != null || !isMonthlySchedule(m.schedule) || meetingKind(m.name) != kind) continue;
    final o = nextOccurrence(m.schedule, d0, grace: Duration.zero);
    if (o != null && _sameDay(o.start, d0)) return (service: m, when: o, event: null);
  }
  final names = services.map((s) => s.name.toLowerCase()).toSet();
  for (final e in events) {
    if (e.insteadOf != null || !_sameDay(e.date, d0) || e.banner.isNotEmpty || e.bannerHidden || names.contains(e.title.toLowerCase())) continue;
    if (meetingKind(e.title) != kind && meetingKind(e.category) != kind) continue;
    final start = eventStart(e);
    return (service: serviceFromEvent(e), when: Occurrence(start, hasTime: start != d0), event: e);
  }
  return null;
}

/// The next weekly occurrence of [service] that nothing replaces (null for monthly services too,
/// which are never replaced: then it is just their next time).
Occurrence? nextOwnOccurrence(ChurchService service, DateTime now, List<ChurchService> services, List<ChurchEvent> events,
    {Duration grace = const Duration(hours: 2)}) {
  var o = nextOccurrence(service.schedule, now, grace: grace);
  for (var i = 0; o != null && i < 6 && replacementOn(service, o.start, services, events) != null; i++) {
    o = nextOccurrence(service.schedule, DateTime(o.start.year, o.start.month, o.start.day + 1), grace: Duration.zero);
  }
  return o;
}

/// Like [nextService], with monthly meetings and same-kind events taking a weekly service's
/// place on their day (the first Friday: All Night Prayer, not the prayer meeting).
NextMeeting? nextMeeting(List<ChurchService> services, List<ChurchEvent> events, DateTime now,
    {Duration grace = const Duration(hours: 2)}) {
  NextMeeting? best;
  void consider(NextMeeting c) {
    if (best == null || c.when.start.isBefore(best!.when.start)) best = c;
  }

  final today = DateTime(now.year, now.month, now.day);
  for (final s in services) {
    // Today's own time may already be over (7:30 PM) while today's replacement (10 PM) isn't.
    final first = nextOccurrence(s.schedule, today, grace: Duration.zero);
    if (first != null && _sameDay(first.start, today)) {
      final r = replacementOn(s, today, services, events);
      if (r != null && _notOver(r.when, now, grace)) consider(r);
    }
    var o = nextOccurrence(s.schedule, now, grace: grace);
    for (var i = 0; o != null && i < 6; i++) {
      final r = replacementOn(s, o.start, services, events);
      if (r == null) {
        consider((service: s, when: o, event: null));
        break;
      }
      if (_notOver(r.when, now, grace)) consider(r);
      o = nextOccurrence(s.schedule, DateTime(o.start.year, o.start.month, o.start.day + 1), grace: Duration.zero);
    }
  }
  return best;
}
