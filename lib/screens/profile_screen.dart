import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/theme.dart';
import '../widgets/profile_photo.dart';
import '../data/models.dart';
import '../widgets/common.dart';
import '../widgets/bethel_app_bar.dart';
import '../app/log.dart';

/// Edit profile (Version 6): photo, full name, phone (verified, used to sign in), optional
/// email and birthday, "Show me on the leaderboard", Save changes, and Delete my account.
class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key});

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  static const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

  late final _name = TextEditingController(text: AppScope.read(context).user?.name ?? '');
  final _email = TextEditingController();
  DateTime? _birthday;
  bool _listed = true;
  bool _loading = true;
  bool _saving = false;
  String? _nameError;
  String? _emailError;

  /// "Let the church celebrate my birthday" (off: nobody is told, elders included).
  bool _celebrate = true;
  bool _celebrateWas = true;

  /// Our wedding anniversary, and my children's birthdays (Settings › Celebrations).
  bool _anniversary = true, _anniversaryWas = true;
  bool _children = true, _childrenWas = true;

  /// Only for those on the church family list as married, or as a parent (or who turned it off).
  bool _married = false, _parent = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final d = await AppScope.read(context).repo.profileDetails();
      if (!mounted) return;
      setState(() {
        // Members who sign in with email see it here until they set a different one.
        _email.text = d.email.isNotEmpty ? d.email : (AppScope.read(context).user?.email ?? '');
        _birthday = d.birthday;
        _listed = d.showOnLeaderboard;
        _celebrate = d.celebrate;
        _celebrateWas = d.celebrate;
        _anniversary = _anniversaryWas = d.celebrateAnniversary;
        _children = _childrenWas = d.celebrateChildren;
        _married = d.married;
        _parent = d.parent;
      });
    } catch (err, st) {
      logQuietly('profile_screen:46', err, st);
      // The form still works with what we have; saving writes everything again.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _pickBirthday() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthday ?? DateTime(now.year - 30, now.month, now.day),
      firstDate: DateTime(1900),
      lastDate: now,
      helpText: 'Your birthday',
    );
    if (picked != null) setState(() => _birthday = picked);
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final email = _email.text.trim();
    setState(() {
      _nameError = name.isEmpty ? 'Add your name' : null;
      _emailError = email.isNotEmpty && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email) ? 'That email doesn’t look right' : null;
    });
    if (_nameError != null || _emailError != null) return;
    final state = AppScope.read(context);
    setState(() => _saving = true);
    try {
      final profile = await state.repo.updateProfile(name: name, email: email, birthday: _birthday, showOnLeaderboard: _listed);
      if (_celebrate != _celebrateWas) await state.repo.setCelebrate(_celebrate);
      if (_anniversary != _anniversaryWas) await state.repo.setCelebration('celebrateAnniversary', _anniversary);
      if (_children != _childrenWas) await state.repo.setCelebration('celebrateChildren', _children);
      state.signInAs(profile);
      if (!mounted) return;
      showBethelToast(context, 'Profile saved');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) showBethelToast(context, 'Couldn’t save. Please try again.', icon: Icons.error_outline_rounded);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() => confirmDeleteAccount(context);

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final user = state.user;
    final phone = user?.phone ?? '';
    Widget label(String text) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: t.colorScheme.onSurfaceVariant)),
        );
    Widget help(String text) =>
        Padding(padding: const EdgeInsets.only(top: 6), child: Text(text, style: t.textTheme.bodySmall));
    BoxDecoration box() =>
        BoxDecoration(color: tk.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: tk.hairline));
    final initials = user?.initials ?? '';
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Edit profile')),
      body: AbsorbPointer(
        absorbing: _saving,
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 40), children: [
          Center(
            child: Column(children: [
              Container(
                width: 104,
                height: 104,
                alignment: Alignment.center,
                decoration: const BoxDecoration(color: BethelColors.forest, shape: BoxShape.circle),
                child: Text(initials.isEmpty ? '?' : initials,
                    style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 38, color: BethelColors.ivory)),
              ),
            ]),
          ),
          const SizedBox(height: 12),
          label('Full name'),
          TileField(
            controller: _name,
            label: 'Full name',
            hint: 'Your full name',
            errorText: _nameError,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.name],
            onChanged: (_) {
              if (_nameError != null) setState(() => _nameError = null);
            },
          ),
          help('Shown on the leaderboard and the prayer wall.'),
          const SizedBox(height: 20),
          label('Phone'),
          Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: box(),
            child: Row(children: [
              Expanded(
                child: Text(phone.isEmpty ? 'Not added' : formatPhone(phone),
                    style: TextStyle(fontSize: 15, color: phone.isEmpty ? t.colorScheme.onSurfaceVariant : t.colorScheme.onSurface)),
              ),
              if (phone.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(color: BethelColors.forest.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(20)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.check_rounded, size: 14, color: t.colorScheme.primary),
                    const SizedBox(width: 4),
                    Text('Verified', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.colorScheme.primary)),
                  ]),
                ),
            ]),
          ),
          help(phone.isEmpty ? 'You sign in with ${user?.email.isNotEmpty == true ? 'your email' : 'Google or Apple'}.' : 'You sign in with this number.'),
          const SizedBox(height: 20),
          label('Email (optional)'),
          TileField(
            controller: _email,
            label: 'Email',
            hint: _loading ? 'Loading…' : 'name@example.com',
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            errorText: _emailError,
            onChanged: (_) {
              if (_emailError != null) setState(() => _emailError = null);
            },
          ),
          const SizedBox(height: 20),
          label('Birthday (optional)'),
          Semantics(
            button: true,
            label: _birthday == null ? 'Add your birthday' : 'Birthday ${_months[_birthday!.month - 1]} ${_birthday!.day}',
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: _pickBirthday,
              child: Container(
                constraints: const BoxConstraints(minHeight: 52),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: box(),
                child: Row(children: [
                  Expanded(
                    child: Text(
                      _birthday == null ? 'Add your birthday' : '${_months[_birthday!.month - 1]} ${_birthday!.day}, ${_birthday!.year}',
                      style: TextStyle(fontSize: 15, color: _birthday == null ? t.colorScheme.onSurfaceVariant : t.colorScheme.onSurface),
                    ),
                  ),
                  if (_birthday != null)
                    IconButton(
                      tooltip: 'Remove birthday',
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () => setState(() => _birthday = null),
                    )
                  else
                    Icon(Icons.calendar_today_outlined, size: 18, color: t.colorScheme.onSurfaceVariant),
                ]),
              ),
            ),
          ),
          help('So the church can wish you on the day.'),
          const SizedBox(height: 20),
          Container(
            constraints: const BoxConstraints(minHeight: 64),
            decoration: BoxDecoration(border: Border.symmetric(horizontal: BorderSide(color: tk.hairline))),
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _listed,
              onChanged: (v) => setState(() => _listed = v),
              title: const Text('Show me on the leaderboard', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              subtitle: Text('Turn off to play privately', style: t.textTheme.bodySmall),
            ),
          ),
          Container(
            constraints: const BoxConstraints(minHeight: 64),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tk.hairline))),
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _celebrate,
              onChanged: (v) => setState(() => _celebrate = v),
              title: const Text('Let the church celebrate my birthday', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              subtitle: Text('Off: nobody is told, the elders included', style: t.textTheme.bodySmall),
            ),
          ),
          if (_married || !_anniversaryWas)
          Container(
            constraints: const BoxConstraints(minHeight: 64),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tk.hairline))),
            child: SwitchListTile(
              key: const ValueKey('celebrate-anniversary'),
              contentPadding: EdgeInsets.zero,
              value: _anniversary,
              onChanged: (v) => setState(() => _anniversary = v),
              title: const Text('Celebrate our wedding anniversary', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              subtitle: Text('Off for either of you: neither is told', style: t.textTheme.bodySmall),
            ),
          ),
          if (_parent || !_childrenWas)
          Container(
            constraints: const BoxConstraints(minHeight: 64),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tk.hairline))),
            child: SwitchListTile(
              key: const ValueKey('celebrate-children'),
              contentPadding: EdgeInsets.zero,
              value: _children,
              onChanged: (v) => setState(() => _children = v),
              title: const Text('My children’s birthdays', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              subtitle: Text('A notification and their promise on your phone', style: t.textTheme.bodySmall),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: BethelColors.ivory))
                : const Text('Save changes'),
          ),
          const SizedBox(height: 12),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: tk.error),
            onPressed: _saving ? null : _delete,
            child: const Text('Delete my account'),
          ),
        ]),
      ),
    );
  }
}

