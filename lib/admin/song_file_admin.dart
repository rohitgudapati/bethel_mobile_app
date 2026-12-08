import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/theme.dart';
import '../widgets/bethel_app_bar.dart';
import '../widgets/common.dart';
import 'admin_store.dart';
import 'admin_ui.dart';

/// Songs › a book › Update from a file (web admin wireframes G–L): choose Word, PDF, text or
/// JSON files, check what would change, fix songs, publish. The server reads the files and
/// writes the songs (readSongBook / applySongBook), keeping a backup for Undo.

/// One song as the file has it (the song book file shape: n, t, tt, r, rt, te, en, a).
class FileSong {
  FileSong.fromMap(Map<String, dynamic> m)
      : n = (m['n'] as num).toInt(),
        t = '${m['t'] ?? ''}',
        tt = '${m['tt'] ?? ''}',
        r = '${m['r'] ?? ''}',
        rt = '${m['rt'] ?? ''}',
        te = '${m['te'] ?? ''}',
        en = '${m['en'] ?? ''}',
        a = '${m['a'] ?? ''}';

  int n;
  String t, tt, r, rt, te, en, a;

  String get title => t.isNotEmpty ? t : tt;

  Map<String, Object?> toMap() => {
        'n': n,
        't': t,
        if (tt.isNotEmpty) 'tt': tt,
        if (r.isNotEmpty) 'r': r,
        if (rt.isNotEmpty) 'rt': rt,
        if (te.isNotEmpty) 'te': te,
        if (en.isNotEmpty) 'en': en,
        if (a.isNotEmpty) 'a': a,
      };
}

enum _Mode { update, replace, newBook }

/// Step 1: the files, and what to do with them.
class SongFileScreen extends StatefulWidget {
  const SongFileScreen({super.key, this.book});

  /// The book to update or replace; null makes a new book.
  final AdminDoc? book;

  @override
  State<SongFileScreen> createState() => _SongFileScreenState();
}

class _SongFileScreenState extends State<SongFileScreen> {
  final _files = <(String, List<int>)>[];
  late _Mode _mode = widget.book == null ? _Mode.newBook : _Mode.update;
  final _name = TextEditingController();
  String _language = 'English';
  bool _busy = false;

  static const _maxBytes = 8 * 1024 * 1024;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  int get _size => _files.fold(0, (n, f) => n + f.$2.length);

