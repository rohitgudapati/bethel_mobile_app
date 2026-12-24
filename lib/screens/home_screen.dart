import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../admin/admin_store.dart' show adminChanges;
import '../app/app_state.dart';
import '../app/refresh_on_resume.dart';
import '../app/theme.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../bible/bible_text.dart';
import '../bible/books.dart';
import '../widgets/motion.dart';
import '../widgets/common.dart';
import '../widgets/sign_in_prompt.dart';
import '../app/clock.dart';
import '../home/home_order.dart';
import '../home/home_layout.dart';
import '../app/church_settings.dart';
import '../home/home_videos.dart';
import '../home/poll_card.dart';
import '../home/continue_card.dart';
import '../home/champion_card.dart';
import '../birthdays/my_promises.dart';
import '../songs/todays_songs.dart';
import '../year/year_log.dart';
import '../year/year_screen.dart';
import '../home/trivia.dart';
import '../home/home_sections.dart';
import '../home/schedule.dart';
import '../home/v6_home.dart';
import '../events/event_banner.dart';
import 'reading_plan_screen.dart';
import 'church_screens.dart';
import 'events_screen.dart';
import 'notifications_screen.dart';
import 'prayer_screen.dart' show openPrayerRequest, openPrayerWall;
import 'shell.dart';
import 'video_screen.dart';
import 'you_screen.dart';
import 'watch_screen.dart' show PlaylistScreen;
import '../app/log.dart';

/// Everything Home shows. Each part fills in as soon as it arrives: first from the copy on the
/// phone (instant), then fresh from the server.
class _HomeData {
  DailyVerse? verse;
  List<ChurchEvent> events = const [];
  List<LiveStream> streams = const [];
  List<NotificationItem> notifications = const [];
  List<ChurchService> services = const [];
  List<VideoPlaylist> playlists = const [];

  /// The channel's newest videos (Home picks "Missed it?" and "New song" from them).
  List<ChannelVideo> videos = const [];
  DailyQuiz? quiz;

  /// The newest open quick poll (members only).
  Poll? poll;
  /// Today's songs, while they show.
  Setlist? songs;
  Leaderboard? board;

  /// Last week's final standings (loaded on Mondays).
  Leaderboard? lastWeek;

  /// Last month's trivia champion (the 1st and 2nd of the month).
  Champion? champion;
  /// Today's celebrations: the member's birthday, their anniversary, their children's
  /// birthdays, each with the elders' promise.
  List<BirthdayPromise> celebrations = const [];

  /// Nothing could be loaded: show the offline notice.
  bool offline = false;
}

