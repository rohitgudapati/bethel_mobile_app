import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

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
import '../widgets/profile_photo.dart';
import 'admin_store.dart';
import 'admin_ui.dart';
import 'pick_files_stub.dart' if (dart.library.js_interop) 'pick_files_web.dart' show downloadTextFile, pickFamilyFile;
import 'upload_parse.dart' show isJsonFile, isXmlFile, isPlainFile;

/// Church admin › Birthdays: the church family list (people, their birthdays, children and
/// their parents, couples and their wedding anniversaries), the elders' promises, and the
/// upload. Members never see any of it; on the day they see only their own copy.
///
/// Families (user, Dec 23, option A): every child's birthday also goes to each parent in the
/// app, whatever the child's age and whether the child has a phone.

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _monthNames = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _daysIn = [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty && !p.endsWith('.')).toList();
  if (parts.isEmpty) return '?';
  return (parts.length == 1 ? parts.first[0] : '${parts.first[0]}${parts.last[0]}').toUpperCase();
}

String _first(String name) => name.trim().split(RegExp(r'\s+')).where((p) => !p.endsWith('.')).firstOrNull ?? name.trim();

/// "Samuel & Grace".
String coupleLabel(AdminDoc? a, AdminDoc? b) => '${_first(a?.str('name') ?? '?')} & ${_first(b?.str('name') ?? '?')}';

/// The next date of a birthday or anniversary from [today] (Feb 29 → Feb 28 in other years).
DateTime nextBirthday(int month, int day, DateTime today) {
  DateTime on(int y) {
    final leap = (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;
    return month == 2 && day == 29 && !leap ? DateTime(y, 2, 28) : DateTime(y, month, day);
  }

  final t = DateTime(today.year, today.month, today.day);
  final d = on(t.year);
  return d.isBefore(t) ? on(t.year + 1) : d;
}

bool _hasBirthday(AdminDoc d) => d.integer('month') >= 1 && d.integer('day') >= 1;

/// A child's age on [day] when the year is known and they are under 18 (adults' ages are never shown).
int? childAgeOn(AdminDoc d, DateTime day) {
  final y = d.integer('year');
  if (y < 1900) return null;
  final age = day.year - y;
  return age >= 0 && age < 18 ? age : null;
}

String _dateLabel(DateTime d) => '${_days[d.weekday - 1]}, ${_months[d.month - 1]} ${d.day}';

/// A person's photo on the list: the one the admins added, or initials.
Widget personPhoto(AdminDoc? d, {double size = 40}) =>
    ProfilePhoto(url: d?.str('listPhotoUrl') ?? '', initials: _initials(d?.str('name') ?? '?'), size: size, background: const Color(0xFFE9D9B8));

/// Two photos, overlapping (a couple).
Widget couplePhoto(AdminDoc? a, AdminDoc? b, {double size = 40}) => SizedBox(
      width: size * 1.45,
      height: size,
      child: Stack(children: [Positioned(left: 0, child: personPhoto(a, size: size)), Positioned(right: 0, child: personPhoto(b, size: size))]),
    );

/// The whole list and the couples, read once for the screens below.
class FamilyList {
  FamilyList(this.people, this.couples, [this.accounts = const []]) : byId = {for (final p in people) p.id: p};
  final List<AdminDoc> people;
  final List<AdminDoc> couples;
  final Map<String, AdminDoc> byId;

  /// Everyone signed in to the app ({uid, name, contact}); empty when they can't be read.
  final List<Map<String, dynamic>> accounts;

  static Future<FamilyList> load(AdminStore admin, {bool withAccounts = false}) async {
    final r = await Future.wait([admin.list('birthdays', limit: 3000), admin.list('anniversaries', limit: 2000)]);
    return FamilyList(r[0], r[1], withAccounts ? await _accounts(admin) : const []);
  }

  /// Family names for matching a first name alone: their own last name, their parents' and
  /// their spouse's ("Nathan" with parent "Vinod Somepalli" matches "Nathan Somepalli").
  Set<String> surnamesOf(AdminDoc p) {
    String? last(AdminDoc? d) {
      final w = normName(d?.str('name') ?? '').split(' ');
      return w.length > 1 ? w.last : null;
    }

    return {
      for (final d in [p, for (final id in p.strings('parentIds')) byId[id], spouseOf(p.id)])
        if (last(d) case final n?) n,
    };
  }

  Set<String> get linkedUids => {for (final p in people) if (_inApp(p)) p.str('uid')};
  Map<String, dynamic>? accountOf(String uid) => accounts.where((a) => a['uid'] == uid).firstOrNull;

  /// People on the list who may be in the app under the same name: one account each.
  List<(AdminDoc, Map<String, dynamic>)> get possibleMatches {
    final linked = linkedUids;
    final taken = <String>{};
    final out = <(AdminDoc, Map<String, dynamic>)>[];
    for (final p in people) {
      final m = nameMatches(p, accounts, linked, surnames: surnamesOf(p));
      // Two accounts with the same name: no suggestion here (the person screen lists both).
      if (m.length == 1 && taken.add('${m.first['uid']}')) out.add((p, m.first));
    }
    // One account matching two people on the list (two "John"s): suggest neither.
    final counts = <String, int>{};
    for (final p in people) {
      for (final a in nameMatches(p, accounts, linked, surnames: surnamesOf(p))) {
        counts['${a['uid']}'] = (counts['${a['uid']}'] ?? 0) + 1;
      }
    }
    return [for (final x in out) if (counts['${x.$2['uid']}'] == 1) x];
  }

  List<String> parentIdsOf(AdminDoc d) => [for (final id in d.strings('parentIds')) if (byId.containsKey(id)) id];
  List<AdminDoc> parentsOf(AdminDoc d) => [for (final id in parentIdsOf(d)) byId[id]!];
  List<AdminDoc> childrenOf(AdminDoc d) => [for (final p in people) if (p.strings('parentIds').contains(d.id)) p];
  AdminDoc? coupleOf(String personId) => couples.where((c) => c.strings('personIds').contains(personId)).firstOrNull;
  AdminDoc? spouseOf(String personId) {
    final c = coupleOf(personId);
    if (c == null) return null;
    final other = c.strings('personIds').where((x) => x != personId).firstOrNull;
    return other == null ? null : byId[other];
  }
}

bool _inApp(AdminDoc d) => d.str('uid').isNotEmpty;

/// A name for matching: lower case, no titles (Bro., Sis., Pastor…), single spaces.
String normName(String name) => name
    .toLowerCase()
    .replaceAll(RegExp(r'\b(bro|sis|br|sr|pastor|pr|rev|dr|mr|mrs|ms|elder)\b\.?'), ' ')
    .replaceAll(RegExp(r'[^a-z\u0C00-\u0C7F ]'), ' ')
    .trim()
    .replaceAll(RegExp(r'\s+'), ' ');

/// App accounts with the same name as [d], not linked to anyone on the list and not marked
/// "Not them". Names alone are only ever a suggestion: an admin confirms each link.
List<Map<String, dynamic>> nameMatches(AdminDoc d, List<Map<String, dynamic>> accounts, Set<String> linked, {Set<String> surnames = const {}}) {
  final n = normName(d.str('name'));
  if (n.isEmpty || _inApp(d)) return const [];
  final no = d.strings('notUids').toSet();
  return [
    for (final a in accounts)
      if (!linked.contains(a['uid']) && !no.contains(a['uid']) && namesAgree(n, normName('${a['name']}'), surnames)) a,
  ];
}

/// Whether a name on the list and an app account's name are the same person's, as far as
/// names go: the same, or the same first name where one has only the first name. A first name
/// on the list matches a full name in the app only with one of the family's names
/// ([surnames]): "Nathan" in the Somepalli family matches "Nathan Somepalli", not "Nathan Paul".
bool namesAgree(String listName, String accountName, Set<String> surnames) {
  if (listName.isEmpty || accountName.isEmpty) return false;
  if (listName == accountName) return true;
  final a = listName.split(' '), b = accountName.split(' ');
  if (a.first != b.first) return false;
  // No family name to go by: still a suggestion (two of that first name: none, see possibleMatches).
  if (a.length == 1 && b.length > 1) return surnames.isEmpty || surnames.contains(b.last);
  if (b.length == 1 && a.length > 1) return true;
  return false;
}

/// App accounts, or none when they can't be read (offline): linking then waits.
Future<List<Map<String, dynamic>>> _accounts(AdminStore admin) => admin.appAccounts().catchError((_) => <Map<String, dynamic>>[]);

/// One person or couple row: photo, name, a line under it, something on the right.
class _PersonRow extends StatelessWidget {
  const _PersonRow({super.key, required this.photo, required this.title, this.subtitle, this.trailing, this.actions, this.onTap, this.last = false, this.subtitleColor});
  final Widget photo;

  /// Buttons under the text (Link, Not them), so long names never push them off the row.
  final Widget? actions;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool last;
  final Color? subtitleColor;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 62),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: tk.hairline))),
        child: Row(children: [
          photo,
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: t.textTheme.titleSmall),
              if (subtitle != null && subtitle!.isNotEmpty) Text(subtitle!, style: t.textTheme.bodySmall?.copyWith(color: subtitleColor)),
              if (actions != null) Padding(padding: const EdgeInsets.only(top: 6), child: actions),
            ]),
          ),
          if (trailing != null) trailing!,
        ]),
      ),
    );
  }
}

