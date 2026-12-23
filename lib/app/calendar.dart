import 'package:add_2_calendar/add_2_calendar.dart' as cal;
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';

import '../widgets/common.dart';
import 'app_state.dart';
import 'clock.dart';
import 'config.dart';
import 'log.dart';
import 'theme.dart';

/// A Google Calendar event form that is already filled in. Times are pinned to Central time
/// (the church's time zone), so the event lands at the right hour for members anywhere.
String calendarUrl({
  required String title,
  required DateTime start,
  Duration length = const Duration(hours: 2),
  String details = '',
  String? location,
  bool allDay = false,
}) {
  String two(int n) => n.toString().padLeft(2, '0');
  String stamp(DateTime d) => '${d.year}${two(d.month)}${two(d.day)}T${two(d.hour)}${two(d.minute)}00';
  String day(DateTime d) => '${d.year}${two(d.month)}${two(d.day)}';
  final end = start.add(length);
  final dates = allDay
      ? '${day(start)}/${day(DateTime(start.year, start.month, start.day + 1))}'
      : '${stamp(start)}/${stamp(end)}';
  return Uri.https('calendar.google.com', '/calendar/render', {
    'action': 'TEMPLATE',
    'text': title,
    'dates': dates,
    'ctz': 'America/Chicago',
    if (details.isNotEmpty) 'details': details,
    if ((location ?? AppConfig.churchAddress).isNotEmpty) 'location': location ?? AppConfig.churchAddress,
  }).toString();
}

/// The event for the phone's own calendar. [start] is a church (Chicago) wall-clock time, so
/// it is turned into the real moment on this phone first.
cal.Event phoneCalendarEvent({
  required String title,
  required DateTime start,
  Duration length = const Duration(hours: 2),
  String details = '',
  String? location,
  bool allDay = false,
}) {
  final from = allDay ? DateTime(start.year, start.month, start.day) : fromChicago(start);
  return cal.Event(
    title: title,
    description: details,
    location: location ?? AppConfig.churchAddress,
    startDate: from,
    endDate: allDay ? from.add(const Duration(days: 1)) : from.add(length),
    allDay: allDay,
    iosParams: cal.IOSParams(reminder: const Duration(minutes: 30)),
  );
}

bool get _iPhone => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// "Add to calendar". On iPhone it asks once which calendar (Apple or Google) unless the member
/// chose one to remember (More › Settings › Calendar). Apple Calendar opens Apple's own "New
/// Event" screen, filled in, with a reminder 30 minutes before. Android opens the phone's
/// calendar app; the web opens Google Calendar.
Future<void> addToCalendar(
  BuildContext context, {
  required String title,
  required DateTime start,
  bool hasTime = true,
  Duration length = const Duration(hours: 2),
  String details = '',
  String? location,
}) async {
  Future<void> google() => openLink(
        context,
        calendarUrl(title: title, start: start, length: length, details: details, location: location, allDay: !hasTime),
      );

  Future<void> phone() async {
    var ok = false;
    var failed = false;
    try {
      ok = await cal.Add2Calendar.addEvent2Cal(
        phoneCalendarEvent(title: title, start: start, length: length, details: details, location: location, allDay: !hasTime),
      );
    } catch (err, st) {
      failed = true;
      logQuietly('calendar:phone', err, st);
    }
    // The calendar couldn't open at all: Google Calendar in the browser still works. On iPhone a
    // false answer means the member tapped Cancel or Discard in Apple's screen, so nothing opens
    // (Android answers false only when there's no calendar app).
    if ((failed || (!ok && _android)) && context.mounted) await google();
  }

  if (_android) return phone();
  if (!_iPhone) return google();

  final state = AppScope.of(context);
  final choice = state.calendarChoice ?? await chooseCalendar(context, title: title, when: start, hasTime: hasTime);
  if (choice == null || !context.mounted) return;
  if (choice == 'apple') return phone();
  return google();
}

