import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../app/app_state.dart';
import '../widgets/bethel_ui.dart';
import '../widgets/common.dart';

/// You › tap your photo (wireframe Z1): Take a photo · Choose from Photos · Remove photo.
/// The photo is made small on the phone (512 px) before it's sent.
Future<void> showProfilePhotoSheet(BuildContext context) async {
  final state = AppScope.read(context);
  final t = Theme.of(context);
  final choice = await showBethelSheet<String>(
    context,
    builder: (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Profile photo', style: t.textTheme.titleLarge),
      const SizedBox(height: 4),
      Text('Shows on the leaderboard, on your birthday and to the elders.', style: t.textTheme.bodySmall),
      const SizedBox(height: 12),
      if (!kIsWeb)
        ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Take a photo'), onTap: () => Navigator.pop(ctx, 'camera')),
      ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('Choose from Photos'), onTap: () => Navigator.pop(ctx, 'gallery')),
      if (state.photoUrl.isNotEmpty)
        ListTile(
          leading: Icon(Icons.delete_outline_rounded, color: t.colorScheme.error),
          title: Text('Remove photo', style: TextStyle(color: t.colorScheme.error)),
          onTap: () => Navigator.pop(ctx, 'remove'),
        ),
    ]),
  );
  if (choice == null || !context.mounted) return;
  try {
    if (choice == 'remove') {
      await state.setPhoto(null);
      if (context.mounted) showToast(context, 'Photo removed.');
      return;
    }
    final f = await ImagePicker().pickImage(
      source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
      preferredCameraDevice: CameraDevice.front,
      maxWidth: 512,
      maxHeight: 512,
      imageQuality: 85,
    );
    if (f == null) return;
    final bytes = await f.readAsBytes();
    await state.setPhoto(bytes);
    if (context.mounted) showToast(context, 'Photo saved.');
  } catch (_) {
    if (context.mounted) showToast(context, 'Couldn’t save the photo. Check your connection and try again.');
  }
}