/// A row for the next birthdays or anniversaries: who, when, promise written, cake.
typedef _Next = ({AdminDoc doc, DateTime day, bool promise});

/// Church admin › Birthdays (wireframes Z6, A1): tomorrow, this week, the next 30 days, as
/// Birthdays and Anniversaries; cake planned; whether the elders' promise is written.
class BirthdaysAdminScreen extends StatefulWidget {
  const BirthdaysAdminScreen({super.key});

  @override
  State<BirthdaysAdminScreen> createState() => _BirthdaysAdminScreenState();
}

class _BirthdaysAdminScreenState extends State<BirthdaysAdminScreen> {
  int _tab = 0;
  late Future<(FamilyList, List<_Next>, List<_Next>)> _data = _load();

  Future<(FamilyList, List<_Next>, List<_Next>)> _load() async {
    final admin = AppScope.read(context).repo.admin;
    final today = appNow();
    final t0 = DateTime(today.year, today.month, today.day);
    final f = await FamilyList.load(admin);
    Future<List<_Next>> next(List<AdminDoc> docs, String collection) async {
      final soon = [
        for (final d in docs)
          if (d.data['celebrate'] != false && _hasBirthday(d)) (doc: d, day: nextBirthday(d.integer('month'), d.integer('day'), today)),
      ].where((x) => daysBetween(t0, x.day) <= 30).toList()
        ..sort((a, b) => a.day.compareTo(b.day));
      return Future.wait([
        for (final x in soon)
          admin
              .get('$collection/${x.doc.id}/promises', '${x.day.year}')
              .then((p) => (doc: x.doc, day: x.day, promise: p != null), onError: (_) => (doc: x.doc, day: x.day, promise: false)),
      ]);
    }

    final couples = [for (final c in f.couples) if (c.strings('personIds').length == 2) c];
    return (f, await next(f.people, 'birthdays'), await next(couples, 'anniversaries'));
  }

  void _reload() => setState(() {
        _data = _load();
      });

  Future<void> _cake(String collection, AdminDoc d, DateTime when, bool on, String name) async {
    final cake = Map<String, Object?>.from(d.data['cake'] is Map ? d.data['cake'] as Map : const {})..['${when.year}'] = on;
    await AppScope.read(context).repo.admin.save(collection, d.id, {'cake': cake}, summary: '${on ? 'Cake planned' : 'No cake'} for $name');
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final today = DateTime(appNow().year, appNow().month, appNow().day);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Birthdays')),
      body: FutureBuilder<(FamilyList, List<_Next>, List<_Next>)>(
        future: _data,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(adminError(snap.error!))));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final (f, births, anniversaries) = snap.data!;
          final rows = _tab == 0 ? births : anniversaries;
          List<_Next> within(int from, int to) => rows.where((r) => daysBetween(today, r.day) >= from && daysBetween(today, r.day) <= to).toList();
          Widget row(_Next x, bool last) {
            final d = x.doc;
            final couple = _tab == 1;
            final a = couple ? f.byId[d.strings('personIds').first] : null;
            final b = couple ? f.byId[d.strings('personIds').last] : null;
            final name = couple ? coupleLabel(a, b) : d.str('name');
            final years = couple && d.integer('year') >= 1900 ? x.day.year - d.integer('year') : null;
            final age = couple ? null : childAgeOn(d, x.day);
            final parents = couple ? const <AdminDoc>[] : f.parentsOf(d);
            return _PersonRow(
              key: ValueKey('next-${d.id}'),
              photo: couple ? couplePhoto(a, b) : personPhoto(d),
              title: '$name${d.flag('child') ? ' (child)' : ''}',
              subtitle: [
                _dateLabel(x.day),
                if (age != null) 'turns $age',
                if (years != null && years > 0) '$years years',
                if (parents.isNotEmpty) '${parents.map((p) => _first(p.str('name'))).join(' & ')}’s',
                if ((d.data['cake'] is Map) && (d.data['cake'] as Map)['${x.day.year}'] == true) 'cake planned',
                if (!couple && !_inApp(d) && parents.every((p) => !_inApp(p))) 'not in the app',
              ].join(' · '),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                AdminBadge(x.promise ? 'Promise ready' : 'No promise', warn: !x.promise),
                PopupMenuButton<bool>(
                  tooltip: 'Cake for $name',
                  icon: const Icon(Icons.cake_outlined),
                  onSelected: (v) => _cake(couple ? 'anniversaries' : 'birthdays', d, x.day, v, name),
                  itemBuilder: (_) => const [PopupMenuItem(value: true, child: Text('Cake planned')), PopupMenuItem(value: false, child: Text('No cake'))],
                ),
              ]),
              onTap: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => WritePromiseScreen(
                      path: '${couple ? 'anniversaries' : 'birthdays'}/${d.id}',
                      name: name,
                      year: x.day.year,
                      when: x.day,
                      kind: couple ? 'anniversary' : 'birthday',
                      photo: couple ? couplePhoto(a, b) : personPhoto(d),
                    ),
                  ),
                );
                if (mounted) _reload();
              },
              last: last,
            );
          }

          Widget section(String label, List<_Next> list) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                AdminEyebrow(label),
                AdminCard(children: [for (final (i, x) in list.indexed) row(x, i == list.length - 1)]),
              ]);
          final tomorrow = within(1, 1), todayList = within(0, 0), week = within(2, 7), later = within(8, 30);
          return ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
            AdminCard(children: [
              AdminRow(
                icon: Icons.list_alt_rounded,
                title: 'Church family list',
                subtitle: 'People, children, couples, photos · members never see it',
                last: true,
                onTap: () async {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => const BirthdayListScreen()));
                  if (mounted) _reload();
                },
              ),
            ]),
            const SizedBox(height: 14),
            SegmentedButton<int>(
              segments: const [ButtonSegment(value: 0, label: Text('Birthdays')), ButtonSegment(value: 1, label: Text('Anniversaries'))],
              selected: {_tab},
              showSelectedIcon: false,
              onSelectionChanged: (v) => setState(() => _tab = v.first),
            ),
            if (rows.isEmpty) AdminHint(_tab == 0 ? 'No birthdays in the next 30 days.' : 'No anniversaries in the next 30 days. Add couples on the church family list.'),
            if (todayList.isNotEmpty) section('Today', todayList),
            if (tomorrow.isNotEmpty) section('Tomorrow', tomorrow),
            if (week.isNotEmpty) section('This week', week),
            if (later.isNotEmpty) section('Next 30 days', later),
            const SizedBox(height: 12),
            Text(
              _tab == 0
                  ? 'Admins get a notification the day before (9 AM). On the day the person gets a wish at 8 AM, and so do their parents. Each sees the promise from then on.'
                  : 'Admins get a notification the day before (9 AM). On the day both of them get a wish at 8 AM and see the promise.',
              style: t.textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ]);
        },
      ),
    );
  }
}

