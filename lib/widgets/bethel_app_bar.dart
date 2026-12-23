import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_state.dart';

/// Keeps the list of open screens (pages only, not dialogs or sheets), so a deep screen
/// knows how far it is from the tabs and can offer a way back.
class RouteTrail extends NavigatorObserver {
  RouteTrail._();
  static final instance = RouteTrail._();

  final List<Route<dynamic>> _pages = [];
  final Map<Route<dynamic>, String> _titles = {};

  /// Every open route, sheets and dialogs too, newest last.
  final List<Route<dynamic>> _all = [];

  /// The route on top (a sheet or dialog when one is open), or null before the first.
  Route<dynamic>? get top => _all.isEmpty ? null : _all.last;

  /// Whether every route above the tabs marked itself as safe to close on return
  /// (`ResumeMarks`). Set by resume_home.dart.
  static bool Function(Route<dynamic>) closable = (_) => false;

  bool get allClosable => _all.skip(1).every(closable);

  /// 0 for the tabs, 1 for the first screen opened from a tab, and so on.
  int depthOf(Route<dynamic>? r) => r == null ? 0 : _pages.indexOf(r);

  void _title(Route<dynamic> r, String t) => _titles[r] = t;

  /// Names the screen [context] is on, for the "Go back to" list (screens without a [BethelAppBar] title).
  static void name(BuildContext context, String title) {
    final r = ModalRoute.of(context);
    if (r != null && title.isNotEmpty) instance._titles[r] = title;
  }

  /// The screens between the tabs and [r] (not counting [r]), nearest first.
  List<(Route<dynamic>, String)> before(Route<dynamic> r) {
    final i = _pages.indexOf(r);
    if (i <= 1) return const [];
    return [for (var k = i - 1; k >= 1; k--) if (_pages[k].isActive) (_pages[k], _titles[_pages[k]] ?? 'Back')];
  }

  void _drop(Route<dynamic>? r) {
    _pages.remove(r);
    _titles.remove(r);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    // A navigator's first screen: start a fresh list (an app rebuilt from scratch).
    if (previousRoute == null) {
      _pages.clear();
      _titles.clear();
      _all.clear();
    }
    if (route is PageRoute) _pages.add(route);
    _all.add(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _drop(route);
    _all.remove(route);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _drop(route);
    _all.remove(route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final i = oldRoute == null ? -1 : _pages.indexOf(oldRoute);
    _drop(oldRoute);
    if (newRoute is PageRoute) i >= 0 ? _pages.insert(i, newRoute) : _pages.add(newRoute);
    final j = oldRoute == null ? -1 : _all.indexOf(oldRoute);
    _all.remove(oldRoute);
    if (newRoute != null) j >= 0 ? _all.insert(j, newRoute) : _all.add(newRoute);
  }
}

/// The app's top bar. The same as [AppBar], plus, on screens three or more taps from
/// the tabs, a Home button; and on any screen two or more deep, holding the back
/// arrow lists the screens on the way back so one tap jumps there.
class BethelAppBar extends StatelessWidget implements PreferredSizeWidget {
  const BethelAppBar({
    super.key,
    this.title,
    this.actions,
    this.leading,
    this.bottom,
    this.automaticallyImplyLeading = true,
    this.backgroundColor,
    this.foregroundColor,
    this.surfaceTintColor,
    this.elevation,
    this.scrolledUnderElevation,
    this.centerTitle,
    this.titleSpacing,
    this.toolbarHeight,
    this.leadingWidth,
    this.flexibleSpace,
    this.systemOverlayStyle,
    this.titleTextStyle,
    this.iconTheme,
    this.actionsIconTheme,
    this.shape,
    this.shadowColor,
    this.primary = true,
    this.trailTitle,
    this.homeFrom = homeDepth,
  });

  final Widget? title;
  final List<Widget>? actions;
  final Widget? leading;
  final PreferredSizeWidget? bottom;
  final bool automaticallyImplyLeading;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final Color? surfaceTintColor;
  final double? elevation;
  final double? scrolledUnderElevation;
  final bool? centerTitle;
  final double? titleSpacing;
  final double? toolbarHeight;
  final double? leadingWidth;
  final Widget? flexibleSpace;
  final SystemUiOverlayStyle? systemOverlayStyle;
  final TextStyle? titleTextStyle;
  final IconThemeData? iconTheme;
  final IconThemeData? actionsIconTheme;
  final ShapeBorder? shape;
  final Color? shadowColor;
  final bool primary;

  /// The name in the "Go back to" list when [title] is not plain text (e.g. the song's title).
  final String? trailTitle;

  /// Screens this many taps from the tabs get the Home button.
  static const homeDepth = 3;

  /// How deep this screen must be for the Home button ([homeDepth] unless set): a song page
  /// gets it from two deep (Songs › book › song), as it did before books opened on By number.
  final int homeFrom;

  @override
  Size get preferredSize => Size.fromHeight((toolbarHeight ?? kToolbarHeight) + (bottom?.preferredSize.height ?? 0));

  String get _titleText => trailTitle ?? switch (title) {
        Text(:final data?) => data,
        _ => 'Back',
      };

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context);
    final trail = RouteTrail.instance;
    final depth = trail.depthOf(route);
    if (route != null && depth >= 0) trail._title(route, _titleText);
    final canBack = leading == null && automaticallyImplyLeading && (route?.canPop ?? false);
    return AppBar(
      title: title,
      leading: canBack && depth >= 2 ? _TrailBackButton(route: route!, title: _titleText) : leading,
      automaticallyImplyLeading: automaticallyImplyLeading,
      actions: [
        ...?actions,
        if (depth >= homeFrom)
          IconButton(
            key: const ValueKey('go-home'),
            tooltip: 'Home',
            icon: const Icon(Icons.home_outlined),
            onPressed: () => goHome(context, from: _titleText),
          ),
      ],
      bottom: bottom,
      backgroundColor: backgroundColor,
      foregroundColor: foregroundColor,
      surfaceTintColor: surfaceTintColor,
      elevation: elevation,
      scrolledUnderElevation: scrolledUnderElevation,
      centerTitle: centerTitle,
      titleSpacing: titleSpacing,
      toolbarHeight: toolbarHeight,
      leadingWidth: leadingWidth,
      flexibleSpace: flexibleSpace,
      systemOverlayStyle: systemOverlayStyle,
      titleTextStyle: titleTextStyle,
      iconTheme: iconTheme,
      actionsIconTheme: actionsIconTheme,
      shape: shape,
      shadowColor: shadowColor,
      primary: primary,
    );
  }
}

