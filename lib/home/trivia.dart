import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_state.dart';
import '../app/clock.dart';
import '../app/theme.dart';
import '../bible/bible_text.dart';
import '../data/models.dart';
import '../widgets/motion.dart';
import '../widgets/common.dart';
import '../widgets/sign_in_prompt.dart';
import '../widgets/bethel_app_bar.dart';
import '../app/log.dart';

/// Home's trivia card (Version 6): a flat brown block with "Today’s 5 questions", five
/// progress bars and Start/Continue. The questions stay hard; the card just doesn't say so.
class TriviaCard extends StatelessWidget {
  const TriviaCard({super.key, required this.quiz, required this.onChanged});
  final DailyQuiz quiz;
  final ValueChanged<DailyQuiz> onChanged;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final q = quiz;
    final status = state.guest
        ? 'Sign in to play and join the leaderboard'
        : [
            '${q.done} of ${q.total} answered',
            if (q.players > 0) '${q.players} played today',
          ].join(' · ');
    final button = state.guest ? 'Sign in to play' : (q.done == 0 ? 'Start' : 'Continue');
    Future<void> open() async {
      if (state.guest) {
        showSignInPrompt(context, title: 'Sign in to play and join the leaderboard', icon: Icons.emoji_events_outlined);
        return;
      }
      final result = await Navigator.push<DailyQuiz>(context, MaterialPageRoute(builder: (_) => TriviaScreen(quiz: q)));
      if (result != null) onChanged(result);
    }

    return Pressable(
      semanticLabel: 'Daily Bible trivia. Today’s ${q.total} questions. $status',
      onTap: open,
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
        decoration: BoxDecoration(color: BethelColors.brown, borderRadius: BorderRadius.circular(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Daily Bible trivia', style: TextStyle(fontSize: 13, color: BethelColors.brassLight)),
          const SizedBox(height: 16),
          Text('Today’s ${q.total} questions',
              style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 28, height: 1.18, color: BethelColors.ivory)),
          const SizedBox(height: 16),
          ExcludeSemantics(
            child: Row(children: [
              for (var i = 0; i < q.total; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: Container(
                    height: 6,
                    decoration: BoxDecoration(
                      color: q.answers.containsKey(i) ? BethelColors.ivory : const Color(0x33F5F2EB),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ],
            ]),
          ),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: Text(status, style: const TextStyle(fontSize: 13, color: Color(0xBFF5F2EB)))),
            const SizedBox(width: 12),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: BethelColors.ivory,
                foregroundColor: BethelColors.forest,
                minimumSize: const Size(0, 48),
                padding: const EdgeInsets.symmetric(horizontal: 24),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
              onPressed: open,
              child: Text(button),
            ),
          ]),
        ]),
      ),
    );
  }
}

/// Five circles: ticks for right answers, crosses for wrong, numbers for the rest.
class QuizDots extends StatelessWidget {
  const QuizDots({super.key, required this.quiz, this.current});
  final DailyQuiz quiz;
  final int? current;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    return Semantics(
      label: '${quiz.done} of ${quiz.total} answered, ${quiz.right} right',
      child: ExcludeSemantics(
        child: Wrap(spacing: 8, children: [
          for (var i = 0; i < quiz.total; i++)
            () {
              final a = quiz.answers[i];
              final right = a?.correct == true;
              return Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: a == null ? null : (right ? t.colorScheme.primary : tk.brassText),
                  border: a != null ? null : Border.all(color: current == i ? t.colorScheme.primary : tk.hairline, width: 1.5),
                ),
                child: a == null
                    ? Text('${i + 1}', style: t.textTheme.labelSmall)
                    : Icon(right ? Icons.check_rounded : Icons.close_rounded, size: 15, color: Colors.white),
              );
            }(),
        ]),
      ),
    );
  }
}

/// The five questions, one at a time. After each answer: right or wrong, the verse, and
/// how much of the church got it right. Pops with the updated quiz.
class TriviaScreen extends StatefulWidget {
  const TriviaScreen({super.key, required this.quiz});
  final DailyQuiz quiz;

