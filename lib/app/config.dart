import 'package:flutter/foundation.dart';

import 'church_settings.dart';

/// App-wide configuration.
///
/// Pass values at build time, for example:
///   flutter run --dart-define=BACKEND=firebase
///
/// Without BACKEND=firebase a debug run or the web preview uses the demo with built-in
/// sample content (see `lib/data/mock_repository.dart`). Phone release builds always use Firebase.
/// This app's version, the same as pubspec.yaml's (a test checks): Church admin › Features ›
/// Lowest app version compares with it.
const appVersion = '2.1.0';

/// True when [version] ("2.0.3") is older than [lowest] ('' never).
bool versionBelow(String version, String lowest) {
  List<int> parts(String v) => v.split('+').first.split('.').map((p) => int.tryParse(p.trim()) ?? 0).toList();
  final a = parts(version), b = parts(lowest.trim());
  if (lowest.trim().isEmpty) return false;
  for (var i = 0; i < 3; i++) {
    final x = i < a.length ? a[i] : 0, y = i < b.length ? b[i] : 0;
    if (x != y) return x < y;
  }
  return false;
}

class AppConfig {
  /// Stripe publishable key (pk_test_… or pk_live_…): safe to ship in the app. Empty = giving
  /// runs as a demo with a stand-in payment sheet. Build with --dart-define=STRIPE_PUBLISHABLE_KEY=pk_…
  static const String stripePublishableKey = String.fromEnvironment('STRIPE_PUBLISHABLE_KEY');

  /// Apple Pay merchant id from the Apple developer account (e.g. merchant.com.bethelprayerhouse).
  static const String appleMerchantId = String.fromEnvironment('APPLE_MERCHANT_ID', defaultValue: 'merchant.com.bethelprayerhouse');

  /// `firebase` to use Firebase, otherwise the built-in demo samples.
  ///
  /// A release build for a phone always uses the live Firebase backend, so a store build can never
  /// ship the demo (where any code works and anyone can open Church admin). The demo stays for
  /// debug runs and the web preview.
  static const String backend = kReleaseMode && !kIsWeb ? 'firebase' : _backendFlag;
  static const String _backendFlag = String.fromEnvironment('BACKEND', defaultValue: 'demo');

  /// Whether the demo shows Church admin. Off in the public preview link (strangers can't look around
  /// the admin screens); on in debug runs, tests, and the CI preview built with --dart-define=DEMO_ADMIN=true.
  /// The live app never uses this: there, admin is a server-set claim checked by the rules.
  static const bool demoAdmin = kDebugMode || bool.fromEnvironment('DEMO_ADMIN');

  /// When and from which commit this build was made ("Dec 2, 5:30 PM · 1a2b3c4"), shown at the
  /// bottom of More so anyone can tell which version they have. Set by tools/update-preview.sh and CI.
  static const String buildStamp = String.fromEnvironment('BUILD_STAMP');

  /// Use the local Firebase emulators (see backend/README.md) instead of the live project.
  static const bool useFirebaseEmulator = bool.fromEnvironment('USE_FIREBASE_EMULATOR');
  static const String emulatorHost = String.fromEnvironment('EMULATOR_HOST', defaultValue: '127.0.0.1');

  // Church details below come from Church admin › Church details (Firestore church/info),
  // with the values that used to be written here as defaults. See church_settings.dart.
  static ChurchSettings get _c => ChurchSettings.current;

  /// The church's YouTube channel.
  static String get youtubeChannelUrl => _c.youtubeUrl;

  /// The church's other pages, shown under "Follow us" on Home.
  static String get facebookUrl => _c.facebookUrl;
  static String get instagramUrl => _c.instagramUrl;
  static String get websiteUrl => _c.websiteUrl;

  /// Opens whatever the channel is streaming now (or its next scheduled stream).
  static String get youtubeLiveUrl => '$youtubeChannelUrl/live';

  /// Sunday worship start (3:00 PM unless an admin changes it).
  static int get sundayServiceHour => _c.sundayHour;
  static int get sundayServiceMinute => _c.sundayMinute;

  static String get churchName => _c.name;
  static String get churchCity => _c.city;
  static String get churchAddress => _c.address;

  /// Google Maps Static API key for the map on Home (`--dart-define=MAPS_API_KEY=...`).
  /// Without it, Home shows a photo of the church instead of the map.
  static const String mapsApiKey = String.fromEnvironment('MAPS_API_KEY');

  /// Google Maps pin for the church.
  static String get mapsUrl =>
      'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent('$churchName, $churchAddress')}';

  /// Privacy policy and terms pages linked from the welcome screen. Empty shows "Link not available yet".
  static String get privacyUrl => _c.privacyUrl;
  static String get termsUrl => _c.termsUrl;

  /// The church's email for Contact us (Church details › Email; the church inbox until it's set).
  static String get churchEmail => _c.email.trim().isNotEmpty ? _c.email.trim() : defaultChurchEmail;
  static const defaultChurchEmail = 'info@bethelprayerhouse.org';

  static bool get isFirebase => backend == 'firebase';
  static bool get isDemo => !isFirebase;
}
