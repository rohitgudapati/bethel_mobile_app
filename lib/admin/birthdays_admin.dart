import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/clock.dart';
import '../app/theme.dart';
import '../bible/bible_search.dart';
import '../bible/bible_text.dart';
import '../birthdays/birthday_parse.dart';
import '../birthdays/my_promises.dart' show PromiseText;
import '../data/models.dart';
import '../widgets/bethel_app_bar.dart';
import '../widgets/common.dart';
import 'admin_store.dart';
import 'admin_ui.dart';
import 'pick_files_stub.dart' if (dart.library.js_interop) 'pick_files_web.dart';
import 'upload_parse.dart' show isJsonFile, isXmlFile, isPlainFile;

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty && !p.endsWith('.')).toList();
  if (parts.isEmpty) return '?';
  return (parts.length == 1 ? parts.first[0] : '${parts.first[0]}${parts.last[0]}').toUpperCase();
}

/// The next date of a birthday from [today] (Feb 29 → Feb 28 in other years).
DateTime nextBirthday(int month, int day, DateTime today) {
  DateTime on(int y) {
    final leap = (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;
    return month == 2 && day == 29 && !leap ? DateTime(y, 2, 28) : DateTime(y, month, day);
  }

  final t = DateTime(today.year, today.month, today.day);
  final d = on(t.year);
  return d.isBefore(t) ? on(t.year + 1) : d;
}

Widget _avatar(BuildContext context, String name) => CircleAvatar(
      radius: 20,
      backgroundColor: const Color(0xFFE9D9B8),
      child: Text(_initials(name), style: Theme.of(context).textTheme.titleSmall?.copyWith(color: BethelColors.forest)),
    );

/// Church admin › Birthdays (wireframe Z6): tomorrow, this week, the next 30 days; cake
/// planned; whether the elders' promise is written. Members never see this.
class BirthdaysAdminScreen extends StatefulWidget {
  const BirthdaysAdminScreen({super.key});

  @override
  State<BirthdaysAdminScreen> createState() => _BirthdaysAdminScreenState();
}

class _BirthdaysAdminScreenState extends State<BirthdaysAdminScreen> {
  late Future<List<(AdminDoc, DateTime, bool)>> _data = _load();

  Future<List<(AdminDoc, DateTime, bool)>> _load() async {
    final admin = AppScope.read(context).repo.admin;
    final today = appNow();
    final all = await admin.list('birthdays', limit: 3000);
    final soon = [
      for (final d in all)
        if (d.data['celebrate'] != false) (d, nextBirthday(d.integer('month'), d.integer('day'), today)),
    ].where((x) => x.$2.difference(DateTime(today.year, today.month, today.day)).inDays <= 30).toList()
      ..sort((a, b) => a.$2.compareTo(b.$2));
    return Future.wait([
      for (final (d, day) in soon)
        admin.get('birthdays/${d.id}/promises', '${day.year}').then((p) => (d, day, p != null), onError: (_) => (d, day, false)),
    ]);
  }

  Future<void> _cake(AdminDoc d, DateTime when, bool on) async {
    final cake = Map<String, Object?>.from(d.data['cake'] is Map ? d.data['cake'] as Map : const {})..['${when.year}'] = on;
    await AppScope.read(context).repo.admin.save('birthdays', d.id, {'cake': cake}, summary: '${on ? 'Cake planned' : 'No cake'} for ${d.str('name')}');
    if (mounted) setState(() {
        _data = _load();
      });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final today = DateTime(appNow().year, appNow().month, appNow().day);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Birthdays')),
      body: FutureBuilder<List<(AdminDoc, DateTime, bool)>>(
        future: _data,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(adminError(snap.error!))));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final rows = snap.data!;
          List<(AdminDoc, DateTime, bool)> within(int from, int to) =>
              rows.where((r) => r.$2.difference(today).inDays >= from && r.$2.difference(today).inDays <= to).toList();
          Widget section(String label, List<(AdminDoc, DateTime, bool)> list) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                AdminEyebrow(label),
                AdminCard(children: [
                  for (final (i, (d, day, promise)) in list.indexed)
                    InkWell(
                      onTap: () async {
                        await Navigator.push(context, MaterialPageRoute(builder: (_) => WritePromiseScreen(person: d, year: day.year, when: day)));
                        if (mounted) setState(() {
        _data = _load();
      });
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(border: i == list.length - 1 ? null : Border(bottom: BorderSide(color: tk.hairline))),
                        child: Row(children: [
                          _avatar(context, d.str('name')),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${d.str('name')}${d.flag('child') ? ' (child)' : ''}', style: t.textTheme.titleSmall),
                              Text(
                                [
                                  '${_days[day.weekday - 1]}, ${_months[day.month - 1]} ${day.day}',
                                  if ((d.data['cake'] is Map) && (d.data['cake'] as Map)['${day.year}'] == true) 'cake planned',
                                  if (d.str('uid').isEmpty) 'not in the app',
                                ].join(' · '),
                                style: t.textTheme.bodySmall,
                              ),
                            ]),
                          ),
                          AdminBadge(promise ? 'Promise ready' : 'No promise', warn: !promise),
                          PopupMenuButton<bool>(
                            tooltip: 'Cake for ${d.str('name')}',
                            icon: const Icon(Icons.cake_outlined),
                            onSelected: (v) => _cake(d, day, v),
                            itemBuilder: (_) => const [
                              PopupMenuItem(value: true, child: Text('Cake planned')),
                              PopupMenuItem(value: false, child: Text('No cake')),
                            ],
                          ),
                        ]),
                      ),
                    ),
                ]),
              ]);
          final tomorrow = within(1, 1), todayList = within(0, 0), week = within(2, 7), later = within(8, 30);
          return ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
            AdminCard(children: [
              AdminRow(
                icon: Icons.list_alt_rounded,
                title: 'Church birthday list',
                subtitle: 'Add people, upload a file · members never see it',
                last: true,
                onTap: () async {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => const BirthdayListScreen()));
                  if (mounted) setState(() {
        _data = _load();
      });
                },
              ),
            ]),
            if (rows.isEmpty) const AdminHint('No birthdays in the next 30 days.'),
            if (todayList.isNotEmpty) section('Today', todayList),
            if (tomorrow.isNotEmpty) section('Tomorrow', tomorrow),
            if (week.isNotEmpty) section('This week', week),
            if (later.isNotEmpty) section('Next 30 days', later),
            const SizedBox(height: 12),
            Text('Admins get a notification the day before (9 AM). On the day the person gets a wish at 8 AM, and sees the promise from then on.',
                style: t.textTheme.bodySmall, textAlign: TextAlign.center),
          ]);
        },
      ),
    );
  }
}