/// The "Add to which calendar?" sheet. Returns 'apple', 'google' or null (closed).
/// With "Remember my choice" ticked the answer is kept for next time.
Future<String?> chooseCalendar(BuildContext context, {required String title, required DateTime when, required bool hasTime}) {
  return showBethelSheet<String>(context, builder: (ctx) => _CalendarSheet(title: title, when: when, hasTime: hasTime));
}

class _CalendarSheet extends StatefulWidget {
  const _CalendarSheet({required this.title, required this.when, required this.hasTime});
  final String title;
  final DateTime when;
  final bool hasTime;

  @override
  State<_CalendarSheet> createState() => _CalendarSheetState();
}

class _CalendarSheetState extends State<_CalendarSheet> {
  bool _remember = false;

  void _pick(String choice) {
    if (_remember) AppScope.of(context).setCalendarChoice(choice);
    Navigator.pop(context, choice);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final w = widget.when;
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final h = w.hour % 12 == 0 ? 12 : w.hour % 12;
    final time = widget.hasTime ? ' · $h:${w.minute.toString().padLeft(2, '0')} ${w.hour < 12 ? 'AM' : 'PM'}' : '';
    Widget option(String key, IconData icon, String name, String sub) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Material(
            color: tk.card,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: tk.hairline)),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => _pick(key),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: tk.raised, borderRadius: BorderRadius.circular(10)),
                    child: Icon(icon, color: t.colorScheme.primary),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(name, style: t.textTheme.titleMedium),
                      Text(sub, style: t.textTheme.bodySmall),
                    ]),
                  ),
                  Icon(Icons.arrow_forward_rounded, color: t.colorScheme.onSurfaceVariant),
                ]),
              ),
            ),
          ),
        );
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 8),
      Text('Add to which calendar?', style: t.textTheme.headlineSmall),
      const SizedBox(height: 4),
      Text('${widget.title} · ${days[w.weekday - 1]}, ${months[w.month - 1]} ${w.day}$time', style: t.textTheme.bodyMedium),
      option('apple', Icons.calendar_month_outlined, 'Apple Calendar', 'Adds it on this iPhone, with a reminder 30 min before'),
      option('google', Icons.event_outlined, 'Google Calendar', 'Opens Google Calendar with everything filled in'),
      const SizedBox(height: 6),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: _remember,
        onChanged: (v) => setState(() => _remember = v ?? false),
        title: const Text('Remember my choice'),
        subtitle: const Text('Change it later in More › Settings › Calendar'),
      ),
    ]);
  }
}

/// More › Settings › Calendar (iPhone): ask each time, or always Apple / always Google.
Future<void> pickCalendarSetting(BuildContext context) async {
  final state = AppScope.of(context);
  final picked = await showBethelSheet<String>(
    context,
    builder: (ctx) {
      final t = Theme.of(ctx);
      Widget row(String key, String label) => RadioListTile<String>(
            contentPadding: EdgeInsets.zero,
            value: key,
            groupValue: state.calendarChoice ?? 'ask',
            onChanged: (v) => Navigator.pop(ctx, v),
            title: Text(label),
          );
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 8),
        Text('Add to calendar', style: t.textTheme.headlineSmall),
        const SizedBox(height: 4),
        Text('Where events go when you tap Add to calendar.', style: t.textTheme.bodyMedium),
        row('ask', 'Ask each time'),
        row('apple', 'Apple Calendar'),
        row('google', 'Google Calendar'),
      ]);
    },
  );
  if (picked != null) state.setCalendarChoice(picked == 'ask' ? null : picked);
}

/// "Ask each time", "Apple Calendar" or "Google Calendar", for the Settings row.
String calendarSettingLabel(String? choice) => switch (choice) {
      'apple' => 'Apple Calendar',
      'google' => 'Google Calendar',
      _ => 'Ask each time',
    };
