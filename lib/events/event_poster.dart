import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../data/models.dart';
import '../widgets/common.dart';

/// An event's picture, or (no picture chosen) a card in the church colours with its title,
/// dates and theme, so a banner never needs a picture.
class EventPoster extends StatelessWidget {
  const EventPoster({super.key, required this.event, this.dates = ''});
  final ChurchEvent event;
  final String dates;

  @override
  Widget build(BuildContext context) {
    if (event.banner.isNotEmpty) return BethelImage(event.banner);
    final t = Theme.of(context);
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [BethelColors.forestDeep, BethelColors.forest]),
      ),
      padding: const EdgeInsets.all(20),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (dates.isNotEmpty)
          Text(dates.toUpperCase(), style: t.textTheme.labelMedium?.copyWith(color: BethelColors.brassLight, letterSpacing: 2, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text(event.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.textTheme.headlineSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
        if (event.theme.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(event.theme, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.textTheme.bodyMedium?.copyWith(color: Colors.white70, fontStyle: FontStyle.italic)),
        ],
      ]),
    );
  }
}
