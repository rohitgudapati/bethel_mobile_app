import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../bethel/ask_to_join.dart';
import '../birthdays/my_promises.dart';
import '../birthdays/photo_sheet.dart';
import '../bible/saved_verses_screen.dart';
import '../app/clock.dart';
import '../app/theme.dart';
import '../data/models.dart';
import '../give/give_screen.dart';
import 'blocked_people_screen.dart';
import 'my_trivia_screen.dart';
import '../widgets/bethel_ui.dart';
import 'notes_screen.dart';
import 'profile_screen.dart';
import 'reading_plan_screen.dart';
import '../widgets/bethel_app_bar.dart';

/// You (wireframe 10b): what the profile icon opens for a signed-in member. Everything personal
/// lives here (profile, giving, reading plan, notes, sign out); More is about the church.
class YouScreen extends StatefulWidget {
  const YouScreen({super.key});

  @override
  State<YouScreen> createState() => _YouScreenState();
}

class _YouScreenState extends State<YouScreen> {
  // The same numbers as My trivia, so the two never disagree.
  late Future<MyTriviaStats?> _board = _loadBoard();
  late Future<BethelStatus> _bethel = AppScope.read(context).repo.bethelStatus();

  Future<MyTriviaStats?> _loadBoard() =>
      AppScope.read(context).repo.myTriviaStats().then<MyTriviaStats?>((b) => b).catchError((Object _) => null);

  void _push(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  Future<void> _signOut() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('Your saved songs and notes stay in your account'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: BethelTokens.of(ctx).error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    AppScope.read(context).signOut();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final user = state.user;
    if (user == null) return const Scaffold();
    final plan = state.plan;
    return Scaffold(
      appBar: BethelAppBar(title: const Text('You')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 32), children: [
        FutureBuilder<MyTriviaStats?>(
          future: _board,
          builder: (context, board) => ProfileCard(
            user: user,
            streak: board.data?.streak ?? 0,
            rank: board.data?.weekRank,
            saved: state.savedSongs.length,
            photoUrl: state.photoUrl,
            onPhoto: () => showProfilePhotoSheet(context),
            onEdit: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => const EditProfileScreen()));
              if (!mounted) return;
              final b = _loadBoard();
              setState(() {
                _board = b;
              });
            },
          ),
        ),
        const SizedBox(height: 24),
        HairlineRow(
          leading: const RowIcon(Icons.emoji_events_outlined),
          title: 'My trivia',
          subtitle: 'Points, streaks, strongest parts of the Bible',
          onTap: () => _push(const MyTriviaScreen()),
        ),
        HairlineRow(
          leading: const RowIcon(Icons.cake_outlined),
          title: 'My birthday promises',
          subtitle: 'From the elders, every year',
          onTap: () => _push(const MyPromisesScreen()),
        ),
        HairlineRow(
          leading: const RowIcon(Icons.favorite_border_rounded),
          title: 'My giving',
          subtitle: 'Gifts, monthly giving and receipts',
          onTap: () => _push(const MyGivingScreen()),
        ),
        HairlineRow(
          leading: const RowIcon(Icons.event_note_outlined),
          title: 'Reading plan',
          subtitle: plan == null
              ? 'Read the whole Bible'
              : plan.dayFor(appNow()) > plan.days
                  ? 'Finished'
                  : 'Day ${plan.dayFor(appNow()).clamp(1, plan.days)} of ${plan.days}',
          onTap: () => _push(const ReadingPlanScreen()),
        ),
        HairlineRow(
          leading: const RowIcon(Icons.edit_note_rounded),
          title: 'Notes',
          subtitle: state.notes.isEmpty ? null : '${state.notes.length} ${state.notes.length == 1 ? 'note' : 'notes'}',
          onTap: () => _push(const NotesScreen()),
        ),
        HairlineRow(
          leading: const RowIcon(Icons.bookmark_border_rounded),
          title: 'Saved verses',
          subtitle: state.savedVerses.isEmpty
              ? 'Tap a verse in the Bible, then Save'
              : '${state.savedVerses.length} ${state.savedVerses.length == 1 ? 'verse' : 'verses'}',
          onTap: () => _push(const SavedVersesScreen()),
        ),
        // The Bethel list (wireframe AC2): on it, waiting, or ask.
        FutureBuilder<BethelStatus>(
          future: _bethel,
          builder: (context, b) {
            final s = b.data;
            if (s == null) return const SizedBox.shrink();
            return HairlineRow(
              leading: const RowIcon(Icons.groups_outlined),
              title: s.member ? 'On the Bethel list' : 'I attend Bethel',
              subtitle: s.member
                  ? 'Church photos and Bethel notifications'
                  : s.asked
                      ? 'Request sent · usually within a day'
                      : 'Ask to join: church photos and Bethel notifications',
              onTap: s.member || s.asked
                  ? null
                  : () async {
                      final sent = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const AskToJoinScreen()));
                      if (sent == true && mounted) setState(() {
        _bethel = AppScope.read(this.context).repo.bethelStatus();
      });
                    },
            );
          },
        ),
        if (state.blockedPeople.isNotEmpty)
          HairlineRow(
            leading: const RowIcon(Icons.block_rounded),
            title: 'Blocked people',
            subtitle: '${state.blockedPeople.length} ${state.blockedPeople.length == 1 ? 'person' : 'people'}',
            onTap: () => _push(const BlockedPeopleScreen()),
          ),
        HairlineRow(
          leading: RowIcon(Icons.logout_rounded, color: tk.error),
          title: 'Sign out',
          titleStyle: t.textTheme.titleSmall?.copyWith(color: tk.error),
          showChevron: false,
          onTap: _signOut,
        ),
        HairlineRow(
          leading: RowIcon(Icons.person_remove_outlined, color: tk.error),
          title: 'Delete my account',
          titleStyle: t.textTheme.titleSmall?.copyWith(color: tk.error),
          showChevron: false,
          onTap: () => confirmDeleteAccount(context),
        ),
      ]),
    );
  }
}
