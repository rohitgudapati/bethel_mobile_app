import 'dart:async';

import 'package:flutter/material.dart';

import '../app/resume_home.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../app/app_state.dart';
import '../app/config.dart';
import '../app/launch.dart';
import '../app/refresh_on_resume.dart';
import '../app/theme.dart';
import '../app/clock.dart';
import '../data/models.dart';
import '../songs/catalog.dart';
import '../songs/catalog_store.dart';
import '../songs/lyrics_view.dart';
import '../songs/song_search.dart';
import '../songs/stanzas.dart';
import '../widgets/common.dart';
import '../widgets/sign_in_prompt.dart';
import '../home/v6_home.dart' show RingsPainter;
import '../widgets/bethel_app_bar.dart';
import '../app/log.dart';

/// Songs tab: the newest album, the song books, albums, and search by title, lyrics or number.
class SongsScreen extends StatefulWidget {
  const SongsScreen({super.key, this.store});

  /// Where the last catalog is kept. Defaults to the phone (live app) or memory (demo).
  final SongCatalogStore? store;

  @override
  State<SongsScreen> createState() => _SongsScreenState();
}

class _SongsScreenState extends State<SongsScreen> with WidgetsBindingObserver, RefreshOnResume {
  final _search = TextEditingController();
  final _focus = FocusNode();
  bool _numbers = false;

  /// Song searches are counted for the admins (words and found or not, never who): once per
  /// search, after the member stops typing for two seconds.
  Timer? _logTimer;
  final _logged = <String>{};

  void _logSoon() {
    _logTimer?.cancel();
    _logTimer = Timer(const Duration(seconds: 2), () {
      final c = _catalog;
      final words = _search.text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      if (c == null || words.length < 2 || words.length > 40 || !_logged.add(words) || !mounted) return;
      final sc = SongScripture.search(c, words);
      final found = !SongSearch.search(c, words).isEmpty || (sc != null && (sc.exact.isNotEmpty || sc.sameBook.isNotEmpty));
      AppScope.read(context).repo.logSongSearch(words, found: found).ignore();
    });
  }

  /// Search results replace the library while this is on. Tapping the field or typing
  /// turns it on; Cancel turns it off.
  bool _searchMode = false;
  bool _openedLaunchBook = false;

  /// What's on screen: the copy kept on the phone first, then the fresh one from the server.
  SongCatalog? _catalog;

  /// Set when the server couldn't be reached and there's nothing to show.
  bool _failed = false;
  Future<void>? _loading;

  static final _demoStore = MemorySongCatalogStore();
  late final SongCatalogStore _store = widget.store ?? (AppConfig.isFirebase ? SongCatalogStore.device() : _demoStore);

  @override
  void initState() {
    super.initState();
    // Tapping the field or typing enters search; focus alone doesn't (it can come back on its own).
    _showSaved();
    _refresh();
  }

