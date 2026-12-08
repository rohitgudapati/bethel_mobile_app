import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/theme.dart';
import '../bible/bible_text.dart';
import '../widgets/common.dart';
import 'admin_store.dart';
import 'admin_ui.dart';
import '../widgets/bethel_app_bar.dart';

/// Church admin › Trivia (wireframes 12i and 12i-2): reported questions, insights, and new
/// questions. The bank is `questionBank/{id}` {q, type, choices, answer, ref, level, status,
/// usedOn}; `answer` is the right choice's index, or for "pick all" a bitmask of right choices.
class TriviaAdminScreen extends StatefulWidget {
  const TriviaAdminScreen({super.key});

  @override
  State<TriviaAdminScreen> createState() => _TriviaAdminScreenState();
}

class _TriviaAdminScreenState extends State<TriviaAdminScreen> {
  late Future<List<AdminDoc>> _reported = _loadReported();
  late Future<Map<String, dynamic>> _insights = AppScope.read(context).repo.admin.triviaInsights();

  Future<List<AdminDoc>> _loadReported() => AppScope.read(context).repo.admin.list('questionBank', where: {'status': 'reported'}, limit: 100);

  void _reload() {
    setState(() {
      _reported = _loadReported();
      _insights = AppScope.read(context).repo.admin.triviaInsights();
    });
  }

  Future<void> _set(AdminDoc d, Map<String, Object?> data, String summary) async {
    try {
      await AppScope.read(context).repo.admin.save('questionBank', d.id, data, summary: summary);
      if (mounted) _reload();
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    }
  }

  Future<void> _fix(AdminDoc d) async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => QuestionEditScreen(existing: d)));
    if (saved == true && mounted) _reload();
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: BethelAppBar(
            title: const Text('Trivia'),
            bottom: const TabBar(tabs: [Tab(text: 'Reported'), Tab(text: 'Insights')]),
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () async {
              final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const QuestionEditScreen()));
              if (saved == true && mounted) _reload();
            },
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add a question'),
          ),
          body: TabBarView(children: [_reportedTab(), _insightsTab()]),
        ),
      );

  Widget _reportedTab() => FutureBuilder<List<AdminDoc>>(
        future: _reported,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(adminError(snap.error!))));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          if (snap.data!.isEmpty) {
            return const Padding(
              padding: EdgeInsets.all(32),
              child: Text('No reported questions. When members report one, or almost nobody gets it right, it comes here and stops being used.',
                  textAlign: TextAlign.center),
            );
          }
          return ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 96), children: [
            for (final d in snap.data!) _questionCard(d),
          ]);
        },
      );

  Widget _questionCard(AdminDoc d) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final choices = d.strings('choices');
    final answer = d.integer('answer');
    final pickAll = d.str('type') == 'pickall';
    bool right(int i) => pickAll ? (answer >> i) & 1 == 1 : i == answer;
    final q = d.str('q');
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AdminCard(padding: const EdgeInsets.all(14), children: [
        Row(children: [
          Icon(Icons.flag_outlined, size: 16, color: tk.brassText),
          const SizedBox(width: 6),
          Expanded(child: Text(d.str('reportedReason', 'Reported'), style: TextStyle(color: tk.brassText, fontWeight: FontWeight.w600, fontSize: 13))),
        ]),
        const SizedBox(height: 6),
        Text(q, style: t.textTheme.titleSmall),
        Text(d.str('ref'), style: t.textTheme.bodySmall),
        const SizedBox(height: 6),
        for (final (i, c) in choices.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              Icon(right(i) ? Icons.check_circle_rounded : Icons.circle_outlined, size: 16, color: right(i) ? t.colorScheme.primary : t.colorScheme.outline),
              const SizedBox(width: 8),
              Expanded(child: Text(c, style: TextStyle(fontWeight: right(i) ? FontWeight.w600 : FontWeight.w400))),
            ]),
          ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: FilledButton(onPressed: () => _fix(d), child: const Text('Fix'))),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton(
              onPressed: () => _set(d, {'status': 'ready', 'reports': 0, 'reportedReason': null}, 'Kept the trivia question “$q”'),
              child: const Text('It’s right'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: t.colorScheme.error),
              onPressed: () => _set(d, {'status': 'retired'}, 'Retired the trivia question “$q”'),
              child: const Text('Retire'),
            ),
          ),
        ]),
      ]),
    );
  }

  Widget _insightsTab() => FutureBuilder<Map<String, dynamic>>(
        future: _insights,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(adminError(snap.error!))));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          return _Insights(data: snap.data!);
        },
      );
}