/// Birthdays › a person or couple (wireframe Z7): a Bible promise, a personal word, who signs
/// it. They see it only from the day; for a child, the parents see it too.
class WritePromiseScreen extends StatefulWidget {
  const WritePromiseScreen({super.key, required this.path, required this.name, required this.year, required this.when, this.kind = 'birthday', this.photo});

  /// 'birthdays/{id}' or 'anniversaries/{id}'.
  final String path;
  final String name;
  final int year;
  final DateTime when;
  final String kind;
  final Widget? photo;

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
    final p = await AppScope.read(context).repo.admin.get('${widget.path}/promises', '${widget.year}');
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
    if (!mounted) return;
    if (_text.isEmpty) return showToast(context, 'Add a Bible promise first.');
    setState(() => _busy = true);
    try {
      final admin = AppScope.read(context).repo.admin;
      await admin.save(
        '${widget.path}/promises',
        '${widget.year}',
        {'ref': _ref.text.trim(), 'text': _text, 'word': _word.text.trim(), 'signed': _signed.text.trim(), 'byUid': admin.myUid},
        summary: 'Wrote the ${widget.kind == 'anniversary' ? 'anniversary' : 'birthday'} promise for ${widget.name}',
      );
      if (!mounted) return;
      showToast(context, 'Saved. ${widget.kind == 'anniversary' ? 'They see it' : '${_first(widget.name)} sees it'} on the day.');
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
    final w = widget.when;
    final anniversary = widget.kind == 'anniversary';
    return Scaffold(
      appBar: BethelAppBar(title: Text(anniversary ? 'Anniversary promise' : 'Birthday promise')),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
              Row(children: [
                widget.photo ?? CircleAvatar(child: Text(_initials(widget.name))),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(widget.name, style: t.textTheme.titleMedium),
                    Text('${const ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'][w.weekday - 1]}, ${_months[w.month - 1]} ${w.day} · they see it only on the day',
                        style: t.textTheme.bodySmall),
                  ]),
                ),
              ]),
              AdminField(label: 'Bible promise', controller: _ref, hint: anniversary ? 'Ecclesiastes 4:9' : 'Numbers 6:24-25'),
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

/// The list's filters (Church family list).
enum _Filter { all, children, couples, notInApp, noPhoto, noBirthday }

const _filterLabels = {
  _Filter.all: 'All',
  _Filter.children: 'Children',
  _Filter.couples: 'Couples',
  _Filter.notInApp: 'Not in the app',
  _Filter.noPhoto: 'No photo',
  _Filter.noBirthday: 'No birthday',
};

/// Church admin › Birthdays › Church family list (wireframe Z8, families): kept by admins;
/// members never see it or their date in it. Add people and couples on the phone or the web
/// admin; uploading a file (and its template) is for the web admin only.
class BirthdayListScreen extends StatefulWidget {
  const BirthdayListScreen({super.key});

  @override
  State<BirthdayListScreen> createState() => _BirthdayListScreenState();
}

class _BirthdayListScreenState extends State<BirthdayListScreen> {
  late Future<FamilyList> _all = _load();
  final _search = TextEditingController();
  _Filter _filter = _Filter.all;

  Future<FamilyList> _load() => FamilyList.load(AppScope.read(context).repo.admin, withAccounts: true);

  void _reload() => setState(() {
        _all = _load();
      });

