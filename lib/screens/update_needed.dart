import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app/church_settings.dart';
import '../app/config.dart';
import '../widgets/common.dart';

/// Church admin › Features › Lowest app version: an older app shows only this, so nobody
/// uses a version the church's server no longer works with.
class UpdateNeededScreen extends StatelessWidget {
  const UpdateNeededScreen({super.key});

  static String get storeUrl => !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? 'https://play.google.com/store/apps/details?id=com.bethelprayerhouse.app'
      : 'itms-apps://apps.apple.com/';

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Icon(Icons.system_update_rounded, size: 48, color: t.colorScheme.primary),
            const SizedBox(height: 20),
            Text('Please update', textAlign: TextAlign.center, style: t.textTheme.headlineSmall),
            const SizedBox(height: 8),
            Text(
              'This version ($appVersion) of ${ChurchSettings.current.name} is too old. '
              'Update to ${ChurchSettings.current.minVersion} or newer to keep using it.',
              textAlign: TextAlign.center,
              style: t.textTheme.bodyMedium,
            ),
            const SizedBox(height: 24),
            FilledButton(onPressed: () => openLink(context, storeUrl), child: const Text('Update')),
          ]),
        ),
      ),
    );
  }
}
