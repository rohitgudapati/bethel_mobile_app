import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../app/app_state.dart';
import '../bible/bible_search.dart';
import '../app/clock.dart';
import '../data/models.dart';
import '../screens/songs_screen.dart';
import '../widgets/common.dart';
import 'admin_store.dart';
import 'admin_ui.dart';
import 'song_file_admin.dart';
import '../widgets/bethel_app_bar.dart';
import '../songs/lyrics_view.dart';
import '../songs/stanzas.dart';

/// Church admin › Song books and albums (wireframes 12b, 12c, 12d, 12d-2).
///
/// Firestore: `songBooks/{id}` {title, language, image, order, songCount}, `songs/{id}`
/// {bookId, number, title, altTitle, lyricist, reference, chordKey, lyrics{English, Telugu}},
/// `albums/{id}` {title, subtitle, image, startDate, endDate, addedOn, songIds, hidden}.
/// A song in a book has the id "<bookId>-<number>", so two songs can never share a number.
/// A song made inside an album has no book (and no number) until someone moves it into one.
/// The server keeps each book's songCount and its download-once catalog up to date.

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _day(DateTime d) => '${_months[d.month - 1]} ${d.day}, ${d.year}';

/// Every song in every book, loaded once per visit to Church admin (admins only).
class _SongIndex {
  static Future<List<AdminDoc>>? _all;
  static AdminStore? _store;
  static Future<List<AdminDoc>> all(AdminStore store) {
    if (!identical(store, _store)) {
      _store = store;
      _all = null;
    }
    return _all ??= () async {
      final books = await store.list('songBooks', orderBy: 'order');
      final out = <AdminDoc>[];
      for (final b in books) {
        out.addAll(await store.list('songs', where: {'bookId': b.id}, orderBy: 'number', limit: 5000));
      }
      return out;
    }();
  }

  static void forget() => _all = null;
}

/// The number the next song added to a book gets: one more than its highest.
int nextSongNumber(Iterable<AdminDoc> bookSongs) =>
    bookSongs.isEmpty ? 1 : bookSongs.map((s) => s.integer('number')).reduce((a, b) => a > b ? a : b) + 1;

String _norm(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// Whether [song] (from another book) is already in a book with these songs: copied from it
/// before, or a song there has the same title.
bool alreadyInBook(AdminDoc song, Iterable<AdminDoc> bookSongs) => bookSongs.any((b) =>
    b.id == song.id ||
    b.str('sourceSongId') == song.id ||
    (song.str('sourceSongId').isNotEmpty && b.str('sourceSongId') == song.str('sourceSongId')) ||
    (_norm(b.str('title')).isNotEmpty && _norm(b.str('title')) == _norm(song.str('title'))));

/// "They'll be numbered 12, 13 and 14 in Christmas Carols 2026."
String numberingText(int first, int count, String bookTitle) => switch (count) {
      0 => 'Pick the songs to add.',
      1 => 'It’ll be number $first in $bookTitle.',
      2 => 'They’ll be numbered $first and ${first + 1} in $bookTitle.',
      3 => 'They’ll be numbered $first, ${first + 1} and ${first + 2} in $bookTitle.',
      _ => 'They’ll be numbered $first to ${first + count - 1} in $bookTitle.',
    };

/// The fields a copied song keeps from the original.
const _copiedFields = ['title', 'altTitle', 'lyrics', 'reference', 'referenceTelugu', 'lyricist', 'chords', 'chordKey', 'audioUrl', 'image'];

/// Adds separate copies of [picked] to [book], numbered from the book's next free number in
/// the order given. Returns the new song ids. Editing a copy never changes the original.
Future<List<String>> copySongsIntoBook(AdminStore store,
    {required AdminDoc book, required List<AdminDoc> bookSongs, required List<AdminDoc> picked, Map<String, String> bookTitles = const {}}) async {
  if (picked.isEmpty) return const [];
  final first = nextSongNumber(bookSongs);
  final docs = <String, Map<String, Object?>>{};
  for (final (i, s) in picked.indexed) {
    final n = first + i;
    docs['${book.id}-$n'] = {
      for (final f in _copiedFields)
        if (s.data[f] != null) f: s.data[f] is Map ? Map<String, Object?>.from(s.data[f] as Map) : s.data[f],
      if (s.data['image'] == null) 'image': '',
      'bookId': book.id,
      'number': n,
      'trendingScore': 0,
      'sourceSongId': s.id,
      'sourceBookId': s.str('bookId'),
    };
  }
  final title = book.str('title');
  final sources = picked.map((s) => s.str('bookId')).toSet();
  final from = sources.length == 1 && bookTitles[sources.first] != null ? bookTitles[sources.first]! : 'other books';
  await store.saveMany('songs', docs,
      summary: picked.length == 1
          ? 'Added ${picked.first.str('title')} to $title from $from'
          : 'Added ${picked.length} songs to $title from $from');
  return docs.keys.toList();
}

String _songLabel(AdminDoc s, Map<String, String> bookTitles) {
  final book = bookTitles[s.str('bookId')];
  return book == null ? 'Only in an album' : '$book ${s.integer('number')}';
}

class SongsAdminScreen extends StatefulWidget {
  const SongsAdminScreen({super.key});

  @override
  State<SongsAdminScreen> createState() => _SongsAdminScreenState();
}

class _SongsAdminScreenState extends State<SongsAdminScreen> {
  late Future<(List<AdminDoc>, List<AdminDoc>)> _data = _load();

  Future<(List<AdminDoc>, List<AdminDoc>)> _load() async {
    final store = AppScope.read(context).repo.admin;
    final books = await store.list('songBooks', orderBy: 'order');
    final albums = await store.list('albums');
    DateTime when(AdminDoc a) => a.date('startDate') ?? a.date('addedOn') ?? DateTime(2000);
    albums.sort((a, b) => when(b).compareTo(when(a)));
    return (books, albums);
  }

  Future<void> _go(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (mounted) setState(() { _data = _load(); });
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: BethelAppBar(
            title: const Text('Song books and albums'),
            bottom: const TabBar(tabs: [Tab(text: 'Song books'), Tab(text: 'Albums')]),
          ),
          body: FutureBuilder<(List<AdminDoc>, List<AdminDoc>)>(
            future: _data,
            builder: (context, snap) {
              if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(adminError(snap.error!))));
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final (books, albums) = snap.data!;
              return TabBarView(children: [
                ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 40), children: [
                  AdminCard(children: [
                    for (final (i, b) in books.indexed)
                      AdminRow(
                        icon: Icons.menu_book_outlined,
                        title: b.str('title'),
                        subtitle: [b.str('language'), '${b.integer('songCount')} songs'].where((s) => s.isNotEmpty).join(' · '),
                        onTap: () => _go(SongBookAdminScreen(book: b)),
                        last: i == books.length - 1,
                      ),
                  ]),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: () => _go(SongBookEditScreen(order: books.length)),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('New song book'),
                  ),
                  if (kIsWeb) ...[
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () => _go(const SongFileScreen()),
                      icon: const Icon(Icons.upload_file_rounded),
                      label: const Text('New song book from a file'),
                    ),
                  ],
                ]),
                ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 40), children: [
                  if (albums.isNotEmpty)
                    AdminCard(children: [
                      for (final (i, a) in albums.indexed)
                        AdminRow(
                          icon: Icons.library_music_outlined,
                          title: a.str('title'),
                          subtitle: [
                            '${a.strings('songIds').length} songs',
                            if (a.date('startDate') != null) _day(a.date('startDate')!),
                            if (a.flag('hidden')) 'hidden',
                          ].join(' · '),
                          onTap: () => _go(AlbumEditScreen(existing: a)),
                          last: i == albums.length - 1,
                        ),
                    ]),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(onPressed: () => _go(const AlbumEditScreen()), icon: const Icon(Icons.add_rounded), label: const Text('New album')),
                ]),
              ]);
            },
          ),
        ),
      );
}

