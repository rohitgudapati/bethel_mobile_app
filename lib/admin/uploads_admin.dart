import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_state.dart';
import '../app/theme.dart';
import '../widgets/bethel_app_bar.dart';
import '../widgets/common.dart';
import 'admin_store.dart';
import 'admin_ui.dart';
import 'pick_files_stub.dart' if (dart.library.js_interop) 'pick_files_web.dart';
import 'upload_parse.dart';
import 'verse_admin.dart' show checkVerseLines;

enum UploadKind { verses, trivia }

/// Church admin › Uploads (wireframe AF3): daily verses and trivia questions, with how long
/// each lasts. Choosing a file opens a check-before-save report (AF4, AF5); nothing is saved
/// until the admin taps Save. Files are chosen in the web admin; the phone shows the counts.
class UploadsScreen extends StatefulWidget {
  const UploadsScreen({super.key, this.kind = UploadKind.verses});
  final UploadKind kind;

  @override
  State<UploadsScreen> createState() => _UploadsScreenState();
}

class _UploadsScreenState extends State<UploadsScreen> {
  late UploadKind _kind = widget.kind;
  bool _replace = false;
  bool _busy = false;
  late Future<Map<String, dynamic>> _stock = AppScope.read(context).repo.admin.uploadStock();

  Future<void> _choose() async {
    final files = await pickSongFiles();
    if (files == null || files.isEmpty || !mounted) return;
    final (name, bytes) = files.first;
    setState(() => _busy = true);
    try {
      final admin = AppScope.read(context).repo.admin;
      final text = isPlainFile(name) ? utf8.decode(bytes, allowMalformed: true) : null;
      List<FileLine> lines() => text != null ? textLines(text) : const [];
      final serverLines = text == null ? await admin.readVerseFile([(name, bytes)]) : const <String>[];
      final fileLines = text == null ? [for (final (i, l) in serverLines.indexed) (line: i + 1, text: l)] : lines();
      if (!mounted) return;
      final saved = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => _kind == UploadKind.verses
              ? VerseUploadReport(fileName: name, lines: text != null ? verseLinesOf(name, text) : fileLines, replace: _replace)
              : TriviaUploadReport(
                  fileName: name,
                  questions: text != null && isJsonFile(name)
                      ? triviaFromJson(text)
                      : text != null && isXmlFile(name)
                          ? triviaFromXml(text)
                          : triviaFromLines(fileLines),
                ),
        ),
      );
      if (saved == true && mounted) setState(() => _stock = admin.uploadStock());
    } on FormatException {
      if (mounted) showToast(context, 'That file couldn’t be read. Check it’s the right format, or try the template.');
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _template() async {
    final verses = _kind == UploadKind.verses;
    final name = verses ? 'Daily verses template.txt' : 'Trivia questions template.txt';
    final text = verses ? verseTemplateText : triviaTemplateText;
    if (await downloadTextFile(name, text)) return;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(verses ? 'Daily verses template' : 'Trivia questions template'),
        content: SingleChildScrollView(child: SelectableText(text, style: const TextStyle(fontFamily: 'monospace', fontSize: 13))),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: text));
              Navigator.pop(ctx);
              showToast(context, 'Copied.');
            },
            child: const Text('Copy'),
          ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Uploads')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: FutureBuilder<Map<String, dynamic>>(
            future: _stock,
            builder: (context, snap) {
              final v = (snap.data?['verses'] as Map?) ?? const {};
              final q = (snap.data?['trivia'] as Map?) ?? const {};
              String n(Object? x) => x is num ? '${x.toInt()}' : '–';
              final versesLeft = v['daysLeft'] is num ? (v['daysLeft'] as num).toInt() : null;
              final triviaLeft = q['daysLeft'] is num ? (q['daysLeft'] as num).toInt() : null;
              return ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
                const AdminEyebrow(kIsWeb ? 'What are you uploading?' : 'How much is left'),
                AdminCard(children: [
                  _KindRow(
                    icon: Icons.menu_book_outlined,
                    title: 'Daily verses',
                    subtitle: versesLeft == null
                        ? 'Loading…'
                        : v['starter'] == true
                            ? 'Using the starter list · upload your own any time'
                            : versesLeft == 1
                                ? '1 day left'
                                : '$versesLeft days left',
                    warn: versesLeft != null && versesLeft <= 30 && v['starter'] != true,
                    selected: _kind == UploadKind.verses,
                    onTap: () => setState(() => _kind = UploadKind.verses),
                  ),
                  _KindRow(
                    icon: Icons.quiz_outlined,
                    title: 'Trivia questions',
                    subtitle: triviaLeft == null
                        ? 'Loading…'
                        : 'Easy ${n(q['easy'])} · Medium ${n(q['medium'])} · Hard ${n(q['hard'])} · $triviaLeft days left',
                    warn: triviaLeft != null && triviaLeft <= 30,
                    selected: _kind == UploadKind.trivia,
                    onTap: () => setState(() => _kind = UploadKind.trivia),
                    last: true,
                  ),
                ]),
                if (snap.hasError) AdminHint(adminError(snap.error!)),
                const SizedBox(height: 20),
                if (kIsWeb) ...[
                  FilledButton.icon(
                    onPressed: _busy ? null : _choose,
                    icon: _busy
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.upload_file_rounded),
                    label: const Text('Choose a file'),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _kind == UploadKind.verses
                        ? 'Word, PDF, text, JSON or XML · one reference per line'
                        : 'Word, PDF, text, JSON or XML · see the template for the layout',
                    textAlign: TextAlign.center,
                    style: t.textTheme.bodySmall,
                  ),
                ] else
                  const AdminHint('Upload files in the web admin (on a computer). The counts here stay up to date.'),
                if (kIsWeb && _kind == UploadKind.verses) ...[
                  const SizedBox(height: 12),
                  AdminChoice<bool>(
                    label: '',
                    options: const {false: 'Add to the list', true: 'Replace the list'},
                    value: _replace,
                    onChanged: (r) => setState(() => _replace = r),
                  ),
                  AdminHint(_replace
                      ? 'A new round starts: no verse repeats until all of these are used.'
                      : 'Verses the list already has are left out.'),
                ] else if (_kind == UploadKind.trivia)
                  const AdminHint('New questions are added to the ones not used yet. Each day uses two easy, two medium and one hard; '
                      'a level that runs out is filled from the next one.'),
                const SizedBox(height: 8),
                if (kIsWeb)
                  Align(
                  child: TextButton.icon(onPressed: _template, icon: const Icon(Icons.download_rounded), label: const Text('Download a template')),
                ),
                const SizedBox(height: 8),
                Text('Admins get a notification when 30 days are left, and again at 14.', textAlign: TextAlign.center, style: t.textTheme.bodySmall),
              ]);
            },
          ),
        ),
      ),
    );
  }
}