/// Screens where leaving would lose typing (Add…, Edit…, New…) ask first.
bool _isForm(String title) => RegExp(r'^(Add|Edit|New|Write|Change)\b').hasMatch(title);

Future<bool> _okToLeave(BuildContext context, String from) async {
  if (!_isForm(from)) return true;
  return await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Leave without saving?'),
          content: const Text('Anything you typed here and did not save will be lost.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Stay')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Leave')),
          ],
        ),
      ) ==
      true;
}

/// Closes every open screen and shows the Home tab.
Future<void> goHome(BuildContext context, {String from = ''}) async {
  if (!await _okToLeave(context, from) || !context.mounted) return;
  // The tab bar listens for this, closes the open screens and switches to Home.
  AppScope.read(context).openRoute.value = 'home';
}

class _TrailBackButton extends StatelessWidget {
  const _TrailBackButton({required this.route, required this.title});

  final ModalRoute<dynamic> route;
  final String title;

  Future<void> _jump(BuildContext context) async {
    final stops = RouteTrail.instance.before(route);
    HapticFeedback.selectionClick();
    final picked = await showModalBottomSheet<Object>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text('Go back to', style: Theme.of(ctx).textTheme.titleMedium),
          ),
          for (final (r, t) in stops)
            ListTile(leading: const Icon(Icons.arrow_back_rounded), title: Text(t), onTap: () => Navigator.pop(ctx, r)),
          ListTile(leading: const Icon(Icons.home_outlined), title: const Text('Home'), onTap: () => Navigator.pop(ctx, 'home')),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (picked == null || !context.mounted) return;
    if (picked == 'home') return goHome(context, from: title);
    if (picked is Route && await _okToLeave(context, title) && context.mounted) {
      Navigator.of(context).popUntil((r) => r == picked);
    }
  }

  @override
  // No tooltip: on phones a tooltip takes the long press for itself.
  Widget build(BuildContext context) => Semantics(
        label: 'Back',
        hint: 'Hold to go back further',
        child: GestureDetector(
          onLongPress: () => _jump(context),
          child: IconButton(
            key: const ValueKey('trail-back'),
            icon: const BackButtonIcon(),
            onPressed: () => Navigator.maybePop(context),
          ),
        ),
      );
}