/// One song book: its songs, search, and Add songs (a new song, or copies of existing ones).
class SongBookAdminScreen extends StatefulWidget {
  const SongBookAdminScreen({super.key, required this.book});
  final AdminDoc book;

  @override
  State<SongBookAdminScreen> createState() => _SongBookAdminScreenState();
}

class _SongBookAdminScreenState extends State<SongBookAdminScreen> {
  late Future<List<AdminDoc>> _songs = _load();
  final _q = TextEditingController();

  /// Every book's title by id, for "Copied from …" and the add sheet.
  Map<String, String> _bookTitles = {};

  Future<List<AdminDoc>> _load() async {
    final store = AppScope.read(context).repo.admin;
    final books = await store.list('songBooks', orderBy: 'order');
    _bookTitles = {for (final b in books) b.id: b.str('title')};
    return store.list('songs', where: {'bookId': widget.book.id}, orderBy: 'number', limit: 5000);
  }

  @override
  void initState() {
    super.initState();
    _q.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _go(Widget page) async {
    final changed = await Navigator.push<Object?>(context, MaterialPageRoute(builder: (_) => page));
    if (changed == 'deleted' && mounted) {
      Navigator.pop(context, true); // the book itself was deleted
      return;
    }
    if (changed == true && mounted) {
      _SongIndex.forget();
      setState(() { _songs = _load(); });
    }
  }

  /// "Add songs to this book": type a new one, or copy existing songs from other books.
  Future<void> _addSongs(List<AdminDoc> songs) async {
    final others = [for (final e in _bookTitles.entries) if (e.key != widget.book.id) e.value];
    final from = switch (others.length) {
      0 => 'Pick from other song books',
      1 => 'Pick from ${others.first}',
      2 => 'Pick from ${others[0]} and ${others[1]}',
      _ => 'Pick from ${others[0]}, ${others[1]} and other books',
    };
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) {
        final t = Theme.of(ctx);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Add songs to this book', style: t.textTheme.titleMedium),
              const SizedBox(height: 12),
              AdminCard(children: [
                AdminRow(icon: Icons.edit_note_rounded, title: 'New song', subtitle: 'Type or paste the words', onTap: () => Navigator.pop(ctx, 'new')),
                AdminRow(icon: Icons.library_add_outlined, title: 'From existing songs', subtitle: from, onTap: () => Navigator.pop(ctx, 'existing'), last: true),
              ]),
              const AdminHint('Existing songs are added as separate copies: editing one here doesn’t change the original book.'),
            ]),
          ),
        );
      },
    );
    if (!mounted || choice == null) return;
    if (choice == 'new') {
      await _go(SongEditScreen(bookId: widget.book.id, bookTitle: widget.book.str('title'), nextNumber: nextSongNumber(songs)));
    } else {
      await _go(AddExistingSongsScreen(book: widget.book, bookSongs: songs));
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.text.trim().toLowerCase();
    return Scaffold(
      appBar: BethelAppBar(title: Text(widget.book.str('title')), actions: [
        // Song book files are loaded in the web admin only.
        if (kIsWeb)
          IconButton(tooltip: 'Update from a file', onPressed: () => _go(SongFileScreen(book: widget.book)), icon: const Icon(Icons.upload_file_rounded)),
        IconButton(tooltip: 'Edit song book', onPressed: () => _go(SongBookEditScreen(existing: widget.book)), icon: const Icon(Icons.edit_outlined)),
      ]),
      body: FutureBuilder<List<AdminDoc>>(
        future: _songs,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(adminError(snap.error!))));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final all = snap.data!;
          final shown = q.isEmpty
              ? all
              : all.where((s) => '${s.integer('number')}' == q || s.str('title').toLowerCase().contains(q) || s.str('altTitle').toLowerCase().contains(q)).toList();
          return Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
              child: TextField(
                controller: _q,
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Find by number or title'),
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 96),
                itemCount: shown.length,
                itemBuilder: (context, i) {
                  final s = shown[i];
                  // Admins only: where a copied song came from.
                  final source = s.str('sourceSongId').isEmpty ? '' : 'Copied from ${_bookTitles[s.str('sourceBookId')] ?? 'another book'}';
                  return AdminRow(
                    title: '${s.integer('number')}. ${s.str('title')}',
                    subtitle: [s.str('altTitle'), source].where((x) => x.isNotEmpty).join('\n'),
                    onTap: () => _go(SongEditScreen(existing: s, bookId: widget.book.id, bookTitle: widget.book.str('title'))),
                  );
                },
              ),
            ),
          ]);
        },
      ),
      floatingActionButton: FutureBuilder<List<AdminDoc>>(
        future: _songs,
        builder: (context, snap) => FloatingActionButton.extended(
          onPressed: !snap.hasData ? null : () => _addSongs(snap.data!),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add songs'),
        ),
      ),
    );
  }
}