  @override
  void dispose() {
    _logTimer?.cancel();
    _search.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// The last catalog kept on the phone, shown at once (unless the server already answered).
  Future<void> _showSaved() async {
    final saved = await _store.read();
    if (saved != null && mounted && _catalog == null) setState(() => _catalog = saved);
  }

  /// Fetches the catalog from the server; what's on screen stays until it arrives.
  /// Runs on open, when the app comes back after a while, and on pull-to-refresh.
  Future<void> _refresh() => _loading ??= _fetch().whenComplete(() => _loading = null);

  Future<void> _fetch() async {
    final repo = AppScope.read(context).repo;
    if (_failed) setState(() => _failed = false);
    try {
      final fresh = await SongCatalog.load(repo);
      markLoaded();
      if (!mounted) return;
      setState(() => _catalog = fresh);
      await _store.write(fresh);
    } catch (err, st) {
      logQuietly('songs_screen:85', err, st);
      // Offline or the server is busy: keep showing the saved copy if there is one.
      if (mounted && _catalog == null) setState(() => _failed = true);
    }
  }

  @override
  void refreshOnResume() => _refresh();

  void _toggleNumbers() {
    // The focused field updates its keyboard in place when the type changes.
    setState(() {
      _numbers = !_numbers;
      _searchMode = true;
    });
    if (!_focus.hasFocus) _focus.requestFocus();
  }

  void _cancelSearch() {
    _search.clear();
    _focus.unfocus();
    setState(() {
      _numbers = false;
      _searchMode = false;
    });
  }

  void _openFirst(SongCatalog c) {
    final q = _search.text.trim();
    final first = SongScripture.search(c, q)?.exact.firstOrNull ?? SongSearch.search(c, q).first;
    if (first != null) openSong(context, first.song);
  }

  void _maybeOpenLaunchBook(SongCatalog c) {
    final wanted = LaunchOptions.book;
    if (_openedLaunchBook || wanted == null) return;
    _openedLaunchBook = true;
    final b = c.books.where((b) => b.album.title.toLowerCase().contains(wanted)).firstOrNull;
    if (b != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => SongBookScreen(book: b)));
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final searching = _searchMode || _search.text.isNotEmpty;
    return SafeArea(
      bottom: false,
      child: Builder(
        builder: (context) {
          final c = _catalog;
          if (c != null) _maybeOpenLaunchBook(c);
          // Pull down to check for new and changed songs.
          return RefreshIndicator(
            onRefresh: _refresh,
            notificationPredicate: (n) => n.depth == 0 && !searching,
            child: CustomScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                  sliver: SliverList.list(children: [
                    if (!searching)
                      ScreenTitle(
                        'Songs',
                        trailing: IconButton(
                          tooltip: 'Saved songs',
                          icon: const Icon(Icons.favorite_border_rounded),
                          onPressed: c == null
                              ? null
                              : () => Navigator.push(context, MaterialPageRoute(builder: (_) => SavedSongsScreen(catalog: c))),
                        ),
                      ),
                    if (!searching) const SizedBox(height: 16),
                    // Keyed so the field (and the keyboard) survives the title disappearing above it.
                    Row(key: const ValueKey('song-search'), children: [
                      Expanded(
                        child: _SearchField(
                          controller: _search,
                          focus: _focus,
                          numbers: _numbers,
                          onChanged: () {
                            setState(() => _searchMode = true);
                            _logSoon();
                          },
                          onTap: () => setState(() => _searchMode = true),
                          onToggleNumbers: _toggleNumbers,
                          onSubmitted: c == null ? null : () => _openFirst(c),
                        ),
                      ),
                      if (searching) TextButton(onPressed: _cancelSearch, child: const Text('Cancel')),
                    ]),
                  ]),
                ),
                if (c == null)
                  SliverToBoxAdapter(
                    child: _failed
                        ? BethelEmptyState(
                            icon: Icons.error_outline_rounded,
                            title: 'Couldn’t load songs',
                            message: 'Check your connection and try again',
                            action: OutlinedButton(onPressed: _refresh, child: const Text('Try again')),
                          )
                        : const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
                  )
                else if (searching)
                  ..._searchResults(c, _search.text.trim(), t)
                else
                  ..._library(c, t),
                SliverToBoxAdapter(child: SizedBox(height: 24 + MediaQuery.paddingOf(context).bottom)),
              ],
            ),
          );
        },
      ),
    );
  }

  // ------------------------------------------------------------------ library

  List<Widget> _library(SongCatalog c, ThemeData t) {
    final state = AppScope.of(context);
    final newest = c.newest;
    final recent = state.recentSongs.take(4).toList();
    final byId = {for (final s in [...c.allSongs, ...state.recentSongs]) s.id: s};
    final favourites = state.guest ? <Song>[] : state.savedSongs.map((id) => byId[id]).whereType<Song>().toList();
    final topicBook = c.books.where((b) => b.topics.isNotEmpty).firstOrNull;
    Widget section(Widget child, {double top = 32}) =>
        SliverPadding(padding: EdgeInsets.fromLTRB(20, top, 20, 0), sliver: SliverToBoxAdapter(child: child));
    void openBook(SongBook b, {String? view}) => Navigator.push(context, MaterialPageRoute(builder: (_) => SongBookScreen(book: b, view: view)));
    return [
      if (c.books.isNotEmpty) section(SongBookCovers(books: c.books, onOpen: openBook), top: 24),
      if (favourites.isNotEmpty) ...[
        section(V6SectionTitle('Your favourites',
            action: favourites.length > 3 ? 'See all ${favourites.length}' : null,
            onAction: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SavedSongsScreen(catalog: c))))),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 156 + 10,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
              itemCount: favourites.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (_, i) => _FavouriteCard(song: favourites[i]),
            ),
          ),
        ),
      ],
      if (recent.isNotEmpty) ...[
        section(V6SectionTitle('Recently viewed', action: 'Clear', onAction: state.clearRecentSongs)),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
          sliver: SliverList.list(children: [for (final s in recent) _RecentRow(song: s)]),
        ),
      ],
      if (topicBook != null) ...[
        section(V6SectionTitle('Browse by topic',
            action: 'All ${topicBook.topics.length}',
            onAction: () => openBook(topicBook, view: 'topics'))),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
          sliver: SliverGrid.builder(
            // Taller with bigger text (Appearance › Text size), so the names never get cut off.
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 12, crossAxisSpacing: 12, mainAxisExtent: 32 + 100 * textScaleOf(context)),
            itemCount: topicBook.topics.length < 4 ? topicBook.topics.length : 4,
            itemBuilder: (_, i) => TopicTile(
              topic: topicBook.topics[i],
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SongTopicScreen(book: topicBook, topic: topicBook.topics[i]))),
            ),
          ),
        ),
      ],
      if (newest != null)
        section(Pressable(
          semanticLabel: 'New album: ${newest.title}',
          onTap: () => openAlbum(context, newest),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: BethelColors.brown, borderRadius: BorderRadius.circular(22)),
            child: Row(children: [
              Container(
                width: 64,
                height: 64,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: const Color(0x1FF5F2EB), borderRadius: BorderRadius.circular(14)),
                child: Text(_year(newest).isEmpty ? '♪' : '’${_year(newest).substring(2)}',
                    style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 22, color: BethelColors.ivory)),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('New album', style: TextStyle(fontSize: 13, color: BethelColors.brassLight)),
                  Text(newest.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: BethelColors.ivory)),
                  if (c.albumSongs[newest.id] != null)
                    Text('${c.albumSongs[newest.id]!.length} songs', style: const TextStyle(fontSize: 13, color: Color(0xBFF5F2EB))),
                ]),
              ),
              const Icon(Icons.chevron_right_rounded, color: BethelColors.ivory),
            ]),
          ),
        )),
      if (c.albums.length > 1)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 8, 20, 0),
          sliver: SliverToBoxAdapter(
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => AlbumsScreen(albums: c.albums))),
                child: Text('All albums (${c.albums.length})'),
              ),
            ),
          ),
        ),
    ];
  }

  // ------------------------------------------------------------------ search

  List<Widget> _searchResults(SongCatalog c, String query, ThemeData t) {
    if (query.isEmpty) {
      return [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
          sliver: SliverToBoxAdapter(
            child: Text(
              _numbers ? 'Type a song number. Return opens the first match.' : 'Search by title, first line, words from the song or a number. Telugu titles can be typed in English letters. Tap # for the number pad.',
              style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
            ),
          ),
        ),
      ];
    }
    final h = SongSearch.search(c, query);
    final scripture = SongScripture.search(c, query);
    if (h.isEmpty && scripture == null) {
      final n = int.tryParse(query);
      final max = c.books.isEmpty ? 0 : c.books.map((b) => b.songs.isEmpty ? 0 : b.songs.last.number).reduce((a, b) => a > b ? a : b);
      return [
        SliverToBoxAdapter(
          child: BethelEmptyState(
            icon: Icons.search_rounded,
            title: n != null ? 'No song number $n' : 'No songs match “$query”',
            message: n != null ? 'Our books go up to $max' : 'Try a song number, the first line, or a shorter word',
          ),
        ),
      ];
    }
    final tk = BethelTokens.of(context);
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
        sliver: SliverList.list(children: [
          // A Bible reference ("psalm 100"): songs on it first, then the rest of that book (AB2, AB3).
          if (scripture != null) ...[
            if (scripture.exact.isNotEmpty) ...[
              BethelSectionTitle('Songs on ${scripture.label} · ${scripture.exact.length}'),
              for (final x in scripture.exact.take(40)) SongRow(song: x.song, showBook: true, lyricMatch: x.line),
            ] else
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  scripture.sameBook.isEmpty
                      ? 'No songs on ${scripture.label} yet.'
                      : 'No songs on ${scripture.label} yet. Here are songs from ${scripture.bookName}.',
                  style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                ),
              ),
            if (scripture.sameBook.isNotEmpty) ...[
              if (scripture.exact.isNotEmpty) const SizedBox(height: 20),
              BethelSectionTitle(scripture.exact.isEmpty
                  ? 'Songs from ${scripture.bookName} · ${scripture.sameBook.length}'
                  : 'Other songs from ${scripture.bookName}'),
              for (final x in scripture.sameBook.take(60)) SongRow(song: x.song, showBook: true, lyricMatch: x.line),
            ],
            if (!h.isEmpty) const SizedBox(height: 20),
          ],
          if (h.numbers.isNotEmpty) ...[
            // The first match gets a big card; the same number in other books follows.
            Pressable(
              semanticLabel: 'Song ${h.numbers.first.song.number}, ${h.numbers.first.song.title}',
              onTap: () => openSong(context, h.numbers.first.song),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: tk.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: tk.hairline)),
                child: Row(children: [
                  HymnPlaque('${h.numbers.first.song.number}', large: true),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(h.numbers.first.book, style: t.textTheme.bodySmall),
                      const SizedBox(height: 2),
                      Text(_display(h.numbers.first.song), style: _titleStyle(context, _display(h.numbers.first.song), size: BethelType.lead)),
                      if (_isTelugu(_display(h.numbers.first.song))) Text(h.numbers.first.song.title, style: t.textTheme.bodySmall),
                    ]),
                  ),
                  Icon(Icons.arrow_forward_rounded, color: t.colorScheme.primary),
                ]),
              ),
            ),
            if (h.numbers.length > 1) ...[
              const SizedBox(height: 16),
              Text('Also number ${h.numbers.first.song.number}', style: t.textTheme.bodySmall),
              for (final x in h.numbers.skip(1)) SongRow(song: x.song, showBook: true),
            ],
          ],
          if (h.close.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text('No exact match. Closest titles:', style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
            ),
            for (final x in h.close.take(20)) SongRow(song: x.song, showBook: true),
          ],
          if (h.titles.isNotEmpty) ...[
            const BethelSectionTitle('Titles'),
            for (final x in h.titles.take(40)) SongRow(song: x.song, showBook: true),
          ],
          if (h.firstLines.isNotEmpty) ...[
            if (h.titles.isNotEmpty) const SizedBox(height: 20),
            const BethelSectionTitle('First lines'),
            for (final x in h.firstLines.take(40)) SongRow(song: x.song, showBook: true, lyricMatch: x.line),
          ],
          if (h.lyrics.isNotEmpty) ...[
            if (h.titles.isNotEmpty || h.firstLines.isNotEmpty) const SizedBox(height: 20),
            const BethelSectionTitle('In lyrics'),
            for (final x in h.lyrics.take(40)) SongRow(song: x.song, showBook: true, lyricMatch: x.line),
          ],
        ]),
      ),
    ];
  }

}

