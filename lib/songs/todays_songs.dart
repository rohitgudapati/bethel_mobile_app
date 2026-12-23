import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/log.dart';
import '../app/theme.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../screens/songs_screen.dart' show openSong;
import 'catalog.dart';
import '../widgets/bethel_app_bar.dart';
import '../widgets/common.dart';

bool _telugu(String s) => s.runes.any((r) => r >= 0x0C00 && r <= 0x0C7F);

/// The title to show first: the Telugu one when there is one (as in the song books).
String setlistTitle(SetlistSong s) => s.altTitle.isNotEmpty && _telugu(s.altTitle) ? s.altTitle : s.title;

/// The other title under it (the English spelling), or ''.
String setlistSubtitle(SetlistSong s) => setlistTitle(s) == s.title ? (s.altTitle.isNotEmpty && !_telugu(s.altTitle) ? s.altTitle : '') : s.title;

TextStyle? _style(BuildContext context, String title) {
  final base = Theme.of(context).textTheme.titleSmall;
  return _telugu(title) ? base?.copyWith(fontFamily: BethelFonts.telugu, fontWeight: FontWeight.w400, fontSize: BethelType.lead, height: 1.4) : base;
}

/// Opens one of today's songs from its book (from the phone's copy when offline).
/// The book is found by its id, which the app only knows once the song books have loaded in
/// this session; opened straight from Home they may not have, so the song books load first.
Future<void> openSetlistSong(BuildContext context, SetlistSong s) async {
  final repo = AppScope.read(context).repo;
  Future<Song?> inBook(BethelRepository? r) async {
    if (r == null) return null;
    try {
      return (await r.songsForAlbum(s.albumId)).where((x) => x.id == s.songId).firstOrNull;
    } catch (_) {
      return null; // book not known yet in this session, or offline
    }
  }

  try {
    var song = await inBook(repo.phoneCopy) ?? await inBook(repo);
    if (song == null) {
      final all = (await SongCatalog.load(repo)).allSongs;
      song = all.where((x) => x.id == s.songId).firstOrNull ??
          all.where((x) => x.albumId == s.albumId && x.number == s.number && x.title == s.title).firstOrNull;
    }
    if (!context.mounted) return;
    if (song == null) {
      showBethelToast(context, 'This song isn’t in the song book any more.');
      return;
    }
    openSong(context, song);
  } catch (err, st) {
    logQuietly('todays_songs:open', err, st);
    if (context.mounted) showBethelToast(context, 'Couldn’t open the song. Check your connection and try again.');
  }
}

/// Home › Today's songs (wireframe AH1): the first three, and See all.
class TodaysSongsCard extends StatelessWidget {
  const TodaysSongsCard({super.key, required this.setlist});
  final Setlist setlist;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final first = setlist.songs.take(3).toList();
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      decoration: BoxDecoration(color: tk.card, borderRadius: BorderRadius.circular(22), border: Border.all(color: tk.hairline)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Text('TODAY’S SONGS · ${setlist.songs.length}',
                style: t.textTheme.labelSmall?.copyWith(color: tk.brassText, letterSpacing: 1.6, fontWeight: FontWeight.w700)),
          ),
          TextButton(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TodaysSongsScreen(setlist: setlist))),
            child: const Text('See all'),
          ),
        ]),
        for (final (i, s) in first.indexed)
          _Row(song: s, last: i == first.length - 1),
        const SizedBox(height: 8),
        Text('Follow along during worship. Saved songs open offline.', style: t.textTheme.bodySmall),
      ]),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.song, this.position, this.last = false});
  final SetlistSong song;
  final int? position;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final title = setlistTitle(song), sub = setlistSubtitle(song);
    return InkWell(
      onTap: () => openSetlistSong(context, song),
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: tk.hairline))),
        child: Row(children: [
          if (position != null) SizedBox(width: 24, child: Text('$position', style: t.textTheme.bodySmall)),
          SizedBox(
            width: 48,
            child: Text(song.number > 0 ? '${song.number}' : '', style: TextStyle(fontFamily: BethelFonts.display, fontSize: 20, color: tk.brassText)),
          ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: _style(context, title)),
              if (sub.isNotEmpty && position != null) Text(sub, style: t.textTheme.bodySmall),
            ]),
          ),
          if (position != null) Icon(Icons.chevron_right_rounded, color: t.colorScheme.onSurfaceVariant),
        ]),
      ),
    );
  }
}

const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const _days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

/// Today's songs, in order (wireframe AH2).
class TodaysSongsScreen extends StatelessWidget {
  const TodaysSongsScreen({super.key, required this.setlist});
  final Setlist setlist;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final d = setlist.date;
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Today’s songs')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
        Text('${setlist.title} · ${_days[d.weekday - 1]}, ${_months[d.month - 1]} ${d.day}', style: t.textTheme.bodySmall),
        const SizedBox(height: 8),
        for (final (i, s) in setlist.songs.indexed) _Row(song: s, position: i + 1, last: i == setlist.songs.length - 1),
      ]),
    );
  }
}