/// Add from existing songs: pick songs from other books; each is added to [book] as a
/// separate copy with the next free number.
class AddExistingSongsScreen extends StatefulWidget {
  const AddExistingSongsScreen({super.key, required this.book, required this.bookSongs});
  final AdminDoc book;

  /// The songs already in [book].
  final List<AdminDoc> bookSongs;

  @override
  State<AddExistingSongsScreen> createState() => _AddExistingSongsScreenState();
}

class _AddExistingSongsScreenState extends State<AddExistingSongsScreen> {
  final _q = TextEditingController();
  late final Future<(List<AdminDoc>, List<AdminDoc>)> _data = _load();

  /// Picked song ids, in the order they were picked (that's the order they're numbered in).
  final _picked = <String>[];
  String? _filter; // a book id, or null for All books
  bool _busy = false;

  Future<(List<AdminDoc>, List<AdminDoc>)> _load() async {
    final store = AppScope.read(context).repo.admin;
    final books = (await store.list('songBooks', orderBy: 'order')).where((b) => b.id != widget.book.id).toList();
    final songs = (await _SongIndex.all(store)).where((s) => s.str('bookId') != widget.book.id).toList();
    return (books, songs);
  }

  @override
  void initState() {
    super.initState();
    _q.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _add(List<AdminDoc> books, List<AdminDoc> songs) async {
    setState(() => _busy = true);
    final byId = {for (final s in songs) s.id: s};
    try {
      final ids = await copySongsIntoBook(
        AppScope.read(context).repo.admin,
        book: widget.book,
        bookSongs: widget.bookSongs,
        picked: [for (final id in _picked) if (byId[id] != null) byId[id]!],
        bookTitles: {for (final b in books) b.id: b.str('title')},
      );
      _SongIndex.forget();
      if (!mounted) return;
      showToast(context, ids.length == 1 ? 'Added 1 song.' : 'Added ${ids.length} songs.');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: BethelAppBar(title: const Text('Add from existing songs')),
        body: FutureBuilder<(List<AdminDoc>, List<AdminDoc>)>(
          future: _data,
          builder: (context, snap) {
            if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(adminError(snap.error!))));
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final (books, songs) = snap.data!;
            final titles = {for (final b in books) b.id: b.str('title')};
            final q = _q.text.trim().toLowerCase();
            final shown = songs
                .where((s) => _filter == null || s.str('bookId') == _filter)
                .where((s) => q.isEmpty || '${s.integer('number')}' == q || s.str('title').toLowerCase().contains(q) || s.str('altTitle').toLowerCase().contains(q))
                .toList();
            return Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: TextField(controller: _q, decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Number or title')),
              ),
              SizedBox(
                height: 52,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8), children: [
                  for (final (id, label) in <(String?, String)>[(null, 'All books'), for (final b in books) (b.id, b.str('title'))])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(label: Text(label), selected: _filter == id, showCheckmark: false, onSelected: (_) => setState(() => _filter = id)),
                    ),
                ]),
              ),
              Expanded(
                child: shown.isEmpty
                    ? Center(child: Text(songs.isEmpty ? 'No songs in other books yet.' : 'No songs match.'))
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(8, 0, 8, 24),
                        itemCount: shown.length,
                        itemBuilder: (context, i) {
                          final s = shown[i];
                          final there = alreadyInBook(s, widget.bookSongs);
                          final label = [
                            titles[s.str('bookId')] ?? 'Another book',
                            '#${s.integer('number')}',
                            if (there) 'already in this book',
                          ].join(' · ');
                          return CheckboxListTile(
                            key: ValueKey('pick-${s.id}'),
                            controlAffinity: ListTileControlAffinity.leading,
                            enabled: !there && !_busy,
                            value: there || _picked.contains(s.id),
                            title: Text(s.str('title')),
                            subtitle: Text(label),
                            onChanged: there
                                ? null
                                : (v) => setState(() {
                                    _picked.remove(s.id);
                                    if (v == true) _picked.add(s.id);
                                  }),
                          );
                        },
                      ),
              ),
            ]);
          },
        ),
        bottomNavigationBar: FutureBuilder<(List<AdminDoc>, List<AdminDoc>)>(
          future: _data,
          builder: (context, snap) {
            final n = _picked.length;
            return SafeArea(
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                decoration: BoxDecoration(border: Border(top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant))),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(numberingText(nextSongNumber(widget.bookSongs), n, widget.book.str('title')), style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: n == 0 || _busy || !snap.hasData ? null : () => _add(snap.data!.$1, snap.data!.$2),
                    child: _busy
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(n == 0 ? 'Add songs' : (n == 1 ? 'Add 1 song' : 'Add $n songs')),
                  ),
                ]),
              ),
            );
          },
        ),
      );
}

