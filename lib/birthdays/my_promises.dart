import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../app/app_state.dart';
import '../app/clock.dart';
import '../app/theme.dart';
import '../data/models.dart';
import '../widgets/bethel_app_bar.dart';
import '../widgets/common.dart';
import '../widgets/profile_photo.dart';

const _days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String _first(String name) => name.trim().split(RegExp(r'\s+')).firstOrNull ?? name;

/// The promise itself: the verse in the display serif, its reference, the elders' word.
class PromiseText extends StatelessWidget {
  const PromiseText({super.key, required this.promise, this.light = true});
  final BirthdayPromise promise;

  /// On the forest card (light text) or on ivory.
  final bool light;

  @override
  Widget build(BuildContext context) {
    final p = promise;
    final ink = light ? Colors.white : BethelColors.ink;
    final soft = light ? const Color(0xFFC9D2CE) : BethelColors.muted;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('“${p.text}”', style: TextStyle(fontFamily: BethelFonts.display, fontSize: 22, height: 1.3, color: ink)),
      const SizedBox(height: 8),
      Text('${p.ref} · KJV', style: TextStyle(fontSize: 14, color: soft)),
      if (p.word.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text('${p.word}${p.signed.isEmpty ? '' : ' — ${p.signed.split(',').first}'}', style: TextStyle(fontSize: 15, height: 1.4, color: ink)),
      ],
    ]);
  }
}

/// Home on the member's birthday (wireframe Z3): the same Home, with one card on top.
class BirthdayHomeCard extends StatefulWidget {
  const BirthdayHomeCard({super.key, required this.promise});
  final BirthdayPromise promise;

  @override
  State<BirthdayHomeCard> createState() => _BirthdayHomeCardState();
}

class _BirthdayHomeCardState extends State<BirthdayHomeCard> {
  late bool _thanked = widget.promise.thanked;

  Future<void> _thank() async {
    setState(() => _thanked = true);
    try {
      await AppScope.read(context).repo.thankPromise(widget.promise.year);
      if (mounted) showToast(context, 'We told the elders. Thank you!');
    } catch (_) {
      if (mounted) setState(() => _thanked = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = widget.promise;
    final name = _first(state.user?.name ?? '');
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
      decoration: BoxDecoration(color: BethelColors.forest, borderRadius: BorderRadius.circular(22)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Text('Happy birthday, $name', style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 26, color: Colors.white, height: 1.15)),
          ),
          ProfilePhoto(url: state.photoUrl, initials: state.user?.initials ?? '', size: 52, ring: const Color(0xFFD9AE55)),
        ]),
        const SizedBox(height: 14),
        if (p.hasPromise) ...[
          const Text('A PROMISE FOR YOU · FROM THE ELDERS',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 1.4, color: BethelColors.brassLight)),
          const SizedBox(height: 10),
          PromiseText(promise: p),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: BethelColors.ivory, foregroundColor: BethelColors.forest),
                onPressed: _thanked ? null : _thank,
                child: Text(_thanked ? 'Thanks sent' : 'Say thanks'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Color(0x8CFFFFFF))),
                onPressed: () => SharePlus.instance.share(ShareParams(text: '“${p.text}” ${p.ref} (KJV)\n\nMy birthday promise from the elders of Bethel Prayer House.')),
                child: const Text('Share'),
              ),
            ),
          ]),
        ] else
          const Text('The Bethel family thanks God for you today.', style: TextStyle(fontSize: 16, color: Color(0xFFC9D2CE))),
      ]),
    );
  }
}

/// The first open on the member's birthday (wireframe Z2, chosen): their photo, "Happy
/// birthday", and confetti that keeps falling until they tap Open my promise or Go to Home.
class BirthdayWelcomeScreen extends StatefulWidget {
  const BirthdayWelcomeScreen({super.key, required this.promise});
  final BirthdayPromise promise;

  @override
  State<BirthdayWelcomeScreen> createState() => _BirthdayWelcomeScreenState();
}

