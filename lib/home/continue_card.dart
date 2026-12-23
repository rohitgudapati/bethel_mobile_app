import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/clock.dart';
import '../app/resume_home.dart';
import '../app/theme.dart';
import '../screens/shell.dart';
import '../songs/todays_songs.dart' show openSetlistSong;

/// Home, after a long time away: "Continue reading John 3" or "Back to Song 47" (wireframe AA5).
/// Tap to go back there; × to dismiss. Gone after a day.
class ContinueCard extends StatelessWidget {
  const ContinueCard({super.key, required this.place});
  final ContinuePlace place;

  void _open(BuildContext context) {
    final state = AppScope.read(context);
    state.setContinue(null);
    final s = place.song;
    if (s == null) {
      state.openBible(place.book, place.chapter);
      AppShell.goToTab(context, AppShell.bible);
    } else {
      openSetlistSong(context, s);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    return Semantics(
      button: true,
      label: '${place.title}. ${place.subtitle(appNow())}',
      excludeSemantics: true,
      child: Material(
        color: t.colorScheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: tk.hairline)),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _open(context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
            child: Row(children: [
              Icon(place.isBible ? Icons.menu_book_outlined : Icons.library_music_outlined, color: BethelColors.forest, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(place.title, style: t.textTheme.bodyLarge, maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(place.subtitle(appNow()), style: t.textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                ]),
              ),
              IconButton(
                tooltip: 'Dismiss',
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () => AppScope.read(context).setContinue(null),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