class _KindRow extends StatelessWidget {
  const _KindRow({required this.icon, required this.title, required this.subtitle, required this.selected, required this.onTap, this.warn = false, this.last = false});
  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final bool warn;
  final bool last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Semantics(
      selected: selected,
      child: AdminRow(
        icon: icon,
        title: title,
        subtitle: subtitle,
        last: last,
        onTap: onTap,
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (warn) const Padding(padding: EdgeInsets.only(right: 8), child: AdminBadge('Running low', warn: true)),
          Icon(selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, color: selected ? t.colorScheme.primary : t.colorScheme.onSurfaceVariant),
        ]),
      ),
    );
  }
}

// ------------------------------------------------------------------ the reports

/// A problem in the report: where it is, what it is, and why it's left out.
typedef UploadProblem = ({int? line, String what, String why});

/// The shared report layout (AF4, AF5): file, three numbers, the problems, Cancel / Save.
class _Report extends StatelessWidget {
  const _Report({
    required this.fileName,
    required this.size,
    required this.counts,
    required this.problems,
    required this.saveLabel,
    required this.busy,
    required this.onSave,
    this.notes = const [],
  });
  final String fileName;
  final String size;
  final List<(int, String)> counts;
  final List<UploadProblem> problems;
  final List<String> notes;
  final String saveLabel;
  final bool busy;
  final VoidCallback? onSave;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Check before saving')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
            AdminCard(children: [AdminRow(icon: Icons.description_outlined, title: fileName, subtitle: size, last: true)]),
            const SizedBox(height: 12),
            Row(children: [
              for (final (i, (n, label)) in counts.indexed) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    decoration: BoxDecoration(color: tk.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: tk.hairline)),
                    child: Column(children: [
                      Text('$n',
                          style: t.textTheme.headlineSmall?.copyWith(
                              color: i == counts.length - 1 && n > 0 ? tk.error : (i == 0 ? t.colorScheme.primary : null))),
                      Text(label, style: t.textTheme.bodySmall),
                    ]),
                  ),
                ),
              ],
            ]),
            for (final n in notes) AdminHint(n),
            if (problems.isNotEmpty) ...[
              const AdminEyebrow('Problems · not saved'),
              AdminCard(children: [
                for (final (i, p) in problems.take(200).indexed)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(border: i == problems.length - 1 || i == 199 ? null : Border(bottom: BorderSide(color: tk.hairline))),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SizedBox(width: 72, child: Text(p.line == null ? '' : 'Line ${p.line}', style: t.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600))),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(p.what, style: t.textTheme.bodyMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
                          Text(p.why, style: t.textTheme.bodySmall?.copyWith(color: tk.error)),
                        ]),
                      ),
                    ]),
                  ),
                if (problems.length > 200) AdminHint('and ${problems.length - 200} more'),
              ]),
            ],
            const SizedBox(height: 16),
            Text('Nothing is saved until you tap Save.', textAlign: TextAlign.center, style: t.textTheme.bodySmall),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: busy ? null : () => Navigator.pop(context, false), child: const Text('Cancel'))),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: busy ? null : onSave,
                  child: busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Text(saveLabel),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// AF4: what a verse file holds. New verses are saved; ones the list already has, repeats in