/// Birthdays › a person (wireframe Z7): a Bible promise, a personal word, who signs it. The
/// person sees it only from their birthday.
class WritePromiseScreen extends StatefulWidget {
  const WritePromiseScreen({super.key, required this.person, required this.year, required this.when});
  final AdminDoc person;
  final int year;
  final DateTime when;

  @override
  State<WritePromiseScreen> createState() => _WritePromiseScreenState();
}

class _WritePromiseScreenState extends State<WritePromiseScreen> {
  final _ref = TextEditingController();
  final _word = TextEditingController();
  late final _signed = TextEditingController(text: '${AppScope.read(context).user?.name ?? 'The elders'}, for the elders');
  String _text = '';
  String? _refProblem;
  bool _busy = false;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _word.addListener(() => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final p = await AppScope.read(context).repo.admin.get('birthdays/${widget.person.id}/promises', '${widget.year}');
    if (!mounted) return;
    setState(() {
      _loaded = true;
      if (p != null) {
        _ref.text = p.str('ref');
        _text = p.str('text');
        _word.text = p.str('word');
        if (p.str('signed').isNotEmpty) _signed.text = p.str('signed');
      }
    });
  }

  @override
  void dispose() {
    _ref.dispose();
    _word.dispose();
    _signed.dispose();
    super.dispose();
  }