  @override
  State<TriviaScreen> createState() => _TriviaScreenState();
}

class _TriviaScreenState extends State<TriviaScreen> {
  late DailyQuiz _quiz = widget.quiz;
  late int _index = widget.quiz.nextIndex ?? 0;

  /// The choice being checked right now: it lights up at once and says "Checking…".
  int? _checking;

  /// The last answer that didn't get through, and what to tell the member (shown with Try again).
  int? _failed;
  String? _error;

  /// Pick all that apply: the choices ticked so far (sent as a bitmask on Check answer).
  final Set<int> _ticked = {};

  /// Questions this member reported today (by index).
  final Set<int> _reported = {};

  Future<void> _report(int index) async {
    const reasons = ['The answer looks wrong', 'The question is unclear', 'Something else'];
    final reason = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Report this question', style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text('If 3 people report it, we stop using it and check it.', style: Theme.of(ctx).textTheme.bodySmall),
            const SizedBox(height: 8),
            for (final r in reasons) HairlineRow(title: r, showChevron: false, onTap: () => Navigator.pop(ctx, r)),
          ]),
        ),
      ),
    );
    if (reason == null || !mounted) return;
    try {
      await AppScope.read(context).repo.reportQuestion(_quiz, index, reason);
      if (!mounted) return;
      setState(() => _reported.add(index));
      showBethelToast(context, 'Thanks. We’ll check this question.');
    } catch (err, st) {
      logQuietly('trivia:179', err, st);
      if (mounted) showBethelToast(context, 'Couldn’t send the report. Try again.', icon: Icons.error_outline_rounded);
    }
  }

  /// One call: the tapped choice lights up with "Checking…" and the reply brings the result.
  /// If it fails, the choice stays lit with a short message and Try again; never a stuck spinner.
  Future<void> _answer(int choice) async {
    if (_quiz.answers.containsKey(_index) || _checking != null) return;
    HapticFeedback.lightImpact();
    final index = _index;
    setState(() {
      _checking = choice;
      _failed = null;
      _error = null;
    });
    try {
      final a = await AppScope.read(context).repo.answerQuiz(_quiz, index, choice);
      if (!mounted) return;
      setState(() {
        _quiz = _quiz.withAnswer(index, a);
        _checking = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _checking = null;
        _failed = choice;
        // The server's own words when it sent some (they are written for members); otherwise the connection.
        _error = e is String && e.isNotEmpty ? e : 'Couldn’t check your answer. Check your connection and try again.';
      });
    }
  }

  void _next() {
    _ticked.clear();
    _failed = null;
    _error = null;
    final n = _quiz.nextIndex;
    if (n == null) {
      setState(() => _index = _quiz.total); // summary
    } else {
      setState(() => _index = n);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (AppScope.of(context).guest) return const MembersOnly(title: 'Sign in to play trivia', icon: Icons.emoji_events_outlined);
    final t = Theme.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _quiz);
      },
      child: Scaffold(
        appBar: BethelAppBar(
          title: Text(_index >= _quiz.total ? 'Today’s trivia' : 'Question ${_index + 1} of ${_quiz.total}'),
          leading: IconButton(tooltip: 'Close', icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(context, _quiz)),
        ),
        body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
          QuizDots(quiz: _quiz, current: _index),
          const SizedBox(height: 20),
          if (_index >= _quiz.total) ..._summary(t) else ..._question(t),
        ]),
      ),
    );
  }

  List<Widget> _question(ThemeData t) {
    final tk = BethelTokens.of(context);
    final item = _quiz.items[_index];
    final a = _quiz.answers[_index];
    return [
      Align(alignment: Alignment.centerLeft, child: _KindChip(type: item.type)),
      const SizedBox(height: 12),
      Text(item.question, style: t.textTheme.headlineSmall?.copyWith(height: 1.35)),
      if (item.type == QuizType.pickAll && a == null) ...[
        const SizedBox(height: 8),
        Text('More than one is right. Tick every right one, then check.', style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
      ],
      const SizedBox(height: 20),
      ...switch (item.type) {
        QuizType.one => _oneAnswer(t, item, a),
        QuizType.trueFalse => _trueFalse(t, item, a),
        QuizType.pickAll => _pickAll(t, item, a),
      },
      if (a == null && _error != null && _checking == null) _retry(t),
      if (a != null) ...[
        const SizedBox(height: 6),
        Text(_verdict(item, a), style: t.textTheme.titleMedium?.copyWith(color: a.correct == true ? t.colorScheme.primary : tk.brassText)),
        if (a.ref.isNotEmpty) _VerseQuote(reference: a.ref),
        if (a.rightPercent != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('${a.rightPercent}% of the church got this right', style: t.textTheme.bodySmall),
          ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _next,
          child: Text(_quiz.nextIndex == null ? 'See your score' : 'Next question'),
        ),
        if (a.correct != null)
          Align(
            child: TextButton.icon(
              onPressed: _reported.contains(_index) ? null : () => _report(_index),
              icon: Icon(_reported.contains(_index) ? Icons.check_rounded : Icons.flag_outlined, size: 18),
              label: Text(_reported.contains(_index) ? 'Reported' : 'Report this question'),
            ),
          ),
      ],
    ];
  }

  String _verdict(QuizItem item, QuizAnswer a) {
    if (a.correct == null) return 'Checking…';
    if (a.correct!) return 'Right! +${a.points} points';
    final answer = a.answer;
    if (answer == null) return 'Not quite.';
    switch (item.type) {
      case QuizType.one:
        return 'Not quite. It’s ${item.choices[answer]}.';
      case QuizType.trueFalse:
        return 'Not quite. It’s ${answer == 0 ? 'true' : 'false'}.';
      case QuizType.pickAll:
        final right = quizPicks(answer);
        final found = quizPicks(a.choice).intersection(right).length;
        return '${found > 0 ? 'Almost' : 'Not quite'}. You found $found of ${right.length}.';
    }
  }

  /// How a choice looks: before answering, ticked, right, or the member's wrong pick.
  ({Color border, Color fill, double width}) _look(ThemeData t, {required bool mine, required bool right, required bool wrong, bool missed = false}) {
    final tk = BethelTokens.of(context);
    final color = right && !missed ? t.colorScheme.primary : (wrong || missed ? tk.brassText : (mine ? t.colorScheme.primary : tk.hairline));
    return (
      border: color,
      fill: right && !missed ? t.colorScheme.primary.withValues(alpha: 0.08) : (mine && !wrong ? t.colorScheme.primary.withValues(alpha: 0.05) : Colors.transparent),
      width: mine || right || wrong || missed ? 1.5 : 1,
    );
  }

  Widget _choiceTile(ThemeData t, {required String text, required VoidCallback? onTap, required ({Color border, Color fill, double width}) look, Widget? leading, Widget? trailing, String? note}) {
    final tk = BethelTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: look.fill,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: look.border, width: look.width)),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 54),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(children: [
                if (leading != null) ...[leading, const SizedBox(width: 12)],
                Expanded(
                  child: Text.rich(TextSpan(text: text, children: [
                    if (note != null) TextSpan(text: '  ·  $note', style: t.textTheme.bodySmall?.copyWith(color: tk.brassText, fontWeight: FontWeight.w600)),
                  ]), style: t.textTheme.bodyLarge),
                ),
                if (trailing != null) trailing,
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _rightIcon(ThemeData t) => PopIn(child: Icon(Icons.check_circle_rounded, color: t.colorScheme.primary, semanticLabel: 'Right answer'));
  Widget _wrongIcon() => PopIn(child: Icon(Icons.cancel_outlined, color: BethelTokens.of(context).brassText, semanticLabel: 'Your answer'));
  /// Small and quiet: the answer is on its way (usually well under a second).
  Widget _checkingLabel(ThemeData t, {Color? color}) => Semantics(
        liveRegion: true,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.6, color: color ?? t.colorScheme.primary)),
          const SizedBox(width: 6),
          Text('Checking…', style: t.textTheme.labelMedium?.copyWith(color: color ?? t.colorScheme.primary)),
        ]),
      );

  /// The answer didn't get through: what happened, and Try again (sends the same answer).
  Widget _retry(ThemeData t) {
    final tk = BethelTokens.of(context);
    return Semantics(
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.only(top: 4, bottom: 8),
        padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
        decoration: BoxDecoration(color: tk.raised, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Icon(Icons.wifi_off_rounded, size: 18, color: tk.brassText),
          const SizedBox(width: 10),
          Expanded(child: Text(_error!, style: t.textTheme.bodySmall)),
          TextButton(onPressed: _failed == null ? null : () => _answer(_failed!), child: const Text('Try again')),
        ]),
      ),
    );
  }

  List<Widget> _oneAnswer(ThemeData t, QuizItem item, QuizAnswer? a) => [
        for (var i = 0; i < item.choices.length; i++)
          () {
            final mine = a?.choice == i || _checking == i || (a == null && _failed == i);
            final right = a?.answer == i;
            final wrong = a != null && mine && !right;
            return Shake(
              active: wrong,
              child: _choiceTile(
                t,
                text: item.choices[i],
                onTap: a != null || _checking != null ? null : () => _answer(i),
                look: _look(t, mine: mine, right: right, wrong: wrong),
                trailing: _checking == i ? _checkingLabel(t) : (right ? _rightIcon(t) : (wrong ? _wrongIcon() : null)),
              ),
            );
          }(),
      ];

  List<Widget> _trueFalse(ThemeData t, QuizItem item, QuizAnswer? a) => [
        Row(children: [
          for (var i = 0; i < 2; i++) ...[
            if (i > 0) const SizedBox(width: 12),
            Expanded(
              child: () {
                final tk = BethelTokens.of(context);
                final mine = a?.choice == i || _checking == i || (a == null && _failed == i);
                final right = a?.answer == i;
                final wrong = a != null && mine && !right;
                final look = _look(t, mine: mine, right: right, wrong: wrong);
                return Material(
                  color: look.fill == Colors.transparent ? tk.card : look.fill,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: look.border, width: look.width)),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: a != null || _checking != null ? null : () => _answer(i),
                    child: SizedBox(
                      height: 112,
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Text(item.choices.length > i ? item.choices[i] : (i == 0 ? 'True' : 'False'),
                            style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 28)),
                        // The icon space only appears once there is something to show, so the word stays centred.
                        if (_checking == i || right || wrong) ...[
                          const SizedBox(height: 6),
                          SizedBox(height: 22, child: _checking == i ? _checkingLabel(t) : (right ? _rightIcon(t) : _wrongIcon())),
                        ],
                      ]),
                    ),
                  ),
                );
              }(),
            ),
          ],
        ]),
        const SizedBox(height: 10),
      ];

  List<Widget> _pickAll(ThemeData t, QuizItem item, QuizAnswer? a) {
    final tk = BethelTokens.of(context);
    final ticked = a == null ? _ticked : quizPicks(a.choice);
    final rightSet = a?.answer == null ? const <int>{} : quizPicks(a!.answer!);
    final busy = _checking != null;
    return [
      for (var i = 0; i < item.choices.length; i++)
        () {
          final mine = ticked.contains(i);
          final right = rightSet.contains(i);
          final done = a?.answer != null;
          final wrong = done && mine && !right;
          final missed = done && right && !mine;
          return Semantics(
            checked: mine,
            child: _choiceTile(
              t,
              text: item.choices[i],
              note: missed ? 'you missed this' : null,
              onTap: a != null || busy ? null : () => setState(() => mine ? _ticked.remove(i) : _ticked.add(i)),
              look: _look(t, mine: mine, right: done && right, wrong: wrong, missed: missed),
              leading: _TickBox(on: mine, color: wrong ? tk.brassText : t.colorScheme.primary),
              trailing: done && right && mine ? _rightIcon(t) : (wrong ? _wrongIcon() : null),
            ),
          );
        }(),
      if (a == null) ...[
        const SizedBox(height: 6),
        Text(
          _ticked.isEmpty ? 'Tick at least one' : '${_ticked.length} ticked',
          textAlign: TextAlign.center,
          style: t.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _ticked.isEmpty || busy ? null : () => _answer(quizMask(_ticked)),
          child: busy ? _checkingLabel(t, color: t.colorScheme.onSurfaceVariant) : const Text('Check answer'),
        ),
      ],
    ];
  }

  List<Widget> _summary(ThemeData t) => [
        Text('${_quiz.right} of ${_quiz.total} right', style: t.textTheme.headlineMedium),
        const SizedBox(height: 4),
        Text('+${_quiz.points} points today · new questions tomorrow', style: t.textTheme.bodyMedium),
        const SizedBox(height: 24),
        FilledButton(onPressed: () => Navigator.pop(context, _quiz), child: const Text('Done')),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LeaderboardScreen())),
          child: const Text('See the leaderboard'),
        ),
      ];
}