String _year(Album a) => RegExp(r'\d{4}').firstMatch('${a.title} ${a.dates}')?.group(0) ?? '';

void openSong(BuildContext context, Song song) {
  AppScope.read(context).openedSong(song);
  Navigator.push(context, MaterialPageRoute(builder: (_) => SongScreen(song: song)));
}

void openAlbum(BuildContext context, Album album) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => AlbumScreen(album: album)));

/// True when the text is mostly Telugu script, so it gets the Telugu serif.
bool _isTelugu(String s) => s.runes.any((r) => r >= 0x0C00 && r <= 0x0C7F);

/// The title to show first: the Telugu title when there is one.
String _display(Song s) => s.altTitle.isNotEmpty && _isTelugu(s.altTitle) ? s.altTitle : s.title;

TextStyle? _titleStyle(BuildContext context, String title, {double? size}) {
  final base = Theme.of(context).textTheme.titleSmall;
  if (!_isTelugu(title)) return size == null ? base : base?.copyWith(fontSize: size);
  return base?.copyWith(fontFamily: BethelFonts.telugu, fontWeight: FontWeight.w400, fontSize: size ?? BethelType.lead, height: 1.4);
}

/// Song books, sized to how many there are: one wide tile; two large tiles side by side;
/// three or more as smaller tiles in a row you swipe (in the order the church sets).
/// Each tile matches Home's This week tiles: the language in spaced capitals, a big song
/// count, the title (Telugu for Songs of Zion), a divider, and a round arrow.
class SongBookCovers extends StatelessWidget {
  const SongBookCovers({super.key, required this.books, required this.onOpen});
  final List<SongBook> books;
  final ValueChanged<SongBook> onOpen;

  /// Forest (with rings), brown, ink, deep green (with rings), then round again.
  static const _colors = [BethelColors.forest, BethelColors.brown, BethelColors.ink, Color(0xFF2F3B37)];
  static const _rings = [true, false, false, true];

  static bool _zion(SongBook b) => b.album.title == 'Songs of Zion';

  @override
  Widget build(BuildContext context) {
    if (books.length == 1) return _BookTile(book: books.first, index: 0, height: 200, onOpen: onOpen);
    if (books.length == 2) {
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: _BookTile(book: books[0], index: 0, height: 230, onOpen: onOpen)),
        const SizedBox(width: 14),
        Expanded(child: _BookTile(book: books[1], index: 1, height: 230, onOpen: onOpen)),
      ]);
    }
    return SizedBox(
      height: 200,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        itemCount: books.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, i) => SizedBox(width: 140, child: _BookTile(book: books[i], index: i, height: 200, small: true, onOpen: onOpen)),
      ),
    );
  }
}

class _BookTile extends StatelessWidget {
  const _BookTile({required this.book, required this.index, required this.height, required this.onOpen, this.small = false});
  final SongBook book;
  final int index;
  final double height;
  final bool small;
  final ValueChanged<SongBook> onOpen;

