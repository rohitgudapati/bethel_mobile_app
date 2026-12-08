import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/theme.dart';
import '../bible/bible_text.dart';
import '../bible/books.dart';
import '../notes/note.dart';
import '../notes/note_sheets.dart';
import '../notes/rich_note.dart';
import '../widgets/common.dart';
import '../widgets/bethel_app_bar.dart';
import '../widgets/sign_in_prompt.dart';

const _mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _shortDate(DateTime d) => d.year == DateTime.now().year ? '${_mon[d.month - 1]} ${d.day}' : '${_mon[d.month - 1]} ${d.day}, ${d.year}';

/// Notes from sermons and Bible reading, filterable by speaker, date and passage.
class NotesScreen extends StatefulWidget {
  const NotesScreen({super.key});

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  NoteFilter _filter = const NoteFilter();

  /// Groups first (a retreat's Day 1, Day 2…) or every note by date. Null: groups when there are any.
  bool? _byGroup;

  /// Groups shown open.
  final Set<String> _open = {};
  bool _searching = false;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _openFilters() async {
    final f = await showModalBottomSheet<NoteFilter>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _FilterSheet(initial: _filter),
    );
    if (f != null) setState(() => _filter = f.copyWith(query: _filter.query));
  }

  void _edit([Note? note, String? groupId]) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => NoteEditScreen(note: note, groupId: groupId)));

  Future<void> _newGroup() async {
    final name = await askGroupName(context);
    if (name == null || !mounted) return;
    final g = AppScope.read(context).addNoteGroup(name);
    setState(() {
      _byGroup = true;
      _open.add(g.id);
    });
  }

  Future<void> _groupMenu(NoteGroup g) async {
    final state = AppScope.read(context);
    final choice = await showBethelSheet<String>(
      context,
      builder: (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(g.name, style: Theme.of(ctx).textTheme.headlineSmall),
        const SizedBox(height: 8),
        ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.add_rounded), title: const Text('New note in this group'), onTap: () => Navigator.pop(ctx, 'new')),
        ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.edit_outlined), title: const Text('Rename group'), onTap: () => Navigator.pop(ctx, 'rename')),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.folder_off_outlined, color: BethelTokens.of(ctx).error),
          title: Text('Remove group', style: TextStyle(color: BethelTokens.of(ctx).error)),
          subtitle: const Text('Its notes stay, outside any group'),
          onTap: () => Navigator.pop(ctx, 'remove'),
        ),
      ]),
    );
    if (!mounted) return;
    switch (choice) {
      case 'new':
        _edit(null, g.id);
      case 'rename':
        final name = await askGroupName(context, initial: g.name);
        if (name != null) state.renameNoteGroup(g.id, name);
      case 'remove':
        state.deleteNoteGroup(g.id);
    }
  }

  String _dateLabel(NoteFilter f) {
    if (f.from == null) return 'Date';
    final from = f.from!, to = f.to ?? DateTime.now();
    return '${_shortDate(from)} – ${_shortDate(to)}';
  }

  @override
  Widget build(BuildContext context) {
    if (AppScope.of(context).guest) return const MembersOnly(title: 'Sign in to keep notes', icon: Icons.edit_note_rounded);
    final state = AppScope.of(context);
    final t = Theme.of(context);
    final all = [...state.notes]..sort((a, b) => b.date.compareTo(a.date) != 0 ? b.date.compareTo(a.date) : b.updated.compareTo(a.updated));
    final shown = all.where(_filter.matches).toList();
    final filtered = !_filter.isEmpty;
    // Groups view: only with groups, and not while searching or filtering.
    final byGroup = (_byGroup ?? state.noteGroups.isNotEmpty) && state.noteGroups.isNotEmpty && !filtered;
    final summary = [
      if (_filter.speaker != null) 'from ${_filter.speaker}',
      if (_filter.from != null) _dateLabel(_filter),
      if (_filter.book != null) 'in ${_filter.book}',
    ].join(' · ');
    return Scaffold(
      appBar: BethelAppBar(
        title: _searching
            ? TextField(
                controller: _search,
                autofocus: true,
                decoration: const InputDecoration(hintText: 'Search notes', filled: false, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none),
                onChanged: (v) => setState(() => _filter = _filter.copyWith(query: v)),
              )
            : const Text('Notes'),
        actions: [
          IconButton(
            tooltip: _searching ? 'Close search' : 'Search notes',
            icon: Icon(_searching ? Icons.close_rounded : Icons.search_rounded),
            onPressed: () => setState(() {
              _searching = !_searching;
              if (!_searching) {
                _search.clear();
                _filter = _filter.copyWith(query: '');
              }
            }),
          ),
        ],
      ),
      floatingActionButton: Row(mainAxisSize: MainAxisSize.min, children: [
        FloatingActionButton.extended(
          heroTag: 'new-group',
          onPressed: _newGroup,
          elevation: 1,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: BethelTokens.of(context).hairline)),
          backgroundColor: t.colorScheme.surface,
          foregroundColor: BethelColors.forest,
          icon: const Icon(Icons.create_new_folder_outlined),
          label: const Text('New group'),
        ),
        const SizedBox(width: 10),
        FloatingActionButton.extended(
        heroTag: 'new-note',
        onPressed: () => _edit(),
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        backgroundColor: t.filledButtonTheme.style?.backgroundColor?.resolve({}),
        foregroundColor: t.filledButtonTheme.style?.foregroundColor?.resolve({}),
        icon: const Icon(Icons.add_rounded),
        label: const Text('New note'),
      ),
      ]),
      body: Column(children: [
        if (all.isNotEmpty)
          SizedBox(
            height: 52,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(20, 4, 20, 8), children: [
              if (state.noteGroups.isNotEmpty) ...[
                ChoiceChip(
                  key: const ValueKey('view-groups'),
                  label: const Text('Groups'),
                  selected: byGroup,
                  showCheckmark: false,
                  onSelected: (_) => setState(() {
                    _byGroup = true;
                    _filter = NoteFilter(query: _filter.query);
                  }),
                ),
                const SizedBox(width: 8),
              ],
              ChoiceChip(
                label: Text(state.noteGroups.isEmpty ? 'All' : 'All notes'),
                selected: !byGroup && _filter.speaker == null && _filter.from == null && _filter.book == null,
                showCheckmark: false,
                onSelected: (_) => setState(() {
                  _byGroup = false;
                  _filter = NoteFilter(query: _filter.query);
                }),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                avatar: const Icon(Icons.person_outline_rounded, size: 16),
                label: Text(_filter.speaker ?? 'Speaker'),
                selected: _filter.speaker != null,
                showCheckmark: false,
                onSelected: (_) => _openFilters(),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                avatar: const Icon(Icons.calendar_today_outlined, size: 16),
                label: Text(_dateLabel(_filter)),
                selected: _filter.from != null,
                showCheckmark: false,
                onSelected: (_) => _openFilters(),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                avatar: const Icon(Icons.menu_book_outlined, size: 16),
                label: Text(_filter.book ?? 'Passage'),
                selected: _filter.book != null,
                showCheckmark: false,
                onSelected: (_) => _openFilters(),
              ),
            ]),
          ),
        if (filtered && summary.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: Row(children: [
              Expanded(child: Text('${shown.length} ${shown.length == 1 ? 'note' : 'notes'} $summary', style: t.textTheme.bodySmall)),
              TextButton(onPressed: () => setState(() => _filter = NoteFilter(query: _filter.query)), child: const Text('Clear')),
            ]),
          ),
        Expanded(
          child: all.isEmpty
              ? const BethelEmptyState(
                  icon: Icons.edit_note_rounded,
                  title: 'No notes yet',
                  message: 'Write down what you hear on Sunday or notice while reading. Add the speaker and date to find it later.',
                )
              : shown.isEmpty
                  ? BethelEmptyState(
                      icon: Icons.search_off_rounded,
                      title: 'No notes match',
                      message: 'Try another speaker, date or word',
                      action: OutlinedButton(onPressed: () => setState(() => _filter = const NoteFilter()), child: const Text('Show all notes')),
                    )
                  : byGroup
                      ? _groupsList(state, all, t)
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 96),
                          itemCount: shown.length,
                          itemBuilder: (_, i) => _NoteRow(note: shown[i], onTap: () => _edit(shown[i])),
                        ),
        ),
      ]),
    );
  }

  /// N1: each group as a card that opens to its notes in date order (Day 1, Day 2, Day 3),
  /// then the notes that aren't in a group.
  Widget _groupsList(AppState state, List<Note> all, ThemeData t) {
    final tk = BethelTokens.of(context);
    final loose = all.where((n) => state.noteGroup(n.groupId) == null).toList();
    return ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 96), children: [
      for (final g in state.noteGroups)
        Builder(builder: (context) {
          final inside = all.where((n) => n.groupId == g.id).toList()..sort((a, b) => a.date.compareTo(b.date) != 0 ? a.date.compareTo(b.date) : a.updated.compareTo(b.updated));
          final open = _open.contains(g.id);
          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(color: t.colorScheme.surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: tk.hairline)),
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              InkWell(
                key: ValueKey('group-${g.id}'),
                onTap: () => setState(() => open ? _open.remove(g.id) : _open.add(g.id)),
                onLongPress: () => _groupMenu(g),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
                  child: Row(children: [
                    const Icon(Icons.folder_outlined, color: BethelColors.brass),
                    const SizedBox(width: 12),
                    Expanded(child: Text(g.name, style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600))),
                    Text(inside.length == 1 ? '1 note' : '${inside.length} notes', style: t.textTheme.bodySmall),
                    IconButton(tooltip: 'Group options', onPressed: () => _groupMenu(g), icon: const Icon(Icons.more_horiz_rounded)),
                    Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: t.colorScheme.onSurfaceVariant),
                    const SizedBox(width: 8),
                  ]),
                ),
              ),
              if (open)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                  child: inside.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: TextButton.icon(onPressed: () => _edit(null, g.id), icon: const Icon(Icons.add_rounded), label: const Text('Write the first note')),
                        )
                      : Column(children: [for (final n in inside) _NoteRow(note: n, onTap: () => _edit(n))]),
                ),
            ]),
          );
        }),
      if (loose.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('NOT IN A GROUP', style: t.textTheme.labelSmall?.copyWith(letterSpacing: 1, fontWeight: FontWeight.w600)),
        ),
        for (final n in loose) _NoteRow(note: n, onTap: () => _edit(n)),
      ],
    ]);
  }
}