/// Home: greeting, verse of the day, a live card while the service streams, what's coming up,
/// and where to pick up (reading plan, latest message).
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver, RefreshOnResume {
  final _data = _HomeData();

  /// Something has arrived (from the phone or the server): show Home instead of the skeleton.
  bool _shown = false;

  /// Each load gets a number; a slower, older load never overwrites a newer one.
  int _generation = 0;
  Future<void>? _loading;

  @override
  void initState() {
    super.initState();
    adminChanges.addListener(_adminChanged);
    _refresh();
  }

  @override
  void dispose() {
    adminChanges.removeListener(_adminChanged);
    super.dispose();
  }

  /// An admin changed something (a banner, a service, the verse…): load Home again, quietly.
  void _adminChanged() {
    if (mounted) _refresh();
  }

  @override
  void refreshOnResume() => _refresh();

  /// Loads Home quietly: what's on screen stays and each card updates as its data arrives.
  /// A change that comes in during a load (an admin edit) loads once more right after it.
  Future<void> _refresh() {
    final running = _loading;
    if (running != null) {
      _again = true;
      return running;
    }
    return _loading = _load().whenComplete(() {
      _loading = null;
      if (_again && mounted) {
        _again = false;
        _refresh();
      }
    });
  }

  bool _again = false;

  /// The first open on a day of celebrations: the welcome (wireframes Z2, K3), once that day.
  /// A child who has their own phone gets the full-screen moment there; their parents get the
  /// card on Home only.
  void _maybeWelcome() {
    final state = AppScope.read(context);
    final shown = [for (final c in _data.celebrations) if (!c.isChild || !c.hasApp) c];
    if (shown.isEmpty || state.guest || !ChurchSettings.current.featureOn('birthdays') || !state.firstCelebrationOpen(appNow())) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).push(
        PageRouteBuilder<String>(
          opaque: true,
          transitionDuration: const Duration(milliseconds: 400),
          pageBuilder: (_, __, ___) => BirthdayWelcomeScreen(promises: shown, all: _data.celebrations),
          transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
        ),
      );
    });
  }

  Future<void> _load() async {
    final gen = ++_generation;
    final state = AppScope.read(context);
    final repo = state.repo;
    final phone = repo.phoneCopy;
    final monday = appNow().weekday == DateTime.monday;
    var failures = 0;

    void put(void Function(_HomeData d) set) {
      if (!mounted || gen != _generation) return;
      setState(() {
        set(_data);
        _shown = true;
      });
    }

    // One part of Home: the phone's copy at once (unless the server is quicker), then the server's.
    Future<void> part<T>(Future<T> Function(BethelRepository r) read, void Function(_HomeData d, T v) set) async {
      var fresh = false;
      if (phone != null) {
        read(phone).then((v) {
          if (!fresh) put((d) => set(d, v));
        }, onError: (Object _) {}); // nothing on the phone yet: wait for the server
      }
      try {
        final v = await read(repo);
        fresh = true;
        put((d) => set(d, v));
      } catch (err, st) {
        logQuietly('home_screen:142', err, st);
        failures++;
      }
    }

    await Future.wait([
      part<DailyVerse?>((r) => r.todayVerse(), (d, v) => d.verse = v),
      part<List<ChurchEvent>>((r) => r.events(), (d, v) => d.events = v),
      part<List<LiveStream>>((r) => r.liveStreams(), (d, v) => d.streams = v),
      part<List<NotificationItem>>((r) => r.notifications(), (d, v) => d.notifications = v),
      part<List<ChurchService>>((r) => r.services(), (d, v) => d.services = v),
      part<List<VideoPlaylist>>((r) => r.playlists(), (d, v) => d.playlists = v),
      part<List<ChannelVideo>>((r) => r.recentVideos(limit: 12), (d, v) => d.videos = v),
      part<DailyQuiz?>((r) => r.dailyQuiz(), (d, v) => d.quiz = v),
      if (!state.guest) part<Poll?>((r) => r.openPoll(), (d, v) => d.poll = v),
      part<Setlist?>((r) => r.todaysSongs(), (d, v) => d.songs = v),
      part<Leaderboard?>((r) => r.leaderboard(limit: 10), (d, v) => d.board = v),
      if (monday) part<Leaderboard?>((r) => r.leaderboard(limit: 3, lastWeek: true), (d, v) => d.lastWeek = v),
      if (appNow().day <= 2) part<Champion?>((r) => r.champion(), (d, v) => d.champion = v),
      if (!state.guest) part<List<BirthdayPromise>>((r) => r.celebrationsToday(), (d, v) => d.celebrations = v),
      // The profile photo may have changed on another phone.
      if (!state.guest) part<void>((r) => state.refreshPhoto(), (d, v) {}),
    ]);
    if (!mounted || gen != _generation) return;
    markLoaded();
    _maybeWelcome();
    setState(() {
      _data.offline = failures >= 7;
      if (!monday) _data.lastWeek = null;
      _shown = true;
    });
    // Reminders the phone sets itself follow what Home just loaded.
    state.scheduleServiceReminders(_data.services, events: _data.events).ignore();
    state.scheduleTriviaReminder(_data.quiz).ignore();
    if (!state.guest) state.askNotificationsOnce().ignore();
  }

  void _openNotification(NotificationItem n) {
    switch (n.kind == 'announcement' ? n.route : n.kind) {
      case 'sermon' || 'watch':
        AppShell.goToTab(context, AppShell.watch);
      case 'prayer':
        openPrayerWall(context);
      case 'reading':
        _openPlan();
      case 'event':
        _push(const EventsScreen());
      default:
        break; // Home, where the bell is.
    }
  }

  void _play(ChannelVideo v) => playVideo(context,
      youtubeId: v.embeddable ? v.id : null, url: 'https://www.youtube.com/watch?v=${v.id}', title: v.title, subtitle: v.preacher);

  void _openPlan() {
    if (needsSignIn(context, 'Sign in to follow a reading plan', icon: Icons.menu_book_outlined)) return;
    _push(const ReadingPlanScreen());
  }

  void _push(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return SafeArea(
      bottom: false,
      child: Builder(
        builder: (context) {
          final data = _shown ? _data : null;
          final unread = data == null ? 0 : state.visibleNotifications(data.notifications).where((n) => !state.readNotifications.contains(n.id)).length;
          return RefreshIndicator(
            color: BethelColors.forest,
            onRefresh: _refresh,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
              // Build (and keep) the whole Home up front: it's a dozen cards, and building them
              // during a fast scroll is what made scrolling stutter.
              cacheExtent: 4000,
              children: [
                V6Greeting(
                  name: state.guest ? 'friend' : state.greetingName,
                  initials: state.guest ? '' : (state.user?.initials ?? ''),
                  photoUrl: state.guest ? '' : state.photoUrl,
                  unread: unread,
                  onBell: () => _push(NotificationsScreen(
                    items: data?.notifications ?? const [],
                    onOpen: _openNotification,
                  )),
                  // Signed in: You (profile, giving, plan, notes). Guest: sign in. More stays the church menu.
                  onAvatar: () => state.guest
                      ? showSignInPrompt(
                          context,
                          title: 'Sign in to Bethel',
                          message: 'Trivia points and streaks, saved songs and notes are kept in your account.',
                        )
                      : Navigator.push(context, MaterialPageRoute(builder: (_) => const YouScreen())),
                ),
                if (state.guest) ...[const SizedBox(height: 20), _SignInNudge(onTap: state.signOut)],
                if (!state.guest && state.continuePlace?.fresh(appNow()) == true) ...[
                  const SizedBox(height: 20),
                  ContinueCard(place: state.continuePlace!),
                ],
                if (data == null) ...[
                  const SizedBox(height: 20),
                  const _HomeSkeleton(),
                ] else ...[
                  if (data.offline) ...[const SizedBox(height: 20), _OfflineNotice(onRetry: _refresh)],
                  if (ChurchSettings.current.maintenance.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    _MaintenanceNotice(text: ChurchSettings.current.maintenance),
                  ],
                  ..._sections(state, data),
                  const SizedBox(height: 32),
                  const FollowUsSection(),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  /// The sections, in the order home_order.dart decides from what is happening now.
  List<Widget> _sections(AppState state, _HomeData data) {
    final now = appNow();
    final live = data.streams.where((s) => s.isLive).firstOrNull;
    // Monthly meetings take a weekly service's place on their day (first Friday: All Night Prayer).
    final next = nextMeeting(data.services.where((s) => !s.isRemote).toList(), data.events, now);
    // Today's online meeting (Bible study on Zoom), counted until 90 minutes after it starts.
    ({ChurchService service, DateTime start})? online;
    for (final s in data.services.where((s) => s.isRemote)) {
      final o = nextOccurrence(s.schedule, now, grace: const Duration(minutes: 90));
      if (o != null && o.hasTime && o.start.year == now.year && o.start.month == now.month && o.start.day == now.day) {
        if (online == null || o.start.isBefore(online.start)) online = (service: s, start: o.start);
      }
    }
    final scheduled = data.streams.where((s) => !s.isLive && s.scheduledStart != null).map((s) => s.scheduledStart!.toLocal()).firstOrNull;
    final nextStart = [next?.when.hasTime == true ? next!.when.start : null, scheduled].whereType<DateTime>().fold<DateTime?>(
        null, (a, b) => a == null || b.isBefore(a) ? b : a);
    // Top card when nothing more urgent is on: the very next service, online ones included.
    final upcoming = nextMeeting(data.services, data.events, now, grace: Duration.zero);
    // An event with a banner is shown by its banner, not again as "today" or "coming up".
    final banner = bannerEvent(data.events, now);
    // "Take off Home" (Church admin › Banners) takes the event off Home completely: no banner,
    // no "today" card, no tile. Its event page and the Events list keep it.
    final events = data.events.where((e) => !identical(e, banner) && !e.bannerHidden).toList();
    final comingUp = comingUpEvent(data.services, events, now);
    // An event shown in the top card (All Night Prayer kept as an event) isn't shown again below.
    final today = eventsToday(data.services, events, now)
        .where((e) => !identical(e, upcoming?.event) && !identical(e, next?.event))
        .toList();
    // Only a recording of a real service is "Missed it?"; a new song says "New song" (home_videos.dart).
    final replay = pickReplay(data.videos, services: data.services, events: data.events, now: now);
    final fresh = pickNewVideo(data.videos, now: now, exceptId: replay?.video.id);
    final quiz = data.quiz;
    final plan = state.plan;
    var planStatus = PlanStatus.none;
    var behindDays = 0;
    if (plan != null) {
      final day = plan.dayFor(now);
      behindDays = state.planProgress.behind(plan, now).length;
      if (day < 1 || day > plan.days) {
        planStatus = PlanStatus.waiting;
      } else if (behindDays > 0) {
        planStatus = PlanStatus.behind;
      } else if (!state.planProgress.dayComplete(plan, day)) {
        planStatus = PlanStatus.today;
      } else {
        planStatus = PlanStatus.done;
      }
    }
    final recap = recapYear(now);
    final recapStats = recap == null ? null : state.yearLog.of(recap);
    final church = ChurchSettings.current;
    final order = applyHomeLayout(orderHome(HomeSignals(
      now: now,
      live: live != null,
      nextStart: nextStart,
      eventToday: today.isNotEmpty,
      lastStreamEnded: replay == null ? null : replay.video.published.add(videoLength(replay.video.duration)),
      newVideo: fresh != null,
      poll: data.poll != null && data.poll!.isOpen(now),
      songs: data.songs?.showing(now) == true,
      yearRecap: recapStats != null && recapStats.days.length >= 3,
      champion: data.champion != null && now.day <= 2,
      birthday: data.celebrations.isNotEmpty,
      triviaTotal: quiz?.total ?? 0,
      triviaDone: quiz?.done ?? 0,
      plan: planStatus,
      guest: state.guest,
      onlineStart: online?.start,
      hasNext: upcoming != null,
      comingUp: comingUp != null,
      banner: banner == null ? BannerPhase.none : banner.isOn(now) ? BannerPhase.during : BannerPhase.before,
    )), order: church.homeOrder, hidden: church.homeHidden, featuresOff: church.featuresOff);
    // The service in the top card is left out of "This week".
    final topService = order.contains(HomeSection.live) || order.contains(HomeSection.startingSoon)
        ? next?.service
        : order.contains(HomeSection.joinOnline) || order.contains(HomeSection.onlineToday)
            ? online?.service
            : order.contains(HomeSection.nextUp)
                ? upcoming?.service
                : null;

    void openTrivia() async {
      if (quiz == null) return;
      final result = await Navigator.push<DailyQuiz>(context, MaterialPageRoute(builder: (_) => TriviaScreen(quiz: quiz)));
      if (result != null && mounted) _refresh();
    }

    void watchLive() {
      if (live == null) return;
      playVideo(context, youtubeId: live.youtubeId, url: live.youtubeUrl, title: live.title, subtitle: live.description, isLive: true);
    }

    Widget? section(HomeSection s) => switch (s) {
          HomeSection.eventBanner => banner == null
              ? null
              : EventBannerCard(event: banner, now: now, live: banner.isOn(now) ? live : null, onWatch: watchLive),
          HomeSection.live => LiveVideoCard(
              stream: live!,
              startedAt: next != null && next.when.hasTime && !next.when.start.isAfter(now) ? next.when.start : null,
              onTap: () => playVideo(context,
                  youtubeId: live.youtubeId, url: live.youtubeUrl, title: live.title, subtitle: live.description, isLive: true),
            ),
          HomeSection.joinOnline => JoinOnlineCard(service: online!.service, start: online.start),
          HomeSection.onlineToday => TopServiceCard(service: online!.service, when: Occurrence(online.start, hasTime: true)),
          HomeSection.startingSoon => next != null ? TopServiceCard(service: next.service, when: next.when) : null,
          HomeSection.nextUp => upcoming == null ? null : TopServiceCard(service: upcoming.service, when: upcoming.when),
          HomeSection.verse => data.verse == null ? null : VerseCard(verse: data.verse!),
          HomeSection.todaysSongs => TodaysSongsCard(setlist: data.songs!),
          HomeSection.eventToday => EventTodayCard(event: today.first),
          HomeSection.poll => PollCard(poll: data.poll!),
          HomeSection.yearRecap => YearRecapCard(year: recap!, stats: recapStats!),
          HomeSection.champion => data.champion == null ? null : ChampionCard(champion: data.champion!),
          HomeSection.birthday => data.celebrations.isEmpty
              ? null
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final (i, c) in data.celebrations.indexed) ...[if (i > 0) const SizedBox(height: 16), BirthdayHomeCard(key: ValueKey('celebration-${c.key}'), promise: c)],
                ]),
          HomeSection.replay => replay == null ? null : ReplayCard(item: replay, onTap: () => _play(replay.video)),
          HomeSection.newVideo => fresh == null ? null : ReplayCard(item: fresh, onTap: () => _play(fresh.video)),
          HomeSection.lastWeekWinners => data.lastWeek == null || data.lastWeek!.top.isEmpty ? null : LeaderboardCard(board: data.lastWeek!, lastWeek: true),
          HomeSection.finalDay => data.board == null
              ? null
              : FinalDayCard(board: data.board!, onPlay: openTrivia, canPlay: quiz != null && !quiz.finished),
          HomeSection.trivia => TriviaCard(quiz: quiz!, onChanged: (_) => _refresh()),
          HomeSection.planBehind => PlanBehindCard(days: behindDays, onOpen: () => _openPlan()),
          HomeSection.planToday || HomeSection.planStart => PlanCard(onOpen: () => _openPlan()),
          HomeSection.thisWeek => WeekTiles(items: weekItems(context, data.services, events, now,
              exclude: topService,
              excludeEvents: {
                if (order.contains(HomeSection.eventToday)) today.first.id,
                if (topService != null && topService.id < 0) -1 - topService.id,
              })),
          HomeSection.comingUp => comingUp == null ? null : ComingUpCard(event: comingUp),
          HomeSection.needPrayer => NeedPrayerRow(onTap: () => openPrayerRequest(context)),
          HomeSection.playlists => data.playlists.isEmpty
              ? null
              : YouTubeShelf(
                  playlists: data.playlists,
                  onOpen: (p) => _push(PlaylistScreen(playlist: p)),
                  onSeeAll: () => AppShell.goToTab(context, AppShell.watch),
                ),
          HomeSection.leaderboard => data.board == null ? null : LeaderboardList(board: data.board!),
          HomeSection.doneToday => DoneTodayRow(
              parts: [
                if (planStatus == PlanStatus.done) 'Reading done',
                if (quiz != null && quiz.finished) 'Trivia ${quiz.right}/${quiz.total}',
                if (state.planProgress.streak(now) > 1) '${state.planProgress.streak(now)}-day streak',
              ],
              onReview: () => quiz != null && quiz.finished ? openTrivia() : _openPlan(),
            ),
        };

    // Cards you tap as a whole sink a little under the finger.
    const pressable = {
      HomeSection.eventBanner, HomeSection.live, HomeSection.startingSoon, HomeSection.nextUp, HomeSection.onlineToday,
      HomeSection.eventToday, HomeSection.replay, HomeSection.newVideo, HomeSection.comingUp, HomeSection.needPrayer, HomeSection.planStart,
    };
    final out = <Widget>[];
    var n = 0;
    for (final s in order) {
      final w = section(s);
      if (w == null) continue;
      out
        ..add(SizedBox(height: out.isEmpty ? 24 : 32))
        ..add(KeyedSubtree(
          key: ValueKey('home-${s.name}'),
          child: EnterFade(index: n++, child: pressable.contains(s) ? PressScale(child: w) : w),
        ));
    }
    return out;
  }
}

class _SignInNudge extends StatelessWidget {
  const _SignInNudge({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    return Pressable(
      onTap: onTap,
      semanticLabel: 'Sign in to save songs and notes',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(color: tk.raised, borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          const RowIcon(Icons.person_outline_rounded),
          const SizedBox(width: 12),
          // The button's label already says this; don't read it twice.
          const Expanded(child: ExcludeSemantics(child: Text('Sign in to save songs and notes'))),
          Text('Sign in', style: t.textTheme.labelLarge?.copyWith(color: t.colorScheme.primary)),
        ]),
      ),
    );
  }
}

/// Church admin › Features › Maintenance message: one line on Home while something is fixed.
class _MaintenanceNotice extends StatelessWidget {
  const _MaintenanceNotice({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(border: Border.all(color: tk.hairline), borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        const RowIcon(Icons.build_outlined),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: t.textTheme.bodyMedium)),
      ]),
    );
  }
}