  @override
  Widget build(BuildContext context) {
    final zion = SongBookCovers._zion(book);
    final i = index % SongBookCovers._colors.length;
    final caps = TextStyle(
        fontSize: small ? 10 : 11, fontWeight: FontWeight.w600, letterSpacing: small ? 1.8 : 2.4, color: BethelColors.brassLight);
    final lang = book.album.language.isEmpty ? 'SONG BOOK' : book.album.language.toUpperCase();
    final title = zion ? 'సీయోను గీతములు' : book.album.title;
    return Pressable(
      semanticLabel: '${book.album.title}, ${book.songs.length} songs${book.album.language.isEmpty ? '' : ', ${book.album.language}'}',
      onTap: () => onOpen(book),
      child: Container(
        height: height,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: SongBookCovers._colors[i], borderRadius: BorderRadius.circular(small ? 20 : 24)),
        child: Stack(children: [
          if (SongBookCovers._rings[i]) const Positioned(right: -40, top: -30, child: CustomPaint(size: Size(150, 150), painter: RingsPainter())),
          Padding(
            padding: EdgeInsets.all(small ? 16 : 18),
            child: ExcludeSemantics(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: Padding(padding: const EdgeInsets.only(top: 4), child: Text(lang, maxLines: 1, overflow: TextOverflow.clip, style: caps))),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text('${book.songs.length}',
                        style: TextStyle(fontFamily: BethelFonts.display, fontSize: small ? 28 : 34, height: 1, color: BethelColors.brassLight)),
                    const SizedBox(height: 2),
                    Text('SONGS', style: caps.copyWith(fontSize: 10, letterSpacing: 1.8)),
                  ]),
                ]),
                Expanded(
                  child: Align(
                    alignment: Alignment.bottomLeft,
                    child: Text(title,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: zion
                            ? TextStyle(fontFamily: BethelFonts.telugu, fontSize: small ? 18 : 22, height: 1.35, color: BethelColors.ivory)
                            : TextStyle(fontFamily: BethelFonts.display, fontSize: small ? 19 : 24, height: 1.15, color: BethelColors.ivory)),
                  ),
                ),
                Container(height: 1, margin: EdgeInsets.only(top: small ? 10 : 12, bottom: small ? 8 : 10), color: const Color(0x2EF5F2EB)),
                Row(children: [
                  Expanded(
                    child: Text(zion ? 'Songs of Zion' : 'Open the book',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: Color(0xD9F5F2EB))),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    width: 32,
                    height: 32,
                    decoration: const BoxDecoration(color: Color(0x1FF5F2EB), shape: BoxShape.circle),
                    child: const Icon(Icons.arrow_forward_rounded, size: 16, color: BethelColors.ivory),
                  ),
                ]),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/// A topic of a song book, words only: Telugu name, English name and the song numbers, with a brass left edge.
class TopicTile extends StatelessWidget {
  const TopicTile({super.key, required this.topic, required this.onTap});
  final SongTopic topic;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tk = BethelTokens.of(context);
    return Pressable(
      semanticLabel: '${topic.en}, songs ${topic.range}',
      onTap: onTap,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: tk.card, borderRadius: BorderRadius.circular(20), border: Border.all(color: tk.hairline)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(width: 4, color: BethelColors.brassText),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
              child: ExcludeSemantics(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (topic.te.isNotEmpty)
                    Text(topic.te, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: BethelFonts.telugu, fontSize: 15, height: 1.4)),
                  Text(topic.en, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, height: 1.25, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  Text(topic.range, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: tk.brassText)),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// A saved song as a small card with its number in brass.
class _FavouriteCard extends StatelessWidget {
  const _FavouriteCard({required this.song});
  final Song song;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final title = _display(song);
    final telugu = _isTelugu(title);
    return Pressable(
      semanticLabel: '${song.number > 0 ? 'Song ${song.number}, ' : ''}${song.title}',
      onTap: () => openSong(context, song),
      child: Container(
        width: 156,
        height: 156,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: tk.card, borderRadius: BorderRadius.circular(20), border: Border.all(color: tk.hairline)),
        child: ExcludeSemantics(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(song.number > 0 ? '${song.number}' : '♪',
                style: TextStyle(fontFamily: BethelFonts.display, fontSize: 34, height: 1, color: tk.brassText)),
            const Spacer(),
            Text(title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: telugu
                    ? const TextStyle(fontFamily: BethelFonts.telugu, fontSize: 15, height: 1.35)
                    : const TextStyle(fontSize: 15, height: 1.3, fontWeight: FontWeight.w500)),
            if (telugu) Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.bodySmall),
          ]),
        ),
      ),
    );
  }
}

/// A recently opened song: brass number, title, and the book it's in.
class _RecentRow extends StatelessWidget {
  const _RecentRow({required this.song});
  final Song song;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final title = _display(song);
    final telugu = _isTelugu(title);
    final sub = [if (telugu) song.title, if ((song.albumTitle ?? '').isNotEmpty) song.albumTitle!].join(' · ');
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: () => openSong(context, song),
        highlightColor: tk.raised,
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tk.hairline))),
          child: Row(children: [
            SizedBox(
              width: 44,
              child: Text(song.number > 0 ? '${song.number}' : '♪',
                  style: TextStyle(fontFamily: BethelFonts.display, fontSize: 22, color: tk.brassText)),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: telugu ? const TextStyle(fontFamily: BethelFonts.telugu, fontSize: 15) : const TextStyle(fontSize: 15)),
                if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.bodySmall),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Typographic cover for a book or album without a picture: Forest-family colour, brass rule, title.
class SongCover extends StatelessWidget {
  const SongCover({super.key, required this.title, required this.sub, required this.color, required this.size, this.telugu = false});
  final String title;
  final String sub;
  final Color color;
  final double size;
  final bool telugu;

  static const _colors = [BethelColors.forest, Color(0xFF3C5A52), BethelColors.ink, Color(0xFF8E7449)];
  static Color colorFor(int id) => _colors[id % _colors.length];

  @override
  Widget build(BuildContext context) {
    final big = size >= 120;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        clipBehavior: Clip.antiAlias,
        padding: EdgeInsets.all(size * 0.1),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(size >= 96 ? 12 : 8)),
        child: Stack(children: [
          Positioned(
            right: -size * 0.22,
            top: -size * 0.22,
            child: Container(
              width: size * 0.5,
              height: size * 0.5,
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: BethelColors.brassLight.withValues(alpha: 0.35))),
            ),
          ),
          Column(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(width: 20, height: 1, color: BethelColors.brassLight),
            SizedBox(height: size * 0.05),
            Text(title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: telugu ? BethelFonts.telugu : BethelFonts.display,
                  fontSize: big ? size * 0.13 : size * 0.15,
                  height: telugu ? 1.35 : 1.15,
                  color: BethelColors.ivory,
                )),
            if (sub.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(sub, style: TextStyle(fontSize: size >= 96 ? 11 : 10, color: BethelColors.brassLight)),
            ],
          ]),
        ]),
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.focus,
    required this.numbers,
    required this.onChanged,
    required this.onToggleNumbers,
    required this.onSubmitted,
    required this.onTap,
  });
  final VoidCallback onTap;
  final TextEditingController controller;
  final FocusNode focus;
  final bool numbers;
  final VoidCallback onChanged;
  final VoidCallback onToggleNumbers;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    return TextField(
      controller: controller,
      focusNode: focus,
      onChanged: (_) => onChanged(),
      onTap: onTap,
      onSubmitted: (_) => onSubmitted?.call(),
      keyboardType: numbers ? TextInputType.number : TextInputType.text,
      inputFormatters: numbers ? [FilteringTextInputFormatter.digitsOnly] : null,
      textInputAction: TextInputAction.search,
      style: const TextStyle(fontSize: BethelType.body),
      decoration: InputDecoration(
        hintText: numbers ? 'Song number' : 'Search songs or type a number',
        hintStyle: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
        fillColor: tk.raised,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        prefixIcon: Icon(Icons.search_rounded, size: 20, color: t.colorScheme.onSurfaceVariant),
        suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
          if (controller.text.isNotEmpty)
            IconButton(
              tooltip: 'Clear search',
              icon: Icon(Icons.close_rounded, size: 18, color: t.colorScheme.onSurfaceVariant),
              onPressed: () {
                controller.clear();
                onChanged();
              },
            ),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Semantics(
              button: true,
              toggled: numbers,
              label: 'Number pad',
              child: Material(
                color: numbers ? t.colorScheme.primary : tk.card,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: numbers ? Colors.transparent : tk.hairline)),
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: onToggleNumbers,
                  child: SizedBox(
                    width: 32,
                    height: 32,
                    child: Icon(Icons.tag_rounded, size: 16, color: numbers ? t.colorScheme.onPrimary : t.colorScheme.onSurface),
                  ),
                ),
              ),
            ),
          ),
        ]),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: t.colorScheme.primary, width: 2)),
      ),
    );
  }
}

