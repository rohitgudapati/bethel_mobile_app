import 'package:flutter/material.dart';

import '../widgets/motion.dart';
import '../widgets/notch_bar.dart';
import '../app/app_state.dart';
import '../app/clock.dart';
import '../app/launch.dart';
import '../app/resume_home.dart';
import '../widgets/bethel_app_bar.dart' show RouteTrail;
import '../data/models.dart';
import '../events/event_screen.dart';
import 'events_screen.dart';
import 'home_screen.dart';
import 'more_screen.dart';
import 'prayer_screen.dart';
import 'bible_reader_screen.dart';
import 'songs_screen.dart';
import 'update_needed.dart';
import 'watch_screen.dart';

/// Bottom navigation: Songs · Watch · Home (centre) · Bible · More. Opens on Home.
/// (Prayer moved out of the tab bar: Home's "Need prayer?" card and More › Prayer.)
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  static const songs = 0, watch = 1, home = 2, bible = 3, more = 4;

  static void goToTab(BuildContext context, int index) =>
      context.findAncestorStateOfType<_AppShellState>()?.select(index);

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  int _index = LaunchOptions.tabs.indexOf(LaunchOptions.startTab ?? 'home');

  /// Tabs are built the first time they're opened (the Bible text loads only when needed).
  late final Set<int> _opened = {_index};

  void select(int i) => setState(() {
        _index = i;
        _opened.add(i);
      });

  AppState? _state;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = AppScope.read(context);
    if (!identical(s, _state)) {
      _state?.openRoute.removeListener(_route);
      _state = s..openRoute.addListener(_route);
      if (s.openRoute.value != null) WidgetsBinding.instance.addPostFrameCallback((_) => _route());
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _state?.openRoute.removeListener(_route);
    super.dispose();
  }

  /// Away this long, the app opens on Home with fresh data (wireframe AA5).
  static const backToHomeAfter = Duration(minutes: 30);
  DateTime? _awaySince;

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused || s == AppLifecycleState.hidden) {
      _awaySince ??= appNow();
    } else if (s == AppLifecycleState.resumed) {
      final since = _awaySince;
      _awaySince = null;
      if (since != null && appNow().difference(since) >= backToHomeAfter) _backToHome();
    }
  }

  /// Closes what the member was reading and shows Home, offering a way back. Anything else
  /// (giving, writing, a video, a form, a sheet) stays exactly as it was.
  void _backToHome() {
    final state = _state;
    if (state == null || !mounted) return;
    final top = RouteTrail.instance.top;
    ContinuePlace? place;
    if (top == null || top.isFirst) {
      if (_index == AppShell.home) return;
      if (_index == AppShell.watch) return; // a video may be playing in the Watch tab
      if (_index == AppShell.bible && !state.guest) {
        place = ContinuePlace.bible(book: state.bibleBook, chapter: state.bibleChapter, at: appNow());
      }
    } else {
      final mark = ResumeMarks.of(top);
      if (mark == null) return;
      // Only when every screen above the tabs may close.
      if (!RouteTrail.instance.allClosable) return;
      place = state.guest ? null : mark();
    }
    if (place != null) state.setContinue(place);
    Navigator.of(context).popUntil((r) => r.isFirst);
    select(AppShell.home);
  }

  /// A tapped notification (or a link inside the app) asked for a screen.
  void _route() {
    final r = _state?.openRoute.value;
    if (r == null || !mounted) return;
    _state!.openRoute.value = null;
    Navigator.of(context).popUntil((route) => route.isFirst);
    switch (r) {
      case 'live' || 'watch':
        select(AppShell.watch);
      case 'prayer':
        select(AppShell.more);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) openPrayerWall(context);
        });
      case 'calendar' || 'services':
        select(AppShell.home);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.of(context).push(MaterialPageRoute(builder: (_) => const EventsScreen()));
        });
      case final String e when e.startsWith('event:'):
        select(AppShell.home);
        _openEvent(e.substring(6));
      default:
        // Trivia, the reading plan and the rest: all start from Home.
        select(AppShell.home);
    }
  }

  /// A notification about an event opens its page (or the Calendar, if it's gone).
  Future<void> _openEvent(String docId) async {
    List<ChurchEvent> all;
    try {
      all = await _state!.repo.events();
    } catch (_) {
      all = const [];
    }
    if (!mounted) return;
    final e = all.where((x) => x.docId == docId).firstOrNull;
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => e == null ? const EventsScreen() : EventScreen(event: e)));
  }

  static const _tabs = <Widget>[
    SongsScreen(),
    WatchScreen(),
    HomeScreen(),
    BibleReaderScreen(asTab: true),
    MoreScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AppScope.read(context).updateNeeded,
      builder: (context, old, shell) => old ? const UpdateNeededScreen() : shell!,
      child: _shell(context),
    );
  }

  Widget _shell(BuildContext context) {
    return Scaffold(
      body: TabFade(index: _index, child: IndexedStack(index: _index, children: [
        for (var i = 0; i < _tabs.length; i++) _opened.contains(i) ? _tabs[i] : const SizedBox.shrink(),
      ])),
      // Wireframe 15g: dark bar with a curve under the open tab and a gold circle rising out of it.
      bottomNavigationBar: NotchBar(
        index: _index,
        onSelect: select,
        tabs: const [
          NotchTab(icon: Icons.library_music_outlined, selectedIcon: Icons.library_music_rounded, label: 'Songs'),
          NotchTab(icon: Icons.play_circle_outline, selectedIcon: Icons.play_circle_rounded, label: 'Watch'),
          NotchTab(icon: Icons.home_outlined, selectedIcon: Icons.home_rounded, label: 'Home'),
          NotchTab(icon: Icons.menu_book_outlined, selectedIcon: Icons.menu_book_rounded, label: 'Bible'),
          NotchTab(icon: Icons.grid_view_outlined, selectedIcon: Icons.grid_view_rounded, label: 'More'),
        ],
      ),
    );
  }
}
