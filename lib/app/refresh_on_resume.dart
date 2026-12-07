import 'package:flutter/widgets.dart';

/// Reloads a screen's data when the app comes back to the front after a while away, so
/// changes an admin made (a new song, an edited event) reach phones without a restart.
///
/// Mix into a State and implement [refreshOnResume]. It runs when the app returns after at
/// least [refreshAfter] since the last load; call [markLoaded] after each successful load.
mixin RefreshOnResume<T extends StatefulWidget> on State<T>, WidgetsBindingObserver {
  /// Shorter than this away (a quick look at a text message) doesn't reload.
  Duration get refreshAfter => const Duration(minutes: 5);

  DateTime _loadedAt = DateTime.now();

  /// Reload quietly; what's on screen stays until the new data arrives.
  void refreshOnResume();

  void markLoaded() => _loadedAt = DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && DateTime.now().difference(_loadedAt) >= refreshAfter) {
      markLoaded(); // one reload per return, even if this fires twice
      refreshOnResume();
    }
  }
}