/// One song in a list: hymn-board plaque, title (Telugu in the Telugu serif), lyricist or book.
class SongRow extends StatelessWidget {
  const SongRow({super.key, required this.song, this.showBook = false, this.lyricMatch, this.trailing});
  final Song song;
  final bool showBook;

  /// The lyric line that matched a search.
  final String? lyricMatch;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final telugu = song.altTitle.isNotEmpty && _isTelugu(song.altTitle);
    final title = telugu ? song.altTitle : song.title;
    final sub = lyricMatch ??
        [
          if (telugu) song.title,
          if (song.lyricist.isNotEmpty) song.lyricist else if (song.artist.isNotEmpty) song.artist,
          if (showBook && (song.albumTitle ?? '').isNotEmpty) song.albumTitle!,
        ].join(' · ');
    return HairlineRow(
      leading: song.number > 0 ? HymnPlaque('${song.number}') : BethelImage(song.image, width: 44, height: 44, radius: 8),
      title: title,
      titleStyle: _titleStyle(context, title),
      subtitle: sub.isEmpty ? null : sub,
      trailing: trailing,
      onTap: () => openSong(context, song),
    );
  }
}

// ===================================================================== song book

/// A song book: every song by number (first), A–Z, or topics (by number range).
class SongBookScreen extends StatefulWidget {
  const SongBookScreen({super.key, required this.book, this.view});
  final SongBook book;

  /// Open on this tab ('number', 'az', 'topics') instead of the member's last one,
  /// e.g. "All 24" under Browse by topic opens Topics.
  final String? view;

  @override
  State<SongBookScreen> createState() => _SongBookScreenState();
}

class _SongBookScreenState extends State<SongBookScreen> {
  /// 'number' (first, default), 'az' or 'topics': the member's last choice is remembered.
  late String? _view = widget.view;
  bool _teluguSort = false;
  String? _letter;

  /// The topic whose number range the By number list is showing; null = all songs.
  String? _range;

  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  /// Search inside this book: a number opens straight to that song; words match titles.
  List<Widget> _found(SongBook b, String q, ThemeData t) {
    final n = int.tryParse(q);
    final lower = q.toLowerCase();
    final hits = n != null
        ? b.songs.where((s) => s.number == n).toList()
        : b.songs.where((s) => s.title.toLowerCase().contains(lower) || s.altTitle.toLowerCase().contains(lower)).toList();
    if (hits.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: BethelEmptyState(
            icon: Icons.search_rounded,
            title: n != null ? 'No song number $n in this book' : 'No songs match “$q”',
            message: n != null ? 'This book has ${b.songs.length} songs' : 'Try a song number or another spelling',
          ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        sliver: SliverList.builder(itemCount: hits.length > 60 ? 60 : hits.length, itemBuilder: (_, i) => SongRow(song: hits[i])),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final b = widget.book;
    final zion = b.album.title == 'Songs of Zion';
    final state = AppScope.read(context);
    final views = ['number', 'az', if (b.topics.isNotEmpty) 'topics'];
    var view = _view ?? state.songBookView;
    if (!views.contains(view)) view = 'number';
    const names = {'number': 'By number', 'az': 'A–Z', 'topics': 'Topics'};
    return Scaffold(
      appBar: BethelAppBar(),
      body: CustomScrollView(slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
          sliver: SliverList.list(children: [
            if (zion) Text('సీయోను గీతములు', style: TextStyle(fontFamily: BethelFonts.telugu, fontSize: 15, color: tk.brassText)),
            Text(b.album.title, style: t.textTheme.displaySmall?.copyWith(height: 1.12)),
            const SizedBox(height: 4),
            Text(
              [
                '${b.songs.length} songs',
                if (b.topics.isNotEmpty) '${b.topics.length} topics' else if (b.album.language.isNotEmpty) b.album.language,
              ].join(' · '),
              style: t.textTheme.bodySmall,
            ),
            const SizedBox(height: 20),
            TileField(
              controller: _query,
              hint: 'Search this book or type a number',
              label: 'Search ${b.album.title}',
              textInputAction: TextInputAction.search,
              onChanged: (_) => setState(() {}),
              trailing: _query.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => setState(_query.clear),
                    ),
            ),
            const SizedBox(height: 12),
            if (_query.text.trim().isEmpty)
              UnderlineTabs(
                labels: [for (final v in views) names[v]!],
                selected: views.indexOf(view),
                onSelected: (i) {
                  setState(() => _view = views[i]);
                  state.setSongBookView(views[i]);
                },
              ),
          ]),
        ),
        if (_query.text.trim().isNotEmpty)
          ..._found(b, _query.text.trim(), t)
        else if (b.songs.isEmpty)
          const SliverToBoxAdapter(
            child: BethelEmptyState(icon: Icons.library_music_outlined, title: 'No songs in this book yet', message: 'Songs appear here once the church adds them'),
          )
        else if (view == 'topics')
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            sliver: SliverGrid.builder(
              // Taller with bigger text (Appearance › Text size), so the names never get cut off.
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 12, crossAxisSpacing: 12, mainAxisExtent: 32 + 100 * textScaleOf(context)),
              itemCount: b.topics.length,
              itemBuilder: (_, i) => TopicTile(
                topic: b.topics[i],
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SongTopicScreen(book: b, topic: b.topics[i]))),
              ),
            ),
          )
        else if (view == 'az')
          ..._az(b, t)
        else
          ..._byNumber(b),
      ]),
    );
  }

  /// Every song in number order. When the book has topics, chips jump to a number range.
  List<Widget> _byNumber(SongBook b) {
    final topic = b.topics.where((x) => x.en == _range).firstOrNull;
    final songs = topic == null ? b.songs : b.inTopic(topic);
    return [
      if (b.topics.isNotEmpty)
        SliverToBoxAdapter(
          child: SizedBox(
            height: 56,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(20, 12, 20, 4), children: [
              for (final x in [null, ...b.topics])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(x == null ? 'All' : '${x.range} ${x.en}'),
                    selected: x?.en == _range,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _range = x?.en),
                  ),
                ),
            ]),
          ),
        ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        sliver: SliverList.builder(itemCount: songs.length, itemBuilder: (_, i) => SongRow(song: songs[i])),
      ),
    ];
  }

  List<Widget> _az(SongBook b, ThemeData t) {
    final hasTelugu = b.songs.any((s) => _isTelugu(s.altTitle));
    String key(Song s) => (_teluguSort && _isTelugu(s.altTitle) ? s.altTitle : s.title).trim();
    final sorted = [...b.songs]..sort((x, y) => key(x).toLowerCase().compareTo(key(y).toLowerCase()));
    String first(Song s) {
      final k = key(s);
      return k.isEmpty ? '#' : String.fromCharCodes(k.runes.take(1)).toUpperCase();
    }

    final letters = <String>[];
    for (final s in sorted) {
      final f = first(s);
      if (!letters.contains(f)) letters.add(f);
    }
    final shown = _letter == null ? sorted : sorted.where((s) => first(s) == _letter).toList();
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
        sliver: SliverToBoxAdapter(
          child: Row(children: [
            Expanded(child: Text(_teluguSort ? 'Sorted by Telugu title' : 'Sorted by English spelling', style: t.textTheme.bodySmall)),
            if (hasTelugu)
              TextButton(
                onPressed: () => setState(() {
                  _teluguSort = !_teluguSort;
                  _letter = null;
                }),
                child: Text(_teluguSort ? 'Sort in English' : 'Sort in తెలుగు', style: const TextStyle(fontFamilyFallback: [BethelFonts.telugu])),
              ),
          ]),
        ),
      ),
      SliverToBoxAdapter(
        child: SizedBox(
          height: 48,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4), children: [
            for (final l in ['All', ...letters])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(l, style: const TextStyle(fontFamilyFallback: [BethelFonts.telugu])),
                  selected: l == 'All' ? _letter == null : _letter == l,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _letter = l == 'All' ? null : l),
                ),
              ),
          ]),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        sliver: SliverList.builder(itemCount: shown.length, itemBuilder: (_, i) => SongRow(song: shown[i])),
      ),
    ];
  }
}