class _NoteRow extends StatelessWidget {
  const _NoteRow({required this.note, required this.onTap});
  final Note note;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final text = plainNote(note.body).trim();
    final body = note.title.trim().isEmpty ? text.split('\n').skip(1).join(' ') : text.replaceAll('\n', ' ');
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tk.hairline))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(note.speaker.isEmpty ? (note.sermonId != null ? 'Sermon' : 'My note') : note.speaker, style: t.textTheme.bodySmall)),
            Text(_shortDate(note.date), style: t.textTheme.bodySmall),
          ]),
          const SizedBox(height: 4),
          Text(note.heading, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.textTheme.titleLarge),
          if (body.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(body, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          ],
          if (note.passage.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(note.passage, style: t.textTheme.bodySmall?.copyWith(color: tk.brassText)),
          ],
        ]),
      ),
    );
  }
}

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.initial});
  final NoteFilter initial;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late NoteFilter _f = widget.initial;
  String? _range; // which quick range is on

  void _quick(String key) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    setState(() {
      if (_range == key) {
        _range = null;
        _f = _f.copyWith(clearDates: true);
        return;
      }
      _range = key;
      final from = switch (key) {
        'month' => DateTime(now.year, now.month, 1),
        'three' => DateTime(now.year, now.month - 2, 1),
        _ => DateTime(now.year, 1, 1),
      };
      _f = _f.copyWith(from: from, to: today);
    });
  }

  Future<void> _custom() async {
    final now = DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 10),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: _f.from == null ? null : DateTimeRange(start: _f.from!, end: _f.to ?? now),
    );
    if (r != null) {
      setState(() {
        _range = 'custom';
        _f = _f.copyWith(from: r.start, to: r.end);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final t = Theme.of(context);
    final speakers = state.noteSpeakers;
    final books = {
      for (final n in state.notes)
        if (parseBibleRef(n.passage) case final r?) bibleBooks[r.book].name
    }.toList();
    final count = state.notes.where(_f.matches).length;
    Widget label(String s) => Padding(padding: const EdgeInsets.only(top: 20, bottom: 8), child: Text(s, style: t.textTheme.bodySmall));
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.paddingOf(context).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Filter notes', style: t.textTheme.headlineSmall),
        label('Speaker'),
        if (speakers.isEmpty)
          Text('Add a speaker to a note to filter by it.', style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant))
        else
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final s in speakers)
              ChoiceChip(
                label: Text(s),
                selected: _f.speaker == s,
                showCheckmark: false,
                onSelected: (on) => setState(() => _f = on ? _f.copyWith(speaker: s) : _f.copyWith(clearSpeaker: true)),
              ),
          ]),
        label('Date'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (k, l) in const [('month', 'This month'), ('three', 'Last 3 months'), ('year', 'This year')])
            ChoiceChip(label: Text(l), selected: _range == k, showCheckmark: false, onSelected: (_) => _quick(k)),
          ChoiceChip(
            avatar: const Icon(Icons.date_range_rounded, size: 16),
            label: Text(_range == 'custom' && _f.from != null ? '${_shortDate(_f.from!)} – ${_shortDate(_f.to!)}' : 'Custom range'),
            selected: _range == 'custom',
            showCheckmark: false,
            onSelected: (_) => _custom(),
          ),
        ]),
        if (books.isNotEmpty) ...[
          label('Passage'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final b in books)
              ChoiceChip(
                label: Text(b),
                selected: _f.book == b,
                showCheckmark: false,
                onSelected: (on) => setState(() => _f = on ? _f.copyWith(book: b) : _f.copyWith(clearBook: true)),
              ),
          ]),
        ],
        const SizedBox(height: 24),
        FilledButton(
          onPressed: count == 0 ? null : () => Navigator.pop(context, _f),
          child: Text(count == 0 ? 'No notes match' : 'Show $count ${count == 1 ? 'note' : 'notes'}'),
        ),
      ]),
    );
  }
}

