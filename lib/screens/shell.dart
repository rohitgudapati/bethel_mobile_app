import 'package:flutter/material.dart';

import '../app/launch.dart';
import '../app/theme.dart';
import 'home_screen.dart';
import 'more_screen.dart';
import 'bible_reader_screen.dart';
import 'songs_screen.dart';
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

class _AppShellState extends State<AppShell> {
  int _index = LaunchOptions.tabs.indexOf(LaunchOptions.startTab ?? 'home');

  /// Tabs are built the first time they're opened (the Bible text loads only when needed).
  late final Set<int> _opened = {_index};

  void select(int i) => setState(() {
        _index = i;
        _opened.add(i);
      });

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
      body: IndexedStack(index: _index, children: [
        for (var i = 0; i < _tabs.length; i++) _opened.contains(i) ? _tabs[i] : const SizedBox.shrink(),
      ]),
      // Flat tab bar with a hairline on top; Forest (Sage in dark mode) marks the selected tab.
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: BethelTokens.of(context).hairline))),
        child: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: select,
          destinations: const [
            NavigationDestination(
                icon: Icon(Icons.library_music_outlined), selectedIcon: Icon(Icons.library_music_rounded), label: 'Songs'),
            NavigationDestination(
                icon: Icon(Icons.play_circle_outline), selectedIcon: Icon(Icons.play_circle_rounded), label: 'Watch'),
            NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Home'),
            NavigationDestination(icon: Icon(Icons.menu_book_outlined), selectedIcon: Icon(Icons.menu_book_rounded), label: 'Bible'),
            NavigationDestination(
                icon: Icon(Icons.grid_view_outlined), selectedIcon: Icon(Icons.grid_view_rounded), label: 'More'),
          ],
        ),
      ),
    );
  }
}
