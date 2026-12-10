import 'package:flutter/material.dart';

import '../widgets/motion.dart';
import '../widgets/notch_bar.dart';
import '../app/app_state.dart';
import '../app/launch.dart';
import 'home_screen.dart';
import 'more_screen.dart';
import 'prayer_screen.dart';
import 'bible_reader_screen.dart';
import 'songs_screen.dart';
import 'watch_screen.dart';

/// Bottom navigation: Songs · Watch · Home (centre) · Bible · More. Opens on Home.
/// (Prayer moved out of the tab bar: Home's "Need prayer?" card and More › Prayer.)
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  static const songs = 0, watch = 1, home = 2, bible = 3, more = 4;

  /// How tall the soft fade above the bottom bar is.
  static const fadeHeight = 32.0;

  static void goToTab(BuildContext context, int index) =>
      context.findAncestorStateOfType<_AppShellState>()?.select(index);

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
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
  void dispose() {
    _state?.openRoute.removeListener(_route);
    super.dispose();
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
      default:
        // Events, services, trivia, the reading plan: all start from Home.
        select(AppShell.home);
    }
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
    return Scaffold(
      body: Stack(children: [
        Positioned.fill(
          child: TabFade(index: _index, child: IndexedStack(index: _index, children: [
            for (var i = 0; i < _tabs.length; i++) _opened.contains(i) ? _tabs[i] : const SizedBox.shrink(),
          ])),
        ),
        // A soft fade just above the bar: content melts into the page instead of being cut off,
        // and the gold circle sits on a calm area. It doesn't take taps.
        const Positioned(left: 0, right: 0, bottom: 0, height: AppShell.fadeHeight, child: BarFade()),
      ]),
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

/// The fade above the bottom bar: clear at the top, the page colour at the bar.
class BarFade extends StatelessWidget {
  const BarFade({super.key});

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [bg.withValues(alpha: 0), bg.withValues(alpha: 0.55), bg.withValues(alpha: 0.92)],
            stops: const [0, 0.6, 1],
          ),
        ),
      ),
    );
  }
}