  Future<void> _pick() async {
    final r = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: const ['docx', 'doc', 'pdf', 'txt', 'json'],
      withData: true,
    );
    if (r == null || !mounted) return;
    setState(() {
      for (final f in r.files) {
        final bytes = f.bytes;
        if (bytes == null) continue;
        _files.removeWhere((x) => x.$1 == f.name);
        _files.add((f.name, bytes));
      }
      if (_files.length > 4) _files.removeRange(0, _files.length - 4);
    });
    if (_size > _maxBytes && mounted) showToast(context, 'These files are too big together (8 MB at most).');
  }

  Future<void> _paste() async {
    final text = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Paste songs'),
        content: SizedBox(
          width: 560,
          child: TextField(
            controller: text,
            maxLines: 14,
            decoration: const InputDecoration(hintText: '1. Title\nFirst verse…\n\n2. Next title\n…'),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Use these')),
        ],
      ),
    );
    final value = text.text;
    text.dispose();
    if (ok == true && value.trim().isNotEmpty && mounted) {
      setState(() {
        _files.removeWhere((x) => x.$1 == 'Pasted songs.txt');
        _files.add(('Pasted songs.txt', utf8.encode(value)));
      });
    }
  }

  Future<void> _check() async {
    if (_files.isEmpty) return showToast(context, 'Add a file first.');
    if (_size > _maxBytes) return showToast(context, 'These files are too big together (8 MB at most).');
    if (_mode == _Mode.newBook && _name.text.trim().isEmpty) return showToast(context, 'Give the new song book a name.');
    setState(() => _busy = true);
    try {
      final store = AppScope.read(context).repo.admin;
      final bookId = _mode == _Mode.newBook ? null : widget.book!.id;
      final r = await store.readSongBook(_files, bookId: bookId, mode: _mode == _Mode.replace ? 'replace' : 'update');
      if (!mounted) return;
      final done = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => SongFileReviewScreen(
            result: r,
            book: _mode == _Mode.newBook ? null : widget.book,
            replace: _mode == _Mode.replace,
            newTitle: _name.text.trim(),
            newLanguage: _language,
            fileNames: [for (final f in _files) f.$1],
          ),
        ),
      );
      if (done == true && mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _radio(_Mode m, String title, String sub) {
    final t = Theme.of(context);
    final on = _mode == m;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => setState(() => _mode = m),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: on ? t.colorScheme.primary : BethelTokens.of(context).hairline, width: on ? 1.6 : 1),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(on ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, color: on ? t.colorScheme.primary : t.colorScheme.onSurfaceVariant),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: t.textTheme.titleSmall),
              Text(sub, style: t.textTheme.bodySmall),
            ]),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final book = widget.book;
    final zion = book != null && (book.str('language') == 'Both' || book.str('title').toLowerCase().contains('zion'));
    return Scaffold(
      appBar: BethelAppBar(title: Text(book == null ? 'New song book from a file' : 'Update from a file')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 40), children: [
            if (book != null) AdminEyebrow(book.str('title')),
            AdminCard(padding: const EdgeInsets.all(18), children: [
              Row(children: [
                Icon(Icons.upload_file_rounded, color: t.colorScheme.primary),
                const SizedBox(width: 10),
                Expanded(child: Text('The song book file', style: t.textTheme.titleMedium)),
              ]),
              const SizedBox(height: 6),
              Text(
                zion
                    ? 'Word (.docx or .doc), PDF, text or JSON. For English and Telugu, add both files: songs are joined by number.'
                    : 'Word (.docx or .doc), PDF, text or JSON. Any layout: “12. Title” then the verses works best.',
                style: t.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              for (final (i, f) in _files.indexed)
                AdminRow(
                  icon: Icons.description_outlined,
                  title: f.$1,
                  subtitle: '${(f.$2.length / 1024).ceil()} KB',
                  trailing: IconButton(
                    tooltip: 'Remove ${f.$1}',
                    onPressed: () => setState(() => _files.removeAt(i)),
                    icon: const Icon(Icons.close_rounded),
                  ),
                  last: i == _files.length - 1,
                ),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton.tonalIcon(
                  onPressed: _files.length >= 4 ? null : _pick,
                  icon: const Icon(Icons.attach_file_rounded),
                  label: Text(_files.isEmpty ? 'Choose file' : 'Add another file'),
                ),
                OutlinedButton(onPressed: _paste, child: const Text('Paste songs')),
              ]),
            ]),
            const AdminLabel('What to do'),
            if (book != null) ...[
              _radio(_Mode.update, 'Update ${book.str('title')}', 'Add new songs and fix changed ones. Everything else stays.'),
              _radio(_Mode.replace, 'Replace the whole book', 'Use only the songs in the file. Songs not in it are removed. A backup is saved first.'),
            ],
            _radio(_Mode.newBook, 'Make a new song book', book == null ? 'Name it and pick its language.' : 'Keep ${book.str('title')} as it is.'),
            if (_mode == _Mode.newBook) ...[
              AdminField(label: 'Book name', controller: _name, capitalization: TextCapitalization.words),
              const SizedBox(height: 8),
              AdminChoice<String>(
                label: 'Language',
                options: const {'English': 'English', 'Telugu': 'Telugu', 'Both': 'Both'},
                value: _language,
                onChanged: (v) => setState(() => _language = v),
              ),
            ],
            const AdminHint('Nothing changes until you press Publish. A scanned PDF (photos of pages) can’t be read; use the Word file.'),
            AdminSaveButton(label: 'Check the songs', busy: _busy, onPressed: _check),
          ]),
        ),
      ),
    );
  }
}