  Future<void> _review(FamilyList f) async {
    final changed = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => MatchReviewScreen(matches: f.possibleMatches)));
    if (changed == true && mounted) _reload();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _edit([AdminDoc? d]) async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => BirthdayPersonScreen(existing: d)));
    if (saved == true && mounted) _reload();
  }

  Future<void> _couple([AdminDoc? c]) async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => CoupleScreen(existing: c)));
    if (saved == true && mounted) _reload();
  }

  Future<void> _upload() async {
    final picked = await pickFamilyFile();
    if (picked == null || !mounted) return;
    final (name, bytes) = picked;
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
      if (saved == true && mounted) _reload();
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    }
  }

  /// The template, saved to the computer (web admin only, like the upload).
  Future<void> _template() => downloadTextFile('church-family-list.csv', birthdayTemplateText);

  String _status(FamilyList f, AdminDoc d) {
    final parents = f.parentsOf(d);
    final spouse = f.spouseOf(d.id);
    return [
      if (d.data['celebrate'] == false) 'Celebrations off',
      _inApp(d) ? 'In the app' : 'Not in the app',
      if (parents.isNotEmpty) 'Parents: ${parents.map((p) => _first(p.str('name'))).join(' & ')}',
      if (spouse != null) 'Married to ${_first(spouse.str('name'))}',
    ].join(' · ');
  }

  bool _matches(FamilyList f, AdminDoc d, String q) {
    if (q.isNotEmpty && ![d.str('name'), d.str('phone'), d.str('email')].any((x) => x.toLowerCase().contains(q))) return false;
    return switch (_filter) {
      _Filter.all => true,
      _Filter.children => d.flag('child') || f.parentIdsOf(d).isNotEmpty,
      _Filter.couples => f.coupleOf(d.id) != null,
      _Filter.notInApp => !_inApp(d),
      _Filter.noPhoto => d.str('listPhotoUrl').isEmpty,
      _Filter.noBirthday => !_hasBirthday(d),
    };
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Church family list')),
      floatingActionButton: FloatingActionButton.extended(onPressed: _edit, icon: const Icon(Icons.person_add_alt_1_outlined), label: const Text('Add person')),
      body: FutureBuilder<FamilyList>(
        future: _all,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(adminError(snap.error!))));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final f = snap.data!;
          final today = appNow();
          final q = _search.text.trim().toLowerCase();
          final shown = f.people.where((d) => _matches(f, d, q)).toList()
            ..sort((a, b) {
              if (_hasBirthday(a) != _hasBirthday(b)) return _hasBirthday(a) ? -1 : 1;
              if (!_hasBirthday(a)) return a.str('name').compareTo(b.str('name'));
              return nextBirthday(a.integer('month'), a.integer('day'), today).compareTo(nextBirthday(b.integer('month'), b.integer('day'), today));
            });
          final inApp = f.people.where(_inApp).length;
          return ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 96), children: [
            Text('Kept by admins. Members never see this list or their date in it.', style: t.textTheme.bodySmall),
            const SizedBox(height: 10),
            Row(children: [
              // Files are uploaded in the web admin only, like songs, verses and trivia.
              if (kIsWeb) ...[
                Expanded(child: OutlinedButton.icon(onPressed: _upload, icon: const Icon(Icons.upload_file_rounded), label: const Text('Upload file'))),
                const SizedBox(width: 10),
              ],
              Expanded(child: OutlinedButton.icon(onPressed: () => _couple(), icon: const Icon(Icons.favorite_border_rounded), label: const Text('Add a couple'))),
            ]),
            if (kIsWeb) Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: _template, icon: const Icon(Icons.download_rounded), label: const Text('Download the template'))),
            AdminHint('${kIsWeb ? 'Word, PDF, CSV, text, JSON or XML · ' : ''}${f.people.length} people · $inApp in the app · ${f.couples.length} couples'),
            if (!kIsWeb) const AdminHint('Upload files in the web admin (on a computer).'),
            if (f.possibleMatches.isNotEmpty) ...[
              AdminCard(children: [
                AdminRow(
                  icon: Icons.link_rounded,
                  title: '${f.possibleMatches.length} ${f.possibleMatches.length == 1 ? 'person' : 'people'} may already be in the app',
                  subtitle: 'Same name as an app account · check and link',
                  onTap: () => _review(f),
                  last: true,
                ),
              ]),
              const SizedBox(height: 10),
            ],
            TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Search by name, phone or email'),
            ),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final e in _filterLabels.entries)
                ChoiceChip(label: Text(e.value), selected: _filter == e.key, onSelected: (_) => setState(() => _filter = e.key)),
            ]),
            const SizedBox(height: 10),
            if (shown.isEmpty) const AdminHint('Nobody here.'),
            if (shown.isNotEmpty)
              AdminCard(children: [
                for (final (i, d) in shown.indexed)
                  _PersonRow(
                    key: ValueKey('person-${d.id}'),
                    photo: personPhoto(d),
                    title: '${d.str('name')}${d.flag('child') ? ' (child)' : ''}',
                    subtitle: _status(f, d),
                    trailing: Text(_hasBirthday(d) ? '${_months[(d.integer('month') - 1).clamp(0, 11)]} ${d.integer('day')}' : 'No birthday', style: t.textTheme.bodyMedium),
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

/// Asks for a photo: camera or library (made small on the phone, 512 px), or remove.
Future<({List<int>? bytes, bool remove})?> pickPersonPhoto(BuildContext context, {required bool hasPhoto, required String name}) async {
  final t = Theme.of(context);
  final choice = await showBethelSheet<String>(
    context,
    builder: (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Photo of $name', style: t.textTheme.titleLarge),
      const SizedBox(height: 4),
      Text('Shown on their birthday when they have no profile photo of their own, and to their parents. Members never see the list.', style: t.textTheme.bodySmall),
      const SizedBox(height: 12),
      if (!kIsWeb) ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Take a photo'), onTap: () => Navigator.pop(ctx, 'camera')),
      ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('Choose from Photos'), onTap: () => Navigator.pop(ctx, 'gallery')),
      if (hasPhoto)
        ListTile(
          leading: Icon(Icons.delete_outline_rounded, color: t.colorScheme.error),
          title: Text('Remove photo', style: TextStyle(color: t.colorScheme.error)),
          onTap: () => Navigator.pop(ctx, 'remove'),
        ),
    ]),
  );
  if (choice == null) return null;
  if (choice == 'remove') return (bytes: null, remove: true);
  final f = await ImagePicker().pickImage(
    source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
    maxWidth: 512,
    maxHeight: 512,
    imageQuality: 85,
  );
  if (f == null) return null;
  return (bytes: await f.readAsBytes(), remove: false);
}

/// Add or change a person on the church family list (wireframe K1): photo, name, birthday
/// (year optional, or none for a parent or spouse), phone and email (they link them to the
/// app), child, parents, spouse and wedding anniversary.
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
  late final _year = TextEditingController(text: (_d?.integer('year') ?? 0) >= 1900 ? '${_d!.integer('year')}' : '');

  /// 0: no birthday (someone on the list as a parent or spouse).
  late int _month = _d != null && _hasBirthday(_d!) ? _d!.integer('month') : 0;

  /// 0: not chosen yet (never today's date by itself: it used to be saved by mistake).
  late int _day = _d != null && _hasBirthday(_d!) ? _d!.integer('day') : 0;
  late bool _child = _d?.flag('child') ?? false;
  late bool _celebrate = _d?.data['celebrate'] != false;
  late String _photo = _d?.str('listPhotoUrl') ?? '';
  late List<String> _parents = [...?_d?.strings('parentIds')];

  /// Their app account: linked by phone or email by itself, or by an admin here.
  late String _uid = _d?.str('uid') ?? '';
  late bool _noAutoLink = _d?.flag('noAutoLink') ?? false;
  late List<String> _notUids = [...?_d?.strings('notUids')];
  FamilyList? _family;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadFamily());
  }

  Future<void> _loadFamily() async {
    final f = await FamilyList.load(AppScope.read(context).repo.admin, withAccounts: true);
    if (mounted) {
      setState(() {
        _family = f;
        _parents = [for (final id in _parents) if (f.byId.containsKey(id)) id];
      });
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _note, _year]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _changePhoto() async {
    final name = _name.text.trim().isEmpty ? 'this person' : _first(_name.text);
    final r = await pickPersonPhoto(context, hasPhoto: _photo.isNotEmpty, name: name);
    if (r == null || !mounted) return;
    if (r.remove) {
      setState(() => _photo = '');
      return;
    }
    setState(() => _busy = true);
    try {
      final url = await AppScope.read(context).repo.admin.upload('churchList', r.bytes!, 'photo.jpg');
      if (mounted) setState(() => _photo = url);
    } catch (e) {
      if (mounted) showToast(context, 'Couldn’t add the photo. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addParent() async {
    final f = _family;
    if (f == null) return;
    final picked = await Navigator.push<List<String>>(
      context,
      MaterialPageRoute(
        builder: (_) => PersonPickerScreen(
          title: 'Add a parent',
          family: f,
          selected: _parents,
          // Not themselves, and not their own children.
          exclude: {if (_d != null) _d!.id, if (_d != null) ...f.childrenOf(_d!).map((c) => c.id)},
          max: 4,
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _parents = picked);
  }

  Future<void> _findAccount() async {
    final f = _family;
    if (f == null) return;
    final taken = f.linkedUids..remove(_uid);
    final a = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(builder: (_) => AccountPickerScreen(accounts: [for (final a in f.accounts) if (!taken.contains(a['uid'])) a])),
    );
    if (a != null && mounted) {
      setState(() {
        _uid = '${a['uid']}';
        _noAutoLink = false;
      });
    }
  }

  Widget _accountSection(ThemeData t) {
    final f = _family;
    if (f == null) return const SizedBox.shrink();
    final linked = _uid.isEmpty ? null : f.accountOf(_uid);
    final me = _d;
    final matches = me == null || _uid.isNotEmpty
        ? const <Map<String, dynamic>>[]
        : nameMatches(AdminDoc(me.id, {...me.data, 'uid': '', 'notUids': _notUids}), f.accounts, f.linkedUids..remove(_uid),
            surnames: f.surnamesOf(AdminDoc(me.id, {...me.data, 'parentIds': _parents})));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const AdminEyebrow('App account'),
      AdminCard(children: [
        if (_uid.isNotEmpty)
          _PersonRow(
            key: const ValueKey('account-linked'),
            photo: const CircleAvatar(radius: 20, child: Icon(Icons.phone_iphone_rounded)),
            title: linked == null ? 'Linked to an app account' : 'Linked to ${linked['name']}',
            subtitle: linked == null ? 'Their birthday goes to their own phone' : '${linked['contact']} · their birthday goes to their phone',
            actions: TextButton(
              onPressed: () => setState(() {
                _uid = '';
                // Unlinked on purpose: their phone or email won't link them again by itself.
                _noAutoLink = true;
              }),
              child: const Text('Unlink'),
            ),
            last: true,
          )
        else ...[
          for (final a in matches)
            _PersonRow(
              key: ValueKey('suggest-${a['uid']}'),
              photo: const CircleAvatar(radius: 20, child: Icon(Icons.person_search_rounded)),
              title: 'Possible match: ${a['name']}',
              subtitle: '${a['contact']}',
              actions: Wrap(spacing: 8, runSpacing: 4, children: [
                TextButton(onPressed: () => setState(() => _notUids = [..._notUids, '${a['uid']}']), child: const Text('Not them')),
                FilledButton(
                  onPressed: () => setState(() {
                    _uid = '${a['uid']}';
                    _noAutoLink = false;
                  }),
                  child: const Text('Link'),
                ),
              ]),
            ),
          _PersonRow(
            key: const ValueKey('find-account'),
            photo: const CircleAvatar(radius: 20, child: Icon(Icons.search_rounded)),
            title: 'Find their account',
            subtitle: f.accounts.isEmpty
                ? 'Not in the app yet. Their phone or email links them when they sign in.'
                : 'Not linked. Their phone or email links them when they sign in.',
            onTap: f.accounts.isEmpty ? null : _findAccount,
            last: true,
          ),
        ],
      ]),
      _goesTo(t, f),
    ]);
  }

  /// Who gets the wishes on the day (wireframe K6): their phone if linked, and each parent's.
  Widget _goesTo(ThemeData t, FamilyList f) {
    final first = _name.text.trim().split(' ').first;
    final phones = <String>[
      if (_uid.isNotEmpty) '$first’s phone',
      for (final id in _parents)
        if (f.byId[id] case final p? when _inApp(p)) '${p.str('name').split(' ').first}’s phone',
    ];
    final waiting = [
      for (final id in _parents)
        if (f.byId[id] case final p? when !_inApp(p)) p.str('name').split(' ').first,
    ];
    final day = _month == 0 || _day == 0 ? null : '${_months[_month - 1]} $_day';
    final text = phones.isEmpty
        ? 'Nobody gets these wishes yet: link $first or a parent to an app account.'
        : '${day == null ? 'On the day' : 'On $day'} the wishes go to ${_list(phones)}.';
    return Container(
      key: const ValueKey('goes-to'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: t.colorScheme.primary.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(text, style: t.textTheme.bodyMedium),
        if (waiting.isNotEmpty)
          Text('${_list(waiting)} ${waiting.length == 1 ? 'isn’t' : 'aren’t'} in the app yet.', style: t.textTheme.bodySmall),
      ]),
    );
  }

  static String _list(List<String> x) => x.length <= 1 ? x.join() : '${x.sublist(0, x.length - 1).join(', ')} and ${x.last}';

  Future<void> _spouse() async {
    final d = _d;
    if (d == null) return showToast(context, 'Save this person first, then add their spouse.');
    final c = _family?.coupleOf(d.id);
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => CoupleScreen(existing: c, first: c == null ? d.id : null)));
    if (saved == true && mounted) await _loadFamily();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final year = int.tryParse(_year.text.trim());
    final now = appNow().year;
    if (_year.text.trim().isNotEmpty && (year == null || year < 1900 || year > now)) {
      return showToast(context, 'The year looks wrong. Leave it empty if you don’t know it.');
    }
    if (_month > 0 && _day == 0) return showToast(context, 'Choose the day of the birthday.');
    if (_month == 0 && _parents.isEmpty && _family?.coupleOf(_d?.id ?? '') == null && _d == null) {
      // A person without a birthday is fine, but say what they are for.
      showToast(context, 'Saved without a birthday: add them as a parent or a spouse.');
    }
    setState(() => _busy = true);
    try {
      final name = _name.text.trim();
      final admin = AppScope.read(context).repo.admin;
      await admin.save(
        'birthdays',
        _d?.id ?? '',
        {
          'name': name,
          // No birthday: month 0 and day 0, so the day's search never finds them.
          'month': _month,
          'day': _month == 0 ? 0 : _day,
          'year': year ?? 0,
          'phone': _phone.text.trim(),
          'email': _email.text.trim(),
          'note': _note.text.trim(),
          'child': _child,
          'celebrate': _celebrate,
          'listPhotoUrl': _photo,
          'parentIds': _parents,
          'uid': _uid,
          'noAutoLink': _noAutoLink,
          'notUids': _notUids,
          if (_d == null) 'source': 'admin',
        },
        summary: _d == null ? 'Added $name to the church family list' : 'Changed $name on the church family list',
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
    if (d == null ||
        !await adminConfirm(
          context,
          title: 'Take ${d.str('name')} off the list?',
          message: 'Their couple ends and children lose them as a parent. You can put the person back from Recently deleted for 30 days.',
          action: 'Take off',
          destructive: true,
        )) {
      return;
    }
    if (!mounted) return;
    await AppScope.read(context).repo.admin.remove('birthdays', d.id, summary: 'Took ${d.str('name')} off the church family list');
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final f = _family;
    final parents = [for (final id in _parents) if (f?.byId[id] != null) f!.byId[id]!];
    final spouse = _d == null ? null : f?.spouseOf(_d!.id);
    final couple = _d == null ? null : f?.coupleOf(_d!.id);
    final children = _d == null || f == null ? const <AdminDoc>[] : f.childrenOf(_d!);
    final notInApp = parents.where((p) => !_inApp(p)).toList();
    return Scaffold(
      appBar: BethelAppBar(title: Text(_d == null ? 'Add person' : 'Edit person')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
          InkWell(
            key: const ValueKey('person-photo'),
            onTap: _busy ? null : _changePhoto,
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(children: [
                ProfilePhoto(url: _photo, initials: _initials(_name.text.isEmpty ? '?' : _name.text), size: 64, background: const Color(0xFFE9D9B8)),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_photo.isEmpty ? 'Add a photo' : 'Change the photo', style: t.textTheme.titleSmall?.copyWith(color: t.colorScheme.primary)),
                    Text('Shown on their day when they have no profile photo', style: t.textTheme.bodySmall),
                  ]),
                ),
              ]),
            ),
          ),
          AdminField(label: 'Name', controller: _name, maxLength: 80, validator: (v) => requiredText(v, 'A name')),
          const AdminLabel('Birthday'),
          // Month on its own line, then day and year: room for large text.
          DropdownButtonFormField<int>(
            key: const ValueKey('birthday-month'),
            initialValue: _month,
            isExpanded: true,
            items: [
              const DropdownMenuItem(value: 0, child: Text('No birthday')),
              for (var m = 1; m <= 12; m++) DropdownMenuItem(value: m, child: Text(_monthNames[m - 1])),
            ],
            onChanged: (v) => setState(() {
              _month = v ?? _month;
              if (_month > 0 && _day > _daysIn[_month - 1]) _day = _daysIn[_month - 1];
            }),
          ),
          if (_month > 0) ...[
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: DropdownButtonFormField<int>(
                  key: ValueKey('day-$_month'),
                  initialValue: _day == 0 ? null : _day,
                  hint: const Text('Day'),
                  isExpanded: true,
                  items: [for (var d = 1; d <= _daysIn[_month - 1]; d++) DropdownMenuItem(value: d, child: Text('$d'))],
                  onChanged: (v) => setState(() => _day = v ?? _day),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextFormField(
                  key: const ValueKey('birthday-year'),
                  controller: _year,
                  keyboardType: TextInputType.number,
                  maxLength: 4,
                  decoration: const InputDecoration(hintText: 'Year (optional)', counterText: ''),
                ),
              ),
            ]),
          ],
          AdminHint(_month == 0 ? 'Fine for a parent or a spouse.' : 'The year is optional. Only a child’s age is ever shown, to their parents.'),
          AdminField(label: 'Phone (links them to the app)', controller: _phone, maxLength: 30, keyboardType: TextInputType.phone),
          AdminField(label: 'Email (links them to the app)', controller: _email, maxLength: 120, keyboardType: TextInputType.emailAddress, capitalization: TextCapitalization.none),
          _accountSection(t),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('A child'),
            subtitle: const Text('Shown as a child on the list'),
            value: _child,
            onChanged: (v) => setState(() => _child = v),
          ),
          const AdminEyebrow('Parents · get this birthday and promise'),
          if (f == null)
            const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator()))
          else
            AdminCard(children: [
              for (final p in parents)
                _PersonRow(
                  key: ValueKey('parent-${p.id}'),
                  photo: personPhoto(p),
                  title: p.str('name'),
                  subtitle: _inApp(p) ? 'In the app' : 'Not in the app yet',
                  subtitleColor: _inApp(p) ? null : const Color(0xFF9B5B1F),
                  trailing: IconButton(
                    tooltip: 'Remove ${p.str('name')} as a parent',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => setState(() => _parents.remove(p.id)),
                  ),
                ),
              _PersonRow(
                key: const ValueKey('add-parent'),
                photo: const CircleAvatar(radius: 20, child: Icon(Icons.add_rounded)),
                title: parents.isEmpty ? 'Add a parent' : 'Add another parent',
                subtitle: 'From the list · up to 4',
                onTap: parents.length >= 4 ? null : _addParent,
                last: true,
              ),
            ]),
          if (notInApp.isNotEmpty)
            AdminHint('${notInApp.map((p) => _first(p.str('name'))).join(' and ')} ${notInApp.length == 1 ? 'isn’t' : 'aren’t'} in the app yet: '
                '${notInApp.length == 1 ? 'they' : 'they'}’ll get it once they sign in with the same phone or email.'),
          if (children.isNotEmpty) AdminHint('Parent of ${children.map((c) => _first(c.str('name'))).join(', ')}.'),
          const AdminEyebrow('Spouse and wedding anniversary'),
          AdminCard(children: [
            _PersonRow(
              key: const ValueKey('spouse'),
              photo: spouse == null ? const CircleAvatar(radius: 20, child: Icon(Icons.favorite_border_rounded)) : personPhoto(spouse),
              title: spouse == null ? 'Add spouse and anniversary' : 'Married to ${spouse.str('name')}',
              subtitle: couple == null
                  ? (_d == null ? 'Save this person first' : 'Both get the wish and the promise')
                  : '${_monthNames[(couple.integer('month') - 1).clamp(0, 11)]} ${couple.integer('day')}${couple.integer('year') >= 1900 ? ', ${couple.integer('year')}' : ''}',
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: _spouse,
              last: true,
            ),
          ]),
          AdminField(label: 'Note for the elders (optional)', controller: _note, maxLines: 2, maxLength: 200),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Celebrate'),
            subtitle: const Text('Off: nobody is told, their parents included'),
            value: _celebrate,
            onChanged: (v) => setState(() => _celebrate = v),
          ),
          AdminSaveButton(label: 'Save', busy: _busy, onPressed: _save),
          if (_d != null) TextButton(onPressed: _delete, child: const Text('Take off the list')),
        ]),
      ),
    );
  }
}

