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

String _initialsOf(String name) {
  final parts = name.replaceAll('&', ' ').trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  return (parts.length == 1 ? parts.first[0] : '${parts.first[0]}${parts.last[0]}').toUpperCase();
}

/// Who a celebration is for, in a circle (two overlapping for a couple): their profile photo,
/// or the one the admins added, or initials.
class CelebrationPhoto extends StatelessWidget {
  const CelebrationPhoto({super.key, required this.promise, this.size = 52});
  final BirthdayPromise promise;
  final double size;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    const ring = Color(0xFFD9AE55);
    final p = promise;
    if (!p.isAnniversary && !p.isChild) {
      return ProfilePhoto(url: state.photoUrl, initials: state.user?.initials ?? '', size: size, ring: ring);
    }
    if (p.isChild) {
      return ProfilePhoto(url: p.photoUrls.firstOrNull ?? '', initials: _initialsOf(p.forName), size: size, ring: ring);
    }
    // A couple: the two photos the server sent; the member's own profile photo stands in for theirs.
    final names = p.forName.split('&').map((x) => x.trim()).toList();
    final urls = [...p.photoUrls];
    if (urls.isEmpty && state.photoUrl.isNotEmpty) urls.add(state.photoUrl);
    Widget one(int i) => ProfilePhoto(url: i < urls.length ? urls[i] : '', initials: i < names.length ? _initialsOf(names[i]) : '', size: size * 0.82, ring: ring);
    return SizedBox(
      width: size * 1.45,
      height: size * 0.82 + 6,
      child: Stack(children: [Positioned(left: 0, child: one(0)), Positioned(right: 0, child: one(1))]),
    );
  }
}

/// The card's heading: "Happy birthday, Samuel", "Happy anniversary, Samuel & Grace",
/// "Jessie turns 10 today".
String celebrationTitle(BirthdayPromise p, String me) {
  if (p.isAnniversary) return p.years != null ? '${p.years} years today' : 'Happy anniversary, ${p.forName}';
  if (p.isChild) return p.age != null ? '${p.forName} turns ${p.age} today' : '${p.forName}’s birthday today';
  return 'Happy birthday, $me';
}

/// Home on a day of celebrations (wireframes Z3, K4, A2): the same Home, one card on top for
/// each: the member's birthday, their wedding anniversary, each of their children's birthdays.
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
      await AppScope.read(context).repo.thankPromise(widget.promise.key.isEmpty ? '${widget.promise.year}' : widget.promise.key);
      if (mounted) showToast(context, 'We told the elders. Thank you!');
    } catch (_) {
      if (mounted) setState(() => _thanked = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = widget.promise;
    final me = _first(state.user?.name ?? '');
    final eyebrow = p.isAnniversary
        ? 'A PROMISE FOR YOU BOTH · FROM THE ELDERS'
        : p.isChild
            ? 'A PROMISE FOR ${p.forName.toUpperCase()} · FROM THE ELDERS'
            : 'A PROMISE FOR YOU · FROM THE ELDERS';
    final sub = p.isAnniversary
        ? (p.years != null ? 'Happy anniversary, ${p.forName}' : 'The Bethel family thanks God for you both.')
        : p.isChild
            ? (p.hasApp ? '${p.forName} got this promise on their phone too.' : 'Read it to ${p.forName} today.')
            : null;
    final shareWhat = p.isAnniversary ? 'Our anniversary promise' : p.isChild ? '${p.forName}’s birthday promise' : 'My birthday promise';
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
      decoration: BoxDecoration(color: BethelColors.forest, borderRadius: BorderRadius.circular(22)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(celebrationTitle(p, me), style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 26, color: Colors.white, height: 1.15)),
              if (sub != null) ...[const SizedBox(height: 4), Text(sub, style: const TextStyle(fontSize: 14, color: Color(0xFFC9D2CE)))],
            ]),
          ),
          const SizedBox(width: 10),
          CelebrationPhoto(promise: p),
        ]),
        const SizedBox(height: 14),
        if (p.hasPromise) ...[
          Text(eyebrow, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 1.4, color: BethelColors.brassLight)),
          const SizedBox(height: 10),
          PromiseText(promise: p),
          const SizedBox(height: 14),
          Wrap(spacing: 10, runSpacing: 8, children: [
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: BethelColors.ivory, foregroundColor: BethelColors.forest),
              onPressed: _thanked ? null : _thank,
              child: Text(_thanked ? 'Thanks sent' : 'Say thanks'),
            ),
            OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Color(0x8CFFFFFF))),
              onPressed: () => SharePlus.instance.share(ShareParams(text: '“${p.text}” ${p.ref} (KJV)\n\n$shareWhat from the elders of Bethel Prayer House.')),
              child: const Text('Share'),
            ),
          ]),
        ] else
          Text(
            p.isAnniversary ? 'The Bethel family thanks God for you both today.' : p.isChild ? 'The Bethel family thanks God for ${p.forName} today.' : 'The Bethel family thanks God for you today.',
            style: const TextStyle(fontSize: 16, color: Color(0xFFC9D2CE)),
          ),
      ]),
    );
  }
}

/// The first open on a day of celebrations (wireframes Z2, K3): who it's for, "Happy
/// birthday", and confetti that keeps falling until they tap Open the promise or Go to Home.
/// [promises] are the ones with a full-screen moment here (a child with their own phone has it
/// there); [all] are the day's celebrations, for the "Today" line.
class BirthdayWelcomeScreen extends StatefulWidget {
  const BirthdayWelcomeScreen({super.key, required this.promises, List<BirthdayPromise>? all}) : all = all ?? promises;
  final List<BirthdayPromise> promises;
  final List<BirthdayPromise> all;