class SongTopicScreen extends StatelessWidget {
  const SongTopicScreen({super.key, required this.book, required this.topic});
  final SongBook book;
  final SongTopic topic;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final songs = book.inTopic(topic);
    return Scaffold(
      appBar: BethelAppBar(),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 32), children: [
        if (topic.te.isNotEmpty) Text(topic.te, style: TextStyle(fontFamily: BethelFonts.telugu, fontSize: 15, color: tk.brassText)),
        Text(topic.en, style: t.textTheme.headlineMedium),
        const SizedBox(height: 4),
        Text('${book.album.title} · songs ${topic.range} · ${songs.length} ${songs.length == 1 ? 'song' : 'songs'}', style: t.textTheme.bodySmall),
        const SizedBox(height: 12),
        if (songs.isEmpty)
          const BethelEmptyState(icon: Icons.library_music_outlined, title: 'No songs here yet', message: 'Songs in this range appear once they’re added')
        else
          for (final s in songs) SongRow(song: s),
      ]),
    );
  }
}

// ===================================================================== albums

class AlbumsScreen extends StatelessWidget {
  const AlbumsScreen({super.key, required this.albums});
  final List<Album> albums;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Albums')),
      body: GridView.builder(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 20, crossAxisSpacing: 16, childAspectRatio: 0.8),
        itemCount: albums.length,
        itemBuilder: (_, i) {
          final a = albums[i];
          return Pressable(
            semanticLabel: a.title,
            onTap: () => openAlbum(context, a),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AspectRatio(
                aspectRatio: 1,
                child: LayoutBuilder(
                  builder: (_, c) => a.image.isEmpty
                      ? SongCover(title: a.title, sub: _year(a), color: SongCover.colorFor(a.id), size: c.maxWidth)
                      : BethelImage(a.image, radius: 12),
                ),
              ),
              const SizedBox(height: 8),
              Text(a.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleSmall),
              Text(a.dates.isNotEmpty ? a.dates : a.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.bodySmall),
            ]),
          );
        },
      ),
    );
  }
}

/// An album: cover, dates, Present all, Save offline, then the songs in the order they'll be sung.
class AlbumScreen extends StatelessWidget {
  const AlbumScreen({super.key, required this.album});
  final Album album;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final t = Theme.of(context);
    return Scaffold(
      appBar: BethelAppBar(actions: [
        IconButton(
          tooltip: 'Share album',
          icon: const Icon(Icons.ios_share_rounded),
          onPressed: () => SharePlus.instance.share(ShareParams(text: '${album.title}${album.dates.isEmpty ? '' : ' · ${album.dates}'}\nSongs in the Bethel Prayer House app')),
        ),
      ]),
      body: AsyncView<List<Song>>(
        load: () => state.repo.songsForAlbum(album.id),
        builder: (context, songs) {
          final allSaved = songs.isNotEmpty && songs.every((s) => state.downloadedSongs.contains(s.id));
          return ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 32), children: [
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              album.image.isEmpty
                  ? SongCover(title: album.title, sub: _year(album), color: SongCover.colorFor(album.id), size: 132)
                  : BethelImage(album.image, width: 132, height: 132, radius: 12),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(album.dates.isEmpty ? 'Album' : 'Album · ${album.dates}', style: t.textTheme.bodySmall),
                  const SizedBox(height: 4),
                  Text(album.title, style: t.textTheme.headlineSmall),
                  const SizedBox(height: 4),
                  Text('${songs.length} ${songs.length == 1 ? 'song' : 'songs'}', style: t.textTheme.bodySmall),
                ]),
              ),
            ]),
            const SizedBox(height: 20),
            if (songs.isNotEmpty)
              Row(children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PresentLoader(song: songs.first, queue: songs))),
                    icon: const Icon(Icons.slideshow_outlined, size: 18),
                    label: const Text('Present all'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      for (final s in songs) {
                        if (allSaved == state.downloadedSongs.contains(s.id)) state.toggleDownload(s.id);
                      }
                      showBethelToast(context, allSaved ? 'Removed from this phone' : 'Saved for offline use', icon: Icons.download_done_rounded);
                    },
                    icon: Icon(allSaved ? Icons.download_done_rounded : Icons.download_rounded, size: 18),
                    label: Text(allSaved ? 'Saved offline' : 'Save offline'),
                  ),
                ),
              ]),
            const SizedBox(height: 12),
            if (songs.isEmpty)
              const BethelEmptyState(icon: Icons.album_outlined, title: 'No songs yet', message: 'Songs appear here once the church adds them')
            else
              for (var i = 0; i < songs.length; i++)
                HairlineRow(
                  leading: HymnPlaque('${i + 1}'),
                  title: _display(songs[i]),
                  titleStyle: _titleStyle(context, _display(songs[i])),
                  subtitle: [
                    if (_isTelugu(_display(songs[i]))) songs[i].title,
                    if ((songs[i].albumTitle ?? '').isNotEmpty) '${songs[i].albumTitle} ${songs[i].number > 0 ? songs[i].number : ''}'.trim(),
                  ].join(' · '),
                  onTap: () => openSong(context, songs[i]),
                ),
          ]);
        },
      ),
    );
  }
}

