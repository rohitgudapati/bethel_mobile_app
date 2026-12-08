import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:flutter/foundation.dart';
import 'log.dart';

/// Firebase App Check: every call to Firestore, Storage and our functions carries a token that
/// proves it comes from the real Bethel app on a real phone (Play Integrity on Android,
/// DeviceCheck on iPhone), not a script. Debug runs use the debug provider; register the debug
/// token printed in the console under Firebase › App Check › Apps › Manage debug tokens.
///
/// The web build is only for testing and doesn't use App Check.
Future<void> startAppCheck() async {
  if (kIsWeb) return;
  try {
    await FirebaseAppCheck.instance.activate(
      providerAndroid: kDebugMode ? AndroidDebugProvider() : AndroidPlayIntegrityProvider(),
      providerApple: kDebugMode ? AppleDebugProvider() : AppleDeviceCheckProvider(),
    );
    await FirebaseAppCheck.instance.setTokenAutoRefreshEnabled(true);
  } catch (e) {
    // Never stop the app from opening; without a token, calls work until enforcement is on.
    debugPrint('App Check could not start: $e');
  }
}

/// The current App Check token for a direct HTTPS call to a function, or null (web, or not ready).
Future<String?> appCheckToken() async {
  if (kIsWeb) return null;
  try {
    return await FirebaseAppCheck.instance.getToken();
  } catch (err, st) {
    logQuietly('app_check:29', err, st);
    return null;
  }
}