/// the file and references that aren't in the Bible are listed with their lines.
class VerseUploadReport extends StatefulWidget {
  const VerseUploadReport({super.key, required this.fileName, required this.lines, required this.replace});
  final String fileName;
  final List<FileLine> lines;
  final bool replace;

  @override
  State<VerseUploadReport> createState() => _VerseUploadReportState();
}

class _VerseUploadReportState extends State<VerseUploadReport> {
  late final Future<_VerseCheck> _check = _run();
  bool _busy = false;

  Future<_VerseCheck> _run() async {
    final admin = AppScope.read(context).repo.admin;
    final inList = widget.replace ? <String>{} : await admin.verseListRefs();
    final checked = await checkVerseLines([for (final l in widget.lines) l.text]);
    // checkVerseLines keeps the order but skips lines without a reference: match them up again.
    final byText = <String, List<int>>{};
    for (final l in widget.lines) {
      (byText[l.text] ??= []).add(l.line);
    }
    final fresh = <Map<String, String>>[];
    final problems = <UploadProblem>[];
    final firstLine = <String, int>{};
    var already = 0;
    for (final c in checked) {
      final lines = byText[c.line];
      final line = lines == null || lines.isEmpty ? null : lines.removeAt(0);
      if (c.problem != null) {
        problems.add((line: line, what: c.line, why: c.problem!));
        continue;
      }
      final key = c.ref!.toLowerCase();
      if (firstLine.containsKey(key)) {
        problems.add((line: line, what: '${c.ref} again', why: 'Same verse on line ${firstLine[key]}'));
        continue;
      }
      firstLine[key] = line ?? 0;
      if (inList.contains(key)) {
        already++;
        continue;
      }
      fresh.add({'ref': c.ref!, 'text': c.text!});
    }
    final skipped = widget.lines.length - checked.length;
    return _VerseCheck(fresh: fresh, already: already, problems: problems, skipped: skipped);
  }