enum _Kind { check, added, changed, same, missing }

const _kindLabel = {
  _Kind.check: 'Check',
  _Kind.added: 'New',
  _Kind.changed: 'Changed',
  _Kind.same: 'Same',
  _Kind.missing: 'Not in file',
};

/// Step 2: what would change, one song at a time, then Publish.
class SongFileReviewScreen extends StatefulWidget {
  const SongFileReviewScreen({
    super.key,
    required this.result,
    required this.book,
    required this.replace,
    required this.newTitle,
    required this.newLanguage,
    required this.fileNames,
  });

  /// What readSongBook returned.
  final Map<String, dynamic> result;
  final AdminDoc? book;
  final bool replace;
  final String newTitle;
  final String newLanguage;
  final List<String> fileNames;

  @override
  State<SongFileReviewScreen> createState() => _SongFileReviewScreenState();
}

class _SongFileReviewScreenState extends State<SongFileReviewScreen> {
  late final List<FileSong> _songs = [
    for (final e in (widget.result['entries'] as List? ?? const [])) FileSong.fromMap((e as Map).cast<String, dynamic>()),
  ];
  late final Map<String, dynamic>? _plan = (widget.result['plan'] as Map?)?.cast<String, dynamic>();
  late final Map<String, dynamic> _current = ((widget.result['current'] as Map?) ?? const {}).cast<String, dynamic>();

  late final Set<int> _added = _nums('create');
  late final Set<int> _same = _nums('same');
  late final Set<int> _changed = {for (final u in _list('update')) (u['n'] as num).toInt()};
  late final Map<int, String> _was = {for (final c in _list('check')) (c['n'] as num).toInt(): '${c['was'] ?? ''}'};
  late final Map<int, String> _missing = {for (final m in _list('missing')) (m['n'] as num).toInt(): '${m['title'] ?? ''}'};

  /// Changed songs whose new words the admin turned down (the song stays as it is).
  final _skip = <int>{};

  /// Songs not in the file that a replace keeps.
  final _keep = <int>{};

  /// A different song at a number, moved to a new number: old number → new number.
  final _moved = <int, int>{};
  final _edited = <int>{};

  late _Kind _filter = _was.isNotEmpty ? _Kind.check : (_changed.isNotEmpty ? _Kind.changed : _Kind.added);
  int? _selected;
  bool _busy = false;
  Map<String, dynamic>? _done;

  Set<int> _nums(String k) => {for (final n in (_plan?[k] as List? ?? const [])) (n as num).toInt()};
  List<Map<String, dynamic>> _list(String k) => [for (final x in (_plan?[k] as List? ?? const [])) (x as Map).cast<String, dynamic>()];

  bool get _isNew => widget.book == null;

  _Kind _kindOf(int n) {
    if (_isNew) return _Kind.added;
    if (_was.containsKey(n)) return _Kind.check;
    if (_changed.contains(n)) return _Kind.changed;
    if (_same.contains(n)) return _Kind.same;
    return _Kind.added;
  }

  List<int> _numbersFor(_Kind k) => switch (k) {
        _Kind.missing => _missing.keys.toList()..sort(),
        _ => [for (final s in _songs) if (_kindOf(s.n) == k) s.n],
      };

  FileSong? _song(int n) => _songs.where((s) => s.n == n).firstOrNull;

  int get _changeCount {
    if (_isNew) return _songs.length;
    final changed = _changed.where((n) => !_skip.contains(n)).length;
    final removed = widget.replace ? _missing.keys.where((n) => !_keep.contains(n)).length : 0;
    return _added.length + changed + removed + _moved.length;
  }

  int _nextFree() {
    final used = {for (final s in _songs) s.n, ..._missing.keys, ..._changed, ..._same};
    var n = used.isEmpty ? 1 : used.reduce((a, b) => a > b ? a : b) + 1;
    while (used.contains(n)) {
      n++;
    }
    return n;
  }