class _OfflineNotice extends StatelessWidget {
  const _OfflineNotice({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      decoration: BoxDecoration(border: Border.all(color: tk.hairline), borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        const RowIcon(Icons.wifi_off_rounded),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('You’re offline', style: t.textTheme.titleSmall),
            const SizedBox(height: 2),
            Text('Couldn’t reach the church. Downloaded songs still work.', style: t.textTheme.bodySmall),
          ]),
        ),
        TextButton(onPressed: onRetry, child: const Text('Retry')),
      ]),
    );
  }
}

/// Verse of the day on the gold card. English first; swipe (or tap తెలుగు) for Telugu.
/// Text comes from the church's verse when it has text, otherwise from the bundled KJV and Telugu Bibles.
class VerseCard extends StatefulWidget {
  const VerseCard({super.key, required this.verse});
  final DailyVerse verse;

  @override
  State<VerseCard> createState() => _VerseCardState();
}

class _VerseCardState extends State<VerseCard> {
  bool _te = false;
  bool _forward = true;
  late Future<String?> _english = _loadEnglish();

  // The Telugu text loads only when someone asks for it (taps తెలుగు or swipes). Loading it
  // meant unpacking the whole Telugu Bible on every app start, the biggest cost of opening
  // the app, for a text most people don't switch to.
  String? _telugu;
  bool _loadingTe = false;