/// The verse behind an answer, from the Bible bundled in the app.
class _VerseQuote extends StatelessWidget {
  const _VerseQuote({required this.reference});
  final String reference;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    return FutureBuilder<String?>(
      future: () async {
        final ref = parseBibleRef(reference);
        if (ref == null) return null;
        await BibleText.load(BibleVersion.kjv);
        return biblePassage(BibleVersion.kjv, ref);
      }(),
      builder: (context, snap) => Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: tk.raised, borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (snap.data != null && snap.data!.isNotEmpty)
            Text('“${snap.data}”', style: t.textTheme.bodyMedium?.copyWith(fontFamily: BethelFonts.display, height: 1.5)),
          Text(reference, style: t.textTheme.labelMedium?.copyWith(color: tk.brassText)),
        ]),
      ),
    );
  }
}

class LeaderRow extends StatelessWidget {
  const LeaderRow({super.key, required this.rank, required this.entry, this.me = false});
  final int rank;
  final LeaderboardEntry entry;
  final bool me;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    const medals = [Color(0xFFC9A44C), Color(0xFFA7ADB4), Color(0xFFB98B5E)];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(shape: BoxShape.circle, color: rank <= 3 ? medals[rank - 1] : tk.raised),
          child: Text('$rank', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: rank <= 3 ? Colors.white : t.colorScheme.onSurface)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(me ? '${entry.name} (you)' : entry.name,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.bodyMedium?.copyWith(fontWeight: me ? FontWeight.w600 : FontWeight.w400)),
        ),
        if (entry.streak > 1) ...[
          Icon(Icons.local_fire_department_rounded, size: 14, color: tk.brassText),
          Text('${entry.streak}', style: t.textTheme.bodySmall),
          const SizedBox(width: 10),
        ],
        Text('${entry.points} pts', style: t.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
      ]),
    );
  }
}