/// Write or edit a note: title, then date, speaker and passage, then the text.
class NoteEditScreen extends StatefulWidget {
  const NoteEditScreen({super.key, this.note, this.passage, this.speaker, this.date, this.title, this.groupId});
  final Note? note;

  /// A new note made inside a group.
  final String? groupId;

  /// Prefills for a new note, e.g. from selected Bible verses.
  final String? passage;
  final String? speaker;
  final DateTime? date;
  final String? title;

  @override
  State<NoteEditScreen> createState() => _NoteEditScreenState();
}

class _NoteEditScreenState extends State<NoteEditScreen> {
  late final _title = TextEditingController(text: widget.note?.title ?? widget.title ?? '');
  late final _body = NoteTextController(text: widget.note?.body ?? '');
  final _bodyFocus = FocusNode();
  late DateTime _date = widget.note?.date ?? widget.date ?? DateTime.now();
  late String _speaker = widget.note?.speaker ?? widget.speaker ?? '';
  late String _passage = widget.note?.passage ?? widget.passage ?? '';
  late String? _group = widget.note?.groupId ?? widget.groupId;
  late final String _id = widget.note?.id ?? AppState.newNoteId();

  /// Auto-save: a moment after the last key, and always when leaving the screen.
  Timer? _autosave;
  bool _dirty = false;
  bool _savedOnce = false;
  String _lastBody = '';
  late final AppState _state = AppScope.read(context);

