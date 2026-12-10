import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/theme.dart';
import 'motion.dart';

/// One tab in [NotchBar].
class NotchTab {
  const NotchTab({required this.icon, required this.selectedIcon, required this.label});
  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// The bottom bar (wireframe 15g): a dark forest bar with a curve that dips under the tab
/// you're on, and a gold circle rising out of it. The curve and circle glide to a new tab
/// with a small bounce. Every tab keeps its name, for easy reading.
class NotchBar extends StatefulWidget {
  const NotchBar({super.key, required this.tabs, required this.index, required this.onSelect});

  final List<NotchTab> tabs;
  final int index;
  final ValueChanged<int> onSelect;

  /// How far the gold circle rises above the bar. It overlaps the page there (the bar's own
  /// box starts at the dark bar), so no strip of background shows above the bar.
  static const rise = 24.0;
  static const barHeight = 66.0;
  static const circle = 54.0;

  static const gold = Color(0xFFD8C08E);
  static const muted = Color(0xFFC9CFC9);

  @override
  State<NotchBar> createState() => _NotchBarState();
}

class _NotchBarState extends State<NotchBar> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  late double _from = widget.index.toDouble();
  late double _to = widget.index.toDouble();
  late final Animation<double> _t = CurvedAnimation(parent: _c, curve: Curves.easeOutBack);

  @override
  void didUpdateWidget(NotchBar old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) {
      _from = _pos;
      _to = widget.index.toDouble();
      if (Motion.reduced(context)) {
        _c.value = 1;
      } else {
        _c.forward(from: 0);
      }
    }
  }

  double get _pos => _from + (_to - _from) * (_c.isAnimating || _c.isCompleted ? _t.value : 1);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final barColor = dark ? BethelColors.forestDeep : BethelColors.forest;
    final bottom = MediaQuery.paddingOf(context).bottom;
    // Labels grow with the reader's text size, but not so far that they no longer fit.
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);
    final n = widget.tabs.length;
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: scaler),
      child: SizedBox(
        height: NotchBar.barHeight + bottom,
        child: LayoutBuilder(builder: (context, box) {
          final slot = box.maxWidth / n;
          return AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              final cx = slot * (_pos + 0.5);
              return Stack(clipBehavior: Clip.none, children: [
                Positioned.fill(child: CustomPaint(painter: _NotchPainter(cx: cx, top: 0, color: barColor))),
                // The gold circle with the open tab's icon.
                Positioned(
                  left: cx - NotchBar.circle / 2,
                  top: -20, // rises over the page
                  child: IgnorePointer(
                    child: Container(
                      width: NotchBar.circle,
                      height: NotchBar.circle,
                      decoration: const BoxDecoration(
                        color: NotchBar.gold,
                        shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: Color(0x26000000), blurRadius: 8, offset: Offset(0, 3))],
                      ),
                      child: Icon(widget.tabs[widget.index].selectedIcon, color: BethelColors.forest, size: 26),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: NotchBar.barHeight,
                  child: Row(children: [
                    for (var i = 0; i < n; i++)
                      Expanded(
                        child: _Tab(
                          tab: widget.tabs[i],
                          selected: i == widget.index,
                          onTap: () {
                            if (i != widget.index) HapticFeedback.selectionClick();
                            widget.onSelect(i);
                          },
                        ),
                      ),
                  ]),
                ),
              ]);
            },
          );
        }),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({required this.tab, required this.selected, required this.onTap});

  final NotchTab tab;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        label: '${tab.label} tab',
        excludeSemantics: true,
        onTap: onTap,
        child: InkResponse(
          onTap: onTap,
          radius: 36,
          highlightColor: Colors.transparent,
          splashColor: NotchBar.gold.withValues(alpha: 0.18),
          child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
            // The open tab's icon is in the gold circle above; keep the row lined up.
            AnimatedOpacity(
              opacity: selected ? 0 : 1,
              duration: Motion.fast,
              child: Icon(tab.icon, color: NotchBar.muted, size: 24),
            ),
            const SizedBox(height: 4),
            Text(
              tab.label,
              maxLines: 1,
              overflow: TextOverflow.fade,
              softWrap: false,
              style: TextStyle(
                fontSize: 12,
                height: 1.2,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? BethelColors.ivory : NotchBar.muted,
              ),
            ),
            const SizedBox(height: 10),
          ]),
        ),
      );
}

/// The bar, with a smooth dip centred at [cx] for the gold circle to sit in.
class _NotchPainter extends CustomPainter {
  _NotchPainter({required this.cx, required this.top, required this.color});

  final double cx;
  final double top;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const half = 48.0, depth = 40.0;
    final p = Path()
      ..moveTo(0, top)
      ..lineTo(cx - half, top)
      ..cubicTo(cx - half + 12, top, cx - half + 16, top + 8, cx - half + 20, top + 16)
      ..cubicTo(cx - half + 28, top + depth - 6, cx - 12, top + depth, cx, top + depth)
      ..cubicTo(cx + 12, top + depth, cx + half - 28, top + depth - 6, cx + half - 20, top + 16)
      ..cubicTo(cx + half - 16, top + 8, cx + half - 12, top, cx + half, top)
      ..lineTo(size.width, top)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawShadow(p, Colors.black, 6, false);
    canvas.drawPath(p, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_NotchPainter old) => old.cx != cx || old.color != color || old.top != top;
}