  @override
  void didUpdateWidget(VerseCard old) {
    super.didUpdateWidget(old);
    if (old.verse.id != widget.verse.id || old.verse.reference != widget.verse.reference) {
      _english = _loadEnglish();
      _telugu = null;
      _te = false;
    }
  }

  /// The verse's own text when it has one (no Bible to open); otherwise from the KJV.
  Future<String?> _loadEnglish() async {
    final v = widget.verse;
    final own = (v.text?.trim().isNotEmpty ?? false) ? v.text!.trim() : null;
    if (own != null) return own;
    final ref = parseBibleRef(v.reference);
    if (ref == null) return null;
    try {
      return await biblePassage(BibleVersion.kjv, ref);
    } catch (err, st) {
      logQuietly('home_screen:498', err, st);
      return null;
    }
  }

  Future<void> _loadTelugu() async {
    final ref = parseBibleRef(widget.verse.reference);
    if (ref == null || _loadingTe || _telugu != null) return;
    setState(() => _loadingTe = true);
    String? te;
    try {
      te = await biblePassage(BibleVersion.te, ref);
    } catch (err, st) {
      logQuietly('home_screen:510', err, st);
    }
    if (!mounted) return;
    setState(() {
      _loadingTe = false;
      _telugu = te;
      if (te == null) _te = false; // couldn't load: stay in English
    });
  }

