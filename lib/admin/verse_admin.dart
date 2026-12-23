import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/clock.dart';
import '../app/theme.dart';
import '../bible/bible_text.dart';
import '../bible/books.dart';
import '../bible/verse_counts.dart';
import '../data/daily_verses.dart';
import '../widgets/common.dart';
import 'admin_store.dart';
import 'uploads_admin.dart' show UploadsScreen;
import 'admin_ui.dart';
import 'pick_files_stub.dart' if (dart.library.js_interop) 'pick_files_web.dart';
import '../widgets/bethel_app_bar.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// `verses/day-YYYY-MM-DD`: the same document that counts the day's likes. Picking a verse
/// sets its `date` and `reference`; the app fills in the English and Telugu text from the
/// Bibles it carries.
String verseDocId(DateTime d) => 'day-${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Church admin › Verse of the day (wireframe 12h): the next two weeks, and a picker.
class VerseAdminScreen extends StatefulWidget {
  const VerseAdminScreen({super.key});

  @override
  State<VerseAdminScreen> createState() => _VerseAdminScreenState();
}

class _VerseAdminScreenState extends State<VerseAdminScreen> {
  late final DateTime _today = DateTime(appNow().year, appNow().month, appNow().day);
  late Future<Map<String, AdminDoc>> _picked = _load();
  late Future<AdminDoc?> _meta = AppScope.read(context).repo.admin.get('verseList', 'meta');
  bool _busy = false;

  Future<void> _repick() async {
    setState(() => _busy = true);
    try {
      final v = await AppScope.read(context).repo.admin.repickVerse();
      if (!mounted) return;
      showToast(context, 'Today’s verse is now ${v['ref']}.');
      setState(() {
        _picked = _load();
      });
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _upload() async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const UploadsScreen()));
    if (saved == true && mounted) {
      setState(() {
        _meta = AppScope.read(context).repo.admin.get('verseList', 'meta');
      });
    }
  }

  Widget _listCard(BuildContext context, AdminDoc? meta, AdminDoc? today) {
    final t = Theme.of(context);
    final count = (meta?.data['count'] as num?)?.toInt() ?? 0;
    final used = count > 0 ? ((meta?.data['used'] as List?)?.length ?? 0) : 0;
    return AdminCard(padding: const EdgeInsets.all(16), children: [
      Text('The verse list', style: t.textTheme.titleMedium),
      const SizedBox(height: 4),
      Text(
        count > 0
            ? '$count verses · ${count - used} left before any repeat${meta?.str('by').isNotEmpty == true ? ' · uploaded by ${meta!.str('by')}' : ''}'
            : 'Using the starter list (${dailyVerseRefs.length} practical verses). Upload your own list any time.',
        style: t.textTheme.bodySmall,
      ),
      const SizedBox(height: 6),
      Text('Every night one verse is picked at random, with no repeats until the whole list is used. '
          'Days you set by hand, and New Year, Good Friday, Easter and Christmas, keep their own verse.',
          style: t.textTheme.bodySmall),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (kIsWeb) FilledButton.tonalIcon(onPressed: _upload, icon: const Icon(Icons.upload_file_rounded), label: const Text('Upload a new list')),
        OutlinedButton(onPressed: _busy || today?.data['picked'] == true ? null : _repick, child: const Text('Pick another for today')),
      ]),
      if (!kIsWeb) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Upload a new list in the web admin.', style: t.textTheme.bodySmall)),
    ]);
  }

  List<DateTime> get _next => [for (var i = 0; i < 14; i++) DateTime(_today.year, _today.month, _today.day + i)];

  Future<Map<String, AdminDoc>> _load() async {
    final store = AppScope.read(context).repo.admin;
    final docs = await Future.wait(_next.map((d) => store.get('verses', verseDocId(d))));
    return {for (final d in docs.whereType<AdminDoc>()) if (d.str('reference').isNotEmpty && d.date('date') != null) d.id: d};
  }

  Future<void> _open(DateTime day, AdminDoc? picked) async {
    final changed = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => VersePickScreen(day: day, current: picked?.str('reference') ?? builtInVerse(day).reference)));
    if (changed == true && mounted) {
      setState(() {
        _picked = _load();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Verse of the day')),
      body: FutureBuilder<Map<String, AdminDoc>>(
        future: _picked,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(adminError(snap.error!))));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 40), children: [
            FutureBuilder<AdminDoc?>(
              future: _meta,
              builder: (context, m) => _listCard(context, m.data, snap.data![verseDocId(_today)]),
            ),
            const SizedBox(height: 16),
            Text('The next two weeks. Tap a day to set its verse by hand.', style: t.textTheme.bodySmall),
            const SizedBox(height: 12),
            AdminCard(children: [
              for (final (i, day) in _next.indexed)
                Builder(builder: (context) {
                  final picked = snap.data![verseDocId(day)];
                  return AdminRow(
                    title: picked?.str('reference') ?? (i == 0 ? builtInVerse(day).reference ?? '' : 'Random from the list'),
                    subtitle: '${i == 0 ? 'Today' : _days[day.weekday - 1]}, ${_months[day.month - 1]} ${day.day}',
                    trailing: picked?.data['picked'] == true
                        ? const AdminBadge('Set by hand', warn: true)
                        : Text(picked != null ? 'From the list' : (i == 0 ? 'Built-in list' : 'Picked that night'), style: t.textTheme.bodySmall),
                    onTap: () => _open(day, picked),
                    last: i == 13,
                  );
                }),
            ]),
          ]);
        },
      ),
    );
  }
}