class _Insights extends StatelessWidget {
  const _Insights({required this.data});
  final Map<String, dynamic> data;

  static int _i(Object? v) => (v as num?)?.round() ?? 0;

  Widget _stat(BuildContext context, String value, String label, {String? note}) {
    final t = Theme.of(context);
    return Expanded(
      child: AdminCard(padding: const EdgeInsets.all(14), children: [
        Text(value, style: t.textTheme.headlineSmall),
        Text(label, style: t.textTheme.bodySmall),
        if (note != null) Text(note, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.colorScheme.primary)),
      ]),
    );
  }

  Widget _bar(BuildContext context, String label, int value, int max, {Color? color}) {
    final t = Theme.of(context);
    final pct = max == 0 ? 0.0 : value / max;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        SizedBox(width: 120, child: Text(label, style: const TextStyle(fontSize: 14))),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: LinearProgressIndicator(value: pct, minHeight: 10, color: color ?? t.colorScheme.primary, backgroundColor: t.colorScheme.surfaceContainerHigh),
          ),
        ),
        SizedBox(width: 52, child: Text('$value', textAlign: TextAlign.right, style: t.textTheme.bodySmall)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final w = (data['thisWeek'] as Map?) ?? const {};
    final weekly = [for (final e in (data['weekly'] as List? ?? const [])) if (e is Map) e];
    final hardest = [for (final e in (data['hardest'] as List? ?? const [])) if (e is Map) e];
    final bank = (data['bank'] as Map?) ?? const {};
    final byType = (bank['byType'] as Map?) ?? const {};
    final byPart = (bank['byPart'] as Map?) ?? const {};
    final players = _i(w['players']), last = _i(w['lastWeekPlayers']);
    final peak = w['peakHour'] is num ? _i(w['peakHour']) : null;
    final maxWeek = weekly.fold<int>(1, (m, e) => _i(e['players']) > m ? _i(e['players']) : m);
    final partMax = byPart.values.fold<int>(1, (m, v) => _i(v) > m ? _i(v) : m);
    final typeTotal = byType.values.fold<int>(0, (s, v) => s + _i(v));
    final thin = byPart.entries.where((e) => partMax > 0 && _i(e.value) < partMax * 0.25).map((e) => e.key).toList();
    String hour(int h) => '${h % 12 == 0 ? 12 : h % 12}–${(h + 1) % 12 == 0 ? 12 : (h + 1) % 12} ${h + 1 < 12 || h + 1 == 24 ? 'AM' : 'PM'}';
    return ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 96), children: [
      Text(data['example'] == true ? 'Example numbers (demo).' : 'Totals and percentages only, never one person’s answers.', style: t.textTheme.bodySmall),
      const AdminEyebrow('This week'),
      Row(children: [
        _stat(context, '$players', 'people played', note: last == 0 ? null : '${players >= last ? '+' : ''}${players - last} vs last week'),
        const SizedBox(width: 10),
        _stat(context, '${(100 * ((w['finishRate'] as num?) ?? 0)).round()}%', 'finished all 5'),
      ]),
      const SizedBox(height: 10),
      Row(children: [
        _stat(context, ((w['avgScore'] as num?) ?? 0).toStringAsFixed(1), 'average score out of 5'),
        const SizedBox(width: 10),
        _stat(context, peak == null ? '–' : hour(peak), 'when most play'),
      ]),
      const AdminEyebrow('Players per week'),
      AdminCard(padding: const EdgeInsets.fromLTRB(12, 16, 12, 12), children: [
        SizedBox(
          height: 140,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (final (i, e) in weekly.indexed)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                    Text('${_i(e['players'])}', style: t.textTheme.labelSmall),
                    const SizedBox(height: 4),
                    Container(
                      height: 90 * _i(e['players']) / maxWeek,
                      decoration: BoxDecoration(
                        color: i == weekly.length - 1 ? t.colorScheme.primary : t.colorScheme.primary.withValues(alpha: 0.35),
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text('${e['week']}', style: t.textTheme.labelSmall, maxLines: 1, overflow: TextOverflow.clip),
                  ]),
                ),
              ),
          ]),
        ),
      ]),
      if (hardest.isNotEmpty) ...[
        const AdminEyebrow('Hardest this week'),
        AdminCard(children: [
          for (final (i, h) in hardest.indexed)
            AdminRow(
              title: '${h['q']}',
              subtitle: '${h['ref']} · ${_i(h['answered'])} answered',
              trailing: Text('${_i(h['percent'])}% right',
                  style: TextStyle(fontWeight: FontWeight.w600, color: _i(h['percent']) < 50 ? t.colorScheme.error : t.colorScheme.primary)),
              last: i == hardest.length - 1,
            ),
        ]),
        const AdminHint('Very low scores often mean a question is worded badly.'),
      ],
      const AdminEyebrow('Question bank'),
      Row(children: [
        _stat(context, '${_i(bank['total'])}', 'questions'),
        const SizedBox(width: 10),
        _stat(context, '${_i(bank['unused'])}', 'not used yet', note: 'about ${_i(bank['daysLeft'])} days'),
      ]),
      const SizedBox(height: 10),
      AdminCard(padding: const EdgeInsets.all(14), children: [
        _bar(context, 'One answer', _i(byType['one']), typeTotal),
        _bar(context, 'True or false', _i(byType['truefalse']), typeTotal),
        _bar(context, 'Pick all', _i(byType['pickall']), typeTotal),
      ]),
      const SizedBox(height: 10),
      AdminCard(padding: const EdgeInsets.all(14), children: [
        Text('BY PART OF THE BIBLE', style: t.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        for (final e in byPart.entries) _bar(context, '${e.key}', _i(e.value), partMax, color: thin.contains(e.key) ? tk.brassText : null),
        if (thin.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text('Write more about: ${thin.join(', ')}', style: TextStyle(color: tk.brassText, fontWeight: FontWeight.w600)),
        ],
      ]),
    ]);
  }
}