/// Saved songs and downloads, with a sign-in state for guests.
class SavedSongsScreen extends StatelessWidget {
  const SavedSongsScreen({super.key, required this.catalog});
  final SongCatalog catalog;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final t = Theme.of(context);
    final all = {for (final s in [...catalog.allSongs, ...state.recentSongs]) s.id: s};
    final saved = state.savedSongs.map((id) => all[id]).whereType<Song>().toList();
    final downloaded = state.downloadedSongs.map((id) => all[id]).whereType<Song>().toList();
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Saved songs')),
      body: state.guest
          ? BethelEmptyState(
              icon: Icons.person_outline_rounded,
              title: 'Sign in to save songs',
              message: 'Your saved songs and downloads stay with your account on every device',
              action: FilledButton(onPressed: () => showSignInPrompt(context, title: 'Sign in to save songs', icon: Icons.favorite_border_rounded), child: const Text('Sign in')),
            )
          : saved.isEmpty && downloaded.isEmpty
              ? const BethelEmptyState(
                  icon: Icons.favorite_border_rounded,
                  title: 'No saved songs yet',
                  message: 'Tap the heart on any song to keep it here. Downloads work without internet.',
                )
              : ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 32), children: [
                  if (saved.isNotEmpty) ...[
                    const BethelSectionTitle('Saved'),
                    for (final s in saved) SongRow(song: s, showBook: true),
                  ],
                  if (downloaded.isNotEmpty) ...[
                    if (saved.isNotEmpty) const SizedBox(height: 20),
                    const BethelSectionTitle('On this phone'),
                    for (final s in downloaded)
                      SongRow(song: s, showBook: true, trailing: Icon(Icons.download_done_rounded, size: 18, color: t.colorScheme.onSurfaceVariant)),
                  ],
                ]),
    );
  }
}

// ===================================================================== song page

/// Song page: lyrics on the page like an open hymnal. Actions in the bar: text size, save, share, present.
class SongScreen extends StatefulWidget {
  const SongScreen({super.key, required this.song});
  final Song song;

  @override
  State<SongScreen> createState() => _SongScreenState();
}

class _SongScreenState extends State<SongScreen> {
  late final Future<Song> _detail = AppScope.read(context).repo.songDetail(widget.song);
  String? _lang;

  void _toggleSave(Song song) {
    final state = AppScope.read(context);
    if (state.guest) {
      _signInPrompt();
      return;
    }
    final saving = !state.savedSongs.contains(song.id);
    state.toggleSavedSong(song.id);
    showBethelToast(context, saving ? 'Saved to your songs' : 'Removed from your songs',
        icon: saving ? Icons.favorite_rounded : Icons.favorite_border_rounded);
  }

  void _signInPrompt() => showSignInPrompt(context, title: 'Sign in to save songs', icon: Icons.favorite_border_rounded);

  void _textSize(Song song) {
    showBethelSheet<void>(context, builder: (ctx) => _TextSizeSheet(song: song));
  }

  Future<void> _share(Song song) async {
    final box = context.findRenderObject() as RenderBox?;
    final book = (song.albumTitle ?? '').isEmpty ? '' : ' · ${song.albumTitle}';
    await SharePlus.instance.share(ShareParams(
      text: '${song.label}$book\nBethel Prayer House',
      sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    return FutureBuilder<Song>(
      future: _detail,
      builder: (context, snap) {
        final song = snap.data ?? widget.song;
        // Back after a long time away: this song may close, and Home offers "Back to Song N".
        ResumeMarks.mark(context, () {
          final album = widget.song.albumId;
          return album == null
              ? null
              : ContinuePlace.song(
                  song: SetlistSong(songId: widget.song.id, albumId: album, number: widget.song.number, title: widget.song.title, altTitle: widget.song.altTitle),
                  at: appNow());
        });
        final langs = song.lyrics.keys.toList();
        final lang = _lang != null && langs.contains(_lang) ? _lang! : (langs.isEmpty ? null : langs.first);
        final lyrics = lang == null ? null : song.lyrics[lang];
        final saved = state.savedSongs.contains(song.id);
        final telugu = song.altTitle.isNotEmpty && _isTelugu(song.altTitle);
        final title = telugu ? song.altTitle : song.title;
        final meta = [
          if (telugu) song.title,
          if (song.lyricist.isNotEmpty) song.lyricist,
          if ((song.albumTitle ?? '').isNotEmpty) song.albumTitle!,
        ].join(' · ');
        return Scaffold(
          appBar: BethelAppBar(trailTitle: song.title, homeFrom: 2, actions: [
            IconButton(tooltip: 'Text size', onPressed: () => _textSize(song), icon: const Icon(Icons.format_size_rounded)),
            IconButton(
              tooltip: saved ? 'Saved' : 'Save',
              onPressed: () => _toggleSave(song),
              icon: Icon(saved ? Icons.favorite_rounded : Icons.favorite_border_rounded, color: saved ? BethelColors.brass : null),
            ),
            IconButton(tooltip: 'Share', onPressed: () => _share(song), icon: const Icon(Icons.ios_share_rounded)),
            IconButton(
              tooltip: 'Present',
              onPressed: lyrics == null
                  ? null
                  : () => Navigator.push(context, MaterialPageRoute(builder: (_) => PresentScreen(song: song, language: lang!))),
              icon: const Icon(Icons.slideshow_outlined),
            ),
            const SizedBox(width: 8),
          ]),
          body: ListView(padding: const EdgeInsets.fromLTRB(24, 8, 24, 48), children: [
            Container(
              padding: const EdgeInsets.only(bottom: 24),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tk.hairline))),
              child: Row(children: [
                song.number > 0 ? HymnPlaque('${song.number}', large: true) : BethelImage(song.image, width: 64, height: 64, radius: 8),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title,
                        style: telugu
                            ? t.textTheme.headlineSmall?.copyWith(fontFamily: BethelFonts.telugu, fontSize: 22, height: 1.4)
                            : t.textTheme.headlineSmall),
                    if (meta.isNotEmpty) ...[const SizedBox(height: 4), Text(meta, style: t.textTheme.bodySmall)],
                    if (song.reference.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(song.reference, style: t.textTheme.bodySmall?.copyWith(color: tk.brassText)),
                    ],
                  ]),
                ),
              ]),
            ),
            if (langs.length > 1) ...[
              const SizedBox(height: 16),
              UnderlineTabs(
                labels: [for (final l in langs) l == 'Telugu' ? 'తెలుగు' : l],
                selected: langs.indexOf(lang!),
                onSelected: (i) => setState(() => _lang = langs[i]),
              ),
            ],
            const SizedBox(height: 24),
            if (snap.connectionState != ConnectionState.done)
              const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
            else if (lyrics == null)
              BethelEmptyState(
                icon: Icons.music_note_outlined,
                title: 'Lyrics haven’t been added yet',
                message: (song.audioUrl ?? '').isEmpty
                    ? 'The church team is typing up this song. No recording has been uploaded either.'
                    : 'The church team is typing up this song. You can listen to the recording.',
                action: (song.audioUrl ?? '').isEmpty
                    ? null
                    : OutlinedButton.icon(
                        onPressed: () => openLink(context, song.audioUrl!),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('Play recording'),
                      ),
              )
            else
              LyricsView(text: lyrics, scale: state.lyricsScale, telugu: lang == 'Telugu'),
          ]),
        );
      },
    );
  }
}