  @override
  void initState() {
    super.initState();
    _lastBody = _body.text;
    _title.addListener(_changed);
    _body.addListener(_bodyChanged);
  }

  @override
  void dispose() {
    _autosave?.cancel();
    if (_dirty) {
      // Leaving with unsaved words (e.g. the app's back gesture): save them, no redraw here.
      final c = _current;
      if (!c.isEmpty) {
        _state.saveNote(c, quiet: true);
      } else if (_state.notes.any((n) => n.id == _id)) {
        _state.deleteNote(_id, quiet: true);
      }
      Future.microtask(_state.notesChanged); // the list behind updates once this screen is gone
    }
    _title.dispose();
    _body.dispose();
    _bodyFocus.dispose();
    super.dispose();
  }

  void _bodyChanged() {
    if (_body.text != _lastBody) {
      final before = _lastBody;
      _lastBody = _body.text;
      if (continueList(_body, before)) _lastBody = _body.text;
      _changed();
    }
    setState(() {}); // the "verse here" chip follows the cursor
  }

  void _changed() {
    _dirty = true;
    _autosave?.cancel();
    _autosave = Timer(const Duration(milliseconds: 800), () => _saveNow());
    if (_savedOnce) setState(() => _savedOnce = false);
  }

  Note get _current => Note(
        id: _id,
        title: _title.text.trim(),
        body: _body.text,
        date: _date,
        speaker: _speaker.trim(),
        passage: _passage.trim(),
        sermonId: widget.note?.sermonId,
        groupId: _group,
        updated: DateTime.now(),
      );