/// Pick people from the church family list (wireframe K2): parents (up to 4) or a spouse (one).
class PersonPickerScreen extends StatefulWidget {
  const PersonPickerScreen({super.key, required this.title, required this.family, this.selected = const [], this.exclude = const {}, this.max = 1});
  final String title;
  final FamilyList family;
  final List<String> selected;
  final Set<String> exclude;
  final int max;

  @override
  State<PersonPickerScreen> createState() => _PersonPickerScreenState();
}

class _PersonPickerScreenState extends State<PersonPickerScreen> {
  late final List<String> _picked = [...widget.selected];
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _tap(String id) => setState(() {
        if (_picked.contains(id)) {
          _picked.remove(id);
        } else if (widget.max == 1) {
          _picked
            ..clear()
            ..add(id);
        } else if (_picked.length < widget.max) {
          _picked.add(id);
        } else {
          showToast(context, 'Up to ${widget.max}.');
        }
      });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final q = _q.text.trim().toLowerCase();
    final people = [
      for (final d in widget.family.people)
        if (!widget.exclude.contains(d.id) && (q.isEmpty || [d.str('name'), d.str('phone'), d.str('email')].any((x) => x.toLowerCase().contains(q)))) d,
    ]..sort((a, b) {
        // Chosen first, then people in the app, then by name.
        final pa = _picked.contains(a.id), pb = _picked.contains(b.id);
        if (pa != pb) return pa ? -1 : 1;
        if (_inApp(a) != _inApp(b)) return _inApp(a) ? -1 : 1;
        return a.str('name').compareTo(b.str('name'));
      });
    return Scaffold(
      appBar: BethelAppBar(title: Text(widget.title)),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 100), children: [
        TextField(
          controller: _q,
          autofocus: true,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Name, phone or email'),
        ),
        const SizedBox(height: 6),
        Text('People on the church family list. Someone new? Add them to the list first.', style: t.textTheme.bodySmall),
        const SizedBox(height: 10),
        if (people.isEmpty) const AdminHint('Nobody found.'),
        if (people.isNotEmpty)
          AdminCard(children: [
            for (final (i, d) in people.indexed)
              _PersonRow(
                key: ValueKey('pick-${d.id}'),
                photo: personPhoto(d),
                title: d.str('name'),
                subtitle: [_inApp(d) ? 'In the app' : 'Not in the app', if (d.str('phone').isNotEmpty) d.str('phone') else if (d.str('email').isNotEmpty) d.str('email')].join(' · '),
                trailing: Icon(_picked.contains(d.id) ? Icons.check_circle_rounded : Icons.circle_outlined, color: _picked.contains(d.id) ? t.colorScheme.primary : null),
                onTap: () => _tap(d.id),
                last: i == people.length - 1,
              ),
          ]),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => Navigator.pop(context, _picked),
          child: Text(widget.max == 1 ? 'Done' : (_picked.isEmpty ? 'Done' : 'Done · ${_picked.length} ${_picked.length == 1 ? 'parent' : 'parents'}')),
        ),
      ]),
    );
  }
}