/// Top three on a podium (2 · 1 · 3).
class Podium extends StatelessWidget {
  const Podium({super.key, required this.top});
  final List<LeaderboardEntry> top;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    const colors = [Color(0xFFC9A44C), Color(0xFFA7ADB4), Color(0xFFB98B5E)];
    const heights = [66.0, 46.0, 32.0];
    Widget col(int i) {
      if (i >= top.length) return const Expanded(child: SizedBox());
      final e = top[i];
      final initials = e.name.split(' ').where((w) => w.isNotEmpty).take(2).map((w) => w[0]).join();
      return Expanded(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: tk.raised, border: Border.all(color: colors[i], width: 2)),
            child: Text(initials, style: t.textTheme.labelLarge),
          ),
          const SizedBox(height: 6),
          Text(e.name, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: t.textTheme.labelMedium),
          Text('${e.points} pts', style: t.textTheme.bodySmall),
          const SizedBox(height: 6),
          Container(
            height: heights[i],
            alignment: Alignment.topCenter,
            padding: const EdgeInsets.only(top: 6),
            decoration: BoxDecoration(color: colors[i], borderRadius: const BorderRadius.vertical(top: Radius.circular(10))),
            child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16)),
          ),
        ]),
      );
    }

    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [col(1), const SizedBox(width: 10), col(0), const SizedBox(width: 10), col(2)]);
  }
}