  @override
  State<BirthdayWelcomeScreen> createState() => _BirthdayWelcomeScreenState();
}

/// "your birthday", "your anniversary", "Jessie's birthday".
String _what(BirthdayPromise p) => p.isAnniversary ? 'your anniversary' : p.isChild ? '${p.forName}’s birthday' : 'your birthday';

String _andList(List<String> xs) => xs.length <= 1 ? xs.join() : '${xs.sublist(0, xs.length - 1).join(', ')} and ${xs.last}';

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
    final me = _first(state.user?.name ?? '');
    final p = widget.promises.first;
    final title = p.isAnniversary ? 'Happy anniversary, ${p.forName}' : p.isChild ? 'Happy birthday, ${p.forName}!' : 'Happy birthday, $me';
    final dateLine = [
      _days[now.weekday - 1].toUpperCase(),
      '${_months[now.month - 1].toUpperCase()} ${now.day}',
      if (p.isChild && p.age != null) '${p.forName.toUpperCase()} TURNS ${p.age}',
      if (p.isAnniversary && p.years != null) '${p.years} YEARS',
    ].join(' · ');
    final anyPromise = widget.all.any((x) => x.hasPromise);
    final message = widget.all.length > 1
        ? 'Today: ${_andList([for (final x in widget.all) _what(x)])}. The Bethel family thanks God for you.${anyPromise ? ' The elders wrote promises: they are on Home.' : ''}'
        : p.isAnniversary
            ? 'The Bethel family thanks God for you both.${p.hasPromise ? ' The elders have a promise for you.' : ''}'
            : p.isChild
                ? 'The Bethel family thanks God for ${p.forName} today.${p.hasPromise ? ' Show this to ${p.forName}: the elders wrote a birthday promise.' : ''}'
                : 'The Bethel family thanks God for you today.${p.hasPromise ? ' The elders have a birthday promise for you.' : ''}';
    return Scaffold(
      backgroundColor: BethelColors.forest,
      body: Stack(children: [
        if (!calm) Positioned.fill(child: IgnorePointer(child: AnimatedBuilder(animation: _spin, builder: (_, __) => CustomPaint(painter: _Confetti(_spin.value))))),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
            child: Column(children: [
              const Spacer(flex: 2),
              CelebrationPhoto(promise: p, size: 132),
              const SizedBox(height: 24),
              Text(dateLine, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, letterSpacing: 1.6, color: BethelColors.brassLight)),
              const SizedBox(height: 8),
              Text(title, textAlign: TextAlign.center, style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 36, color: Colors.white, height: 1.1)),
              const SizedBox(height: 12),
              Text(message, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, height: 1.4, color: Color(0xFFC9D2CE))),
              const Spacer(flex: 3),
              if (anyPromise)
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: BethelColors.ivory, foregroundColor: BethelColors.forest, minimumSize: const Size.fromHeight(52)),
                    onPressed: () => Navigator.pop(context, 'promise'),
                    child: Text(widget.all.where((x) => x.hasPromise).length > 1
                        ? 'Open the promises'
                        : p.isChild
                            ? 'Open ${p.forName}’s promise'
                            : p.isAnniversary
                                ? 'Open our promise'
                                : 'Open my promise'),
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

/// You › Birthday promises (wireframes Z4, K5): every promise the elders gave: yours, your
/// wedding anniversary's, and each of your children's, newest first.
class MyPromisesScreen extends StatelessWidget {
  const MyPromisesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    Widget one(BirthdayPromise p) => Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: tk.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: tk.hairline)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                [
                  '${p.year} · ${_months[p.month - 1].toUpperCase()} ${p.day}',
                  if (p.isChild && p.age != null) 'AGE ${p.age}',
                  if (p.isAnniversary && p.years != null) '${p.years} YEARS',
                ].join(' · '),
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.4, color: tk.brassText)),
            const SizedBox(height: 8),
            Text('“${p.text}”', style: t.textTheme.titleMedium?.copyWith(fontFamily: BethelFonts.display, fontWeight: FontWeight.w400, height: 1.3)),
            const SizedBox(height: 6),
            Text([p.ref, if (p.signed.isNotEmpty) 'from ${p.signed.split(',').first}'].join(' · '), style: t.textTheme.bodySmall),
            if (p.word.isNotEmpty) ...[const SizedBox(height: 8), Text(p.word, style: t.textTheme.bodyMedium)],
          ]),
        );
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Birthday promises')),
      body: AsyncView<List<BirthdayPromise>>(
        load: () => AppScope.read(context).repo.myPromises(),
        builder: (context, list) {
          final mine = [for (final p in list) if (!p.isChild && !p.isAnniversary) p];
          final ours = [for (final p in list) if (p.isAnniversary) p];
          final children = <String, List<BirthdayPromise>>{};
          for (final p in list.where((p) => p.isChild)) {
            children.putIfAbsent(p.forName, () => []).add(p);
          }
          Widget group(String label, List<BirthdayPromise> ps) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 10),
                  child: Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: 1.2, color: tk.brassText)),
                ),
                for (final p in ps..sort((a, b) => b.year.compareTo(a.year))) one(p),
              ]);
          return ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 32), children: [
            Text('Every promise the elders gave: yours, and your family’s. Only you can read these.', style: t.textTheme.bodyMedium),
            const SizedBox(height: 16),
            if (list.isEmpty)
              const BethelEmptyState(icon: Icons.cake_outlined, title: 'None yet', message: 'On your birthday the elders’ promise appears here.')
            else ...[
              if (mine.isNotEmpty) group('YOURS', mine),
              if (ours.isNotEmpty) group('OUR ANNIVERSARY', ours),
              for (final e in children.entries) group(e.key.toUpperCase(), e.value),
            ],
          ]);
        },
      ),
    );
  }
}