enum _Type { one, truefalse, pickall }

/// Add a question, or fix a reported one.
class QuestionEditScreen extends StatefulWidget {
  const QuestionEditScreen({super.key, this.existing});
  final AdminDoc? existing;

  @override
  State<QuestionEditScreen> createState() => _QuestionEditScreenState();
}

class _QuestionEditScreenState extends State<QuestionEditScreen> {
  final _form = GlobalKey<FormState>();
  AdminDoc? get _d => widget.existing;
  late _Type _type = switch (_d?.str('type')) { 'truefalse' => _Type.truefalse, 'pickall' => _Type.pickall, _ => _Type.one };
  late final _q = TextEditingController(text: _d?.str('q') ?? '');
  late final _ref = TextEditingController(text: _d?.str('ref') ?? '');
  late final List<TextEditingController> _choices = [
    for (var i = 0; i < 4; i++) TextEditingController(text: i < (_d?.strings('choices').length ?? 0) ? _d!.strings('choices')[i] : ''),
  ];
  late int _answer = _d?.integer('answer') ?? 0; // index, or bitmask for pick all
  late String _level = _d?.str('level').isNotEmpty == true ? _d!.str('level') : 'medium';
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_q, _ref, ..._choices]) {
      c.dispose();
    }
    super.dispose();
  }

  List<String> get _choiceTexts => _type == _Type.truefalse ? const ['True', 'False'] : [for (final c in _choices) c.text.trim()].where((c) => c.isNotEmpty).toList();

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final choices = _choiceTexts;
    if (_type != _Type.truefalse && choices.length < (_type == _Type.pickall ? 3 : 2)) {
      showToast(context, _type == _Type.pickall ? 'Give at least 3 choices.' : 'Give at least 2 choices.');
      return;
    }
    if (choices.toSet().length != choices.length) {
      showToast(context, 'Two choices are the same.');
      return;
    }
    if (_type == _Type.pickall ? (_answer == 0 || _answer >= (1 << choices.length)) : (_answer < 0 || _answer >= choices.length)) {
      showToast(context, _type == _Type.pickall ? 'Tick every right choice.' : 'Tick the right choice.');
      return;
    }
    setState(() => _busy = true);
    final q = _q.text.trim();
    final data = <String, Object?>{
      'q': q,
      'type': _type.name,
      'choices': choices,
      'answer': _answer,
      'ref': _ref.text.trim(),
      'level': _level,
      'status': 'ready',
      'usedOn': null,
      if (_d != null) ...{'reports': 0, 'reportedReason': null},
      if (_d == null) ...{'source': 'admin', 'createdAt': DateTime.now()},
    };
    try {
      await AppScope.read(context).repo.admin.save('questionBank', _d?.id ?? '', data,
          summary: _d == null ? 'Added the trivia question “$q”' : 'Fixed the trivia question “$q”');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = _type == _Type.truefalse ? 2 : 4;
    return Scaffold(
      appBar: BethelAppBar(title: Text(_d == null ? 'Add a question' : 'Fix the question')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
          AdminChoice<_Type>(
            label: 'Type',
            options: const {_Type.one: 'One answer', _Type.truefalse: 'True or false', _Type.pickall: 'Pick all'},
            value: _type,
            onChanged: (v) => setState(() {
              _type = v;
              _answer = v == _Type.pickall ? 0 : 0;
            }),
          ),
          AdminField(label: 'Question', controller: _q, maxLines: 3, validator: (v) => requiredText(v, 'The question')),
          AdminLabel(_type == _Type.pickall ? 'Choices (tick every right one)' : 'Choices (tick the right one)'),
          for (var i = 0; i < count; i++)
            Row(children: [
              if (_type == _Type.pickall)
                Checkbox(value: (_answer >> i) & 1 == 1, onChanged: (v) => setState(() => _answer ^= 1 << i))
              else
                Radio<int>(value: i, groupValue: _answer, onChanged: (v) => setState(() => _answer = v ?? 0)),
              Expanded(
                child: _type == _Type.truefalse
                    ? Text(i == 0 ? 'True' : 'False', style: const TextStyle(fontSize: 16))
                    : TextFormField(controller: _choices[i], decoration: InputDecoration(hintText: 'Choice ${i + 1}${i >= 2 ? ' (optional)' : ''}')),
              ),
            ]),
          AdminField(
            label: 'Bible verse',
            controller: _ref,
            hint: 'Daniel 6:16',
            help: 'The app checks the verse exists.',
            validator: (v) => v.isEmpty ? 'Every question needs its verse.' : (parseBibleRef(v) == null ? 'That verse wasn’t found. Write it like “1 Kings 6:38”.' : null),
          ),
          AdminChoice<String>(label: 'How hard', options: const {'easy': 'Easy', 'medium': 'Medium', 'hard': 'Hard'}, value: _level, onChanged: (v) => setState(() => _level = v)),
          AdminSaveButton(label: _d == null ? 'Add question' : 'Save and use again', busy: _busy, onPressed: _save),
        ]),
      ),
    );
  }
}