  Future<void> _checkRef() async {
    final typed = _ref.text.trim();
    final r = parseBibleRef(typed.replaceAll('–', '-'));
    if (r == null) {
      final s = BibleSearch.reference(typed);
      if (s?.verse == null) {
        setState(() {
          _text = '';
          _refProblem = typed.isEmpty ? null : 'Type a verse, like Numbers 6:24-25';
        });
        return;
      }
    }
    final ref = r ?? () {
      final s = BibleSearch.reference(typed)!;
      return BibleRef(s.book, s.chapter, s.verse!, s.verse!);
    }();
    final text = await biblePassage(BibleVersion.kjv, ref);
    if (!mounted) return;
    setState(() {
      _text = text ?? '';
      _refProblem = text == null ? 'That verse isn’t in the Bible' : null;
    });
  }

  Future<void> _save() async {
    await _checkRef();
    if (_text.isEmpty) return showToast(context, 'Add a Bible promise first.');
    setState(() => _busy = true);
    try {
      final admin = AppScope.read(context).repo.admin;
      await admin.save(
        'birthdays/${widget.person.id}/promises',
        '${widget.year}',
        {'ref': _ref.text.trim(), 'text': _text, 'word': _word.text.trim(), 'signed': _signed.text.trim(), 'byUid': admin.myUid},
        summary: 'Wrote the birthday promise for ${widget.person.str('name')}',
      );
      if (!mounted) return;
      showToast(context, 'Saved. ${widget.person.str('name').split(' ').first} sees it on the day.');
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
    final p = widget.person;
    final w = widget.when;
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Birthday promise')),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
              Row(children: [
                _avatar(context, p.str('name')),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p.str('name'), style: t.textTheme.titleMedium),
                    Text('${const ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'][w.weekday - 1]}, ${_months[w.month - 1]} ${w.day} · they see it only on the day',
                        style: t.textTheme.bodySmall),
                  ]),
                ),
              ]),
              AdminField(label: 'Bible promise', controller: _ref, hint: 'Numbers 6:24-25'),
              Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: _checkRef, child: const Text('Show the verse'))),
              if (_refProblem != null) AdminHint(_refProblem!),
              if (_text.isNotEmpty) Text('“$_text”', style: t.textTheme.bodyLarge?.copyWith(fontFamily: BethelFonts.display, height: 1.35)),
              AdminField(label: 'A personal word (optional)', controller: _word, maxLines: 4, maxLength: 300),
              AdminField(label: 'Signed', controller: _signed, maxLength: 80),
              if (_text.isNotEmpty) ...[
                const AdminEyebrow('Preview'),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(color: BethelColors.forest, borderRadius: BorderRadius.circular(20)),
                  child: PromiseText(
                    promise: BirthdayPromise(year: widget.year, month: w.month, day: w.day, ref: _ref.text.trim(), text: _text, word: _word.text.trim(), signed: _signed.text.trim()),
                  ),
                ),
              ],
              AdminSaveButton(label: 'Save promise', busy: _busy, onPressed: _save),
            ]),
    );
  }
}

/// Church admin › Birthdays › Church birthday list (wireframe Z8): kept by admins; members
/// never see it or their date in it.
class BirthdayListScreen extends StatefulWidget {
  const BirthdayListScreen({super.key});

  @override
  State<BirthdayListScreen> createState() => _BirthdayListScreenState();
}

class _BirthdayListScreenState extends State<BirthdayListScreen> {
  late Future<List<AdminDoc>> _all = _load();
  final _search = TextEditingController();

