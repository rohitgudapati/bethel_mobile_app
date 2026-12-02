/// Which channel videos Home shows, and with what words. Pure: give it the videos, the church's
/// services and events and the time; get the card.
///
///   Missed it?   only a recording of a real service: the sync calls it a service (not a song,
///                short, testimony or interview, from its title, description, tags, category and
///                playlists), it is at least 20 minutes long, and it started near a service or event
///                time (30 minutes before to 1 hour after). Shown for 24 hours after it ends.
///   New …        a new song, testimony, interview or message: for 3 days, with its own label
///                ("NEW SONG"). Never called a service.
library;

import '../data/models.dart';
import 'schedule.dart';

/// What Home shows for one video.
class HomeVideo {
  const HomeVideo({required this.video, required this.label, required this.headline, required this.detail, required this.service});
  final ChannelVideo video;

  /// Small capitals above: "MISSED IT?", "NEW SONG"…
  final String label;

  /// "Watch today’s Bible Study", or the video's title.
  final String headline;

  /// The line under it.
  final String detail;

  /// A recording of a service (the "Missed it?" card).
  final bool service;
}

/// "1:58:40" or "6:10" → a duration.
Duration videoLength(String d) {
  final parts = d.split(':').map((p) => int.tryParse(p.trim()) ?? 0).toList();
  var secs = 0;
  for (final p in parts) {
    secs = secs * 60 + p;
  }
  return Duration(seconds: secs);
}

/// The service or event session that [start] belongs to (30 minutes before to 1 hour after its
/// start), or null when it doesn't line up with any.
String? serviceAt(DateTime start, List<ChurchService> services, List<ChurchEvent> events) {
  bool near(DateTime s) => !start.isBefore(s.subtract(const Duration(minutes: 30))) && !start.isAfter(s.add(const Duration(hours: 1)));
  for (final s in services) {
    // Starts from the day before through the day after, so a late stream still matches.
    for (final t in upcomingStarts(s.schedule, start.subtract(const Duration(days: 1)), days: 2)) {
      if (near(t)) return s.name;
    }
  }
  for (final e in events) {
    final sessions = e.sessions.isNotEmpty ? e.sessions : [EventSession(title: e.title, start: e.date)];
    for (final s in sessions) {
      if (near(s.start)) return e.title;
    }
  }
  return null;
}

/// The "Missed it?" card, or null.
HomeVideo? pickReplay(List<ChannelVideo> videos,
    {required List<ChurchService> services, required List<ChurchEvent> events, required DateTime now}) {
  for (final v in videos) {
    if (!v.liveRecording || v.type != 'sermon' || v.needsLabel) continue;
    final length = videoLength(v.duration);
    if (length < const Duration(minutes: 20)) continue;
    final ended = v.published.add(length);
    if (v.published.isAfter(now) || now.difference(ended) >= const Duration(hours: 24)) continue;
    // With no schedule loaded we can't check the time, so only the clues count.
    final name = services.isEmpty && events.isEmpty ? 'service' : serviceAt(v.published, services, events);
    if (name == null) continue;
    final today = v.published.year == now.year && v.published.month == now.month && v.published.day == now.day;
    final evening = v.published.hour >= 17;
    final when = today ? (evening ? 'tonight’s' : 'today’s') : (evening ? 'last night’s' : 'yesterday’s');
    return HomeVideo(video: v, label: 'MISSED IT?', headline: 'Watch $when $name', detail: v.title, service: true);
  }
  return null;
}

const _newLabels = {
  'song': 'NEW SONG',
  'testimony': 'NEW TESTIMONY',
  'interview': 'NEW INTERVIEW',
  'sermon': 'NEW MESSAGE',
};

/// A new song, testimony, interview or message from the last 3 days, or null. Never a service
/// recording (that is "Missed it?") and never a short.
HomeVideo? pickNewVideo(List<ChannelVideo> videos, {required DateTime now, String? exceptId}) {
  for (final v in videos) {
    if (v.id == exceptId || v.needsLabel) continue;
    final label = _newLabels[v.type];
    if (label == null) continue;
    // A service recording is never "new" content, even when it isn't the one in Missed it?.
    if (v.type == 'sermon' && v.liveRecording) continue;
    if (v.published.isAfter(now) || now.difference(v.published) >= const Duration(days: 3)) continue;
    return HomeVideo(
      video: v,
      label: label,
      headline: v.title,
      detail: v.preacher.isNotEmpty ? v.preacher : 'New on our YouTube channel',
      service: false,
    );
  }
  return null;
}
