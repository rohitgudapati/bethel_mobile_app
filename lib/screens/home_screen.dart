import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../admin/admin_store.dart' show adminChanges;
import '../app/app_state.dart';
import 'appearance_screen.dart';
import '../app/theme.dart';
import '../data/models.dart';
import '../bible/bible_text.dart';
import '../bible/books.dart';
import '../widgets/motion.dart';
import '../widgets/common.dart';
import '../widgets/sign_in_prompt.dart';
import '../app/clock.dart';
import '../home/home_order.dart';
import '../home/home_videos.dart';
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

/// Everything Home shows, loaded together so the screen appears in one go.
class _HomeData {
  _HomeData({
    required this.verse,
    required this.events,
    required this.streams,
    required this.notifications,
    required this.services,
    required this.playlists,
    required this.videos,
    required this.quiz,
    required this.board,
    required this.lastWeek,
    required this.offline,
  });

  final DailyVerse? verse;
  final List<ChurchEvent> events;
  final List<LiveStream> streams;
  final List<NotificationItem> notifications;
  final List<ChurchService> services;
  final List<VideoPlaylist> playlists;

  /// The most recent recorded live stream (for "Missed it?").
  /// The channel's newest videos (Home picks "Missed it?" and "New song" from them).
  final List<ChannelVideo> videos;
  final DailyQuiz? quiz;
  final Leaderboard? board;

  /// Last week's final standings (loaded on Mondays).
  final Leaderboard? lastWeek;

  /// Nothing could be loaded: show the offline notice.
  final bool offline;
}

