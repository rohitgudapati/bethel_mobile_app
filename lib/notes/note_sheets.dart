import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/theme.dart';
import '../bible/bible_text.dart';
import '../bible/books.dart';
import '../screens/bible_reader_screen.dart';
import '../widgets/bethel_ui.dart';
import 'note.dart';
import '../app/log.dart';

/// What the person chose in the verse sheet.
enum VerseChoice { insert, open }

/// Tapping a reference in a note (N3): the verse in English or Telugu, "Insert verse into note"
/// and "Open … in the Bible". Returns the text to insert (with its reference), or null.
Future<String?> showVerseSheet(BuildContext context, BibleRef ref) async {
  String? insert;
  await showBethelSheet<void>(context, builder: (_) => _VerseSheet(ref: ref, onInsert: (t) => insert = t));
  return insert;
}

class _VerseSheet extends StatefulWidget {
  const _VerseSheet({required this.ref, required this.onInsert});
  final BibleRef ref;
  final void Function(String text) onInsert;

  @override
  State<_VerseSheet> createState() => _VerseSheetState();
}

class _VerseSheetState extends State<_VerseSheet> {
  bool _telugu = false;
  String? _en, _te;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load(BibleVersion.kjv);
  }

  Future<void> _load(BibleVersion v) async {
    try {
      final verses = await BibleText.chapter(v, widget.ref.book, widget.ref.chapter);
      final to = widget.ref.to.clamp(widget.ref.from, verses.length);
      final text = [for (var i = widget.ref.from; i <= to; i++) verses[i - 1]].join(' ');
      if (!mounted) return;
      setState(() => v == BibleVersion.kjv ? _en = text : _te = text);
    } catch (err, st) {
      logQuietly('note_sheets:49', err, st);
      if (mounted) setState(() => _failed = true);
    }
  }

  String get _ref {
    final r = widget.ref;
    return bibleRef(r.book, r.chapter, verses: [for (var i = r.from; i <= r.to; i++) i], telugu: _telugu);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final text = _telugu ? _te : _en;
    final r = widget.ref;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('$_ref · ${_telugu ? 'Telugu' : 'KJV'}', style: t.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700, color: BethelColors.brown)),
      const SizedBox(height: 10),
      if (_failed)
        Text('That verse couldn’t be found.', style: t.textTheme.bodyMedium)
      else if (text == null)
        const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
      else
        Text('“$text”',
            style: TextStyle(fontFamily: _telugu ? BethelFonts.telugu : BethelFonts.display, fontSize: 21, height: 1.45, color: t.colorScheme.onSurface)),
      const SizedBox(height: 12),
      Row(children: [
        ChoiceChip(label: const Text('English'), selected: !_telugu, showCheckmark: false, onSelected: (_) => setState(() => _telugu = false)),
        const SizedBox(width: 8),
        ChoiceChip(
          label: const Text('తెలుగు'),
          selected: _telugu,
          showCheckmark: false,
          onSelected: (_) {
            setState(() => _telugu = true);
            if (_te == null) _load(BibleVersion.te);
          },
        ),
      ]),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: text == null
            ? null
            : () {
                widget.onInsert('“$text” ($_ref)');
                Navigator.pop(context);
              },
        child: const Text('Insert verse into note'),
      ),
      const SizedBox(height: 10),
      OutlinedButton(
        onPressed: () {
          AppScope.read(context).openBible(r.book, r.chapter);
          Navigator.pop(context);
          Navigator.push(context, MaterialPageRoute(builder: (_) => const BibleReaderScreen()));
        },
        child: Text('Open ${bibleBooks[r.book].name} ${r.chapter} in the Bible'),
      ),
      const SizedBox(height: 8),
      Text('Typing a reference like “John 3:16” turns it into a link',
          textAlign: TextAlign.center, style: t.textTheme.bodySmall),
    ]);
  }
}

/// "Put in a group" (N4): the groups, "No group" and "New group…". Returns the chosen group's id,
/// '' for no group, or null if closed.
Future<String?> showGroupSheet(BuildContext context, {String? current}) =>
    showBethelSheet<String>(context, builder: (_) => _GroupSheet(current: current));

class _GroupSheet extends StatelessWidget {
  const _GroupSheet({this.current});
  final String? current;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final t = Theme.of(context);
    Widget option(String? id, String name, {String? sub}) {
      final selected = (current ?? '') == (id ?? '');
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(id == null ? Icons.do_not_disturb_alt_rounded : Icons.folder_outlined, color: BethelColors.brass),
        title: Text(name),
        subtitle: sub == null ? null : Text(sub),
        trailing: Icon(selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
            color: selected ? BethelColors.forest : t.colorScheme.outline),
        onTap: () => Navigator.pop(context, id ?? ''),
      );
    }

    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Put in a group', style: t.textTheme.headlineSmall),
      const SizedBox(height: 8),
      for (final g in state.noteGroups) option(g.id, g.name, sub: _count(state, g)),
      option(null, 'No group'),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        icon: const Icon(Icons.add_rounded),
        label: const Text('New group…'),
        onPressed: () async {
          final name = await askGroupName(context);
          if (name == null || !context.mounted) return;
          final g = AppScope.read(context).addNoteGroup(name);
          if (context.mounted) Navigator.pop(context, g.id);
        },
      ),
      const SizedBox(height: 8),
      Text('Inside a group, notes are listed in date order, so a retreat reads Day 1, Day 2, Day 3.', style: t.textTheme.bodySmall),
    ]);
  }

  static String _count(AppState s, NoteGroup g) {
    final n = s.notes.where((x) => x.groupId == g.id).length;
    return n == 1 ? '1 note' : '$n notes';
  }
}

/// Asks for a group name (new or renamed). Null if cancelled or empty.
Future<String?> askGroupName(BuildContext context, {String initial = ''}) async {
  final ctrl = TextEditingController(text: initial);
  final name = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(initial.isEmpty ? 'New group' : 'Rename group'),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(hintText: 'e.g. Youth Retreat 2026'),
        onSubmitted: (v) => Navigator.pop(ctx, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: Text(initial.isEmpty ? 'Create' : 'Save')),
      ],
    ),
  );
  ctrl.dispose();
  final v = name?.trim() ?? '';
  return v.isEmpty ? null : v;
}
