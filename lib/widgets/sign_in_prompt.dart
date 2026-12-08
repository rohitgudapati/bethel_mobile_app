import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/theme.dart';
import 'bethel_app_bar.dart';
import 'bethel_ui.dart';

/// Bottom sheet for guests who try something that needs an account (saving a song, a note, a comment).
/// "Continue" goes back to the sign-in screen; "Not now" closes the sheet.
Future<void> showSignInPrompt(
  BuildContext context, {
  required String title,
  IconData icon = Icons.person_outline_rounded,
  String message = guestMessage,
}) {
  final t = Theme.of(context);
  final tk = BethelTokens.of(context);
  return showBethelSheet<void>(
    context,
    builder: (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Center(
        child: Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(color: tk.raised, shape: BoxShape.circle),
          child: Icon(icon, color: t.colorScheme.primary),
        ),
      ),
      const SizedBox(height: 16),
      Text(title, textAlign: TextAlign.center, style: t.textTheme.headlineSmall),
      const SizedBox(height: 8),
      Text(message,
          textAlign: TextAlign.center, style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
      const SizedBox(height: 20),
      FilledButton(
        onPressed: () {
          Navigator.pop(ctx);
          Navigator.of(context).popUntil((r) => r.isFirst);
          AppScope.read(context).signOut();
        },
        child: const Text('Sign in'),
      ),
      TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Not now')),
    ]),
  );
}

/// What guests read when something needs an account.
const guestMessage = 'Notes, trivia, prayer requests and saved songs are kept in your account. Phone, Apple, Google or email all work.';

/// True (and shows the sign-in sheet) when a guest tries something that needs an account.
bool needsSignIn(BuildContext context, String title, {IconData icon = Icons.lock_outline_rounded}) {
  if (!AppScope.read(context).guest) return false;
  showSignInPrompt(context, title: title, icon: icon);
  return true;
}

/// A whole screen that needs an account (notes, trivia, the leaderboard, prayer, the reading
/// plan). Guests who reach it see why and a Sign in button instead of the screen.
class MembersOnly extends StatelessWidget {
  const MembersOnly({super.key, required this.title, this.icon = Icons.lock_outline_rounded});

  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const BethelAppBar(),
        body: BethelEmptyState(
          icon: icon,
          title: title,
          message: guestMessage,
          action: FilledButton(
            onPressed: () {
              Navigator.of(context).popUntil((r) => r.isFirst);
              AppScope.read(context).signOut();
            },
            child: const Text('Sign in'),
          ),
        ),
      );
}