class _TextSizeSheet extends StatelessWidget {
  const _TextSizeSheet({required this.song});
  final Song song;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final t = Theme.of(context);
    final downloaded = state.downloadedSongs.contains(song.id);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Text size', style: t.textTheme.titleLarge),
      const SizedBox(height: 12),
      Row(children: [
        const Text('A', style: TextStyle(fontFamily: BethelFonts.display, fontSize: 15)),
        Expanded(
          child: Slider(
            value: state.lyricsScale,
            min: 0.8,
            max: 1.8,
            divisions: 10,
            label: '${(state.lyricsScale * 100).round()}%',
            onChanged: (v) => state.setLyricsScale(v, save: false),
            onChangeEnd: state.setLyricsScale,
          ),
        ),
        const Text('A', style: TextStyle(fontFamily: BethelFonts.display, fontSize: 26)),
      ]),
      const Divider(height: 24),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: downloaded,
        onChanged: (_) => state.toggleDownload(song.id),
        title: const Text('Available offline'),
        subtitle: const Text('Keep these lyrics on this phone'),
      ),
      const SizedBox(height: 12),
      FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
    ]);
  }
}

/// Loads full lyrics, then opens present mode.
class PresentLoader extends StatelessWidget {
  const PresentLoader({super.key, required this.song, this.queue});
  final Song song;

  /// Songs to present one after another (an album's Present all).
  final List<Song>? queue;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0D0C),
      body: queue != null
          ? AsyncView<List<Song>>(
              load: () => Future.wait([for (final s in queue!) AppScope.read(context).repo.songDetail(s)]),
              builder: (context, full) {
                final withLyrics = full.where((s) => s.lyrics.isNotEmpty).toList();
                if (withLyrics.isEmpty) {
                  return Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Text('None of these songs have lyrics yet',
                          textAlign: TextAlign.center, style: TextStyle(color: BethelColors.ivory, fontSize: BethelType.lead)),
                      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Back')),
                    ]),
                  );
                }
                return PresentScreen(song: withLyrics.first, language: withLyrics.first.lyrics.keys.first, queue: withLyrics);
              },
            )
          : AsyncView<Song>(
        load: () => AppScope.read(context).repo.songDetail(song),
        builder: (context, full) => full.lyrics.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text('Lyrics for this song haven’t been added yet',
                        textAlign: TextAlign.center, style: TextStyle(color: BethelColors.ivory, fontSize: BethelType.lead)),
                    TextButton(onPressed: () => Navigator.pop(context), child: const Text('Back')),
                  ]),
                ),
              )
            : PresentScreen(song: full, language: full.lyrics.keys.first),
      ),
    );
  }
}

/// Full-screen lyrics for projecting during worship: one stanza per page, swipe or use the arrows.
class PresentScreen extends StatefulWidget {
  const PresentScreen({super.key, required this.song, required this.language, this.queue});
  final Song song;
  final String language;

  /// Several songs in a row; each uses [language] when it has it, otherwise its first language.
  final List<Song>? queue;

  @override
  State<PresentScreen> createState() => _PresentScreenState();
}

class _PresentScreenState extends State<PresentScreen> {
  final _pages = PageController();
  int _page = 0;

  /// Every stanza to show, with its song, language, and place within the song.
  late final List<({Song song, String text, bool telugu, int verse, int verses})> _slides = [
    for (final song in widget.queue ?? [widget.song])
      ...() {
        final lang = song.lyrics.containsKey(widget.language) ? widget.language : song.lyrics.keys.firstOrNull;
        final parts = splitStanzas(song.lyrics[lang] ?? '');
        return [
          for (var i = 0; i < parts.length; i++) (song: song, text: parts[i], telugu: lang == 'Telugu', verse: i + 1, verses: parts.length)
        ];
      }(),
  ];
  List<String> get _stanzas => [for (final x in _slides) x.text];

  void _go(int delta) {
    final next = (_page + delta).clamp(0, _stanzas.length - 1);
    if (reduceMotion(context)) {
      _pages.jumpToPage(next);
    } else {
      _pages.animateToPage(next, duration: const Duration(milliseconds: 280), curve: Curves.easeOut);
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFF0B0D0C);
    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 8, 28, 24),
          child: Column(children: [
            Row(children: [
              Expanded(
                child: Text(
                    _slides.isEmpty
                        ? widget.song.title
                        : '${(widget.queue != null ? '${widget.queue!.indexOf(_slides[_page].song) + 1}/${widget.queue!.length} · ' : '')}${_slides[_page].song.title} · Verse ${_slides[_page].verse} of ${_slides[_page].verses}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: BethelType.caption, color: BethelColors.nightMuted)),
              ),
              _RoundButton(
                icon: Icons.close_rounded,
                label: 'Exit present mode',
                onTap: () => Navigator.pop(context),
                filled: false,
              ),
            ]),
            Expanded(
              child: PageView.builder(
                controller: _pages,
                itemCount: _stanzas.length,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (_, i) => Center(
                  child: SingleChildScrollView(
                    child: Text(_stanzas[i],
                        style: TextStyle(
                          fontFamily: _slides[i].telugu ? BethelFonts.telugu : BethelFonts.display,
                          fontSize: _slides[i].telugu ? 28 : BethelType.display,
                          height: _slides[i].telugu ? 1.6 : 1.35,
                          color: BethelColors.ivory,
                        )),
                  ),
                ),
              ),
            ),
            Row(children: [
              _RoundButton(icon: Icons.chevron_left_rounded, label: 'Previous verse', onTap: _page > 0 ? () => _go(-1) : null, filled: false),
              Expanded(
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  for (var i = 1; i <= (_slides.isEmpty ? 0 : _slides[_page].verses); i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: i == _slides[_page].verse ? 24 : 8,
                      height: 4,
                      decoration: BoxDecoration(
                        color: i == _slides[_page].verse ? BethelColors.brass : const Color(0x4DFFFFFF),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                ]),
              ),
              _RoundButton(
                  icon: Icons.chevron_right_rounded,
                  label: 'Next verse',
                  onTap: _page < _stanzas.length - 1 ? () => _go(1) : null,
                  filled: true),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.label, required this.onTap, required this.filled});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Opacity(
        opacity: enabled ? 1 : 0.35,
        child: Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: filled ? BethelColors.ivory : Colors.transparent,
            border: filled ? null : Border.all(color: const Color(0x33FFFFFF)),
          ),
          child: Icon(icon, size: 26, color: filled ? BethelColors.ink : BethelColors.nightMuted),
        ),
      ),
    );
  }
}