  Future<List<AdminDoc>> _load() async {
    final list = await AppScope.read(context).repo.admin.list('birthdays', limit: 3000);
    final today = appNow();
    return list..sort((a, b) => nextBirthday(a.integer('month'), a.integer('day'), today).compareTo(nextBirthday(b.integer('month'), b.integer('day'), today)));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _edit([AdminDoc? d]) async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => BirthdayPersonScreen(existing: d)));
    if (saved == true && mounted) setState(() {
        _all = _load();
      });
  }

  Future<void> _upload() async {
    final files = await pickSongFiles();
    if (files == null || files.isEmpty || !mounted) return;
    final (name, bytes) = files.first;
    if (name.toLowerCase().endsWith('.xlsx') || name.toLowerCase().endsWith('.xls')) {
      return showToast(context, 'Save the sheet as CSV (File › Save as › CSV) and upload that.');
    }
    try {
      final text = isPlainFile(name) || name.toLowerCase().endsWith('.csv') ? utf8.decode(bytes, allowMalformed: true) : null;
      final lines = text != null
          ? [for (final (i, l) in const LineSplitter().convert(text).indexed) if (l.trim().isNotEmpty) (i + 1, l)]
          : [for (final (i, l) in (await AppScope.read(context).repo.admin.readVerseFile([(name, bytes)])).indexed) (i + 1, l)];
      if (!mounted) return;
      final saved = await Navigator.push<bool>(
        context,
        MaterialPageRoute(builder: (_) => BirthdayUploadReport(fileName: name, text: text, lines: lines, json: isJsonFile(name), xml: isXmlFile(name))),
      );
      if (saved == true && mounted) setState(() {
        _all = _load();
      });
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    }
  }

  String _status(AdminDoc d) {
    if (d.data['celebrate'] == false) return 'Celebrations off (their choice)';
    if (d.str('uid').isNotEmpty) return 'In the app';
    if (d.flag('child')) return 'Not in the app · parents get the wish';
    return 'Not in the app';
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Church birthday list')),
      floatingActionButton: FloatingActionButton.extended(onPressed: _edit, icon: const Icon(Icons.person_add_alt_1_outlined), label: const Text('Add person')),
      body: FutureBuilder<List<AdminDoc>>(
        future: _all,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(adminError(snap.error!))));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final all = snap.data!;
          final inApp = all.where((d) => d.str('uid').isNotEmpty).length;
          final q = _search.text.trim().toLowerCase();
          final shown = q.isEmpty ? all : all.where((d) => d.str('name').toLowerCase().contains(q)).toList();
          return ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 96), children: [
            Text('Kept by admins. Members never see this list or their date in it.', style: t.textTheme.bodySmall),
            const SizedBox(height: 10),
            if (kIsWeb)
              OutlinedButton.icon(onPressed: _upload, icon: const Icon(Icons.upload_file_rounded), label: const Text('Upload file')),
            AdminHint('Word, PDF, CSV, text, JSON or XML · ${all.length} people · $inApp in the app'),
            TextField(controller: _search, onChanged: (_) => setState(() {}), decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Search')),
            const SizedBox(height: 10),
            AdminCard(children: [
              for (final (i, d) in shown.indexed)
                AdminRow(
                  title: '${d.str('name')}${d.flag('child') ? ' (child)' : ''}',
                  subtitle: _status(d),
                  trailing: Text('${_months[(d.integer('month') - 1).clamp(0, 11)]} ${d.integer('day')}', style: t.textTheme.bodyMedium),
                  onTap: () => _edit(d),
                  last: i == shown.length - 1,
                ),
            ]),
          ]);
        },
      ),
    );
  }
}

/// Add or change a person on the birthday list.
class BirthdayPersonScreen extends StatefulWidget {
  const BirthdayPersonScreen({super.key, this.existing});
  final AdminDoc? existing;

  @override
  State<BirthdayPersonScreen> createState() => _BirthdayPersonScreenState();
}