/// New song book, or rename / change its language and cover.
class SongBookEditScreen extends StatefulWidget {
  const SongBookEditScreen({super.key, this.existing, this.order = 0});
  final AdminDoc? existing;
  final int order;

  @override
  State<SongBookEditScreen> createState() => _SongBookEditScreenState();
}

class _SongBookEditScreenState extends State<SongBookEditScreen> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.existing?.str('title') ?? '');
  late String _language = widget.existing?.str('language').isNotEmpty == true ? widget.existing!.str('language') : 'English';
  late String _image = widget.existing?.str('image') ?? '';
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  static String _slug(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-|-$'), '');

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final store = AppScope.read(context).repo.admin;
    final title = _title.text.trim();
    try {
      var id = widget.existing?.id ?? _slug(title);
      if (widget.existing == null) {
        if (id.isEmpty) id = 'book-${DateTime.now().millisecondsSinceEpoch}';
        if (await store.get('songBooks', id) != null) throw 'There’s already a song book called $title.';
      }
      await store.save(
        'songBooks',
        id,
        {
          'title': title,
          'language': _language,
          if (_image.isNotEmpty) 'image': _image,
          if (widget.existing == null) ...{'order': widget.order, 'songCount': 0},
        },
        summary: widget.existing == null ? 'Added the song book $title' : 'Changed the song book $title',
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Deletes the book and its songs (after a backup on the server). It can be put back from
  /// Recently deleted for 30 days. Saved songs come back with it, as the songs keep their ids.
  Future<void> _delete() async {
    final d = widget.existing!;
    final title = d.str('title');
    final count = d.integer('songCount');
    if (!await adminConfirm(
      context,
      title: 'Delete $title?',
      message: 'The book and its ${count == 1 ? '1 song' : '$count songs'} leave the app for everyone. '
          'Albums keep their other songs. You can put the whole book back from Recently deleted for 30 days.',
      action: 'Delete book',
      destructive: true,
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      await AppScope.read(context).repo.admin.deleteSongBook(d.id);
      if (!mounted) return;
      showToast(context, 'Deleted $title. Put it back from Recently deleted if you need it.');
      // Back to the list of books: the book's page closes too (see _BookScreen._go).
      Navigator.pop(context, 'deleted');
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: BethelAppBar(title: Text(widget.existing == null ? 'New song book' : 'Edit song book')),
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
            AdminField(label: 'Name', controller: _title, capitalization: TextCapitalization.words, validator: (v) => requiredText(v, 'A name')),
            AdminChoice<String>(label: 'Language', options: const {'English': 'English', 'Telugu': 'Telugu', 'Both': 'Both'}, value: _language, onChanged: (v) => setState(() => _language = v)),
            _CoverPicker(image: _image, folder: 'songbooks', onChanged: (u) => setState(() => _image = u)),
            AdminSaveButton(label: 'Save', busy: _busy, onPressed: _save),
            if (widget.existing != null) ...[
              const SizedBox(height: 12),
              Center(
                child: TextButton(
                  key: const Key('delete-song-book'),
                  onPressed: _busy ? null : _delete,
                  style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                  child: const Text('Delete this song book'),
                ),
              ),
            ],
          ]),
        ),
      );
}

/// Add or edit a song (12c), or a new song inside an album (12d-2) when [albumTitle] is set.
class SongEditScreen extends StatefulWidget {
  const SongEditScreen({super.key, this.existing, this.bookId, this.bookTitle, this.nextNumber = 1, this.albumTitle});
  final AdminDoc? existing;
  final String? bookId;
  final String? bookTitle;
  final int nextNumber;

  /// Adding to this album: "Where this song lives" is offered, and the new song's id is
  /// returned to the album editor.
  final String? albumTitle;

  @override
  State<SongEditScreen> createState() => _SongEditScreenState();
}

class _SongEditScreenState extends State<SongEditScreen> {
  final _form = GlobalKey<FormState>();
  AdminDoc? get _d => widget.existing;
  late final _number = TextEditingController(text: '${_d?.integer('number') ?? widget.nextNumber}');
  late final _title = TextEditingController(text: _d?.str('title') ?? '');
  late final _alt = TextEditingController(text: _d?.str('altTitle') ?? '');
  late final _key = TextEditingController(text: _d?.str('chordKey') ?? '');
  late final _lyricist = TextEditingController(text: _d?.str('lyricist') ?? '');
  late final _reference = TextEditingController(text: _d?.str('reference') ?? '');

  /// Bible verses in this song (AB4): searching one finds the song first.
  late final List<String> _refs = _d?.strings('refs') ?? [];
  late final _en = TextEditingController(text: _lyrics('English'));
  late final _te = TextEditingController(text: _lyrics('Telugu'));
  String _lang = 'English';
  bool _busy = false;

  /// For a new song inside an album: put it in a book too?
  bool _alsoInBook = false;
  List<AdminDoc> _books = const [];
  String? _pickedBook;

  String _lyrics(String l) => (_d?.data['lyrics'] is Map ? (_d!.data['lyrics'] as Map)[l] : null) as String? ?? '';
  bool get _inBook => (_d != null && _d!.str('bookId').isNotEmpty) || (_d == null && (widget.albumTitle == null || _alsoInBook));
  String? get _bookId => _d?.str('bookId').isNotEmpty == true ? _d!.str('bookId') : (widget.albumTitle == null ? widget.bookId : _pickedBook);

  @override
  void initState() {
    super.initState();
    if (widget.albumTitle != null) _loadBooks();
  }

  Future<void> _loadBooks() async {
    final books = await AppScope.read(context).repo.admin.list('songBooks', orderBy: 'order');
    if (!mounted) return;
    setState(() {
      _books = books;
      _pickedBook = books.isEmpty ? null : books.first.id;
    });
  }

  @override
  void dispose() {
    for (final c in [_number, _title, _alt, _key, _lyricist, _reference, _en, _te]) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, Object?> _data() => {
        'title': _title.text.trim(),
        'altTitle': _alt.text.trim(),
        'chordKey': _key.text.trim().isEmpty ? null : _key.text.trim(),
        'lyricist': _lyricist.text.trim(),
        'reference': _reference.text.trim(),
        'refs': _refs,
        'lyrics': {
          if (_en.text.trim().isNotEmpty) 'English': _en.text.trim(),
          if (_te.text.trim().isNotEmpty) 'Telugu': _te.text.trim(),
        },
      };

  Song _preview() => Song(
        id: -1,
        number: _inBook ? int.tryParse(_number.text.trim()) ?? 0 : 0,
        title: _title.text.trim().isEmpty ? 'Untitled' : _title.text.trim(),
        altTitle: _alt.text.trim(),
        artist: '',
        lyricist: _lyricist.text.trim(),
        reference: _reference.text.trim(),
        image: '',
        albumTitle: widget.bookTitle ?? widget.albumTitle,
        chordKey: _key.text.trim().isEmpty ? null : _key.text.trim(),
        lyrics: (_data()['lyrics'] as Map).cast<String, String>(),
      );

  String? _checkNumber(String v) {
    if (!_inBook || _d != null) return null;
    final n = int.tryParse(v);
    return n == null || n < 1 || n > 9999 ? 'A number from 1 to 9999.' : null;
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_en.text.trim().isEmpty && _te.text.trim().isEmpty) {
      showToast(context, 'Add the lyrics in English or Telugu.');
      return;
    }
    setState(() => _busy = true);
    final store = AppScope.read(context).repo.admin;
    final title = _title.text.trim();
    try {
      String id;
      if (_d != null) {
        id = _d!.id;
        await store.save('songs', id, _data(), summary: 'Changed the song $title');
      } else if (_inBook) {
        final book = _bookId;
        if (book == null) throw 'Pick a song book.';
        final n = int.parse(_number.text.trim());
        id = '$book-$n';
        if (await store.get('songs', id) != null) throw 'Number $n is already taken in this book. The next free number is ${widget.nextNumber}.';
        await store.save('songs', id, {..._data(), 'bookId': book, 'number': n, 'image': '', 'trendingScore': 0},
            summary: 'Added song $n, $title');
      } else {
        id = await store.save('songs', '', {..._data(), 'number': 0, 'image': '', 'trendingScore': 0, 'albumOnly': widget.albumTitle},
            summary: 'Added the song $title to ${widget.albumTitle}');
      }
      if (!mounted) return;
      Navigator.pop(context, widget.albumTitle != null && _d == null ? id : true);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// An album-only song moves into a book: new id "<book>-<number>", albums updated, the old
  /// copy goes to Recently deleted.
  Future<void> _moveToBook() async {
    final store = AppScope.read(context).repo.admin;
    final books = await store.list('songBooks', orderBy: 'order');
    if (!mounted || books.isEmpty) return;
    final picked = await showDialog<AdminDoc>(
      context: context,
      builder: (ctx) => SimpleDialog(title: const Text('Move into which song book?'), children: [
        for (final b in books) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, b), child: Text(b.str('title'))),
      ]),
    );
    if (picked == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final songs = await store.list('songs', where: {'bookId': picked.id}, orderBy: 'number', limit: 5000);
      final n = songs.isEmpty ? 1 : songs.map((s) => s.integer('number')).reduce((a, b) => a > b ? a : b) + 1;
      final newId = '${picked.id}-$n';
      final title = _title.text.trim();
      await store.save('songs', newId, {..._data(), 'bookId': picked.id, 'number': n, 'image': '', 'trendingScore': 0},
          summary: 'Moved $title into ${picked.str('title')} as $n');
      for (final a in await store.list('albums')) {
        final ids = a.strings('songIds');
        if (ids.contains(_d!.id)) {
          await store.save('albums', a.id, {'songIds': [for (final s in ids) s == _d!.id ? newId : s]}, summary: 'Updated ${a.str('title')}');
        }
      }
      await store.remove('songs', _d!.id, summary: 'Moved $title into a song book');
      if (!mounted) return;
      showToast(context, 'Moved into ${picked.str('title')} as number $n.');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final title = _d!.str('title');
    if (!await adminConfirm(context,
        title: 'Delete $title?', message: 'It leaves the song book and any album. You can put it back from Recently deleted for 30 days.', action: 'Delete', destructive: true)) {
      return;
    }
    if (!mounted) return;
    try {
      await AppScope.read(context).repo.admin.remove('songs', _d!.id, summary: 'Deleted the song $title');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final albumOnlyExisting = _d != null && _d!.str('bookId').isEmpty;
    return Scaffold(
      appBar: BethelAppBar(title: Text(_d != null ? 'Edit song' : (widget.albumTitle != null ? 'New song' : 'Add a song'))),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
          if (widget.albumTitle != null && _d == null)
            Padding(padding: const EdgeInsets.only(top: 12), child: AdminCard(padding: const EdgeInsets.all(14), children: [Text('Adding to ${widget.albumTitle}', style: t.textTheme.titleSmall)])),
          if (_inBook || _d == null && widget.albumTitle == null)
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: AdminField(
                  key: const ValueKey('song-number'),
                  label: _d == null ? 'Number' : 'Number (can’t change)',
                  controller: _number,
                  keyboardType: TextInputType.number,
                  validator: _checkNumber,
                  help: _d == null ? 'Next free number' : null,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(child: AdminField(label: 'Key (optional)', controller: _key, capitalization: TextCapitalization.characters, hint: 'G')),
            ]),
          AdminField(label: 'Title (English)', controller: _title, capitalization: TextCapitalization.words, validator: (v) => requiredText(v, 'A title')),
          AdminField(label: 'Title (Telugu, optional)', controller: _alt),
          const SizedBox(height: 16),
          SegmentedButton<String>(
            segments: const [ButtonSegment(value: 'English', label: Text('English lyrics')), ButtonSegment(value: 'Telugu', label: Text('Telugu lyrics'))],
            selected: {_lang},
            onSelectionChanged: (s) => setState(() => _lang = s.first),
          ),
          AdminField(
            key: ValueKey('lyrics-$_lang'),
            label: 'Lyrics',
            controller: _lang == 'English' ? _en : _te,
            maxLines: 14,
            hint: 'Verse 1…',
            help: 'Leave an empty line between verses, or start each verse with its number (“1.”) and the chorus with “Chorus:” (or “పల్లవి:”): then a stray empty line never starts a new verse.',
          ),
          // Exactly what members will see (the same code as the song page and Present).
          ListenableBuilder(
            listenable: _lang == 'English' ? _en : _te,
            builder: (context, _) {
              final text = (_lang == 'English' ? _en : _te).text;
              if (text.trim().isEmpty) return const SizedBox.shrink();
              final count = splitStanzas(text).length;
              return Container(
                key: const ValueKey('lyrics-preview'),
                margin: const EdgeInsets.only(top: 4, bottom: 16),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('How members will see it · $count ${count == 1 ? 'stanza' : 'stanzas'}',
                      style: Theme.of(context).textTheme.labelLarge),
                  const SizedBox(height: 12),
                  LyricsView(text: text, scale: 0.85, telugu: _lang == 'Telugu'),
                ]),
              );
            },
          ),
          AdminField(label: 'Lyricist (optional)', controller: _lyricist, capitalization: TextCapitalization.words),
          AdminField(label: 'Bible reference (optional)', controller: _reference, hint: 'Psalm 27:4'),
          _SongVerses(
            refs: _refs,
            texts: [
              ('the title', _title.text),
              ('the Telugu title', _alt.text),
              for (final l in [_en.text, _te.text]) ('the first line', l.split('\n').firstWhere((x) => x.trim().isNotEmpty, orElse: () => '')),
            ],
            already: _reference.text,
            onChanged: () => setState(() {}),
          ),
          if (widget.albumTitle != null && _d == null) ...[
            const AdminLabel('Where this song lives'),
            RadioGroup<bool>(
              groupValue: _alsoInBook,
              onChanged: (v) => setState(() => _alsoInBook = v ?? false),
              child: Column(children: [
                RadioListTile<bool>(
                  contentPadding: EdgeInsets.zero,
                  value: false,
                  title: Text('Only in ${widget.albumTitle}'),
                  subtitle: const Text('No song number.'),
                ),
                RadioListTile<bool>(
                  contentPadding: EdgeInsets.zero,
                  value: true,
                  title: const Text('Also in a song book'),
                  subtitle: Text(_books.isEmpty ? 'Gets the next free number' : 'Gets the next free number in the book you pick'),
                ),
              ]),
            ),
            if (_alsoInBook && _books.isNotEmpty)
              AdminChoice<String>(
                label: 'Song book',
                options: {for (final b in _books) b.id: b.str('title')},
                value: _pickedBook ?? _books.first.id,
                onChanged: (v) => setState(() => _pickedBook = v),
              ),
            const AdminHint('Either way it shows up in search like any other song.'),
          ],
          const SizedBox(height: 20),
          OutlinedButton.icon(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SongScreen(song: _preview()))),
            icon: const Icon(Icons.visibility_outlined),
            label: const Text('Preview as members see it'),
          ),
          AdminSaveButton(label: _d != null ? 'Save song' : (widget.albumTitle != null ? 'Add to album' : 'Save song'), busy: _busy, onPressed: _save),
          if (albumOnlyExisting)
            TextButton.icon(onPressed: _busy ? null : _moveToBook, icon: const Icon(Icons.drive_file_move_outline), label: const Text('Move into a song book')),
          if (_d != null)
            TextButton(onPressed: _busy ? null : _delete, style: TextButton.styleFrom(foregroundColor: t.colorScheme.error), child: const Text('Delete this song')),
        ]),
      ),
    );
  }
}

