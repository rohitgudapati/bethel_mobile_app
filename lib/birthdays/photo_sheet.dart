import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../app/app_state.dart';
import '../app/theme.dart';
import '../widgets/bethel_app_bar.dart';
import '../widgets/bethel_ui.dart';
import '../widgets/common.dart';
import '../widgets/profile_photo.dart';

/// You › tap your photo: see it full size, or add one when there is none yet.
Future<void> openProfilePhoto(BuildContext context) async {
  if (AppScope.read(context).photoUrl.isEmpty) return showProfilePhotoSheet(context);
  await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const ProfilePhotoScreen()));
}

/// Your own profile photo, full size, with Change and Remove (wireframe Z10).
class ProfilePhotoScreen extends StatefulWidget {
  const ProfilePhotoScreen({super.key});

  @override
  State<ProfilePhotoScreen> createState() => _ProfilePhotoScreenState();
}

class _ProfilePhotoScreenState extends State<ProfilePhotoScreen> {
  bool _busy = false;

  Future<void> _change() async {
    await showProfilePhotoSheet(context);
    // Removed in the sheet: nothing left to look at.
    if (mounted && AppScope.read(context).photoUrl.isEmpty) Navigator.pop(context);
  }

  Future<void> _remove() async {
    setState(() => _busy = true);
    try {
      await AppScope.read(context).setPhoto(null);
      if (!mounted) return;
      showToast(context, 'Photo removed.');
      Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      showToast(context, 'Couldn’t remove the photo. Check your connection and try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final t = Theme.of(context);
    final size = (MediaQuery.sizeOf(context).shortestSide - 40).clamp(160.0, 320.0);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Profile photo')),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 40, 20, 20),
              child: Center(
                child: Column(children: [
                  Semantics(
                    image: true,
                    label: 'Your profile photo',
                    child: ProfilePhoto(url: state.photoUrl, initials: state.user?.initials ?? '', size: size),
                  ),
                  const SizedBox(height: 22),
                  Text(state.user?.name ?? '', textAlign: TextAlign.center, style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 26, height: 1.25)),
                  const SizedBox(height: 6),
                  Text('Shows on the leaderboard, on your birthday and to the elders.', textAlign: TextAlign.center, style: t.textTheme.bodySmall),
                ]),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              FilledButton.icon(onPressed: _busy ? null : _change, icon: const Icon(Icons.photo_camera_outlined, size: 20), label: const Text('Change photo')),
              const SizedBox(height: 8),
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: t.colorScheme.error, minimumSize: const Size(0, 48)),
                onPressed: _busy ? null : _remove,
                icon: const Icon(Icons.delete_outline_rounded, size: 20),
                label: const Text('Remove photo'),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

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
