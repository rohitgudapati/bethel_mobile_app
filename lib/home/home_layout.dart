/// Church admin › Home layout (wireframe AE1) and › Features (AE2), applied to the order
/// Home works out for itself (home_order.dart).
///
/// What is happening now (live, starting soon, an event's banner on its days) always stays on
/// top; the admin's order moves the tiles from the verse down, and a hidden tile, or one whose
/// feature is off, leaves Home.
library;

import 'home_order.dart';

/// The parts of Home an admin can move or hide.
enum HomeTile {
  events('Event banners', 'When there is one'),
  verse('Verse of the day', 'Always'),
  songs('Today’s songs', 'When the worship team posts them'),
  nextService('Next service', 'Always'),
  poll('Quick poll', 'When one is open'),
  trivia('Morning trivia', '6 AM – 11 PM'),
  thisWeek('This week', 'Services and meetings'),
  readingPlan('Reading plan', 'For people following a plan'),
  videos('Videos and playlists', 'Replays, new videos, playlists'),
  prayer('Prayer wall', 'Requests to pray for'),
  leaderboard('Leaderboard', 'Trivia scores'),
  birthday('Birthday and anniversary card', 'On the member’s own day'),
  champion('Monthly champion', 'The first days of the month'),
  yearRecap('Your year at Bethel', 'In December');

  const HomeTile(this.label, this.when);
  final String label;
  final String when;

  static HomeTile? byName(String name) {
    for (final t in values) {
      if (t.name == name) return t;
    }
    return null;
  }
}

/// Church admin › Features: parts of the app that can be turned off for everyone.
enum Feature {
  trivia('Morning trivia', 'Home tile, 7 AM push, leaderboard'),
  leaderboard('Leaderboard', 'Weekly and monthly'),
  prayerWall('Prayer wall', 'Requests and “I prayed”'),
  birthdays('Birthdays', 'Wishes, promises, elders’ list'),
  give('Give in More', 'The Give screen and its card'),
  gallery('Photo gallery', 'Photos in More'),
  polls('Quick polls', 'The poll card on Home'),
  rsvp('Who is coming', 'Coming / Maybe / Can’t come on events'),
  yearRecap('Your year at Bethel', 'The December recap on Home');

  const Feature(this.label, this.about);
  final String label;
  final String about;
}

HomeTile? tileOf(HomeSection s) => switch (s) {
      HomeSection.eventBanner || HomeSection.eventToday || HomeSection.comingUp => HomeTile.events,
      HomeSection.verse => HomeTile.verse,
      HomeSection.todaysSongs => HomeTile.songs,
      HomeSection.nextUp || HomeSection.onlineToday => HomeTile.nextService,
      HomeSection.poll => HomeTile.poll,
      HomeSection.trivia || HomeSection.finalDay => HomeTile.trivia,
      HomeSection.thisWeek => HomeTile.thisWeek,
      HomeSection.planBehind || HomeSection.planToday || HomeSection.planStart => HomeTile.readingPlan,
      HomeSection.replay || HomeSection.newVideo || HomeSection.playlists => HomeTile.videos,
      HomeSection.needPrayer => HomeTile.prayer,
      HomeSection.leaderboard || HomeSection.lastWeekWinners => HomeTile.leaderboard,
      HomeSection.birthday => HomeTile.birthday,
      HomeSection.champion => HomeTile.champion,
      HomeSection.yearRecap => HomeTile.yearRecap,
      _ => null,
    };

/// The sections a switched-off feature takes away.
bool _featureOff(HomeSection s, Set<String> off) => switch (s) {
      HomeSection.trivia || HomeSection.finalDay || HomeSection.lastWeekWinners || HomeSection.leaderboard => off.contains(Feature.trivia.name) ||
          (s != HomeSection.trivia && s != HomeSection.finalDay && off.contains(Feature.leaderboard.name)),
      HomeSection.needPrayer => off.contains(Feature.prayerWall.name),
      HomeSection.birthday => off.contains(Feature.birthdays.name),
      HomeSection.poll => off.contains(Feature.polls.name),
      HomeSection.yearRecap => off.contains(Feature.yearRecap.name),
      HomeSection.champion => off.contains(Feature.trivia.name) || off.contains(Feature.leaderboard.name),
      _ => false,
    };

/// [sections] as Home ordered them, with the admin's [order] (HomeTile names), [hidden] tiles
/// and switched-off features applied.
List<HomeSection> applyHomeLayout(List<HomeSection> sections, {List<String> order = const [], Set<String> hidden = const {}, Set<String> featuresOff = const {}}) {
  final verseAt = sections.indexOf(HomeSection.verse);
  final out = <HomeSection>[];
  var fixedCount = 0;
  for (var i = 0; i < sections.length; i++) {
    final s = sections[i];
    final tile = tileOf(s);
    // What is happening now stays, even if its tile is hidden (a live event's banner).
    final fixed = verseAt >= 0 && i < verseAt;
    // These cards sit above the verse but aren't "happening now": hiding them works anywhere.
    final always = tile == HomeTile.birthday || tile == HomeTile.champion || tile == HomeTile.yearRecap;
    if ((!fixed || always) && tile != null && hidden.contains(tile.name)) continue;
    if (_featureOff(s, featuresOff)) continue;
    out.add(s);
    if (fixed) fixedCount++;
  }
  if (order.isEmpty) return out;

  final rank = <HomeTile, int>{};
  for (final n in order) {
    final t = HomeTile.byName(n);
    if (t != null && !rank.containsKey(t)) rank[t] = rank.length;
  }
  // Tiles the admin's list doesn't name (new in a later version) go after the named ones.
  final start = fixedCount;
  final slots = <int>[];
  final moving = <(int, int, HomeSection)>[];
  for (var i = start; i < out.length; i++) {
    final t = tileOf(out[i]);
    if (t == null) continue;
    slots.add(i);
    moving.add((rank[t] ?? rank.length + t.index, i, out[i]));
  }
  moving.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
  for (var k = 0; k < slots.length; k++) {
    out[slots[k]] = moving[k].$3;
  }
  return out;
}
