import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'admin_web/admin_web.dart';
import 'app/app_state.dart';
import 'app/config.dart';
import 'firebase_options.dart';

/// Bethel Admin: the web admin for church admins on a laptop (admin.bethelprayerhouse.org).
/// Same code, data, rules and admin screens as the app's Church admin, laid out for a big screen.
///
/// Build:  flutter build web --release -t lib/main_admin.dart --dart-define=BACKEND=firebase
/// (tools/update-admin.sh builds and uploads it.)
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (AppConfig.isFirebase) {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  }
  final state = AppState();
  await state.restore();
  runApp(AdminWebApp(state: state));
  state.refreshAdmin();
  state.refreshChurch();
}
