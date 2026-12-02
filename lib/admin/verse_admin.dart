import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/clock.dart';
import '../bible/bible_text.dart';
import '../bible/books.dart';
import '../bible/verse_counts.dart';
import '../data/daily_verses.dart';
import '../widgets/common.dart';
import 'admin_store.dart';
import 'admin_ui.dart';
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
            Text('Days you don’t pick use the built-in list of verses.', style: t.textTheme.bodySmall),
            const SizedBox(height: 12),
            AdminCard(children: [
              for (final (i, day) in _next.indexed)
                Builder(builder: (context) {
                  final picked = snap.data![verseDocId(day)];
                  return AdminRow(
                    title: picked?.str('reference') ?? builtInVerse(day).reference ?? '',
                    subtitle: '${i == 0 ? 'Today' : _days[day.weekday - 1]}, ${_months[day.month - 1]} ${day.day}',
                    trailing: picked != null ? const AdminBadge('You picked', warn: true) : Text('From the list', style: t.textTheme.bodySmall),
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