class _BirthdayWelcomeScreenState extends State<BirthdayWelcomeScreen> with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final now = appNow();
    final calm = MediaQuery.of(context).disableAnimations;
    final name = _first(state.user?.name ?? '');
    return Scaffold(
      backgroundColor: BethelColors.forest,
      body: Stack(children: [
        if (!calm) Positioned.fill(child: IgnorePointer(child: AnimatedBuilder(animation: _spin, builder: (_, __) => CustomPaint(painter: _Confetti(_spin.value))))),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
            child: Column(children: [
              const Spacer(flex: 2),
              ProfilePhoto(url: state.photoUrl, initials: state.user?.initials ?? '', size: 132, ring: const Color(0xFFD9AE55)),
              const SizedBox(height: 24),
              Text('${_days[now.weekday - 1].toUpperCase()} · ${_months[now.month - 1].toUpperCase()} ${now.day}',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, letterSpacing: 1.6, color: BethelColors.brassLight)),
              const SizedBox(height: 8),
              Text('Happy birthday, $name',
                  textAlign: TextAlign.center, style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 36, color: Colors.white, height: 1.1)),
              const SizedBox(height: 12),
              Text(
                widget.promise.hasPromise
                    ? 'The Bethel family thanks God for you today. The elders have a birthday promise for you.'
                    : 'The Bethel family thanks God for you today.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 17, height: 1.4, color: Color(0xFFC9D2CE)),
              ),
              const Spacer(flex: 3),
              if (widget.promise.hasPromise)
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: BethelColors.ivory, foregroundColor: BethelColors.forest, minimumSize: const Size.fromHeight(52)),
                    onPressed: () => Navigator.pop(context, 'promise'),
                    child: const Text('Open my promise'),
                  ),
                ),
              const SizedBox(height: 8),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                onPressed: () => Navigator.pop(context, 'home'),
                child: const Text('Go to Home'),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// Gold, ivory and sage pieces falling and turning, on a loop (the same pieces each time).
class _Confetti extends CustomPainter {
  _Confetti(this.t);
  final double t;
  static const _colors = [Color(0xFFD9AE55), Color(0xFFF5F2EB), Color(0xFF9FC1B6), Color(0xFFE2CFAE)];

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.Random(7);
    final paint = Paint();
    for (var i = 0; i < 60; i++) {
      final x0 = r.nextDouble() * size.width, speed = 0.6 + r.nextDouble() * 0.8, phase = r.nextDouble();
      final y = ((t * speed + phase) % 1.0) * (size.height + 40) - 20;
      final x = x0 + math.sin((t * 2 * math.pi * speed) + i) * 14;
      paint.color = _colors[i % _colors.length].withValues(alpha: 0.9);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(t * 2 * math.pi * (i.isEven ? 1 : -1) + i);
      canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-4, -2, 8, 4), const Radius.circular(1)), paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_Confetti old) => old.t != t;
}

/// You › My birthday promises (wireframe Z4): every promise the elders gave, newest first.
class MyPromisesScreen extends StatelessWidget {
  const MyPromisesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('My birthday promises')),
      body: AsyncView<List<BirthdayPromise>>(
        load: () => AppScope.read(context).repo.myPromises(),
        builder: (context, list) => ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 32), children: [
          Text('Every promise the elders gave you on your birthday.', style: t.textTheme.bodyMedium),
          const SizedBox(height: 16),
          if (list.isEmpty)
            const BethelEmptyState(icon: Icons.cake_outlined, title: 'None yet', message: 'On your birthday the elders’ promise appears here.')
          else
            for (final p in list)
              Container(
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(color: tk.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: tk.hairline)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${p.year} · ${_months[p.month - 1].toUpperCase()} ${p.day}',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.4, color: tk.brassText)),
                  const SizedBox(height: 8),
                  Text('“${p.text}”', style: t.textTheme.titleMedium?.copyWith(fontFamily: BethelFonts.display, fontWeight: FontWeight.w400, height: 1.3)),
                  const SizedBox(height: 6),
                  Text([p.ref, if (p.signed.isNotEmpty) 'from ${p.signed.split(',').first}'].join(' · '), style: t.textTheme.bodySmall),
                  if (p.word.isNotEmpty) ...[const SizedBox(height: 8), Text(p.word, style: t.textTheme.bodyMedium)],
                ]),
              ),
        ]),
      ),
    );
  }
}
