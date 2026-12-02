import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app/theme.dart';
import 'give_screen.dart';

/// The Give card at the top of More (wireframe 10a): the same for guests and members.
class GiveCard extends StatelessWidget {
  const GiveCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: BethelColors.forest, borderRadius: BorderRadius.circular(22)),
      child: Stack(children: [
        const Positioned(right: -70, top: -70, width: 220, height: 220, child: IgnorePointer(child: CustomPaint(painter: _Rings()))),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Row(children: [
              Icon(Icons.favorite_border_rounded, size: 24, color: BethelColors.brassLight),
              SizedBox(width: 10),
              Flexible(
                child: Text('TITHES & OFFERINGS',
                    maxLines: 2,
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.6, color: BethelColors.brassLight)),
              ),
            ]),
            const SizedBox(height: 14),
            const Text('Give to Bethel', style: TextStyle(fontFamily: BethelFonts.display, fontSize: 28, height: 1.15, color: BethelColors.ivory)),
            const SizedBox(height: 4),
            const Text('Card or Apple Pay · one time or monthly · tax-deductible',
                style: TextStyle(fontSize: 14, color: Color(0xCCF5F2EB))),
            const SizedBox(height: 14),
            FilledButton(
              key: const Key('give-now'),
              style: FilledButton.styleFrom(
                backgroundColor: BethelColors.ivory,
                foregroundColor: BethelColors.forest,
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const GiveScreen())),
              child: const Text('Give now'),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _Rings extends CustomPainter {
  const _Rings();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = BethelColors.brassLight.withValues(alpha: 0.16);
    final c = size.center(Offset.zero);
    for (final r in [40.0, 65.0, 90.0, 108.0]) {
      canvas.drawCircle(c, math.min(r, size.shortestSide / 2), p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