  void _show(bool te) {
    if (te == _te) return;
    setState(() {
      _forward = te;
      _te = te;
    });
    if (te && _telugu == null) _loadTelugu();
  }

  String _teRef(BibleRef r) => '${bibleBooks[r.book].teName} ${r.chapter}:${r.from}${r.to > r.from ? '–${r.to}' : ''}';

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final verse = widget.verse;
    final ref = verse.reference ?? '';
    final parsed = parseBibleRef(ref);
    final liked = state.isVerseLiked(verse.id);
    final likes = verse.likes + (liked ? 1 : 0);
    return FutureBuilder<String?>(
      future: _english,
      builder: (context, snap) {
        final en = snap.data ?? ((verse.text?.trim().isNotEmpty ?? false) ? verse.text!.trim() : null);
        final te = _telugu;
        // Every verse with a Bible reference has a Telugu text: offer the switch straight away.
        final hasTe = parsed != null;
        final showTe = _te && te != null;
        final text = showTe ? te : en;
        // English / తెలుగు segmented toggle on a light wash.
        Widget lang(String label, bool isTe) => Semantics(
              button: true,
              selected: showTe == isTe,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _show(isTe),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: showTe == isTe ? BethelColors.card : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(label,
                      style: TextStyle(
                        fontSize: BethelType.caption,
                        fontWeight: isTe ? FontWeight.w400 : FontWeight.w600,
                        fontFamily: isTe ? BethelFonts.telugu : null,
                        color: showTe == isTe ? BethelColors.verseInk : BethelColors.verseLabel,
                      )),
                ),
              ),
            );
        return Pressable(
          semanticLabel: 'Verse of the day. Opens past verses.',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VerseArchiveScreen())),
          child: Container(
            padding: const EdgeInsets.fromLTRB(22, 22, 12, 12),
            decoration: BoxDecoration(color: BethelColors.brassLight, borderRadius: BorderRadius.circular(24)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Row(children: [
                  const Expanded(
                    child: Text('Verse of the day', style: TextStyle(fontSize: BethelType.caption, color: BethelColors.verseLabel)),
                  ),
                  if (hasTe)
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(color: const Color(0x66FFFFFF), borderRadius: BorderRadius.circular(10)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        lang('English', false),
                        lang('తెలుగు', true),
                        if (_loadingTe)
                          const Padding(
                            padding: EdgeInsets.only(left: 4, right: 4),
                            child: SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.5, color: BethelColors.verseInk)),
                          ),
                      ]),
                    ),
                ]),
              ),
              const SizedBox(height: 14),
              if (text == null)
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: BethelImage(verse.image ?? '', height: 180, radius: 12),
                )
              else
                GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragEnd: hasTe
                      ? (d) {
                          final v = d.primaryVelocity ?? 0;
                          if (v.abs() > 150) _show(!_te);
                        }
                      : null,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: AnimatedSwitcher(
                      duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 260),
                      transitionBuilder: (child, a) {
                        final incoming = child.key == ValueKey(showTe);
                        final from = Offset((incoming == _forward) ? 0.15 : -0.15, 0);
                        return FadeTransition(
                          opacity: a,
                          child: SlideTransition(position: Tween(begin: from, end: Offset.zero).animate(a), child: child),
                        );
                      },
                      layoutBuilder: (current, previous) => Stack(alignment: Alignment.topLeft, children: [...previous, if (current != null) current]),
                      child: Text('“$text”',
                          key: ValueKey(showTe),
                          style: showTe
                              ? const TextStyle(fontFamily: BethelFonts.telugu, fontSize: 19, height: 1.75, color: BethelColors.verseInk)
                              : const TextStyle(fontFamily: BethelFonts.display, fontSize: 25, height: 1.35, color: BethelColors.verseInk)),
                    ),
                  ),
                ),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  child: Text(
                    showTe && parsed != null ? '${_teRef(parsed)} · తెలుగు' : (ref.isEmpty ? 'KJV' : '$ref · KJV'),
                    style: const TextStyle(
                        fontSize: BethelType.caption,
                        fontWeight: FontWeight.w600,
                        color: BethelColors.verseLabel,
                        fontFamilyFallback: [BethelFonts.telugu]),
                  ),
                ),
                Semantics(
                  button: true,
                  selected: liked,
                  label: liked ? 'Liked, $likes likes' : 'Like, $likes likes',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => needsSignIn(context, 'Sign in to like the verse', icon: Icons.favorite_border_rounded) ? null : state.toggleVerseLike(verse.id),
                    child: SizedBox(
                      height: 44,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: ExcludeSemantics(
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            PopSwitch(
                                child: Icon(liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                                    key: ValueKey(liked), size: 18, color: BethelColors.verseInk)),
                            if (likes > 0) ...[
                              const SizedBox(width: 6),
                              Text('$likes',
                                  style: const TextStyle(fontSize: BethelType.caption, fontWeight: FontWeight.w600, color: BethelColors.verseInk)),
                            ],
                          ]),
                        ),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Share verse',
                  onPressed: () => shareVerse(context, verse, text: text, reference: showTe && parsed != null ? _teRef(parsed) : null),
                  icon: const Icon(Icons.ios_share_rounded, size: 18, color: BethelColors.verseInk),
                ),
              ]),
            ]),
          ),
        );
      },
    );
  }
}