  void _move(int n) {
    final s = _song(n);
    if (s == null) return;
    setState(() {
      final to = _nextFree();
      _moved[n] = to;
      s.n = to;
      _selected = to;
    });
  }

  void _unmove(int from) {
    final to = _moved.remove(from);
    final s = to == null ? null : _song(to);
    if (s == null) return;
    setState(() {
      s.n = from;
      _selected = from;
    });
  }

  Future<void> _edit(FileSong s) async {
    final changed = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => _SongFileEditScreen(song: s)));
    if (changed == true && mounted) setState(() => _edited.add(s.n));
  }

  Future<void> _publish() async {
    final store = AppScope.read(context).repo.admin;
    final removed = widget.replace ? _missing.keys.where((n) => !_keep.contains(n)).length : 0;
    if (widget.replace) {
      final ok = await adminConfirm(
        context,
        title: 'Replace ${widget.book!.str('title')}?',
        message: 'The book will have exactly the ${_songs.length} songs from the file'
            '${removed > 0 ? ', and $removed songs not in it will be removed' : ''}. '
            'A backup is saved first, so you can undo this.',
        action: 'Replace the book',
      );
      if (!ok || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      final keep = {..._keep, ..._moved.keys};
      final entries = <Map<String, Object?>>[];
      for (final s in _songs) {
        if (_skip.contains(s.n)) {
          // Turned down: the song stays as it is (and a replace keeps it).
          keep.add(s.n);
          continue;
        }
        entries.add(s.toMap());
      }
      final r = await store.applySongBook(
        bookId: widget.book?.id,
        newTitle: widget.newTitle,
        newLanguage: widget.newLanguage,
        mode: widget.replace ? 'replace' : 'update',
        entries: entries,
        keep: keep.toList(),
      );
      adminChanged();
      if (mounted) setState(() => _done = r);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _undo() async {
    final id = '${_done?['backupId'] ?? ''}';
    if (id.isEmpty) return;
    final ok = await adminConfirm(context,
        title: 'Undo this update?', message: 'The book goes back to how it was before.', action: 'Undo', destructive: true);
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await AppScope.read(context).repo.admin.undoSongBook(id);
      adminChanged();
      if (!mounted) return;
      showToast(context, 'Done. The book is back to how it was.');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _bookTitle => widget.book?.str('title') ?? widget.newTitle;

  @override
  Widget build(BuildContext context) {
    if (_done != null) return _doneView(context);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Check the changes')),
      body: LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 1000;
        final list = _listView(context, wide);
        final sel = _selected;
        return Column(children: [
          _summary(context),
          Expanded(
            child: wide
                ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(child: list),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: sel == null
                          ? Center(child: Text('Pick a song to see what changes.', style: Theme.of(context).textTheme.bodySmall))
                          : _detail(context, sel),
                    ),
                  ])
                : list,
          ),
          _publishBar(context),
        ]);
      }),
    );
  }

  Widget _summary(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final notes = [for (final n in (widget.result['notes'] as List? ?? const [])) '$n'];
    Widget tile(_Kind k, int count, String label) => InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => setState(() {
            _filter = k;
            _selected = null;
          }),
          child: Container(
            width: 136,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: tk.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _filter == k ? t.colorScheme.primary : tk.hairline, width: _filter == k ? 1.6 : 1),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: t.textTheme.bodySmall),
              Text('$count', style: t.textTheme.headlineSmall),
            ]),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${widget.fileNames.join(' + ')} · ${notes.join(' · ')}', style: t.textTheme.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 10),
        // One row that scrolls sideways, so the list keeps its room on a phone.
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(spacing: 10, children: [
            if (_isNew)
              tile(_Kind.added, _songs.length, 'Songs')
            else ...[
              if (_was.isNotEmpty) tile(_Kind.check, _was.length, 'Different song?'),
              tile(_Kind.added, _added.length, 'New'),
              tile(_Kind.changed, _changed.length - _was.length, 'Changed'),
              tile(_Kind.same, _same.length, 'Same'),
              tile(_Kind.missing, _missing.length, widget.replace ? 'Not in file · removed' : 'Not in file · kept'),
            ],
          ]),
        ),
      ]),
    );
  }

  Widget _listView(BuildContext context, bool wide) {
    final nums = _numbersFor(_filter);
    if (nums.isEmpty) return Center(child: Text('Nothing here.', style: Theme.of(context).textTheme.bodySmall));
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      itemCount: nums.length,
      itemBuilder: (context, i) {
        final n = nums[i];
        final s = _song(n);
        final title = s?.title ?? _missing[n] ?? '';
        final note = switch (_filter) {
          _Kind.check => 'Was “${_was[n]}”',
          _Kind.missing => widget.replace ? (_keep.contains(n) ? 'Kept' : 'Will be removed') : 'Stays as it is',
          _Kind.changed => _skip.contains(n) ? 'Keeping the words in the app' : 'Words or details change',
          _ => '',
        };
        final badges = [
          if (_edited.contains(n)) 'Edited',
          if (_moved.containsValue(n)) 'Moved',
        ];
        return Material(
          color: wide && _selected == n ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.06) : Colors.transparent,
          child: AdminRow(
            title: '$n. $title',
            subtitle: note,
            trailing: badges.isEmpty ? null : AdminBadge(badges.join(' · ')),
            last: i == nums.length - 1,
            onTap: () {
              if (wide) {
                setState(() => _selected = n);
              } else {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => StatefulBuilder(
                      builder: (ctx, refresh) => Scaffold(
                        appBar: BethelAppBar(title: Text('Song $n')),
                        body: _detail(ctx, n, refresh: () {
                          refresh(() {});
                          setState(() {});
                        }),
                      ),
                    ),
                  ),
                );
              }
            },
          ),
        );
      },
    );
  }

  Widget _detail(BuildContext context, int n, {VoidCallback? refresh}) {
    final t = Theme.of(context);
    void update(VoidCallback f) {
      setState(f);
      refresh?.call();
    }

    final movedFrom = _moved.entries.where((e) => e.value == n).map((e) => e.key).firstOrNull;
    final kind = _missing.containsKey(n) && _song(n) == null ? _Kind.missing : _kindOf(movedFrom ?? n);
    final s = _song(n);
    final now = _current['${movedFrom ?? n}'] as Map?;
    final nowLyrics = ((now?['lyrics'] as Map?) ?? const {}).cast<String, dynamic>();
    return ListView(padding: const EdgeInsets.all(20), children: [
      Text('NO. $n · ${_kindLabel[kind]!.toUpperCase()}', style: t.textTheme.labelSmall?.copyWith(color: BethelTokens.of(context).brassText, letterSpacing: 1.2)),
      const SizedBox(height: 4),
      Row(children: [
        Expanded(child: Text(s?.title ?? _missing[n] ?? '', style: t.textTheme.headlineSmall)),
        if (s != null)
          OutlinedButton.icon(
              onPressed: () async {
                await _edit(s);
                refresh?.call();
              },
              icon: const Icon(Icons.edit_outlined, size: 18), label: const Text('Edit')),
      ]),
      if (kind == _Kind.check || movedFrom != null) ...[
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: BethelTokens.of(context).brassText.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(12)),
          child: Text(
            movedFrom != null
                ? 'Moved to number $n. Number $movedFrom keeps “${_was[movedFrom]}”, so favourites stay on it.'
                : 'Number $n is “${_was[n]}” in the app. If this is a different song, move it to a new number so members’ favourites stay on the old one.',
            style: t.textTheme.bodyMedium,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          ChoiceChip(label: Text('Keep at ${movedFrom ?? n}'), selected: movedFrom == null, showCheckmark: false, onSelected: (_) {
            if (movedFrom != null) {
              _unmove(movedFrom);
              refresh?.call();
            }
          }),
          ChoiceChip(label: const Text('Move to a new number'), selected: movedFrom != null, showCheckmark: false, onSelected: (_) {
            if (movedFrom == null) {
              _move(n);
              refresh?.call();
            }
          }),
        ]),
      ],
      if (kind == _Kind.changed || (kind == _Kind.check && movedFrom == null))
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: !_skip.contains(n),
          onChanged: (v) => update(() => v == true ? _skip.remove(n) : _skip.add(n)),
          title: const Text('Use the new words and details'),
          subtitle: const Text('Favourites, picture and chords stay either way.'),
        ),
      if (kind == _Kind.missing && widget.replace)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _keep.contains(n),
          onChanged: (v) => update(() => v ? _keep.add(n) : _keep.remove(n)),
          title: const Text('Keep this song'),
          subtitle: const Text('Otherwise it is removed with the replace.'),
        ),
      const SizedBox(height: 12),
      if (now != null && s != null && movedFrom == null)
        LayoutBuilder(builder: (context, box) {
          final a = _Words(label: 'IN THE APP NOW', title: '${now['title'] ?? ''}', words: _wordsOf(nowLyrics['English'], nowLyrics['Telugu']), other: _wordsOf(s.en, s.te), old: true);
          final b = _Words(label: 'FROM THE FILE', title: s.title, words: _wordsOf(s.en, s.te), other: _wordsOf(nowLyrics['English'], nowLyrics['Telugu']));
          return box.maxWidth >= 560
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 16), Expanded(child: b)])
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, const SizedBox(height: 16), b]);
        })
      else if (s != null)
        _Words(label: 'FROM THE FILE', title: s.title, words: _wordsOf(s.en, s.te), other: null)
      else if (now != null)
        _Words(label: 'IN THE APP NOW', title: '${now['title'] ?? ''}', words: _wordsOf(nowLyrics['English'], nowLyrics['Telugu']), other: null),
    ]);
  }

  static String _wordsOf(Object? en, Object? te) => [if ('${en ?? ''}'.isNotEmpty) '$en', if ('${te ?? ''}'.isNotEmpty) '$te'].join('\n\n');

  Widget _publishBar(BuildContext context) {
    final t = Theme.of(context);
    final count = _changeCount;
    final label = _isNew
        ? 'Make ${widget.newTitle} with ${_songs.length} songs'
        : widget.replace
            ? 'Replace the book'
            : 'Publish $count changes';
    final note = Text(
      widget.replace
          ? '${_songs.length} songs from the file. A backup of today’s book is saved first.'
          : 'Members see the changes the next time Songs refreshes, on iPhone and Android.',
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onPrimary),
    );
    final button = FilledButton(
      style: FilledButton.styleFrom(backgroundColor: BethelTokens.of(context).brassText, foregroundColor: t.colorScheme.onPrimary),
      onPressed: _busy || (count == 0 && !widget.replace) ? null : _publish,
      child: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        color: t.colorScheme.primary,
        child: LayoutBuilder(
          builder: (context, box) => box.maxWidth >= 640
              ? Row(children: [Expanded(child: note), const SizedBox(width: 12), button])
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [note, const SizedBox(height: 8), button]),
        ),
      ),
    );
  }

  Widget _doneView(BuildContext context) {
    final t = Theme.of(context);
    final d = _done!;
    Widget stat(Object n, String label) => Expanded(
          child: AdminCard(padding: const EdgeInsets.all(14), children: [
            Text('$n', style: t.textTheme.headlineSmall),
            Text(label, style: t.textTheme.bodySmall),
          ]),
        );
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Published')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(padding: const EdgeInsets.all(24), children: [
            Icon(Icons.check_circle_rounded, size: 56, color: t.colorScheme.primary),
            const SizedBox(height: 12),
            Text('$_bookTitle is ${_isNew ? 'ready' : 'updated'}', style: t.textTheme.headlineSmall),
            const SizedBox(height: 6),
            Text('Members get the songs the next time Songs refreshes, on iPhone and Android. No app update needed. Favourites, pictures and chords were kept.',
                style: t.textTheme.bodyMedium),
            const SizedBox(height: 18),
            Row(children: [
              stat(d['added'] ?? 0, 'songs added'),
              const SizedBox(width: 10),
              stat(d['changed'] ?? 0, 'songs updated'),
              if ((d['removed'] ?? 0) != 0) ...[const SizedBox(width: 10), stat(d['removed'], 'songs removed')],
              const SizedBox(width: 10),
              stat(d['total'] ?? 0, 'songs in the book'),
            ]),
            const SizedBox(height: 20),
            FilledButton(onPressed: _busy ? null : () => Navigator.pop(context, true), child: const Text('Back to the book')),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: _busy ? null : _undo, child: const Text('Undo this update')),
            const AdminHint('This update is saved in History.'),
          ]),
        ),
      ),
    );
  }
}

