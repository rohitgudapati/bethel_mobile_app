import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show timeDilation;

import 'app/app_state.dart';
import 'app/config.dart';
import 'app/launch.dart';
import 'app/theme.dart';
import 'firebase_options.dart';
import 'notifications/device_notifications.dart';
import 'screens/shell.dart';
import 'screens/welcome_screen.dart';
import 'widgets/bethel_app_bar.dart';
import 'app/app_check.dart';
import 'widgets/keyboard_dismiss.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (AppConfig.isFirebase) {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    if (AppConfig.useFirebaseEmulator) {
      FirebaseFirestore.instance.useFirestoreEmulator(AppConfig.emulatorHost, 8080);
      await FirebaseAuth.instance.useAuthEmulator(AppConfig.emulatorHost, 9099);
    } else {
      await startAppCheck();
    }
  }
  // Real notifications on phones with the live backend; the demo and web keep a stand-in.
  final phone = !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);
  final state = AppState(notifications: AppConfig.isFirebase && phone ? DeviceNotificationService() : null);
  await state.restore();
  if (LaunchOptions.slow > 1) timeDilation = LaunchOptions.slow;
  runApp(BethelApp(state: state));
  state.startNotifications();
  state.refreshAdmin();
  state.refreshChurch();
}

class BethelApp extends StatelessWidget {
  const BethelApp({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: ListenableBuilder(
        listenable: state,
        builder: (context, _) => MaterialApp(
          title: AppConfig.churchName,
          debugShowCheckedModeBanner: false,
          theme: BethelTheme.light(),
          darkTheme: BethelTheme.dark(),
          themeMode: state.themeMode,
          navigatorObservers: [RouteTrail.instance],
          // Text size and bold from Appearance, on top of the phone's own settings.
          // The keyboard closes on a finger scroll or a tap outside, app-wide (keyboard_dismiss.dart).
          builder: (context, child) {
            final mq = MediaQuery.of(context);
            if (state.textSize == 1.0 && !state.boldText) return KeyboardDismiss(child: child!);
            final phone = mq.textScaler.scale(16) / 16;
            return MediaQuery(
              data: mq.copyWith(
                textScaler: TextScaler.linear((phone * state.textSize).clamp(1.0, 2.2)),
                boldText: mq.boldText || state.boldText,
              ),
              child: KeyboardDismiss(child: child!),
            );
          },
          home: state.signedIn ? const AppShell() : const WelcomeScreen(),
        ),
      ),
    );
  }
}
