import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../widgets/bethel_ui.dart';
import 'stanzas.dart';

/// Lyrics on the page, one block per stanza, in the reading serif. Used by the song page and
/// by the admin preview, so admins see exactly what members will see.
///
/// Song books like Songs of Zion write their own verse numbers ("1.") and refrain labels
/// ("Pallavi :", "పల్లవి :"), so labels are only added to songs that have none: "Verse 1", "Verse 2".
/// Refrains get a short brass rule so they are easy to find while singing.
class LyricsView extends StatelessWidget {
  const LyricsView({super.key, required this.text, this.scale = 1, required this.telugu});
  final String text;
  final double scale;
  final bool telugu;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final stanzas = splitStanzas(text);
    final labelled = stanzas.any(isLabelled);
    final style = TextStyle(
      fontFamily: telugu ? BethelFonts.telugu : BethelFonts.display,
      fontSize: (telugu ? 18 : BethelType.title) * scale,
      height: telugu ? 1.8 : 1.6,
      color: t.colorScheme.onSurface,
    );
    final label = t.textTheme.bodySmall;
    var verse = 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final s in stanzas)
        Padding(
          padding: const EdgeInsets.only(bottom: 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (isRefrain(s))
              const Padding(padding: EdgeInsets.only(bottom: 8, top: 8), child: BrassRule(width: 24))
            else if (!labelled)
              Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('Verse ${++verse}', style: label)),
            Text(s, style: style),
          ]),
        ),
    ]);
  }
}