/// Book, chapter, verse (or a few verses); the text shows as it will on Home.
class VersePickScreen extends StatefulWidget {
  const VersePickScreen({super.key, required this.day, this.current});
  final DateTime day;
  final String? current;

  @override
  State<VersePickScreen> createState() => _VersePickScreenState();
}

class _VersePickScreenState extends State<VersePickScreen> {
  late final BibleRef? _start = parseBibleRef(widget.current);
  late int _book = _start?.book ?? 18; // Psalms
  late int _chapter = _start?.chapter ?? 23;
  late int _from = _start?.from ?? 1;
  late int _to = _start?.to ?? 1;
  bool _busy = false;

  int get _verses => bibleVerseCounts[_book][_chapter - 1];
  String get _ref => bibleRef(_book, _chapter, verses: [for (var v = _from; v <= _to; v++) v]);

  Future<(String?, String?)> _text() async {
    final r = BibleRef(_book, _chapter, _from, _to);
    return (await biblePassage(BibleVersion.kjv, r), await biblePassage(BibleVersion.te, r));
  }

  Future<void> _save({bool clear = false}) async {
    setState(() => _busy = true);
    final day = widget.day;
    final label = '${_months[day.month - 1]} ${day.day}';
    try {
      await AppScope.read(context).repo.admin.save(
        'verses',
        verseDocId(day),
        clear ? {'date': null, 'reference': null, 'picked': false} : {'date': DateTime(day.year, day.month, day.day), 'reference': _ref, 'text': null, 'picked': true},
        summary: clear ? 'Verse for $label back to the built-in list' : 'Verse for $label: $_ref',
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final day = widget.day;
    return Scaffold(
      appBar: BethelAppBar(title: Text('${_days[day.weekday - 1]}, ${_months[day.month - 1]} ${day.day}')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
        const AdminLabel('Book'),
        DropdownButtonFormField<int>(
          initialValue: _book,
          isExpanded: true,
          items: [for (final b in bibleBooks) DropdownMenuItem(value: b.index, child: Text(b.name))],
          onChanged: (v) => setState(() {
            _book = v ?? _book;
            _chapter = 1;
            _from = _to = 1;
          }),
        ),
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const AdminLabel('Chapter'),
              DropdownButtonFormField<int>(
                key: ValueKey('ch-$_book'),
                initialValue: _chapter,
                isExpanded: true,
                items: [for (var c = 1; c <= bibleBooks[_book].chapters; c++) DropdownMenuItem(value: c, child: Text('$c'))],
                onChanged: (v) => setState(() {
                  _chapter = v ?? _chapter;
                  _from = _to = 1;
                }),
              ),
            ]),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const AdminLabel('Verse'),
              DropdownButtonFormField<int>(
                key: ValueKey('v-$_book-$_chapter'),
                initialValue: _from,
                isExpanded: true,
                items: [for (var v = 1; v <= _verses; v++) DropdownMenuItem(value: v, child: Text('$v'))],
                onChanged: (v) => setState(() {
                  _from = v ?? _from;
                  if (_to < _from) _to = _from;
                }),
              ),
            ]),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const AdminLabel('To'),
              DropdownButtonFormField<int>(
                key: ValueKey('to-$_book-$_chapter-$_from'),
                initialValue: _to,
                isExpanded: true,
                items: [for (var v = _from; v <= _verses && v <= _from + 5; v++) DropdownMenuItem(value: v, child: Text('$v'))],
                onChanged: (v) => setState(() => _to = v ?? _to),
              ),
            ]),
          ),
        ]),
        const SizedBox(height: 20),
        FutureBuilder<(String?, String?)>(
          key: ValueKey(_ref),
          future: _text(),
          builder: (context, snap) => AdminCard(padding: const EdgeInsets.all(16), children: [
            Text(snap.data?.$1 == null ? '…' : '“${snap.data!.$1}”', style: t.textTheme.titleMedium?.copyWith(height: 1.45)),
            if (snap.data?.$2 != null) ...[
              const SizedBox(height: 10),
              Text(snap.data!.$2!, style: const TextStyle(fontFamilyFallback: ['NotoSansTelugu'], height: 1.6)),
            ],
            const SizedBox(height: 8),
            Text('$_ref · KJV and Telugu', style: t.textTheme.bodySmall),
          ]),
        ),
        AdminSaveButton(label: 'Use for ${_months[day.month - 1]} ${day.day}', busy: _busy, onPressed: _save),
        if (widget.current != null)
          TextButton(onPressed: _busy ? null : () => _save(clear: true), child: const Text('Use the built-in verse instead')),
      ]),
    );
  }
}