/// One side of the comparison: lines the other side doesn't have are marked.
class _Words extends StatelessWidget {
  const _Words({required this.label, required this.title, required this.words, required this.other, this.old = false});
  final String label;
  final String title;
  final String words;
  final String? other;
  final bool old;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final others = other == null ? null : {for (final l in other!.split('\n')) l.trim()};
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(label, style: t.textTheme.labelSmall?.copyWith(letterSpacing: 1, fontWeight: FontWeight.w700, color: t.colorScheme.onSurfaceVariant)),
      const SizedBox(height: 6),
      Text(title, style: t.textTheme.titleSmall),
      const SizedBox(height: 6),
      for (final line in words.split('\n'))
        Container(
          margin: const EdgeInsets.only(bottom: 2),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            color: others == null || line.trim().isEmpty || others.contains(line.trim())
                ? null
                : (old ? tk.error.withValues(alpha: 0.10) : t.colorScheme.primary.withValues(alpha: 0.10)),
          ),
          child: Text(line, style: t.textTheme.bodyMedium?.copyWith(height: 1.5)),
        ),
    ]);
  }
}

/// Fix one song before publishing.
class _SongFileEditScreen extends StatefulWidget {
  const _SongFileEditScreen({required this.song});
  final FileSong song;

  @override
  State<_SongFileEditScreen> createState() => _SongFileEditScreenState();
}

