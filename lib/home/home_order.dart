/// Decides the order of the Home screen from what is happening right now. Pure: give it
/// the signals, get the sections. Anything that doesn't apply is left out.
///
/// Version 6 · Premium:
/// The daily verse leads Home. Something moves above it only when it is happening now or soon:
///   Above the verse   live stream; online meeting in its join window (30 min before to 90 min
///                     after, Zoom); a service starting within the hour; an event banner on the
///                     event's days from 11 AM (or while it streams)
///   Verse             the daily verse (gold card)
///   Under the verse   the event banner on the event's days before 11 AM, or before its days;
///                     the online meeting later today, or the next service
///   Today        event today, a quick poll, "Missed it?" (a service recording, 24 h), a new song/testimony/
///                message (3 days), last week's winners (Mon),
///                final day of the leaderboard (Sun), today's trivia, reading behind
///   Browse       this week, reading plan, coming up (next event after this week), YouTube playlists,
///                "Need prayer?", leaderboard (Tue–Sat), done for today, start a reading plan
library;

enum HomeSection {
  champion,
  birthday,
  eventBanner,
  live,
  joinOnline,
  startingSoon,
  nextUp,
  verse,
  todaysSongs,
  eventToday,
  poll,
  yearRecap,
  onlineToday,
  replay,
  newVideo,
  lastWeekWinners,
  finalDay,
  trivia,
  planBehind,
  planToday,
  thisWeek,
  comingUp,
  needPrayer,
  playlists,
  leaderboard,
  doneToday,
  planStart,
}

/// none: no banner · before: shown under the verse until the event · during: on the event's days.
enum BannerPhase { none, before, during }

/// none: no plan · behind: earlier days unread · today: today's portion unread ·
/// done: today's portion read · waiting: the plan starts later or has finished.
enum PlanStatus { none, behind, today, done, waiting }

class HomeSignals {
  const HomeSignals({
    required this.now,
    this.live = false,
    this.nextStart,
    this.eventToday = false,
    this.lastStreamEnded,
    this.triviaTotal = 0,
    this.triviaDone = 0,
    this.plan = PlanStatus.none,
    this.guest = false,
    this.onlineStart,
    this.hasNext = false,
    this.comingUp = false,
    this.banner = BannerPhase.none,
    this.newVideo = false,
    this.poll = false,
    this.songs = false,
    this.yearRecap = false,
    this.champion = false,
    this.birthday = false,
  });

  /// The 1st and 2nd of a month: last month's trivia champion (wireframe AF2).
  final bool champion;

  /// It's the member's birthday: one extra card on top, for the day (wireframe Z3).
  final bool birthday;

  /// A quick poll is open (members only; Church admin › Quick polls).
  final bool poll;

  /// Today's songs are showing (the evening before a service until the end of its day).
  final bool songs;

  /// Dec 20 – Jan 6, for a member with something to show: Your year at Bethel.
  final bool yearRecap;

  /// A new song, testimony, interview or message from the last 3 days (see home_videos.dart).
  final bool newVideo;

  final DateTime now;
  final bool live;

  /// Start of the next service or scheduled stream, if known.
  final DateTime? nextStart;
  final bool eventToday;

  /// When the last recording of a real service ended (for "Missed it?"). Songs, Premieres and
  /// other videos never count (home_videos.dart picks it).
  final DateTime? lastStreamEnded;
  final int triviaTotal;
  final int triviaDone;
  final PlanStatus plan;
  final bool guest;

  /// Today's online meeting (Bible study on Zoom), if there is one.
  final DateTime? onlineStart;

  /// A next service is known (for the top card when nothing more urgent is happening).
  final bool hasNext;

  /// An event after this week's 7 days is on the calendar ("Coming up").
  final bool comingUp;

  /// An event banner to show, and whether its days have come.
  final BannerPhase banner;

  /// Join window: from 30 minutes before until 90 minutes after the start.
  bool get onlineNow {
    final s = onlineStart;
    if (s == null) return false;
    return !now.isBefore(s.subtract(const Duration(minutes: 30))) && now.isBefore(s.add(const Duration(minutes: 90)));
  }

