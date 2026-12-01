import 'package:flutter/widgets.dart';

import '../widgets/common.dart';
import 'config.dart';

/// "Add to calendar" without a native plugin: opens a Google Calendar event form that is
/// already filled in. Times are pinned to Central time (the church's time zone), so the
/// event lands at the right hour for members anywhere.
///
/// Later: a native calendar plugin (or an .ics file) for people who use Apple Calendar.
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

Future<void> addToCalendar(
  BuildContext context, {
  required String title,
  required DateTime start,
  bool hasTime = true,
  Duration length = const Duration(hours: 2),
  String details = '',
  String? location,
}) =>
    openLink(
      context,
      calendarUrl(title: title, start: start, length: length, details: details, location: location, allDay: !hasTime),
    );