class _SongFileEditScreenState extends State<_SongFileEditScreen> {
  late final _t = TextEditingController(text: widget.song.t);
  late final _tt = TextEditingController(text: widget.song.tt);
  late final _r = TextEditingController(text: widget.song.r);
  late final _rt = TextEditingController(text: widget.song.rt);
  late final _a = TextEditingController(text: widget.song.a);
  late final _en = TextEditingController(text: widget.song.en);
  late final _te = TextEditingController(text: widget.song.te);

  @override
  void dispose() {
    for (final c in [_t, _tt, _r, _rt, _a, _en, _te]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    if (_t.text.trim().isEmpty && _tt.text.trim().isEmpty) return showToast(context, 'The song needs a title.');
    final s = widget.song
      ..t = _t.text.trim()
      ..tt = _tt.text.trim()
      ..r = _r.text.trim()
      ..rt = _rt.text.trim()
      ..a = _a.text.trim()
      ..en = _en.text.trim()
      ..te = _te.text.trim();
    if (s.t.isEmpty) s.t = s.tt;
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: BethelAppBar(title: Text('Edit song ${widget.song.n}'), actions: [
          TextButton(onPressed: _save, child: const Text('Save')),
        ]),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
              AdminField(label: 'Title', controller: _t, capitalization: TextCapitalization.words),
              AdminField(label: 'Telugu title', controller: _tt),
              AdminField(label: 'Bible reference', controller: _r),
              AdminField(label: 'Telugu reference', controller: _rt),
              AdminField(label: 'Author', controller: _a, capitalization: TextCapitalization.words),
              AdminField(label: 'English words', controller: _en, maxLines: 14, help: 'Leave a blank line between verses.'),
              AdminField(label: 'Telugu words', controller: _te, maxLines: 14),
              AdminSaveButton(label: 'Save song', busy: false, onPressed: _save),
            ]),
          ),
        ),
      );
}
