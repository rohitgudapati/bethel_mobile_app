import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Motion: short, quiet and purposeful. Every animation here is 150–450 ms, eases out, and is
/// skipped when the phone asks for less motion (iPhone: Reduce Motion; Android: Remove
/// animations).
class Motion {
  static const fast = Duration(milliseconds: 160);
  static const medium = Duration(milliseconds: 280);
  static const slow = Duration(milliseconds: 420);
  static const ease = Curves.easeOutCubic;

  static bool reduced(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// Endless loops (the live dot) stay still under `flutter test`, where they would keep
  /// pumpAndSettle from ever settling.
  static final bool loops = !WidgetsBinding.instance.runtimeType.toString().contains('TestWidgetsFlutterBinding');
}

/// Fades in and rises 14 px the first time it appears. [index] staggers a list (60 ms apart,
/// at most eight steps), so Home's cards arrive one after another instead of all at once.
class EnterFade extends StatefulWidget {
  const EnterFade({super.key, required this.child, this.index = 0});
  final Widget child;
  final int index;

  @override
  State<EnterFade> createState() => _EnterFadeState();
}

class _EnterFadeState extends State<EnterFade> with SingleTickerProviderStateMixin {
  // The stagger is the start of an Interval, not a Timer, so nothing is left pending.
  late final int _delayMs = 60 * math.min(widget.index, 8);
  late final AnimationController _c =
      AnimationController(vsync: this, duration: Duration(milliseconds: _delayMs + Motion.slow.inMilliseconds));
  late final Animation<double> _t =
      CurvedAnimation(parent: _c, curve: Interval(_delayMs / (_delayMs + Motion.slow.inMilliseconds), 1, curve: Motion.ease));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c.isAnimating || _c.isCompleted) return;
    // Only the first screenful fades in. A card built because the list is being scrolled to it
    // appears as it is: sliding it in mid-scroll made the page look like it was shaking.
    final pos = Scrollable.maybeOf(context)?.position;
    final scrolled = pos != null && pos.hasPixels && pos.pixels > 1;
    if (Motion.reduced(context) || scrolled) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _t,
        child: widget.child,
        builder: (context, child) => Opacity(
          opacity: _t.value,
          child: Transform.translate(offset: Offset(0, 14 * (1 - _t.value)), child: child),
        ),
      );
}

/// Sinks to 97 % while a finger is on it, like a card being pressed. Lets go as soon as the
/// finger moves (a scroll), so scrolling never looks like a tap.
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.child, this.scale = 0.97});
  final Widget child;
  final double scale;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;
  Offset? _start;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    if (Motion.reduced(context)) return widget.child;
    return Listener(
      onPointerDown: (e) {
        _start = e.position;
        _set(true);
      },
      onPointerMove: (e) {
        if (_start != null && (e.position - _start!).distance > 8) _set(false);
      },
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: _down ? Motion.fast : Motion.medium,
        curve: _down ? Curves.easeOut : Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}

/// The red "live" dot, with a soft ring that grows and fades every 1.6 s.
class PulseDot extends StatefulWidget {
  const PulseDot({super.key, this.size = 8, this.color = const Color(0xFFE5484D)});
  final double size;
  final Color color;

  @override
  State<PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<PulseDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    Motion.reduced(context) || !Motion.loops ? _c.stop() : _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return SizedBox(
      width: s,
      height: s,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = Curves.easeOut.transform(_c.value);
          return Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
            if (_c.isAnimating)
              Container(
                width: s * (1 + 1.6 * t),
                height: s * (1 + 1.6 * t),
                decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color.withValues(alpha: 0.45 * (1 - t))),
              ),
            Container(width: s, height: s, decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color)),
          ]);
        },
      ),
    );
  }
}

/// Swaps its child with a small spring: the heart when liking the verse, a tick when saving.
class PopSwitch extends StatelessWidget {
  const PopSwitch({super.key, required this.child});

  /// Give the child a key that changes with its state (e.g. ValueKey(liked)).
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (Motion.reduced(context)) return child;
    return AnimatedSwitcher(
      duration: Motion.medium,
      switchInCurve: Curves.easeOutBack,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (c, a) => ScaleTransition(scale: Tween(begin: 0.4, end: 1.0).animate(a), child: FadeTransition(opacity: a, child: c)),
      child: child,
    );
  }
}

/// Grows in from half size with a little overshoot the first time it appears (answer marks).
class PopIn extends StatelessWidget {
  const PopIn({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (Motion.reduced(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.5, end: 1),
      duration: Motion.medium,
      curve: Curves.easeOutBack,
      builder: (context, v, child) => Transform.scale(scale: v, child: Opacity(opacity: ((v - 0.5) * 2).clamp(0, 1), child: child)),
      child: child,
    );
  }
}

/// A short side-to-side shake when [active] turns true (a wrong answer). Three small swings,
/// 360 ms, never more than 6 px.
class Shake extends StatefulWidget {
  const Shake({super.key, required this.active, required this.child});
  final bool active;
  final Widget child;

  @override
  State<Shake> createState() => _ShakeState();
}

class _ShakeState extends State<Shake> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 360));

  @override
  void didUpdateWidget(Shake old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active && !Motion.reduced(context)) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        child: widget.child,
        builder: (context, child) =>
            Transform.translate(offset: Offset(6 * math.sin(_c.value * math.pi * 6) * (1 - _c.value), 0), child: child),
      );
}

/// Cross-fades the visible tab when switching tabs (the tabs themselves stay alive).
class TabFade extends StatefulWidget {
  const TabFade({super.key, required this.index, required this.child});
  final int index;
  final Widget child;

  @override
  State<TabFade> createState() => _TabFadeState();
}

class _TabFadeState extends State<TabFade> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: Motion.medium, value: 1);

  @override
  void didUpdateWidget(TabFade old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index && !Motion.reduced(context)) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        child: widget.child,
        builder: (context, child) {
          final t = Motion.ease.transform(_c.value);
          return Opacity(opacity: 0.0 + t, child: Transform.translate(offset: Offset(0, 8 * (1 - t)), child: child));
        },
      );
}
