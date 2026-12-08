import 'package:flutter/foundation.dart';

/// Errors the app recovers from by itself (offline, a damaged saved copy, a server that's busy):
/// the screen carries on with what it has, but the error is no longer lost without a trace.
/// Each one is printed to the device log and kept in a short list; crash reporting (Firebase
/// Crashlytics, "Ready to grow") plugs in through [quietErrorHook] so they reach the church's
/// console too.
void logQuietly(String where, Object error, [StackTrace? stack]) {
  final line = '[$where] $error';
  debugPrint(line);
  recentQuietErrors.add('${DateTime.now().toIso8601String()} $line');
  if (recentQuietErrors.length > 50) recentQuietErrors.removeAt(0);
  try {
    quietErrorHook?.call(where, error, stack);
  } catch (_) {
    // The reporter itself failed: nothing more to do (and never loop back here).
  }
}

/// Set once at startup by crash reporting, when it's added.
void Function(String where, Object error, StackTrace? stack)? quietErrorHook;

/// The last 50 recovered errors on this phone, newest last (for a support screen later).
final List<String> recentQuietErrors = [];