class _BirthdayPersonScreenState extends State<BirthdayPersonScreen> {
  final _form = GlobalKey<FormState>();
  AdminDoc? get _d => widget.existing;
  late final _name = TextEditingController(text: _d?.str('name') ?? '');
  late final _phone = TextEditingController(text: _d?.str('phone') ?? '');
  late final _email = TextEditingController(text: _d?.str('email') ?? '');
  late final _note = TextEditingController(text: _d?.str('note') ?? '');
  late int _month = _d?.integer('month') ?? appNow().month;
  late int _day = _d?.integer('day') ?? appNow().day;
  late bool _child = _d?.flag('child') ?? false;
  late bool _celebrate = _d?.data['celebrate'] != false;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final name = _name.text.trim();
      await AppScope.read(context).repo.admin.save(
        'birthdays',
        _d?.id ?? '',
        {
          'name': name,
          'month': _month,
          'day': _day,
          'phone': _phone.text.trim(),
          'email': _email.text.trim(),
          'note': _note.text.trim(),
          'child': _child,
          'celebrate': _celebrate,
          if (_d == null) 'source': 'admin',
        },
        summary: _d == null ? 'Added $name to the birthday list' : 'Changed $name on the birthday list',
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final d = _d;
    if (d == null || !await adminConfirm(context, title: 'Take ${d.str('name')} off the list?', message: 'You can put it back from Recently deleted for 30 days.', action: 'Take off', destructive: true)) {
      return;
    }
    if (!mounted) return;
    await AppScope.read(context).repo.admin.remove('birthdays', d.id, summary: 'Took ${d.str('name')} off the birthday list');
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    const daysIn = [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
    return Scaffold(
      appBar: BethelAppBar(title: Text(_d == null ? 'Add person' : 'Edit person')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
          AdminField(label: 'Name', controller: _name, maxLength: 80, validator: (v) => requiredText(v, 'A name')),
          const AdminLabel('Birthday (day and month; the year is never needed)'),
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<int>(
                initialValue: _month,
                items: [for (var m = 1; m <= 12; m++) DropdownMenuItem(value: m, child: Text(_months[m - 1]))],
                onChanged: (v) => setState(() {
                  _month = v ?? _month;
                  if (_day > daysIn[_month - 1]) _day = daysIn[_month - 1];
                }),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DropdownButtonFormField<int>(
                key: ValueKey('day-$_month'),
                initialValue: _day,
                items: [for (var d = 1; d <= daysIn[_month - 1]; d++) DropdownMenuItem(value: d, child: Text('$d'))],
                onChanged: (v) => setState(() => _day = v ?? _day),
              ),
            ),
          ]),
          AdminField(label: 'Phone (links them to the app)', controller: _phone, maxLength: 30),
          AdminField(label: 'Email (links them to the app)', controller: _email, maxLength: 120),
          AdminField(label: 'Note for the elders (optional)', controller: _note, maxLines: 2, maxLength: 200),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('A child'), subtitle: const Text('The parents get the wish'), value: _child, onChanged: (v) => setState(() => _child = v)),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Celebrate'),
              subtitle: const Text('Off: nobody is told'),
              value: _celebrate,
              onChanged: (v) => setState(() => _celebrate = v)),
          AdminSaveButton(label: 'Save', busy: _busy, onPressed: _save),
          if (_d != null) TextButton(onPressed: _delete, child: const Text('Take off the list')),
        ]),
      ),
    );
  }
}

/// Upload a birthday file › Check the file (wireframe Z9). Nothing is saved until Save.
class BirthdayUploadReport extends StatefulWidget {
  const BirthdayUploadReport({super.key, required this.fileName, required this.text, required this.lines, this.json = false, this.xml = false});
  final String fileName;

  /// The file's text (CSV, text, JSON, XML), or null for Word and PDF ([lines] then).
  final String? text;
  final List<(int, String)> lines;
  final bool json;
  final bool xml;

  @override
  State<BirthdayUploadReport> createState() => _BirthdayUploadReportState();
}

class _BirthdayUploadReportState extends State<BirthdayUploadReport> {
  bool _monthFirst = true;
  late Future<(List<BirthdayRow>, List<String>, Map<String, dynamic>)> _check = _run();
  bool _busy = false;

  (List<BirthdayRow>, List<String>) _rows() {
    final t = widget.text;
    if (t != null && widget.json) return (birthdaysFromJson(t, monthFirst: _monthFirst), const ['Name', 'Birthday', 'Phone', 'Email']);
    if (t != null && widget.xml) return (birthdaysFromXml(t, monthFirst: _monthFirst), const ['Name', 'Birthday', 'Phone', 'Email']);
    final r = birthdaysFromLines(widget.lines, monthFirst: _monthFirst);
    return (r.rows, r.columns);
  }