/// A couple on the church family list (wireframe A1): the two people, their wedding date (the
/// year is optional), celebrate, a note. "End this anniversary" for a divorce or a death: quiet,
/// nobody is told.
class CoupleScreen extends StatefulWidget {
  const CoupleScreen({super.key, this.existing, this.first});
  final AdminDoc? existing;

  /// A new couple from a person's screen: that person.
  final String? first;

  @override
  State<CoupleScreen> createState() => _CoupleScreenState();
}

class _CoupleScreenState extends State<CoupleScreen> {
  AdminDoc? get _c => widget.existing;
  late List<String?> _people = _c != null ? [..._c!.strings('personIds')] : [widget.first, null];

  /// 0: not chosen yet. A new couple's date is never filled in, so today is never saved by mistake.
  late int _month = _c?.integer('month') ?? 0;
  late int _day = _c?.integer('day') ?? 0;
  late final _year = TextEditingController(text: (_c?.integer('year') ?? 0) >= 1900 ? '${_c!.integer('year')}' : '');
  late final _note = TextEditingController(text: _c?.str('note') ?? '');
  late bool _celebrate = _c?.data['celebrate'] != false;
  FamilyList? _family;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (_people.length < 2) _people = [..._people, null];
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final f = await FamilyList.load(AppScope.read(context).repo.admin);
      if (mounted) setState(() => _family = f);
    });
  }

  @override
  void dispose() {
    _year.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pick(int i) async {
    final f = _family;
    if (f == null) return;
    final other = _people[1 - i];
    final picked = await Navigator.push<List<String>>(
      context,
      MaterialPageRoute(
        builder: (_) => PersonPickerScreen(
          title: i == 0 ? 'Choose a spouse' : 'Choose the other spouse',
          family: f,
          selected: [if (_people[i] != null) _people[i]!],
          exclude: {
            if (other != null) other,
            // Already married to someone else on the list.
            for (final c in f.couples)
              if (c.id != _c?.id) ...c.strings('personIds'),
          },
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _people[i] = picked.firstOrNull);
  }

  Future<void> _save() async {
    final a = _people[0], b = _people[1];
    if (a == null || b == null) return showToast(context, 'Choose both people.');
    if (a == b) return showToast(context, 'Choose two different people.');
    if (_month == 0 || _day == 0) return showToast(context, 'Choose the wedding date: the month and the day.');
    final f = _family;
    final taken = f?.couples.where((c) => c.id != _c?.id && (c.strings('personIds').contains(a) || c.strings('personIds').contains(b))).firstOrNull;
    if (taken != null) return showToast(context, 'One of them is already married to someone else on the list.');
    final year = int.tryParse(_year.text.trim());
    if (_year.text.trim().isNotEmpty && (year == null || year < 1900 || year > appNow().year)) {
      return showToast(context, 'The year looks wrong. Leave it empty if you don’t know it.');
    }
    setState(() => _busy = true);
    try {
      final name = coupleLabel(f?.byId[a], f?.byId[b]);
      await AppScope.read(context).repo.admin.save(
        'anniversaries',
        _c?.id ?? '',
        {
          'personIds': [a, b],
          'month': _month,
          'day': _day,
          'year': year ?? 0,
          'note': _note.text.trim(),
          'celebrate': _celebrate,
          if (_c == null) 'source': 'admin',
        },
        summary: _c == null ? 'Added the couple $name' : 'Changed the couple $name',
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _end() async {
    final c = _c;
    if (c == null) return;
    final f = _family;
    final name = coupleLabel(f?.byId[_people[0]], f?.byId[_people[1]]);
    if (!await adminConfirm(
      context,
      title: 'End $name’s anniversary?',
      message: 'For a divorce or the death of a spouse. Nobody is told, and no wish is sent again. You can put it back from Recently deleted for 30 days.',
      action: 'End it',
      destructive: true,
    )) {
      return;
    }
    if (!mounted) return;
    await AppScope.read(context).repo.admin.remove('anniversaries', c.id, summary: 'Ended the anniversary of $name');
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final f = _family;
    Widget slot(int i) {
      final p = _people[i] == null ? null : f?.byId[_people[i]];
      return _PersonRow(
        key: ValueKey('spouse-$i'),
        photo: p == null ? const CircleAvatar(radius: 20, child: Icon(Icons.person_add_alt_1_outlined)) : personPhoto(p),
        title: p?.str('name') ?? (i == 0 ? 'Choose a spouse' : 'Choose the other spouse'),
        subtitle: p == null ? 'From the church family list' : (_inApp(p) ? 'In the app' : 'Not in the app yet'),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => _pick(i),
        last: i == 1,
      );
    }

    return Scaffold(
      appBar: BethelAppBar(title: Text(_c == null ? 'Add a couple' : 'Couple')),
      body: f == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
              AdminCard(children: [slot(0), slot(1)]),
              const AdminLabel('Wedding anniversary'),
              DropdownButtonFormField<int>(
                key: const ValueKey('anniversary-month'),
                initialValue: _month == 0 ? null : _month.clamp(1, 12),
                hint: const Text('Month'),
                isExpanded: true,
                items: [for (var m = 1; m <= 12; m++) DropdownMenuItem(value: m, child: Text(_monthNames[m - 1]))],
                onChanged: (v) => setState(() {
                  _month = v ?? _month;
                  if (_month > 0 && _day > _daysIn[_month - 1]) _day = _daysIn[_month - 1];
                }),
              ),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<int>(
                    key: ValueKey('anniversary-day-$_month'),
                    initialValue: _day == 0 ? null : _day.clamp(1, _daysIn[_month.clamp(1, 12) - 1]),
                    hint: const Text('Day'),
                    isExpanded: true,
                    items: [for (var d = 1; d <= _daysIn[_month.clamp(1, 12) - 1]; d++) DropdownMenuItem(value: d, child: Text('$d'))],
                    onChanged: (v) => setState(() => _day = v ?? _day),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    key: const ValueKey('anniversary-year'),
                    controller: _year,
                    keyboardType: TextInputType.number,
                    maxLength: 4,
                    decoration: const InputDecoration(hintText: 'Year (optional)', counterText: ''),
                  ),
                ),
              ]),
              const AdminHint('The year is optional. With it, their card says “25 years”.'),
              AdminField(label: 'Note for the elders (optional)', controller: _note, maxLines: 2, maxLength: 200),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Celebrate'),
                subtitle: const Text('Either of them can also turn it off in their settings'),
                value: _celebrate,
                onChanged: (v) => setState(() => _celebrate = v),
              ),
              AdminSaveButton(label: 'Save', busy: _busy, onPressed: _save),
              if (_c != null) TextButton(onPressed: _end, child: const Text('End this anniversary')),
            ]),
    );
  }
}