/// The weekly leaderboard card (Tuesday–Saturday) and, with [lastWeek], Monday's winners.
class LeaderboardCard extends StatelessWidget {
  const LeaderboardCard({super.key, required this.board, this.lastWeek = false});
  final Leaderboard board;
  final bool lastWeek;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final b = board;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      decoration: BoxDecoration(color: tk.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: tk.hairline)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(lastWeek ? 'Last week’s winners' : 'Leaderboard', style: t.textTheme.titleLarge),
        Text(lastWeek ? 'Final standings' : 'This week · starts over every Monday', style: t.textTheme.bodySmall),
        const SizedBox(height: 14),
        if (b.top.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(lastWeek ? 'Nobody played last week.' : 'No scores yet this week. Play today’s trivia to be first.', style: t.textTheme.bodyMedium),
          )
        else
          Podium(top: b.top.take(3).toList()),
        if (b.me != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: tk.raised, borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              Text('#${b.myRank ?? '-'}', style: t.textTheme.titleMedium),
              const SizedBox(width: 12),
              Expanded(child: Text(lastWeek ? 'You finished with ${b.me!.points} points' : 'You · ${b.me!.name}', style: t.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600))),
              if (!lastWeek) Text('${b.me!.points} pts', style: t.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
            ]),
          ),
        ],
        if (lastWeek)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text('A new week has started — everyone is back to 0.', style: t.textTheme.bodySmall),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LeaderboardScreen(lastWeek: lastWeek))),
            child: const Text('See full leaderboard'),
          ),
        ),
      ]),
    );
  }
}

