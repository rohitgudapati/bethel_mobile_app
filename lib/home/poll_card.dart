import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/clock.dart';
import '../app/log.dart';
import '../app/theme.dart';
import '../data/models.dart';
import '../widgets/common.dart';

const _ivoryMuted = Color(0xC7F5F2EB); // ivory at 78%, as on the other dark Home cards
const _days = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];

/// Home › Quick poll (wireframe AG4): tap an answer; the bars show after you answer, and you
/// can change it until the poll closes. Admins ask it in Church admin › Quick polls.
class PollCard extends StatefulWidget {
  const PollCard({super.key, required this.poll});
  final Poll poll;

  @override
  State<PollCard> createState() => _PollCardState();
}

class _PollCardState extends State<PollCard> {
  late Poll _poll = widget.poll;
  bool _busy = false;

  @override
  void didUpdateWidget(PollCard old) {
    super.didUpdateWidget(old);
    if (!_busy) _poll = widget.poll;
  }

  Future<void> _vote(int i) async {
    if (_busy || _poll.myChoice == i) return;
    final before = _poll;
    setState(() {
      _busy = true;
      _poll = _poll.answered(i);
    });
    try {
      await AppScope.read(context).repo.votePoll(_poll.id, i);
    } catch (err, st) {
      logQuietly('poll_card:vote', err, st);
      if (!mounted) return;
      setState(() => _poll = before);
      showBethelToast(context, 'Couldn’t save your answer. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _closes(DateTime now) {
    final c = _poll.closesAt;
    final days = DateTime(c.year, c.month, c.day).difference(DateTime(now.year, now.month, now.day)).inDays;
    return days <= 0 ? 'CLOSES TODAY' : days == 1 ? 'CLOSES TOMORROW' : days < 7 ? 'CLOSES ${_days[c.weekday - 1]}' : 'CLOSES IN $days DAYS';
  }

  @override
  Widget build(BuildContext context) {
    final p = _poll;
    final now = appNow();
    final answered = p.myChoice != null;
    final bars = answered && p.showResults;
    final total = p.total;
    return Semantics(
      container: true,
      label: 'Quick poll',
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
        decoration: BoxDecoration(color: BethelColors.forest, borderRadius: BorderRadius.circular(24)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('QUICK POLL · ${_closes(now)}',
              style: const TextStyle(fontSize: 12, letterSpacing: 1.2, fontWeight: FontWeight.w600, color: BethelColors.brassLight)),
          const SizedBox(height: 12),
          Text(p.question, style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 24, height: 1.2, color: BethelColors.ivory)),
          const SizedBox(height: 14),
          for (final (i, o) in p.options.indexed) ...[
            _Option(
              label: o,
              chosen: p.myChoice == i,
              percent: bars && total > 0 ? (p.countOf(i) * 100 / total).round() : null,
              onTap: () => _vote(i),
            ),
            const SizedBox(height: 8),
          ],
          Text(
            !answered
                ? (p.showResults ? 'Tap one · anonymous · results show after you answer' : 'Tap one · answers are anonymous')
                : [
                    if (p.showResults) total == 1 ? '1 answer' : '$total answers',
                    'you chose ${p.options[p.myChoice!]}',
                    'tap to change',
                  ].join(' · '),
            style: const TextStyle(fontSize: 13, color: _ivoryMuted),
          ),
        ]),
      ),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({required this.label, required this.chosen, required this.onTap, this.percent});
  final String label;
  final bool chosen;
  final int? percent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final showBar = percent != null;
    return Semantics(
      button: true,
      selected: chosen,
      label: showBar ? '$label, $percent percent' : label,
      excludeSemantics: true,
      child: Material(
        color: showBar ? const Color(0x14FFFFFF) : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: showBar ? BorderSide.none : BorderSide(color: chosen ? BethelColors.brassLight : const Color(0x40FFFFFF), width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Stack(children: [
              if (showBar)
                Positioned.fill(
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: (percent! / 100).clamp(0.0, 1.0),
                    child: ColoredBox(color: chosen ? const Color(0x73D9AE55) : const Color(0x1AFFFFFF)),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(children: [
                  Expanded(child: Text(label, style: const TextStyle(fontSize: BethelType.body, color: BethelColors.ivory))),
                  if (chosen) const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.check_rounded, size: 18, color: BethelColors.ivory)),
                  if (showBar) Padding(padding: const EdgeInsets.only(left: 10), child: Text('$percent%', style: const TextStyle(fontSize: 15, color: BethelColors.ivory))),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