/// Build a meeting album (12d): name, dates, cover, songs in the order they're sung.
class AlbumEditScreen extends StatefulWidget {
  const AlbumEditScreen({super.key, this.existing});
  final AdminDoc? existing;

  @override
  State<AlbumEditScreen> createState() => _AlbumEditScreenState();
}

class _AlbumEditScreenState extends State<AlbumEditScreen> {
  final _form = GlobalKey<FormState>();
  AdminDoc? get _d => widget.existing;
  late final _title = TextEditingController(text: _d?.str('title') ?? '');
  late final _subtitle = TextEditingController(text: _d?.str('subtitle') ?? 'Bethel Prayer House');
  final _q = TextEditingController();
  late DateTime _start = _d?.date('startDate') ?? DateTime(appNow().year, appNow().month, appNow().day);
  late DateTime? _end = _d?.date('endDate');
  late String _image = _d?.str('image') ?? '';
  late bool _hidden = _d?.flag('hidden') ?? false;
  late final List<String> _ids = _d?.strings('songIds') ?? [];
  final Map<String, AdminDoc> _known = {};
  Map<String, String> _bookTitles = {};
  List<AdminDoc> _all = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _q.addListener(() => setState(() {}));
    _loadSongs();
  }

  Future<void> _loadSongs() async {
    final store = AppScope.read(context).repo.admin;
    final books = await store.list('songBooks');
    final all = await _SongIndex.all(store);
    final missing = _ids.where((id) => !all.any((s) => s.id == id)).toList();
    final extra = <AdminDoc>[];
    for (final id in missing) {
      final d = await store.get('songs', id); // songs that live only in an album
      if (d != null) extra.add(d);
    }
    if (!mounted) return;
    setState(() {
      _bookTitles = {for (final b in books) b.id: b.str('title')};
      _all = all;
      for (final s in [...all, ...extra]) {
        _known[s.id] = s;
      }
    });
  }

  @override
  void dispose() {
    for (final c in [_title, _subtitle, _q]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _newSong() async {
    final title = _title.text.trim().isEmpty ? 'this album' : _title.text.trim();
    final id = await Navigator.push<Object>(context, MaterialPageRoute(builder: (_) => SongEditScreen(albumTitle: title)));
    if (id is! String || !mounted) return;
    final d = await AppScope.read(context).repo.admin.get('songs', id);
    _SongIndex.forget();
    if (d != null && mounted) {
      setState(() {
        _known[id] = d;
        _ids.add(id);
      });
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_end != null && _end!.isBefore(_start)) {
      showToast(context, '“To” can’t be before “From”.');
      return;
    }
    setState(() => _busy = true);
    final title = _title.text.trim();
    try {
      await AppScope.read(context).repo.admin.save(
        'albums',
        _d?.id ?? '',
        {
          'title': title,
          'subtitle': _subtitle.text.trim(),
          'startDate': _start,
          'endDate': _end ?? _start,
          'songIds': _ids,
          'hidden': _hidden,
          if (_image.isNotEmpty) 'image': _image,
          if (_d == null) 'addedOn': appNow(),
        },
        summary: _d == null ? 'Added the album $title' : 'Changed the album $title',
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final title = _d!.str('title');
    if (!await adminConfirm(context, title: 'Delete $title?', message: 'The songs stay in their books. You can put the album back from Recently deleted for 30 days.', action: 'Delete', destructive: true)) {
      return;
    }
    if (!mounted) return;
    try {
      await AppScope.read(context).repo.admin.remove('albums', _d!.id, summary: 'Deleted the album $title');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    }
  }

  Future<DateTime?> _pick(DateTime initial) =>
      showDatePicker(context: context, initialDate: initial, firstDate: DateTime(2000), lastDate: DateTime(appNow().year + 3));

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final q = _q.text.trim().toLowerCase();
    final hits = q.isEmpty
        ? const <AdminDoc>[]
        : _all
            .where((s) => '${s.integer('number')}' == q || s.str('title').toLowerCase().contains(q) || s.str('altTitle').toLowerCase().contains(q))
            .take(20)
            .toList();
    return Scaffold(
      appBar: BethelAppBar(title: Text(_d == null ? 'New album' : 'Edit album')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
          AdminField(label: 'Album name', controller: _title, capitalization: TextCapitalization.words, hint: 'Special Meetings 2026', validator: (v) => requiredText(v, 'A name')),
          AdminField(label: 'Subtitle', controller: _subtitle),
          Row(children: [
            Expanded(
              child: AdminPickerField(label: 'From', value: _day(_start), onTap: () async {
                final d = await _pick(_start);
                if (d != null) setState(() => _start = d);
              }),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: AdminPickerField(label: 'To (optional)', value: _end == null ? 'Same day' : _day(_end!), onTap: () async {
                final d = await _pick(_end ?? _start);
                if (d != null) setState(() => _end = d);
              }),
            ),
          ]),
          _CoverPicker(image: _image, folder: 'albums', onChanged: (u) => setState(() => _image = u)),
          AdminLabel('Songs · ${_ids.length}'),
          if (_ids.isEmpty) const AdminHint('No songs yet. Search below to add them.'),
          ReorderableListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            onReorder: (from, to) => setState(() => _ids.insert(to > from ? to - 1 : to, _ids.removeAt(from))),
            children: [
              for (final (i, id) in _ids.indexed)
                ListTile(
                  key: ValueKey(id),
                  contentPadding: EdgeInsets.zero,
                  leading: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_indicator_rounded)),
                  title: Text(_known[id]?.str('title') ?? 'Loading…'),
                  subtitle: Text(_known[id] == null ? '' : _songLabel(_known[id]!, _bookTitles)),
                  trailing: IconButton(
                    tooltip: 'Remove from album',
                    onPressed: () => setState(() => _ids.removeAt(i)),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ),
            ],
          ),
          const AdminEyebrow('Add songs'),
          TextField(controller: _q, decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Number or title, any song book')),
          for (final s in hits)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(s.str('title')),
              subtitle: Text(_songLabel(s, _bookTitles)),
              trailing: _ids.contains(s.id)
                  ? const Text('Added')
                  : FilledButton.tonal(onPressed: () => setState(() => _ids.add(s.id)), child: const Text('Add')),
            ),
          const SizedBox(height: 12),
          OutlinedButton.icon(onPressed: _newSong, icon: const Icon(Icons.add_rounded), label: const Text('New song (not in any book)')),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Hidden'),
            subtitle: const Text('Not shown in the Songs tab while you prepare it'),
            value: _hidden,
            onChanged: (v) => setState(() => _hidden = v),
          ),
          AdminSaveButton(label: 'Save album', busy: _busy, onPressed: _save),
          if (_d != null)
            TextButton(onPressed: _busy ? null : _delete, style: TextButton.styleFrom(foregroundColor: t.colorScheme.error), child: const Text('Delete this album')),
        ]),
      ),
    );
  }
}