/// Sunday: the leaderboard closes tonight. Shows your gap to the next place.
class FinalDayCard extends StatelessWidget {
  const FinalDayCard({super.key, required this.board, required this.onPlay, this.canPlay = true});
  final Leaderboard board;
  final VoidCallback onPlay;
  final bool canPlay;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final b = board;
    final rank = b.myRank;
    final above = rank != null && rank > 1 && rank - 2 < b.top.length ? b.top[rank - 2] : null;
    final headline = b.me == null
        ? 'Last day to get on this week’s board'
        : rank == 1
            ? 'You’re #1 — hold on to it today'
            : above != null
                ? 'You’re #$rank — ${above.points - b.me!.points} points behind ${above.name.split(' ').first} for #${rank! - 1}'
                : 'You’re #$rank this week';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: tk.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: tk.brassText, width: 1.5)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.emoji_events_outlined, size: 16, color: tk.brassText),
          const SizedBox(width: 8),
          Expanded(
            child: Text('FINAL DAY · LEADERBOARD CLOSES TONIGHT',
                style: t.textTheme.labelSmall?.copyWith(color: tk.brassText, letterSpacing: 0.8, fontWeight: FontWeight.w700)),
          ),
        ]),
        const SizedBox(height: 8),
        Text(headline, style: t.textTheme.titleLarge),
        if (canPlay) Text('Today’s questions could move you up.', style: t.textTheme.bodySmall),
        const SizedBox(height: 6),
        if (above != null) LeaderRow(rank: rank! - 1, entry: above),
        if (b.me != null) LeaderRow(rank: rank ?? 0, entry: b.me!, me: true),
        if (b.me == null)
          for (var i = 0; i < b.top.length && i < 3; i++) LeaderRow(rank: i + 1, entry: b.top[i]),
        if (canPlay) ...[
          const SizedBox(height: 8),
          FilledButton(onPressed: onPlay, child: const Text('Play today’s questions')),
        ],
      ]),
    );
  }
}

