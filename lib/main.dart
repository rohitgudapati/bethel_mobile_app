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

class BethelApp extends StatefulWidget {
  const BethelApp({super.key, required this.state});

  final AppState state;

  @override
  State<BethelApp> createState() => _BethelAppState();
}

/// What the whole app is drawn with. Only a change here redraws the app from the top;
/// everything else (a like, opening a song, a slider step) redraws just the screens using it.
typedef _Look = ({ThemeMode theme, double textSize, bool bold, bool signedIn});

class _BethelAppState extends State<BethelApp> {
  // Built once: building the themes on every change was part of what made taps slow.
  static final _light = BethelTheme.light();
  static final _dark = BethelTheme.dark();

  AppState get state => widget.state;
  late final _look = ValueNotifier<_Look>(_lookNow());

  _Look _lookNow() => (theme: state.themeMode, textSize: state.textSize, bold: state.boldText, signedIn: state.signedIn);
  void _changed() => _look.value = _lookNow(); // records compare by value: same look, no redraw

  @override
  void initState() {
    super.initState();
    state.addListener(_changed);
  }

  @override
  void didUpdateWidget(BethelApp old) {
    super.didUpdateWidget(old);
    if (!identical(old.state, state)) {
      old.state.removeListener(_changed);
      state.addListener(_changed);
      _changed();
    }
  }

  @override
  void dispose() {
    state.removeListener(_changed);
    _look.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: ValueListenableBuilder<_Look>(
        valueListenable: _look,
        builder: (context, look, _) => MaterialApp(
          title: AppConfig.churchName,
          debugShowCheckedModeBanner: false,
          theme: _light,
          darkTheme: _dark,
          themeMode: look.theme,
          navigatorObservers: [RouteTrail.instance],
          // Text size and bold from Appearance, on top of the phone's own settings.
          // The keyboard closes on a finger scroll or a tap outside, app-wide (keyboard_dismiss.dart).
          builder: (context, child) {
            final mq = MediaQuery.of(context);
            if (look.textSize == 1.0 && !look.bold) return KeyboardDismiss(child: child!);
            final phone = mq.textScaler.scale(16) / 16;
            return MediaQuery(
              data: mq.copyWith(
                textScaler: TextScaler.linear((phone * look.textSize).clamp(1.0, 2.2)),
                boldText: mq.boldText || look.bold,
              ),
              child: KeyboardDismiss(child: child!),
            );
          },
          home: look.signedIn ? const AppShell() : const WelcomeScreen(),
        ),
      ),
    );
  }
}