/// Pick and upload a cover picture.
class _CoverPicker extends StatefulWidget {
  const _CoverPicker({required this.image, required this.folder, required this.onChanged});
  final String image;
  final String folder;
  final ValueChanged<String> onChanged;

  @override
  State<_CoverPicker> createState() => _CoverPickerState();
}

class _CoverPickerState extends State<_CoverPicker> {
  bool _busy = false;

  Future<void> _pick() async {
    try {
      final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 85);
      if (f == null || !mounted) return;
      setState(() => _busy = true);
      widget.onChanged(await AppScope.read(context).repo.admin.upload(widget.folder, await f.readAsBytes(), f.name));
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const AdminLabel('Cover picture (optional)'),
        Row(children: [
          if (widget.image.isNotEmpty) ...[
            ClipRRect(borderRadius: BorderRadius.circular(12), child: SizedBox(width: 72, height: 72, child: BethelImage(widget.image))),
            const SizedBox(width: 12),
          ],
          Flexible(
            child: TextButton.icon(
              onPressed: _busy ? null : _pick,
              icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.photo_outlined),
              label: Text(widget.image.isEmpty ? 'Choose a picture' : 'Change picture'),
            ),
          ),
        ]),
      ]);
}

/// Edit song › Bible verses in this song (wireframe AB4): chips, Add verse, and a suggestion
/// when the title or first line names a passage ("Found కీర్తన 100 in the title. Add Psalm 100?").
class _SongVerses extends StatelessWidget {
  const _SongVerses({required this.refs, required this.texts, required this.already, required this.onChanged});
  final List<String> refs;
  final List<(String, String)> texts;
  final String already;
  final VoidCallback onChanged;