  Future<void> _save(_VerseCheck c) async {
    setState(() => _busy = true);
    try {
      final r = await AppScope.read(context).repo.admin.saveVerseList(c.fresh, replace: widget.replace);
      adminChanged();
      if (!mounted) return;
      showToast(context, widget.replace ? 'The list now has ${r['count']} verses.' : 'Added ${r['added']} verses (${r['count']} in all).');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_VerseCheck>(
        future: _check,
        builder: (context, snap) {
          if (snap.hasError) {
            return Scaffold(appBar: BethelAppBar(title: const Text('Check before saving')), body: Center(child: Text(adminError(snap.error!))));
          }
          final c = snap.data;
          if (c == null) return Scaffold(appBar: BethelAppBar(title: const Text('Check before saving')), body: const Center(child: CircularProgressIndicator()));
          return _Report(
            fileName: widget.fileName,
            size: widget.lines.length == 1 ? '1 line' : '${widget.lines.length} lines',
            counts: [(c.fresh.length, 'new'), (c.already, 'already in the list'), (c.problems.length, 'problems')],
            problems: c.problems,
            notes: [
              if (c.skipped > 0) '${c.skipped} ${c.skipped == 1 ? 'line' : 'lines'} without a reference skipped (headings, Telugu, verse words).',
              if (widget.replace) 'Replace: the current list is set aside and a new round starts with these.',
            ],
            saveLabel: c.fresh.length == 1 ? 'Save 1 verse' : 'Save ${c.fresh.length} verses',
            busy: _busy,
            onSave: c.fresh.isEmpty ? null : () => _save(c),
          );
        },
      );
}

class _VerseCheck {
  _VerseCheck({required this.fresh, required this.already, required this.problems, required this.skipped});
  final List<Map<String, String>> fresh;
  final int already;
  final List<UploadProblem> problems;
  final int skipped;
}

/// AF5: what a trivia file holds, checked here (references) and on the server (everything
/// else, and repeats against the questions already in the bank).
class TriviaUploadReport extends StatefulWidget {
  const TriviaUploadReport({super.key, required this.fileName, required this.questions});
  final String fileName;
  final List<UploadQuestion> questions;

  @override
  State<TriviaUploadReport> createState() => _TriviaUploadReportState();
}

class _TriviaUploadReportState extends State<TriviaUploadReport> {
  late final Future<_TriviaCheck> _check = _run();
  bool _busy = false;

  /// Questions sent to the server (the ones that passed the checks here), by their index there.
  final List<UploadQuestion> _sent = [];

  Future<_TriviaCheck> _run() async {
    final local = <UploadProblem>[];
    for (final q in widget.questions) {
      final why = [...q.readProblems, if (refProblem(q.ref) case final p?) p];
      if (why.isEmpty) {
        _sent.add(q);
      } else {
        local.add((line: q.line, what: _label(q), why: why.join(' · ')));
      }
    }
    if (_sent.isEmpty) return _TriviaCheck(ready: 0, duplicates: 0, problems: local);
    final r = await AppScope.read(context).repo.admin.triviaUpload([for (final q in _sent) q.toJson()]);
    return _TriviaCheck(
      ready: (r['ready'] as num?)?.toInt() ?? 0,
      duplicates: (r['duplicates'] as num?)?.toInt() ?? 0,
      problems: [...local, ..._problems(r['problems']), ..._problems(r['repeats'])]..sort((a, b) => (a.line ?? 0).compareTo(b.line ?? 0)),
    );
  }

  String _label(UploadQuestion q) {
    final n = widget.questions.indexOf(q) + 1;
    final type = switch (q.type) { 'truefalse' => 'True or false', 'pickall' => 'Pick all', _ => 'One answer' };
    return q.q.isEmpty ? 'Q $n · $type' : 'Q $n · $type · ${q.q}';
  }

  List<UploadProblem> _problems(Object? list) => [
        if (list is List)
          for (final p in list.whereType<Map>())
            () {
              final i = (p['index'] as num?)?.toInt() ?? -1;
              final q = i >= 0 && i < _sent.length ? _sent[i] : null;
              return (
                line: q?.line ?? (p['line'] as num?)?.toInt(),
                what: q == null ? '${p['q'] ?? ''}' : _label(q),
                why: [for (final w in (p['why'] as List? ?? const [])) '$w'].join(' · '),
              );
            }(),
      ];

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      final r = await AppScope.read(context).repo.admin.triviaUpload([for (final q in _sent) q.toJson()], save: true);
      adminChanged();
      if (!mounted) return;
      final n = (r['saved'] as num?)?.toInt() ?? 0;
      showToast(context, n == 1 ? 'Saved 1 question.' : 'Saved $n questions.');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_TriviaCheck>(
        future: _check,
        builder: (context, snap) {
          if (snap.hasError) {
            return Scaffold(appBar: BethelAppBar(title: const Text('Check before saving')), body: Center(child: Text(adminError(snap.error!))));
          }
          final c = snap.data;
          if (c == null) return Scaffold(appBar: BethelAppBar(title: const Text('Check before saving')), body: const Center(child: CircularProgressIndicator()));
          final total = widget.questions.length;
          return _Report(
            fileName: widget.fileName,
            size: total == 1 ? '1 question' : '$total questions',
            counts: [(c.ready, 'ready'), (c.duplicates, 'already in'), (c.problems.length - c.duplicates, 'problems')],
            problems: c.problems,
            notes: [if (total == 0) 'No questions found. Check the file follows the template.'],
            saveLabel: c.ready == 1 ? 'Save 1 question' : 'Save ${c.ready} questions',
            busy: _busy,
            onSave: c.ready == 0 ? null : _save,
          );
        },
      );
}

class _TriviaCheck {
  _TriviaCheck({required this.ready, required this.duplicates, required this.problems});
  final int ready;
  final int duplicates;
  final List<UploadProblem> problems;
}