  Future<(List<BirthdayRow>, List<String>, Map<String, dynamic>)> _run() async {
    final (rows, cols) = _rows();
    final r = await AppScope.read(context).repo.admin.importBirthdays([for (final x in rows) x.toJson()]);
    return (rows, cols, r);
  }

  Future<void> _save(List<BirthdayRow> rows) async {
    setState(() => _busy = true);
    try {
      final r = await AppScope.read(context).repo.admin.importBirthdays([for (final x in rows) x.toJson()], save: true);
      if (!mounted) return;
      showToast(context, 'Saved ${r['saved']} birthdays.');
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
    final tk = BethelTokens.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Check the file')),
      body: FutureBuilder<(List<BirthdayRow>, List<String>, Map<String, dynamic>)>(
        future: _check,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(adminError(snap.error!))));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final (rows, cols, r) = snap.data!;
          int n(String k) => (r[k] as num?)?.toInt() ?? 0;
          final problems = [
            for (final p in (r['problems'] as List? ?? const []).whereType<Map>())
              (
                line: (p['line'] as num?)?.toInt(),
                name: '${p['name'] ?? ''}',
                why: '${p['why']}' == 'Birthday is not a real date' || '${p['why']}' == 'No birthday'
                    ? (rows.where((x) => x.line == p['line']).firstOrNull?.raw.isNotEmpty ?? false
                        ? 'Birthday “${rows.firstWhere((x) => x.line == p['line']).raw}” ${'${p['why']}' == 'No birthday' ? 'isn’t understood' : 'is not a real date'}'
                        : '${p['why']}')
                    : '${p['why']}',
              ),
          ];
          final possible = (r['possible'] as List? ?? const []).length;
          final ready = n('created') + n('updated');
          Widget count(int v, String label, {bool bad = false}) => Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(color: tk.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: tk.hairline)),
                  child: Column(children: [
                    Text('$v', style: t.textTheme.headlineSmall?.copyWith(color: bad && v > 0 ? tk.error : t.colorScheme.primary)),
                    Text(label, style: t.textTheme.bodySmall),
                  ]),
                ),
              );
          return ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
            Text('Nothing is saved until you tap Save. Members never see this.', style: t.textTheme.bodySmall),
            const SizedBox(height: 10),
            AdminCard(children: [
              AdminRow(
                icon: Icons.description_outlined,
                title: widget.fileName,
                subtitle: '${rows.length} rows read · columns found: ${cols.join(', ')}',
                last: true,
              ),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              count(n('created'), 'new'),
              const SizedBox(width: 8),
              count(n('updated'), 'updated'),
              const SizedBox(width: 8),
              count(n('same'), 'no change'),
              const SizedBox(width: 8),
              count(problems.length, 'problems', bad: true),
            ]),
            const AdminEyebrow('Linked to the app'),
            AdminHint('${n('linked')} by phone or email${possible > 0 ? ' · $possible possible matches by name: check them on the list' : ''}'),
            if (problems.isNotEmpty) ...[
              const AdminEyebrow('Fix or skip'),
              AdminCard(children: [
                for (final (i, p) in problems.indexed)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(border: i == problems.length - 1 ? null : Border(bottom: BorderSide(color: tk.hairline))),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SizedBox(width: 48, child: Text(p.line == null ? '' : 'L${p.line}', style: t.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600))),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(p.name.isEmpty ? '(no name)' : p.name, style: t.textTheme.bodyMedium),
                          Text(p.why, style: t.textTheme.bodySmall?.copyWith(color: tk.error)),
                        ]),
                      ),
                    ]),
                  ),
              ]),
            ],
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: Text('Dates read as ${_monthFirst ? 'month / day (US)' : 'day / month'}.', style: t.textTheme.bodySmall)),
              TextButton(onPressed: () => setState(() {
                    _monthFirst = !_monthFirst;
                    _check = _run();
                  }), child: const Text('Change')),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Cancel'))),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: _busy || ready == 0 ? null : () => _save(rows),
                  child: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Text('Save $ready birthdays'),
                ),
              ),
            ]),
          ]);
        },
      ),
    );
  }
}
