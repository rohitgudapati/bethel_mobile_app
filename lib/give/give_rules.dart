import 'package:flutter/foundation.dart';

import '../app/church_settings.dart';

/// Whether Give shows on this device. On iPhone it waits for the church's switch (Church admin ›
/// Church details › Give in the iPhone app), which goes on after Apple approves the church as a
/// nonprofit (App Store Review Guidelines 3.2.1(vi) and 3.2.2). Android and the web always show it.
bool giveShown() => kIsWeb || defaultTargetPlatform != TargetPlatform.iOS || ChurchSettings.current.giveOnIphone;