/// Church family list › Possible matches: people on the list with the same name as one app
/// account. Linking sends their birthday to their own phone (and still to their parents').
/// Names alone never link anyone: an admin checks each one.
class MatchReviewScreen extends StatefulWidget {
  const MatchReviewScreen({super.key, required this.matches});
  final List<(AdminDoc, Map<String, dynamic>)> matches;

  @override
  State<MatchReviewScreen> createState() => _MatchReviewScreenState();
}

class _MatchReviewScreenState extends State<MatchReviewScreen> {
  /// person id → 'linked' or 'no'.
  final _done = <String, String>{};
  bool _busy = false;

  Future<void> _answer(AdminDoc d, Map<String, dynamic> a, bool link) async {
    final admin = AppScope.read(context).repo.admin;
    try {
      await admin.save(
        'birthdays',
        d.id,
        link ? {'uid': '${a['uid']}', 'noAutoLink': false} : {'notUids': [...d.strings('notUids'), '${a['uid']}']},
        summary: link ? 'Linked ${d.str('name')} to their app account' : '${d.str('name')}: not the app account ${a['name']}',
      );
      if (mounted) setState(() => _done[d.id] = link ? 'linked' : 'no');
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    }
  }

  Future<void> _linkAll() async {
    setState(() => _busy = true);
    for (final (d, a) in widget.matches) {
      if (_done.containsKey(d.id)) continue;
      await _answer(d, a, true);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final left = widget.matches.where((m) => !_done.containsKey(m.$1.id)).length;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _done.isNotEmpty);
      },
      child: Scaffold(
        appBar: BethelAppBar(title: const Text('Possible matches')),
        body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
          Text('These people have the same name as someone signed in to the app. Link the ones you know are the same person: '
              'their birthday then goes to their own phone, and still to their parents.', style: t.textTheme.bodySmall),
          const SizedBox(height: 12),
          AdminCard(children: [
            for (final (i, (d, a)) in widget.matches.indexed)
              _PersonRow(
                key: ValueKey('match-${d.id}'),
                photo: personPhoto(d),
                title: d.str('name'),
                subtitle: [
                  'App: ${a['name']}${'${a['contact']}'.isEmpty ? '' : ' · ${a['contact']}'}',
                  if (d.str('phone').isNotEmpty || d.str('email').isNotEmpty) 'List: ${d.str('phone').isNotEmpty ? d.str('phone') : d.str('email')}',
                ].join('\n'),
                actions: switch (_done[d.id]) {
                  'linked' => const AdminBadge('Linked'),
                  'no' => const AdminBadge('Not them'),
                  _ => Wrap(spacing: 8, runSpacing: 4, children: [
                      TextButton(onPressed: () => _answer(d, a, false), child: const Text('Not them')),
                      FilledButton(onPressed: () => _answer(d, a, true), child: const Text('Link')),
                    ]),
                },
                last: i == widget.matches.length - 1,
              ),
          ]),
          if (left > 1) AdminSaveButton(label: 'Link all $left', busy: _busy, onPressed: _linkAll),
        ]),
      ),
    );
  }
}

