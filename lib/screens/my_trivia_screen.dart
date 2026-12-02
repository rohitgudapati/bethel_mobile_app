import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/theme.dart';
import '../data/models.dart';
import '../widgets/common.dart';
import '../widgets/bethel_app_bar.dart';
import '../widgets/sign_in_prompt.dart';

/// You › My trivia (wireframe 12i-3): only this member sees it.
class MyTriviaScreen extends StatefulWidget {
  const MyTriviaScreen({super.key});

  @override
  State<MyTriviaScreen> createState() => _MyTriviaScreenState();
}

class _MyTriviaScreenState extends State<MyTriviaScreen> {
  late final Future<MyTriviaStats> _stats = AppScope.read(context).repo.myTriviaStats();
  late final Future<ProfileDetails> _profile = AppScope.read(context).repo.profileDetails();
  bool? _listed;

  Future<void> _setListed(bool v, ProfileDetails p) async {
    final state = AppScope.read(context);
    final user = state.user;
    if (user == null) return;
    setState(() => _listed = v);
    try {
      await state.repo.updateProfile(name: user.name, email: p.email, birthday: p.birthday, showOnLeaderboard: v);
    } catch (e) {
      if (!mounted) return;
      setState(() => _listed = !v);
      showToast(context, '$e');
    }
  }

  Widget _stat(BuildContext context, String value, String label) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: tk.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: tk.hairline)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value, style: t.textTheme.headlineSmall),
          Text(label, style: t.textTheme.bodySmall),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (AppScope.of(context).guest) return const MembersOnly(title: 'Sign in to see your trivia', icon: Icons.emoji_events_outlined);
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    const days = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    return Scaffold(
      appBar: BethelAppBar(title: const Text('My trivia')),
      body: FutureBuilder<MyTriviaStats>(
        future: _stats,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('$snap.error')));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final s = snap.data!;
          final today = DateTime.now();
          return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 40), children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(color: tk.card, borderRadius: BorderRadius.circular(20), border: Border.all(color: tk.hairline)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('ALL-TIME POINTS', style: t.textTheme.labelSmall?.copyWith(letterSpacing: 1.2)),
                Text('${s.points}', style: t.textTheme.displaySmall),
                if (s.weekRank != null)
                  Text('#${s.weekRank} this week · ${s.weekPoints} pts', style: TextStyle(color: t.colorScheme.primary, fontWeight: FontWeight.w600)),
              ]),
            ),
            const SizedBox(height: 12),
            Row(children: [_stat(context, '${s.answered}', 'questions answered'), const SizedBox(width: 10), _stat(context, '${s.percent}%', 'right')]),
            const SizedBox(height: 10),
            Row(children: [_stat(context, '${s.streak}', 'day streak now'), const SizedBox(width: 10), _stat(context, '${s.bestStreak}', 'best streak')]),
            const SizedBox(height: 24),
            Text('LAST 7 DAYS', style: t.textTheme.labelSmall?.copyWith(color: tk.brassText, letterSpacing: 1.6, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Row(children: [
              for (final (i, done) in s.lastDays.indexed)
                Expanded(
                  child: Column(children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: done ? t.colorScheme.primary : null,
                        border: done ? null : Border.all(color: tk.hairline, width: 1.5),
                      ),
                      child: done ? Icon(Icons.check_rounded, size: 18, color: t.colorScheme.onPrimary) : null,
                    ),
                    const SizedBox(height: 4),
                    Text(days[today.subtract(Duration(days: s.lastDays.length - 1 - i)).weekday - 1], style: t.textTheme.bodySmall),
                  ]),
                ),
            ]),
            if (s.parts.isNotEmpty) ...[
              const SizedBox(height: 24),
              Text('STRONGEST AND WEAKEST', style: t.textTheme.labelSmall?.copyWith(color: tk.brassText, letterSpacing: 1.6, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              for (final (i, p) in s.parts.indexed)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    SizedBox(width: 130, child: Text(p.name)),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(5),
                        child: LinearProgressIndicator(
                          value: p.percent / 100,
                          minHeight: 10,
                          color: i == s.parts.length - 1 && s.parts.length > 1 ? tk.brassText : t.colorScheme.primary,
                          backgroundColor: t.colorScheme.surfaceContainerHigh,
                        ),
                      ),
                    ),
                    SizedBox(width: 44, child: Text('${p.percent}%', textAlign: TextAlign.right, style: t.textTheme.bodySmall)),
                  ]),
                ),
            ],
            const SizedBox(height: 16),
            FutureBuilder<ProfileDetails>(
              future: _profile,
              builder: (context, p) => SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Show me on the leaderboard'),
                subtitle: const Text('Off: you still play and get points, privately'),
                value: _listed ?? p.data?.showOnLeaderboard ?? true,
                onChanged: p.hasData ? (v) => _setListed(v, p.data!) : null,
              ),
            ),
            Text('Only you see this page.', style: t.textTheme.bodySmall),
          ]);
        },
      ),
    );
  }
}