/// "+16305550123" → "+1 (630) 555-0123"; other numbers are shown as given.
String formatPhone(String e164) {
  final d = e164.replaceAll(RegExp(r'\D'), '');
  if (d.length == 11 && d.startsWith('1')) {
    return '+1 (${d.substring(1, 4)}) ${d.substring(4, 7)}-${d.substring(7)}';
  }
  if (d.length == 10) return '+1 (${d.substring(0, 3)}) ${d.substring(3, 6)}-${d.substring(6)}';
  return e164;
}

/// More's profile card for members: avatar, name, contact, three stats and Edit profile.
class ProfileCard extends StatelessWidget {
  const ProfileCard(
      {super.key, required this.user, required this.streak, required this.rank, required this.saved, required this.onEdit, this.photoUrl = '', this.onPhoto});

  /// The profile photo, and what tapping it does (You › tap your photo).
  final String photoUrl;
  final VoidCallback? onPhoto;
  final UserProfile user;
  final int streak;
  final int? rank;
  final int saved;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    Widget stat(String value, String label) => Expanded(
          child: Semantics(
            label: '$value $label',
            child: ExcludeSemantics(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(value, style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 28, height: 1, color: BethelColors.ivory)),
                const SizedBox(height: 4),
                Text(label, style: const TextStyle(fontSize: 13, color: Color(0xB8F5F2EB))),
              ]),
            ),
          ),
        );
    final contact = user.phone.isNotEmpty ? formatPhone(user.phone) : user.email;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
      decoration: BoxDecoration(color: BethelColors.forest, borderRadius: BorderRadius.circular(22)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Semantics(
            button: onPhoto != null,
            label: onPhoto == null ? null : (photoUrl.isEmpty ? 'Add a profile photo' : 'Change your profile photo'),
            child: GestureDetector(
              onTap: onPhoto,
              child: Stack(clipBehavior: Clip.none, children: [
                ProfilePhoto(url: photoUrl, initials: user.initials, size: 60),
                if (onPhoto != null)
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: const BoxDecoration(color: BethelColors.ivory, shape: BoxShape.circle),
                      child: const Icon(Icons.photo_camera_outlined, size: 14, color: BethelColors.forest),
                    ),
                  ),
              ]),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(user.name, style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 22, height: 1.25, color: BethelColors.ivory)),
              if (contact.isNotEmpty) Text(contact, style: const TextStyle(fontSize: 13, color: Color(0xBFF5F2EB))),
            ]),
          ),
        ]),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.only(top: 16),
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0x29F5F2EB)))),
          child: Row(children: [
            stat('$streak', 'day streak'),
            const SizedBox(width: 12),
            stat(rank == null ? '–' : '#$rank', 'trivia'),
            const SizedBox(width: 12),
            stat('$saved', saved == 1 ? 'saved song' : 'saved songs'),
          ]),
        ),
        const SizedBox(height: 18),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: BethelColors.ivory,
            side: const BorderSide(color: Color(0x73F5F2EB), width: 1.5),
            backgroundColor: Colors.transparent,
            minimumSize: const Size(0, 48),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          onPressed: onEdit,
          icon: const Icon(Icons.edit_outlined, size: 18),
          label: const Text('Edit profile'),
        ),
      ]),
    );
  }
}