/// A person › App account › Find their account: everyone signed in to the app, by name, email
/// or phone; accounts already linked to someone else on the list are left out.
class AccountPickerScreen extends StatefulWidget {
  const AccountPickerScreen({super.key, required this.accounts});
  final List<Map<String, dynamic>> accounts;

  @override
  State<AccountPickerScreen> createState() => _AccountPickerScreenState();
}

class _AccountPickerScreenState extends State<AccountPickerScreen> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.text.trim().toLowerCase();
    final shown = [
      for (final a in widget.accounts)
        if (q.isEmpty || '${a['name']} ${a['contact']}'.toLowerCase().contains(q)) a,
    ]..sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Find their account')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
        TextField(
          controller: _q,
          autofocus: true,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Name, email or phone'),
        ),
        const SizedBox(height: 10),
        if (shown.isEmpty) const AdminHint('Nobody found. They need to sign in to the app once.'),
        if (shown.isNotEmpty)
          AdminCard(children: [
            for (final (i, a) in shown.indexed)
              _PersonRow(
                key: ValueKey('account-${a['uid']}'),
                photo: CircleAvatar(radius: 20, child: Text(_initials('${a['name']}'))),
                title: '${a['name']}',
                subtitle: '${a['contact']}',
                onTap: () => Navigator.pop(context, a),
                last: i == shown.length - 1,
              ),
          ]),
      ]),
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
    const all = ['Name', 'Birthday', 'Phone', 'Email', 'Child', 'Parent 1', 'Parent 2', 'Spouse', 'Anniversary'];
    if (t != null && widget.json) return (birthdaysFromJson(t, monthFirst: _monthFirst), all);
    if (t != null && widget.xml) return (birthdaysFromXml(t, monthFirst: _monthFirst), all);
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
      showToast(context, 'Saved. ${r['saved']} people, ${r['families'] ?? 0} families, ${r['couples'] ?? 0} couples.');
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
                why: '${p['why']}' == 'Birthday is not a real date' || '${p['why']}' == 'Birthday isn’t understood'
                    ? (rows.where((x) => x.line == p['line']).firstOrNull?.raw.isNotEmpty ?? false
                        ? 'Birthday “${rows.firstWhere((x) => x.line == p['line']).raw}” ${'${p['why']}' == 'Birthday isn’t understood' ? 'isn’t understood' : 'is not a real date'}'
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
            if (n('families') > 0 || n('couples') > 0) ...[
              const AdminEyebrow('Families'),
              AdminHint([
                if (n('families') > 0) '${n('families')} ${n('families') == 1 ? 'child' : 'children'} linked to their parents',
                if (n('couples') > 0) '${n('couples')} ${n('couples') == 1 ? 'couple' : 'couples'} with their anniversary',
              ].join(' · ')),
            ],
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
                  onPressed: _busy || (ready == 0 && n('families') == 0 && n('couples') == 0) ? null : () => _save(rows),
                  child: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Text(ready > 0 ? 'Save $ready people' : 'Save'),
                ),
              ),
            ]),
          ]);
        },
      ),
    );
  }
}