/// Home: greeting, verse of the day, a live card while the service streams, what's coming up,
/// and where to pick up (reading plan, latest message).
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late Future<_HomeData> _future = _load();

  @override
  void initState() {
    super.initState();
    adminChanges.addListener(_adminChanged);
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

  Future<_HomeData> _load() async {
    final repo = AppScope.read(context).repo;
    var failures = 0;
    Future<T> safe<T>(Future<T> Function() load, T fallback) async {
      try {
        return await load();
      } catch (_) {
        failures++;
        return fallback;
      }
    }

    final state = AppScope.read(context);
    final monday = appNow().weekday == DateTime.monday;
    final results = await Future.wait<Object?>([
      safe<DailyVerse?>(() => repo.todayVerse(), null),
      safe<List<ChurchEvent>>(() => repo.events(), const []),
      safe<List<LiveStream>>(() => repo.liveStreams(), const []),
      safe<List<NotificationItem>>(() => repo.notifications(), const []),
      safe<List<ChurchService>>(() => repo.services(), const []),
      safe<List<VideoPlaylist>>(() => repo.playlists(), const []),
      safe<List<ChannelVideo>>(() => repo.recentVideos(limit: 12), const []),
      safe<DailyQuiz?>(() => repo.dailyQuiz(), null),
      safe<Leaderboard?>(() => repo.leaderboard(limit: 10), null),
      if (monday) safe<Leaderboard?>(() => repo.leaderboard(limit: 3, lastWeek: true), null),
    ]);
    // Reminders the phone sets itself follow what Home just loaded.
    state.scheduleServiceReminders(results[4] as List<ChurchService>).ignore();
    state.scheduleTriviaReminder(results[7] as DailyQuiz?).ignore();
    if (!state.guest) state.askNotificationsOnce().ignore();
    return _HomeData(
      verse: results[0] as DailyVerse?,
      events: results[1] as List<ChurchEvent>,
      streams: results[2] as List<LiveStream>,
      notifications: results[3] as List<NotificationItem>,
      services: results[4] as List<ChurchService>,
      playlists: results[5] as List<VideoPlaylist>,
      videos: results[6] as List<ChannelVideo>,
      quiz: results[7] as DailyQuiz?,
      board: results[8] as Leaderboard?,
      lastWeek: monday ? results[9] as Leaderboard? : null,
      offline: failures >= 7,
    );
  }

  Future<void> _refresh() async {
    final f = _load();
    setState(() { _future = f; });
    await f;
  }

  void _openNotification(String kind) {
    switch (kind) {
      case 'sermon':
        AppShell.goToTab(context, AppShell.watch);
      case 'prayer':
        openPrayerWall(context);
      case 'reading':
        _openPlan();
      default:
        _push(const EventsScreen());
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
      child: FutureBuilder<_HomeData>(
        future: _future,
        builder: (context, snap) {
          final data = snap.data;
          final unread = data == null ? 0 : data.notifications.where((n) => !state.readNotifications.contains(n.id)).length;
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
                if (data == null) ...[
                  const SizedBox(height: 20),
                  const _HomeSkeleton(),
                ] else ...[
                  if (data.offline) ...[const SizedBox(height: 20), _OfflineNotice(onRetry: _refresh)],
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
    final next = nextService(data.services.where((s) => !s.isOnline).toList(), now);
    // Today's online meeting (Bible study on Zoom), counted until 90 minutes after it starts.
    ({ChurchService service, DateTime start})? online;
    for (final s in data.services.where((s) => s.isOnline)) {
      final o = nextOccurrence(s.schedule, now, grace: const Duration(minutes: 90));
      if (o != null && o.hasTime && o.start.year == now.year && o.start.month == now.month && o.start.day == now.day) {
        if (online == null || o.start.isBefore(online.start)) online = (service: s, start: o.start);
      }
    }
    final scheduled = data.streams.where((s) => !s.isLive && s.scheduledStart != null).map((s) => s.scheduledStart!.toLocal()).firstOrNull;
    final nextStart = [next?.when.hasTime == true ? next!.when.start : null, scheduled].whereType<DateTime>().fold<DateTime?>(
        null, (a, b) => a == null || b.isBefore(a) ? b : a);
    // Top card when nothing more urgent is on: the very next service, online ones included.
    final upcoming = nextService(data.services, now, grace: Duration.zero);
    // An event with a banner is shown by its banner, not again as "today" or "coming up".
    final banner = bannerEvent(data.events, now);
    // "Take off Home" (Church admin › Banners) takes the event off Home completely: no banner,
    // no "today" card, no tile. Its event page and the Events list keep it.
    final events = data.events.where((e) => !identical(e, banner) && !e.bannerHidden).toList();
    final comingUp = comingUpEvent(data.services, events, now);
    final today = eventsToday(data.services, events, now);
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
    final order = orderHome(HomeSignals(
      now: now,
      live: live != null,
      nextStart: nextStart,
      eventToday: today.isNotEmpty,
      lastStreamEnded: replay == null ? null : replay.video.published.add(videoLength(replay.video.duration)),
      newVideo: fresh != null,
      triviaTotal: quiz?.total ?? 0,
      triviaDone: quiz?.done ?? 0,
      plan: planStatus,
      guest: state.guest,
      onlineStart: online?.start,
      hasNext: upcoming != null,
      comingUp: comingUp != null,
      banner: banner == null ? BannerPhase.none : banner.isOn(now) ? BannerPhase.during : BannerPhase.before,
    ));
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
          HomeSection.eventToday => EventTodayCard(event: today.first),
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
              exclude: topService, excludeEvents: order.contains(HomeSection.eventToday) ? {today.first.id} : const {})),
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
      // Offered once, right under the verse: bigger text for anyone who finds the default small.
      if (s == HomeSection.verse && !state.askedTextSize) {
        out
          ..add(const SizedBox(height: 16))
          ..add(_TextSizeTip(
            onYes: () {
              state.dismissTextSizeTip();
              _push(const AppearanceScreen());
            },
            onNo: state.dismissTextSizeTip,
          ));
      }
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
  late Future<(String?, String?)> _texts = _load();

  @override
  void didUpdateWidget(VerseCard old) {
    super.didUpdateWidget(old);
    if (old.verse.id != widget.verse.id || old.verse.reference != widget.verse.reference) _texts = _load();
  }

  Future<(String?, String?)> _load() async {
    final v = widget.verse;
    final ref = parseBibleRef(v.reference);
    String? en = (v.text?.trim().isNotEmpty ?? false) ? v.text!.trim() : null;
    String? te;
    if (ref != null) {
      try {
        en ??= await biblePassage(BibleVersion.kjv, ref);
        te = await biblePassage(BibleVersion.te, ref);
      } catch (_) {}
    }
    return (en, te);
  }

  void _show(bool te) {
    if (te == _te) return;
    setState(() {
      _forward = te;
      _te = te;
    });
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
    return FutureBuilder<(String?, String?)>(
      future: _texts,
      builder: (context, snap) {
        final en = snap.data?.$1 ?? ((verse.text?.trim().isNotEmpty ?? false) ? verse.text!.trim() : null);
        final te = snap.data?.$2;
        final hasTe = te != null;
        final showTe = _te && hasTe;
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
                      child: Row(mainAxisSize: MainAxisSize.min, children: [lang('English', false), lang('తెలుగు', true)]),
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

/// "Need bigger text?" Shown once on Home; either answer hides it for good.
class _TextSizeTip extends StatelessWidget {
  const _TextSizeTip({required this.onYes, required this.onNo});

  final VoidCallback onYes;
  final VoidCallback onNo;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    return Container(
      key: const ValueKey('text-size-tip'),
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
      decoration: BoxDecoration(color: tk.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: tk.hairline)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.text_increase_rounded, color: t.colorScheme.primary),
          const SizedBox(width: 10),
          Expanded(child: Text('Need bigger text?', style: t.textTheme.titleMedium)),
        ]),
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.only(left: 34, right: 8),
          child: Text('Make the words larger or bolder everywhere in the app.', style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
        ),
        Wrap(alignment: WrapAlignment.end, children: [
          TextButton(onPressed: onNo, child: const Text('No thanks')),
          TextButton(onPressed: onYes, child: const Text('Make text bigger')),
        ]),
      ]),
    );
  }
}