  /// Saves what's on screen (an empty note is removed). [quiet]: while typing, no redraw.
  void _saveNow({bool quiet = true}) {
    _autosave?.cancel();
    if (!_dirty) return;
    _dirty = false;
    final c = _current;
    if (c.isEmpty) {
      if (_state.notes.any((n) => n.id == _id)) _state.deleteNote(_id);
    } else {
      _state.saveNote(c, quiet: quiet);
    }
    if (mounted && !c.isEmpty) setState(() => _savedOnce = true);
  }

  void _done() {
    _saveNow(quiet: false);
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this note?'),
        content: const Text('It can’t be brought back.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: BethelTokens.of(ctx).error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (r == true && mounted) {
      _dirty = false;
      _autosave?.cancel();
      _state.deleteNote(_id);
      Navigator.pop(context);
      showBethelToast(context, 'Note deleted', icon: Icons.delete_outline_rounded);
    }
  }

  void _set(VoidCallback f) {
    setState(f);
    _changed();
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2000), lastDate: DateTime(DateTime.now().year + 1));
    if (d != null) _set(() => _date = d);
  }

  Future<void> _pickSpeaker() async {
    final r = await showBethelSheet<String>(context, builder: (_) => _SpeakerSheet(current: _speaker));
    if (r != null) _set(() => _speaker = r);
  }

  Future<void> _pickPassage() async {
    final r = await showBethelSheet<String>(context, builder: (_) => _PassageSheet(current: _passage));
    if (r != null) _set(() => _passage = r);
  }

  Future<void> _pickGroup() async {
    final g = await showGroupSheet(context, current: _group);
    if (g != null) _set(() => _group = g.isEmpty ? null : g);
  }

  /// The verse sheet for [ref]; "Insert" puts the verse into the note on its own line.
  Future<void> _openVerse(BibleRef ref) async {
    final text = await showVerseSheet(context, ref);
    if (text == null || !mounted) return;
    insertBlock(_body, text);
    _bodyFocus.requestFocus();
  }

  /// "Add verse": the reference at the cursor, or ask for one.
  Future<void> _addVerse() async {
    final here = _body.selection.isValid ? refAt(_body.text, _body.selection.start) : null;
    if (here != null) return _openVerse(here.ref);
    final typed = await showBethelSheet<String>(context, builder: (_) => const _PassageSheet(current: ''));
    if (typed == null || typed.isEmpty || !mounted) return;
    final ref = parseBibleRef(typed) ?? parseBibleRef('$typed:1');
    if (ref != null) await _openVerse(ref);
  }

  @override
  Widget build(BuildContext context) {
    if (AppScope.of(context).guest) return const MembersOnly(title: 'Sign in to write notes', icon: Icons.edit_note_rounded);
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final group = _state.noteGroup(_group);
    final here = _bodyFocus.hasFocus && _body.selection.isValid ? refAt(_body.text, _body.selection.start) : null;
    Widget chip(IconData icon, String label, bool set, VoidCallback onTap) => ActionChip(
          avatar: Icon(icon, size: 16, color: set ? t.colorScheme.onSurface : t.colorScheme.onSurfaceVariant),
          label: Text(label, style: TextStyle(color: set ? t.colorScheme.onSurface : t.colorScheme.onSurfaceVariant)),
          onPressed: onTap,
        );
    Widget tool(String tooltip, Widget icon, VoidCallback onTap) => IconButton(
          tooltip: tooltip,
          onPressed: () {
            onTap();
            _bodyFocus.requestFocus();
          },
          icon: icon,
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        );
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _saveNow(quiet: false);
      },
      child: Scaffold(
        appBar: BethelAppBar(
          actions: [
            if (_savedOnce || (widget.note != null && !_dirty))
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Row(children: [
                  const Icon(Icons.check_rounded, size: 16, color: BethelColors.brass),
                  const SizedBox(width: 4),
                  Text('Saved', style: t.textTheme.bodySmall),
                ]),
              ),
            if (widget.note != null) IconButton(tooltip: 'Delete note', onPressed: _delete, icon: const Icon(Icons.delete_outline_rounded)),
            TextButton(onPressed: _done, child: const Text('Done')),
            const SizedBox(width: 8),
          ],
        ),
        body: Column(children: [
          Expanded(
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: ActionChip(
                    key: const ValueKey('note-group'),
                    avatar: const Icon(Icons.folder_outlined, size: 16, color: BethelColors.brown),
                    label: Text(group?.name ?? 'Add to a group'),
                    onPressed: _pickGroup,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _title,
                  textCapitalization: TextCapitalization.sentences,
                  style: t.textTheme.headlineMedium,
                  decoration: InputDecoration(
                    hintText: 'Title',
                    hintStyle: t.textTheme.headlineMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  chip(Icons.calendar_today_outlined, longDateShort(_date), true, _pickDate),
                  chip(Icons.person_outline_rounded, _speaker.isEmpty ? 'Add speaker' : _speaker, _speaker.isNotEmpty, _pickSpeaker),
                  chip(Icons.menu_book_outlined, _passage.isEmpty ? 'Add passage' : _passage, _passage.isNotEmpty, _pickPassage),
                ]),
                const SizedBox(height: 16),
                Divider(color: tk.hairline, height: 1),
                const SizedBox(height: 16),
                TextField(
                  key: const ValueKey('note-body'),
                  controller: _body,
                  focusNode: _bodyFocus,
                  autofocus: widget.note == null && (widget.title?.isNotEmpty ?? false),
                  minLines: 10,
                  maxLines: null,
                  keyboardType: TextInputType.multiline,
                  textCapitalization: TextCapitalization.sentences,
                  style: TextStyle(fontFamily: BethelFonts.display, fontSize: BethelType.lead, height: 1.6, color: t.colorScheme.onSurface),
                  decoration: InputDecoration(
                    hintText: 'Write your note. Type a verse like John 3:16 to link it.',
                    hintStyle: TextStyle(fontFamily: BethelFonts.display, fontSize: BethelType.lead, color: t.colorScheme.onSurfaceVariant),
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ],
            ),
          ),
          // The cursor is on a verse: open it (N3).
          if (here != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: ActionChip(
                  key: const ValueKey('verse-here'),
                  avatar: const Icon(Icons.menu_book_outlined, size: 16, color: BethelColors.forest),
                  label: Text('${here.text} · Open'),
                  onPressed: () => _openVerse(here.ref),
                ),
              ),
            ),
          // Formatting (N2): bold, italic, bullets, numbers, add a verse.
          Container(
            decoration: BoxDecoration(color: t.colorScheme.surface, border: Border(top: BorderSide(color: tk.hairline))),
            padding: EdgeInsets.fromLTRB(8, 4, 8, 4 + (MediaQuery.viewInsetsOf(context).bottom > 0 ? 0 : MediaQuery.paddingOf(context).bottom)),
            child: Row(children: [
              tool('Bold', const Icon(Icons.format_bold_rounded), () => toggleWrap(_body, '**')),
              tool('Italic', const Icon(Icons.format_italic_rounded), () => toggleWrap(_body, '*')),
              tool('Bullet list', const Icon(Icons.format_list_bulleted_rounded), () => toggleList(_body, numbered: false)),
              tool('Numbered list', const Icon(Icons.format_list_numbered_rounded), () => toggleList(_body, numbered: true)),
              const Spacer(),
              FilledButton.tonalIcon(
                key: const ValueKey('add-verse'),
                style: FilledButton.styleFrom(backgroundColor: BethelColors.brassSoft, foregroundColor: const Color(0xFF2E2414), minimumSize: const Size(0, 40)),
                onPressed: _addVerse,
                icon: const Icon(Icons.menu_book_outlined, size: 18),
                label: const Text('Add verse'),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

const _wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
String longDateShort(DateTime d) => '${_wd[d.weekday - 1]}, ${_shortDate(d)}';

class _SpeakerSheet extends StatefulWidget {
  const _SpeakerSheet({required this.current});
  final String current;

  @override
  State<_SpeakerSheet> createState() => _SpeakerSheetState();
}

class _SpeakerSheetState extends State<_SpeakerSheet> {
  late final _ctrl = TextEditingController(text: widget.current);
  late final Future<List<String>> _elders =
      AppScope.read(context).repo.elders().then((l) => l.map((e) => e.name).toList()).catchError((Object _) => <String>[]);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final t = Theme.of(context);
    return FutureBuilder<List<String>>(
      future: _elders,
      builder: (context, snap) {
        final names = {...state.noteSpeakers, ...?snap.data}.toList();
        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Speaker', style: t.textTheme.headlineSmall),
          const SizedBox(height: 12),
          TileField(
            controller: _ctrl,
            label: 'Speaker name',
            hint: 'Name',
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (v) => Navigator.pop(context, v.trim()),
          ),
          if (names.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final n in names) ActionChip(label: Text(n), onPressed: () => Navigator.pop(context, n)),
            ]),
          ],
          const SizedBox(height: 16),
          Row(children: [
            if (widget.current.isNotEmpty) TextButton(onPressed: () => Navigator.pop(context, ''), child: const Text('Remove')),
            const Spacer(),
            FilledButton(onPressed: () => Navigator.pop(context, _ctrl.text.trim()), child: const Text('Done')),
          ]),
        ]);
      },
    );
  }
}