/// Verse of the day › Upload a new list (web admin, wireframe N): a Word, PDF or text file with
/// one reference per line. Every reference is checked against the Bible in the app, and its
/// KJV words are filled in, before anything is saved.
class VerseListUploadScreen extends StatefulWidget {
  const VerseListUploadScreen({super.key});

  @override
  State<VerseListUploadScreen> createState() => _VerseListUploadScreenState();
}

/// One line of the file, checked.
typedef CheckedVerse = ({String line, String? ref, String? text, String? problem});

/// Finds a Bible reference in a line ("12. Psalm 31:24 – Be strong…" → Psalm 31:24).
BibleRef? findBibleRef(String line) {
  final clean = line.replaceFirst(RegExp(r'^\s*(\d+[.)]\s+|[-•*]\s*)'), '');
  final direct = parseBibleRef(clean);
  if (direct != null) return direct;
  for (final m in RegExp(r'((?:[1-3]\s*)?[A-Za-z][A-Za-z .]*?)\s*(\d+)\s*:\s*(\d+)(?:\s*[-–—]\s*(\d+))?').allMatches(clean)) {
    // Drop leading words until the book name is found ("Today Psalm 31:24" → "Psalm 31:24").
    final words = m.group(0)!.trim().split(RegExp(r'\s+'));
    for (var i = 0; i < words.length - 1; i++) {
      final r = parseBibleRef(words.sublist(i).join(' '));
      if (r != null) return r;
    }
  }
  return null;
}

/// "Psalm 31:24", "Proverbs 3:5–6": the way the church writes references.
String verseRefLabel(BibleRef r) =>
    bibleRef(r.book, r.chapter, verses: [for (var v = r.from; v <= r.to; v++) v]).replaceFirst(RegExp(r'^Psalms '), 'Psalm ');

/// Checks every line: a reference that exists gets its KJV words; one that doesn't says why.
Future<List<CheckedVerse>> checkVerseLines(List<String> lines) async {
  final out = <CheckedVerse>[];
  for (final line in lines) {
    final r = findBibleRef(line);
    if (r == null) {
      // Headings and notes without a reference are skipped quietly; a line that looks like one is reported.
      if (RegExp(r'\d+\s*:\s*\d+').hasMatch(line)) {
        final book = RegExp(r'^\s*(?:\d+[.)]\s+)?((?:[1-3]\s*)?[A-Za-z]+)').firstMatch(line)?.group(1) ?? 'the book';
        out.add((line: line, ref: null, text: null, problem: 'There’s no book called “$book”. Check the spelling.'));
      }
      continue;
    }
    final text = await biblePassage(BibleVersion.kjv, r);
    if (text == null) {
      final verses = bibleVerseCounts[r.book][r.chapter - 1];
      out.add((line: line, ref: null, text: null, problem: '${bibleBooks[r.book].name} ${r.chapter} has $verses verses.'));
      continue;
    }
    out.add((line: line, ref: verseRefLabel(r), text: text, problem: null));
  }
  return out;
}

class _VerseListUploadScreenState extends State<VerseListUploadScreen> {
  final _files = <(String, List<int>)>[];
  List<CheckedVerse>? _checked;
  bool _replace = true;
  bool _busy = false;

  Future<void> _pick() async {
    final picked = await pickSongFiles();
    if (picked == null || !mounted) return;
    setState(() {
      _files
        ..clear()
        ..addAll(picked);
      _checked = null;
    });
  }