/// "Delete my account" (You page and Edit profile): asks twice, then deletes the sign-in. The
/// server then removes the member's profile, trivia, prayer requests and phones, and stops any
/// monthly gift. Returns true when the account is gone.
Future<bool> confirmDeleteAccount(BuildContext context) async {
  final tk = BethelTokens.of(context);
  final yes = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Delete your account?'),
      content: const Text(
          'This removes your profile, trivia points and streaks, prayer requests, saved songs and notes, and stops any monthly gift. '
          'Past gifts stay in the church’s records for tax receipts.\n\nThis can’t be undone.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep my account')),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: tk.error),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Delete account'),
        ),
      ],
    ),
  );
  if (yes != true || !context.mounted) return false;
  final state = AppScope.read(context);
  // Apple (and sometimes Google) shows its own "Sign in" sheet to confirm a delete. Say so first,
  // so nobody thinks they're being signed back in.
  final by = state.repo.deleteConfirmedBy;
  if (by.isNotEmpty) {
    final apple = by == 'apple';
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(apple ? 'Confirm with Apple' : 'Confirm with Google'),
        content: Text(apple
            ? 'To delete your account, Apple asks you to confirm it’s you (with Face ID or your passcode). '
                'Apple’s screen says “Sign in”, but this only confirms the delete: you won’t be signed back in.'
            : 'To delete your account, Google may ask you to confirm it’s you. '
                'Its screen may say “Sign in”, but this only confirms the delete: you won’t be signed back in.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep my account')),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: tk.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(apple ? 'Confirm with Apple' : 'Continue'),
          ),
        ],
      ),
    );
    if (go != true || !context.mounted) return false;
  }
  try {
    await state.repo.deleteAccount();
    if (!context.mounted) return true;
    Navigator.of(context).popUntil((r) => r.isFirst);
    state.forgetPersonalData();
    state.signOut();
    showBethelToast(context, 'Your account was deleted.');
    return true;
  } catch (e) {
    if (context.mounted) {
      showBethelToast(context, e is String ? e : 'Couldn’t delete your account. Please try again.', icon: Icons.error_outline_rounded);
    }
    return false;
  }
}