/// The full leaderboard (wireframe AF1): This week · <this month> · All time, or last week's final one.
class LeaderboardScreen extends StatefulWidget {
  const LeaderboardScreen({super.key, this.lastWeek = false, this.period = BoardPeriod.week});
  final bool lastWeek;
  final BoardPeriod period;

  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen> {
  late BoardPeriod _period = widget.period;

  static const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

  @override
  Widget build(BuildContext context) {
    if (AppScope.of(context).guest) return const MembersOnly(title: 'Sign in to see the leaderboard', icon: Icons.emoji_events_outlined);
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final now = appNow();
    final month = _months[now.month - 1];
    final lastDay = DateTime(now.year, now.month + 1, 0).day;
    final note = widget.lastWeek
        ? 'Final standings'
        : switch (_period) {
            BoardPeriod.week => 'Starts over every Monday',
            BoardPeriod.month => 'Month ends ${month.substring(0, 3)} $lastDay at midnight. Ties: more right answers, then earlier answers.',
            BoardPeriod.allTime => 'Every point since the monthly board began',
          };
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Leaderboard')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 32), children: [
        if (widget.lastWeek)
          Text('Last week', style: t.textTheme.headlineSmall)
        else
          SegmentedButton<BoardPeriod>(
            showSelectedIcon: false,
            segments: [
              const ButtonSegment(value: BoardPeriod.week, label: Text('This week')),
              ButtonSegment(value: BoardPeriod.month, label: Text(month)),
              const ButtonSegment(value: BoardPeriod.allTime, label: Text('All time')),
            ],
            selected: {_period},
            onSelectionChanged: (s) => setState(() => _period = s.first),
          ),
        const SizedBox(height: 8),
        Text(note, style: t.textTheme.bodySmall),
        const SizedBox(height: 12),
        AsyncView<Leaderboard>(
          key: ValueKey(_period),
          load: () => AppScope.read(context).repo.leaderboard(limit: 50, lastWeek: widget.lastWeek, period: widget.lastWeek ? BoardPeriod.week : _period),
          builder: (context, b) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (b.top.isEmpty)
              const BethelEmptyState(
                icon: Icons.emoji_events_outlined,
                title: 'No scores yet',
                message: 'Answer today’s trivia on Home to be the first on the board',
              )
            else ...[
              for (var i = 0; i < b.top.length; i++) LeaderRow(rank: i + 1, entry: b.top[i], me: b.top[i].uid == b.me?.uid),
              if (b.me != null && (b.myRank ?? 0) > b.top.length) ...[
                const SizedBox(height: 4),
                Divider(color: tk.hairline),
                LeaderRow(rank: b.myRank!, entry: b.me!, me: true),
              ],
            ],
          ]),
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: tk.raised, borderRadius: BorderRadius.circular(12)),
          child: Text(
            'How points work: 5 questions a day, the same for everyone. 10 points for each right answer, plus 2 for every day in a row you’ve finished them (up to 10 extra). '
            'The champion of each month is on Home on the 1st.',
            style: t.textTheme.bodySmall?.copyWith(height: 1.45),
          ),
        ),
      ]),
    );
  }
}

/// "ONE ANSWER", "TRUE OR FALSE" or "PICK ALL THAT APPLY" above the question.
class _KindChip extends StatelessWidget {
  const _KindChip({required this.type});
  final QuizType type;

  @override
  Widget build(BuildContext context) {
    final tk = BethelTokens.of(context);
    final label = switch (type) {
      QuizType.one => 'ONE ANSWER',
      QuizType.trueFalse => 'TRUE OR FALSE',
      QuizType.pickAll => 'PICK ALL THAT APPLY',
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: tk.raised, borderRadius: BorderRadius.circular(999)),
      child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.6, color: tk.brassText)),
    );
  }
}

/// A square tick box for pick-all choices.
class _TickBox extends StatelessWidget {
  const _TickBox({required this.on, required this.color});
  final bool on;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: on ? color : null,
        borderRadius: BorderRadius.circular(7),
        border: on ? null : Border.all(color: Theme.of(context).colorScheme.onSurfaceVariant, width: 1.5),
      ),
      child: on ? Icon(Icons.check_rounded, size: 17, color: Theme.of(context).colorScheme.onPrimary) : null,
    );
  }
}