  /// Later today, before the join window opens, and nothing in person comes first
  /// (Wednesday: the Sister's Meeting at noon leads until it starts, then Bible Study).
  bool get onlineLaterToday {
    final s = onlineStart;
    if (s == null || onlineNow) return false;
    final first = nextStart;
    if (first != null && first.isAfter(now) && first.isBefore(s)) return false;
    return s.year == now.year && s.month == now.month && s.day == now.day && now.isBefore(s);
  }

  bool get startingSoon {
    final s = nextStart;
    if (live || s == null) return false;
    final mins = s.difference(now).inMinutes;
    return mins >= 0 && mins <= 60;
  }

  bool get replay {
    final e = lastStreamEnded;
    if (live || e == null || e.isAfter(now)) return false;
    return now.difference(e) < const Duration(hours: 24);
  }

  bool get triviaFinished => triviaTotal > 0 && triviaDone >= triviaTotal;
}

List<HomeSection> orderHome(HomeSignals s) {
  final monday = s.now.weekday == DateTime.monday;
  final sunday = s.now.weekday == DateTime.sunday;
  // Above the verse: only what is happening now or within the hour, most urgent first.
  // (The online meeting's card goes up an hour before; its Join button turns on 30 minutes before.)
  final urgent = s.live
      ? HomeSection.live
      : s.onlineNow
          ? HomeSection.joinOnline
          : s.startingSoon
              ? HomeSection.startingSoon
              : s.onlineLaterToday && s.onlineStart!.difference(s.now) <= const Duration(hours: 1)
                  ? HomeSection.onlineToday
                  : null;
  // Under the verse: what is coming later (tonight's Bible Study, the next service).
  final later = urgent != null
      ? null
      : s.onlineLaterToday
          ? HomeSection.onlineToday
          : s.hasNext
              ? HomeSection.nextUp
              : null;
  final during = s.banner == BannerPhase.during;
  // On the event's days the verse still leads until 11 AM; from 11 (or while it streams) the banner goes up.
  final bannerUp = during && (s.now.hour >= 11 || s.live);
  return [
    if (s.birthday && !s.guest) HomeSection.birthday,
    // While the event streams its banner is the live card itself, so the live card isn't repeated.
    if (bannerUp) HomeSection.eventBanner,
    if (urgent != null && !(bannerUp && urgent == HomeSection.live)) urgent,
    // Last month's champion opens the 1st, unless something is happening now.
    if (s.champion && urgent == null && !bannerUp) HomeSection.champion,
    HomeSection.verse,
    if (s.champion && (urgent != null || bannerUp)) HomeSection.champion,
    // Right under the verse: people open it during worship.
    if (s.songs) HomeSection.todaysSongs,
    if (during && !bannerUp) HomeSection.eventBanner,
    // The plain "next service" gives way to the event on its days.
    if (later != null && !(during && later == HomeSection.nextUp)) later,
    if (s.banner == BannerPhase.before) HomeSection.eventBanner,
    // Today, for you
    if (s.eventToday) HomeSection.eventToday,
    if (s.poll && !s.guest) HomeSection.poll,
    if (s.yearRecap && !s.guest) HomeSection.yearRecap,
    if (s.replay) HomeSection.replay,
    if (s.newVideo) HomeSection.newVideo,
    if (monday && !s.guest) HomeSection.lastWeekWinners,
    if (sunday && !s.guest) HomeSection.finalDay,
    if (s.triviaTotal > 0 && (s.guest || !s.triviaFinished)) HomeSection.trivia,
    if (s.plan == PlanStatus.behind) HomeSection.planBehind,
    // Browse
    HomeSection.thisWeek,
    if (s.plan == PlanStatus.today || s.plan == PlanStatus.waiting) HomeSection.planToday,
    if (s.comingUp) HomeSection.comingUp,
    HomeSection.playlists,
    HomeSection.needPrayer,
    // Guests don't see the leaderboard (they can't play).
    if (!s.guest && !monday && !sunday) HomeSection.leaderboard,
    if (!s.guest && (s.triviaFinished || s.plan == PlanStatus.done)) HomeSection.doneToday,
    if (s.plan == PlanStatus.none) HomeSection.planStart,
  ];
}
