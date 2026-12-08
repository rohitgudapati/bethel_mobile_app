import 'log.dart';

/// Optional launch settings read from the web address, used by the shareable
/// preview, e.g. `index.html?start=songs&book=zion`.
///
///   start  songs | watch | home | prayer | more   – skips the welcome screen as a guest
///   book   part of a song book title to open first
///   live   1 = demo shows the service as live
///   member 1 = signed in as a demo member (to try trivia in the preview)
class LaunchOptions {
  static Map<String, String> get _params {
    try {
      return Uri.base.queryParameters;
    } catch (err, st) {
      logQuietly('launch:12', err, st);
      return const {};
    }
  }

  static const tabs = ['songs', 'watch', 'home', 'bible', 'more'];

  static String? get startTab {
    final t = _params['start']?.toLowerCase();
    return tabs.contains(t) ? t : null;
  }

  static bool get skipWelcome => startTab != null;

  static String? get book => _params['book']?.toLowerCase();

  /// `member=1` signs the preview in as a demo member, so trivia can be played.
  static bool get member => _params['member'] == '1';

  /// `live=1` shows the demo as if the Sunday service were streaming right now.
  static bool get forceLive => _params['live'] == '1';

  /// `now=2026-12-06T15:10` moves the demo's clock (see clock.dart).
  static String? get now => _params['now'];

  /// `slow=5` plays every animation five times slower (for recording the demo on a slow
  /// computer, then speeding the video back up).
  static double get slow => double.tryParse(_params['slow'] ?? '') ?? 1;
}