  static String _label(SearchRef r) => r.label().replaceFirst(RegExp(r'^Psalms '), 'Psalm ');

  /// The first passage named in the song's own words that isn't tagged yet.
  (String, String, String)? _suggestion() {
    final have = {for (final t in [already, ...refs]) if (BibleSearch.reference(t.trim()) case final r?) _label(r)};
    final pattern = RegExp(r'(?:[1-3]\s*)?[A-Za-z\u0c00-\u0c7f]+\s*\d+(?:\s*[:.]\s*\d+)?');
    for (final (where, text) in texts) {
      for (final m in pattern.allMatches(text)) {
        final r = BibleSearch.reference(m.group(0)!);
        if (r != null && !have.contains(_label(r))) return (where, m.group(0)!, _label(r));
      }
    }
    return null;
  }

  Future<void> _add(BuildContext context) async {
    final c = TextEditingController();
    final label = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        final r = BibleSearch.reference(c.text.trim());
        return AlertDialog(
          title: const Text('Add a Bible verse'),
          content: TextField(
            controller: c,
            autofocus: true,
            decoration: InputDecoration(
              hintText: 'Psalm 100, John 3:16',
              helperText: c.text.trim().isEmpty ? null : (r == null ? 'Not a passage in the Bible' : _label(r)),
            ),
            onChanged: (_) => set(() {}),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            TextButton(onPressed: r == null ? null : () => Navigator.pop(ctx, _label(r)), child: const Text('Add')),
          ],
        );
      }),
    );
    c.dispose();
    if (label != null && !refs.contains(label)) {
      refs.add(label);
      onChanged();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final s = _suggestion();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const AdminLabel('Bible verses in this song'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final r in refs)
          InputChip(
            label: Text(r),
            onDeleted: () {
              refs.remove(r);
              onChanged();
            },
            deleteButtonTooltipMessage: 'Remove $r',
          ),
        ActionChip(avatar: const Icon(Icons.add_rounded, size: 18), label: const Text('Add verse'), onPressed: () => _add(context)),
      ]),
      if (s != null) ...[
        const SizedBox(height: 8),
        AdminCard(padding: const EdgeInsets.fromLTRB(16, 4, 8, 4), children: [
          Row(children: [
            Expanded(child: Text('Found “${s.$2}” in ${s.$1}. Add ${s.$3}?', style: t.textTheme.bodyMedium)),
            TextButton(
              onPressed: () {
                refs.add(s.$3);
                onChanged();
              },
              child: const Text('Add'),
            ),
          ]),
        ]),
      ],
      AdminHint(refs.isEmpty ? 'Members who search a verse find the songs tagged with it first.' : 'Members who search “${refs.first}” find this song first.'),
    ]);
  }
}

