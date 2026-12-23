import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../data/models.dart';
import 'trivia.dart' show LeaderboardScreen;

/// Home on the 1st and 2nd: last month's trivia champion (wireframe AF2). Tap for the board.
class ChampionCard extends StatelessWidget {
  const ChampionCard({super.key, required this.champion});
  final Champion champion;

  @override
  Widget build(BuildContext context) {
    final c = champion;
    final line = [
      c.points == 1 ? '1 point' : '${c.points} points',
      if (c.days > 0) c.days == 1 ? '1 day played' : '${c.days} days played',
    ].join(' · ');
    return Semantics(
      button: true,
      label: 'Champion of ${c.monthName}: ${c.name}, $line',
      excludeSemantics: true,
      child: Material(
        color: BethelColors.forest,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LeaderboardScreen())),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
            child: Row(children: [
              Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
                Container(
                  width: 64,
                  height: 64,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE9D9B8),
                    shape: BoxShape.circle,
                    border: Border.all(color: const Color(0xFFD9AE55), width: 3),
                  ),
                  child: Text(c.initials, style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 24, color: BethelColors.forest)),
                ),
                const Positioned(top: -18, child: Icon(Icons.emoji_events_outlined, size: 22, color: Color(0xFFD9AE55))),
              ]),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('CHAMPION OF ${c.monthName.toUpperCase()}',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, letterSpacing: 1.4, color: BethelColors.brassLight)),
                  const SizedBox(height: 4),
                  Text(c.name, style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 26, color: Colors.white, height: 1.15)),
                  Text(line, style: const TextStyle(fontSize: 14, color: Color(0xFFC9D2CE))),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
