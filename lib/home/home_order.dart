/// Decides the order of the Home screen from what is happening right now. Pure: give it
/// the signals, get the sections. Anything that doesn't apply is left out.
///
/// Version 6 · Premium:
///   Banner       an event banner (Special Meetings, Christmas…): at the very top on the event's
///                days (it becomes the live card while the event is streaming), under the verse
///                before them, and gone after the last day
///   Top card     exactly one: live stream; online meeting in its join window (Zoom); a service
///                starting within the hour; the online meeting later today; or the next service
///   Always       the daily verse (gold card)
///   Today        event today, today's service replay, last week's winners (Mon),
///                final day of the leaderboard (Sun), today's trivia, reading behind
///   Browse       this week, reading plan, coming up (next event after this week), YouTube playlists,
///                "Need prayer?", leaderboard (Tue–Sat), done for today, start a reading plan
library;

enum HomeSection {
  eventBanner,
  live,
  joinOnline,
  startingSoon,
  nextUp,
  verse,
  eventToday,
  onlineToday,
  replay,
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
  });

  final DateTime now;
  final bool live;

  /// Start of the next service or scheduled stream, if known.
  final DateTime? nextStart;
  final bool eventToday;

  /// When the last live stream ended (for "Missed it? Watch today's service").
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
  // One top card, most urgent first.
  final top = s.live
      ? HomeSection.live
      : s.onlineNow
          ? HomeSection.joinOnline
          : s.startingSoon
              ? HomeSection.startingSoon
              : s.onlineLaterToday
                  ? HomeSection.onlineToday
                  : s.hasNext
                      ? HomeSection.nextUp
                      : null;
  final during = s.banner == BannerPhase.during;
  return [
    // On the event's days its banner leads Home. While streaming it is the live card itself;
    // a service starting soon or an online meeting still follows it, the plain "next up" does not.
    if (during) HomeSection.eventBanner,
    if (top != null && !(during && (top == HomeSection.live || top == HomeSection.nextUp))) top,
    HomeSection.verse,
    if (s.banner == BannerPhase.before) HomeSection.eventBanner,
    // Today, for you
    if (s.eventToday) HomeSection.eventToday,
    if (s.replay) HomeSection.replay,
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
