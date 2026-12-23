import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/log.dart';
import '../app/theme.dart';
import '../data/models.dart';
import '../widgets/common.dart';
import '../widgets/sign_in_prompt.dart';

/// "Are you coming?" on an event with RSVP on (wireframe AG6): Coming / Maybe / Can't come, and
/// how many from the family. Saved as soon as it changes; it can be changed any time.
class RsvpCard extends StatefulWidget {
  const RsvpCard({super.key, required this.event});
  final ChurchEvent event;

  @override
  State<RsvpCard> createState() => _RsvpCardState();
}

class _RsvpCardState extends State<RsvpCard> {
  Rsvp? _mine;
  bool _loaded = false;

  /// What the server's totals said when the page opened, so our own change shows at once.
  Rsvp? _atOpen;

  @override
  void initState() {
    super.initState();
    final state = AppScope.read(context);
    if (state.guest) {
      _loaded = true;
      return;
    }
    state.repo.myRsvp(widget.event).then((r) {
      if (!mounted) return;
      setState(() {
        _mine = r;
        _atOpen = r;
        _loaded = true;
      });
    }, onError: (Object err, StackTrace st) {
      logQuietly('rsvp_card:load', err, st);
      if (mounted) setState(() => _loaded = true);
    });
  }

  Future<void> _save(Rsvp r) async {
    final before = _mine;
    setState(() => _mine = r);
    try {
      await AppScope.read(context).repo.saveRsvp(widget.event, r);
    } catch (err, st) {
      logQuietly('rsvp_card:save', err, st);
      if (!mounted) return;
      setState(() => _mine = before);
      showBethelToast(context, 'Couldn’t save. Check your connection and try again.');
    }
  }

  int _peopleOf(Rsvp? r, String answer) => r != null && r.answer == answer ? r.people : 0;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final state = AppScope.of(context);
    final coming = widget.event.rsvpComing - _peopleOf(_atOpen, 'yes') + _peopleOf(_mine, 'yes');
    final heading = Text('ARE YOU COMING?',
        style: t.textTheme.labelSmall?.copyWith(color: tk.brassText, letterSpacing: 1.6, fontWeight: FontWeight.w700));
    if (state.guest) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        heading,
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () => needsSignIn(context, 'Sign in to tell the church you’re coming', icon: Icons.how_to_reg_outlined),
          child: const Text('Sign in to answer'),
        ),
      ]);
    }
    final answer = _mine?.answer;
    final people = _mine?.people ?? 1;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      heading,
      const SizedBox(height: 8),
      SegmentedButton<String>(
        showSelectedIcon: false,
        emptySelectionAllowed: true,
        segments: const [
          ButtonSegment(value: 'yes', label: Text('Coming')),
          ButtonSegment(value: 'maybe', label: Text('Maybe')),
          ButtonSegment(value: 'no', label: Text('Can’t come')),
        ],
        selected: {if (answer != null) answer},
        onSelectionChanged: !_loaded
            ? null
            : (s) {
                if (s.isEmpty) return;
                _save(Rsvp(answer: s.first, people: s.first == 'no' ? 0 : (people < 1 ? 1 : people)));
              },
      ),
      if (answer == 'yes' || answer == 'maybe') ...[
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: tk.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: tk.hairline)),
          child: Row(children: [
            IconButton.outlined(
              tooltip: 'One fewer',
              onPressed: people <= 1 ? null : () => _save(Rsvp(answer: answer!, people: people - 1)),
              icon: const Icon(Icons.remove_rounded),
            ),
            SizedBox(
              width: 44,
              child: Text('$people',
                  textAlign: TextAlign.center, semanticsLabel: people == 1 ? '1 person' : '$people people', style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 28)),
            ),
            IconButton.outlined(
              tooltip: 'One more',
              onPressed: people >= 20 ? null : () => _save(Rsvp(answer: answer!, people: people + 1)),
              icon: const Icon(Icons.add_rounded),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(people == 1 ? 'Just me' : 'from my family, me included', style: t.textTheme.bodySmall)),
          ]),
        ),
      ],
      const SizedBox(height: 8),
      Text(
        [
          if (coming > 0) coming == 1 ? '1 person coming so far.' : '$coming people coming so far.',
          answer == null ? 'Your answer helps the church plan food and seats.' : 'You can change this any time.',
        ].join(' '),
        style: t.textTheme.bodySmall,
      ),
    ]);
  }
}