class _PassageSheet extends StatefulWidget {
  const _PassageSheet({required this.current});
  final String current;

  @override
  State<_PassageSheet> createState() => _PassageSheetState();
}

class _PassageSheetState extends State<_PassageSheet> {
  late final _ctrl = TextEditingController(text: widget.current);
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _done() {
    final v = _ctrl.text.trim();
    if (v.isEmpty) {
      Navigator.pop(context, '');
      return;
    }
    final r = parseBibleRef(v) ?? parseBibleRef('$v:1');
    if (r == null) {
      setState(() => _error = 'Try a reference like John 3:16 or Psalm 23');
      return;
    }
    final whole = parseBibleRef(v) == null; // a chapter without verses
    final b = bibleBooks[r.book].name;
    Navigator.pop(context, whole ? '$b ${r.chapter}' : '$b ${r.chapter}:${r.from}${r.to > r.from ? '–${r.to}' : ''}');
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Passage', style: t.textTheme.headlineSmall),
      const SizedBox(height: 12),
      TileField(
        controller: _ctrl,
        label: 'Bible reference',
        hint: 'John 3:16',
        autofocus: true,
        errorText: _error,
        textInputAction: TextInputAction.done,
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _done(),
      ),
      const SizedBox(height: 16),
      Row(children: [
        if (widget.current.isNotEmpty) TextButton(onPressed: () => Navigator.pop(context, ''), child: const Text('Remove')),
        const Spacer(),
        FilledButton(onPressed: _done, child: const Text('Done')),
      ]),
    ]);
  }
}