  Future<void> _paste() async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Paste verses'),
        content: SizedBox(width: 520, child: TextField(controller: c, maxLines: 14, decoration: const InputDecoration(hintText: 'Psalm 31:24\nIsaiah 41:10\nPhilippians 4:13'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Use these')),
        ],
      ),
    );
    final text = c.text;
    c.dispose();
    if (ok == true && text.trim().isNotEmpty && mounted) {
      setState(() {
        _files
          ..clear()
          ..add(('Pasted verses.txt', utf8.encode(text)));
        _checked = null;
      });
    }
  }

  Future<void> _check() async {
    if (_files.isEmpty) return showToast(context, 'Add a file first.');
    setState(() => _busy = true);
    try {
      final plain = _files.every((f) => f.$1.toLowerCase().endsWith('.txt'));
      final lines = plain
          ? [for (final f in _files) ...utf8.decode(f.$2, allowMalformed: true).split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty)]
          : await AppScope.read(context).repo.admin.readVerseFile(_files);
      final checked = await checkVerseLines(lines);
      if (mounted) setState(() => _checked = checked);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<CheckedVerse> get _good {
    final seen = <String>{};
    return [for (final c in _checked ?? const <CheckedVerse>[]) if (c.ref != null && seen.add(c.ref!)) c];
  }

  Future<void> _save() async {
    final good = _good;
    if (good.isEmpty) return;
    setState(() => _busy = true);
    try {
      final r = await AppScope.read(context).repo.admin.saveVerseList([for (final c in good) {'ref': c.ref!, 'text': c.text!}], replace: _replace);
      adminChanged();
      if (!mounted) return;
      showToast(context, _replace ? 'The list now has ${r['count']} verses.' : 'Added ${r['added']} verses (${r['count']} in all).');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final checked = _checked;
    final good = _good;
    final repeats = checked == null ? 0 : checked.where((c) => c.ref != null).length - good.length;
    final problems = checked == null ? const <CheckedVerse>[] : checked.where((c) => c.problem != null).toList();
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Upload a verse list')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 40), children: [
            Text('Word, PDF or text. One reference per line, like “Psalm 31:24”. Other words on the line are fine. '
                'The KJV and Telugu words come from the Bible in the app.', style: t.textTheme.bodySmall),
            const SizedBox(height: 12),
            AdminCard(padding: const EdgeInsets.all(16), children: [
              for (final f in _files) AdminRow(icon: Icons.description_outlined, title: f.$1, subtitle: '${(f.$2.length / 1024).ceil()} KB', last: true),
              Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton.tonalIcon(onPressed: _pick, icon: const Icon(Icons.attach_file_rounded), label: Text(_files.isEmpty ? 'Choose file' : 'Choose another file')),
                OutlinedButton(onPressed: _paste, child: const Text('Paste verses')),
              ]),
            ]),
            if (checked == null) AdminSaveButton(label: 'Check the verses', busy: _busy, onPressed: _check),
            if (checked != null) ...[
              const AdminLabel('What we found'),
              AdminCard(padding: const EdgeInsets.all(16), children: [
                _Result(ok: true, text: '${good.length} verses found, with their words'),
                if (repeats > 0) _Result(ok: true, text: '$repeats repeats left out'),
                if (problems.isEmpty) const _Result(ok: true, text: 'Every reference was found'),
                for (final p in problems.take(30)) _Result(ok: false, text: '“${p.line}”: ${p.problem}'),
                if (problems.length > 30) _Result(ok: false, text: 'and ${problems.length - 30} more not found'),
              ]),
              const SizedBox(height: 8),
              AdminChoice<bool>(
                label: 'The list',
                options: const {true: 'Replace the current list', false: 'Add to the current list'},
                value: _replace,
                onChanged: (v) => setState(() => _replace = v),
              ),
              AdminHint(_replace ? 'A new round starts: no verse repeats until all of these are used.' : 'Verses the list already has are left out.'),
              AdminSaveButton(label: 'Use these ${good.length} verses', busy: _busy, onPressed: good.isEmpty ? () {} : _save),
            ],
          ]),
        ),
      ),
    );
  }
}

class _Result extends StatelessWidget {
  const _Result({required this.ok, required this.text});
  final bool ok;
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(ok ? Icons.check_circle_rounded : Icons.error_outline_rounded, size: 20, color: ok ? t.colorScheme.primary : BethelTokens.of(context).error),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: t.textTheme.bodyMedium)),
      ]),
    );
  }
}