Future<void> shareVerse(BuildContext context, DailyVerse verse, {String? text, String? reference}) async {
  AppScope.read(context).repo.shareVerse(verse.id).ignore();
  final ref = reference ?? verse.reference ?? '';
  final body = text ?? verse.text?.trim();
  final share = (body?.isNotEmpty ?? false)
      ? '“$body”\n$ref${reference == null ? ' (KJV)' : ''}\n\nVerse of the day · Bethel Prayer House'
      : 'Verse of the day $ref · Bethel Prayer House';
  final box = context.findRenderObject() as RenderBox?;
  await SharePlus.instance.share(ShareParams(
    text: share,
    sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
  ));
}

class _HomeSkeleton extends StatelessWidget {
  const _HomeSkeleton();

  @override
  Widget build(BuildContext context) {
    Widget row(double lead) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(children: [
            SkeletonBox(width: lead, height: lead == 24 ? 24 : 48),
            const SizedBox(width: 16),
            const Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                FractionallySizedBox(widthFactor: 0.7, child: SkeletonBox(height: 14)),
                SizedBox(height: 8),
                FractionallySizedBox(widthFactor: 0.45, child: SkeletonBox(height: 12)),
              ]),
            ),
          ]),
        );
    return Semantics(
      label: 'Loading',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SkeletonBox(height: 188, radius: 20),
        const SizedBox(height: 24),
        const SkeletonBox(width: 140, height: 20),
        row(44),
        row(44),
        const SizedBox(height: 20),
        const SkeletonBox(width: 120, height: 20),
        row(24),
        row(24),
      ]),
    );
  }
}
