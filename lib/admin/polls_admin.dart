import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/clock.dart';
import '../home/schedule.dart';
import '../widgets/bethel_app_bar.dart';
import '../widgets/common.dart';
import 'admin_store.dart';
import 'admin_ui.dart';
import 'notify_phones.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
String _when(DateTime d) => '${_days[d.weekday - 1]}, ${_months[d.month - 1]} ${d.day} · ${clockTime(d)}';

/// One number per option from a poll document's counts.
List<int> pollCountsOf(AdminDoc d) =>
    [for (final v in (d.data['counts'] is List ? d.data['counts'] as List : const [])) (v as num?)?.toInt() ?? 0];

/// Church admin › Quick polls (wireframe AG5): open and closed polls with their results,
/// and New poll. Members answer on Home; only the counts are kept, never who chose what.
class PollsAdminScreen extends StatefulWidget {
  const PollsAdminScreen({super.key});

  @override
  State<PollsAdminScreen> createState() => _PollsAdminScreenState();
}

class _PollsAdminScreenState extends State<PollsAdminScreen> {
  late Future<List<AdminDoc>> _polls = _load();

  Future<List<AdminDoc>> _load() => AppScope.read(context).repo.admin.list('polls', orderBy: 'createdAt', descending: true, limit: 30);

  Future<void> _new() async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const NewPollScreen()));
    if (saved == true && mounted) setState(() {
        _polls = _load();
      });
  }

  Future<void> _delete(AdminDoc d) async {
    final total = pollCountsOf(d).fold(0, (a, b) => a + b);
    if (!await adminConfirm(context,
        title: 'Delete “${d.str('question')}”?',
        message: [
          'It leaves Home and this list${total > 0 ? ', with its $total ${total == 1 ? 'answer' : 'answers'}' : ''}.',
          'You can put it back from Recently deleted for 30 days.',
        ].join(' '),
        action: 'Delete',
        destructive: true)) {
      return;
    }
    if (!mounted) return;
    try {
      await AppScope.read(context).repo.admin.remove('polls', d.id, summary: 'Deleted the poll “${d.str('question')}”');
      if (mounted) {
        showToast(context, 'Deleted.');
        setState(() {
          _polls = _load();
        });
      }
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    }
  }

  Future<void> _edit(AdminDoc d) async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => NewPollScreen(editing: d)));
    if (saved == true && mounted) setState(() {
        _polls = _load();
      });
  }

  Future<void> _close(AdminDoc d) async {
    if (!await adminConfirm(context,
        title: 'Close “${d.str('question')}”?', message: 'Members can’t answer any more. It leaves Home; the results stay here.', action: 'Close poll')) {
      return;
    }
    if (!mounted) return;
    try {
      await AppScope.read(context).repo.admin.save('polls', d.id, {'closesAt': appNow()}, summary: 'Closed the poll “${d.str('question')}”');
      if (mounted) setState(() {
        _polls = _load();
      });
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Quick polls')),
      floatingActionButton: FloatingActionButton.extended(onPressed: _new, icon: const Icon(Icons.add_rounded), label: const Text('New poll')),
      body: FutureBuilder<List<AdminDoc>>(
        future: _polls,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(adminError(snap.error!))));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final now = appNow();
          if (snap.data!.isEmpty) {
            return const Padding(
              padding: EdgeInsets.all(32),
              child: Text('No polls yet. Ask something simple, like which Saturday suits the picnic. It shows on Home until it closes.',
                  textAlign: TextAlign.center),
            );
          }
          return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 96), children: [
            for (final d in snap.data!) ...[
              _PollResults(doc: d, open: d.date('closesAt')?.isAfter(now) == true, onClose: () => _close(d), onEdit: () => _edit(d), onDelete: () => _delete(d)),
              const SizedBox(height: 12),
            ],
            Text('Only the totals are kept. Nobody, admins included, can see who chose what.', style: t.textTheme.bodySmall),
          ]);
        },
      ),
    );
  }
}

class _PollResults extends StatelessWidget {
  const _PollResults({required this.doc, required this.open, required this.onClose, required this.onEdit, required this.onDelete});
  final AdminDoc doc;
  final bool open;
  final VoidCallback onClose;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final options = doc.strings('options');
    final counts = pollCountsOf(doc);
    final total = counts.fold(0, (a, b) => a + b);
    final closes = doc.date('closesAt');
    return AdminCard(padding: const EdgeInsets.fromLTRB(16, 14, 16, 8), children: [
      Row(children: [
        Expanded(child: Text(doc.str('question'), style: t.textTheme.titleMedium)),
        AdminBadge(open ? 'Open' : 'Closed', warn: !open),
      ]),
      const SizedBox(height: 4),
      Text([
        total == 1 ? '1 answer' : '$total answers',
        if (closes != null) '${open ? 'closes' : 'closed'} ${_when(closes)}',
      ].join(' · '), style: t.textTheme.bodySmall),
      const SizedBox(height: 10),
      for (final (i, o) in options.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            Expanded(child: Text(o)),
            Text(total == 0 ? '0' : '${i < counts.length ? counts[i] : 0} · ${((i < counts.length ? counts[i] : 0) * 100 / total).round()}%',
                style: t.textTheme.bodySmall),
          ]),
        ),
      // A Wrap, not a Row: with large text the three buttons go on two lines instead of overflowing.
      Wrap(alignment: WrapAlignment.spaceBetween, children: [
        TextButton(onPressed: onEdit, child: const Text('Edit')),
        if (open) TextButton(onPressed: onClose, child: const Text('Close now')),
        TextButton(
          onPressed: onDelete,
          style: TextButton.styleFrom(foregroundColor: t.colorScheme.error),
          child: const Text('Delete'),
        ),
      ]),
    ]);
  }
}

/// New poll: a question, 2 to 5 answers, when it closes, and whether members see results.
/// With [editing]: the same form for a poll nobody has answered yet.
class NewPollScreen extends StatefulWidget {
  const NewPollScreen({super.key, this.editing});
  final AdminDoc? editing;

  @override
  State<NewPollScreen> createState() => _NewPollScreenState();
}

class _NewPollScreenState extends State<NewPollScreen> {
  final _form = GlobalKey<FormState>();
  late final AdminDoc? _editing = widget.editing;
  late final _question = TextEditingController(text: _editing?.str('question') ?? '');
  late final _options = _editing == null
      ? [TextEditingController(), TextEditingController()]
      : [for (final o in _editing!.strings('options')) TextEditingController(text: o)];
  late DateTime _closes = _editing?.date('closesAt') ?? _defaultClose();
  late bool _showResults = _editing?.data['showResults'] != false;

  /// Notify phones: a poll sends nothing unless an admin asks.
  late PushChoice _push = PushChoice.from(_editing?.data);
  late final bool _sentNow = _editing?.data['notices'] is Map && (_editing!.data['notices'] as Map)['now'] == true;
  bool _sendAgain = false;
  bool _busy = false;

  /// Answers people have already chosen: they can be reworded, not removed (a member's choice
  /// is kept by its place in the list). New answers can still be added.
  late final int _answered = _editing == null ? 0 : pollCountsOf(_editing!).fold(0, (a, b) => a + b);
  late final int _kept = _answered > 0 ? _editing!.strings('options').length : 0;

  /// Next Sunday at 9 PM (a week from today if today is Sunday).
  static DateTime _defaultClose() {
    final now = appNow();
    final add = (DateTime.sunday - now.weekday) % 7;
    final d = now.add(Duration(days: add == 0 ? 7 : add));
    return DateTime(d.year, d.month, d.day, 21);
  }

  @override
  void dispose() {
    _question.dispose();
    for (final c in _options) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickClose() async {
    final now = appNow();
    final d = await showDatePicker(context: context, initialDate: _closes.isBefore(now) ? now : _closes, firstDate: now, lastDate: now.add(const Duration(days: 60)));
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_closes));
    if (t == null) return;
    final at = DateTime(d.year, d.month, d.day, t.hour, t.minute);
    if (!at.isAfter(now)) {
      if (mounted) showToast(context, 'Pick a time later than now.');
      return;
    }
    setState(() => _closes = at);
  }

  Future<void> _publish() async {
    if (!_form.currentState!.validate()) return;
    final answers = [for (final c in _options) c.text.trim()].where((a) => a.isNotEmpty).toList();
    if (answers.length < 2) {
      showToast(context, 'Add at least two answers.');
      return;
    }
    if (answers.toSet().length != answers.length) {
      showToast(context, 'Two answers are the same.');
      return;
    }
    final q = _question.text.trim();
    final editing = _editing;
    if (editing == null &&
        !await adminConfirm(context,
            title: 'Publish this poll?', message: 'It shows on Home for members until ${_when(_closes)}. You can close it sooner.', action: 'Publish')) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      final admin = AppScope.read(context).repo.admin;
      if (editing != null) {
        // Someone may have answered while this was open: then no answer may go.
        final now = await admin.get('polls', editing.id) ?? editing;
        final counts = pollCountsOf(now);
        final total = counts.fold(0, (a, b) => a + b);
        final before = now.strings('options');
        if (total > 0 && (answers.length < before.length || [for (final o in _options.take(before.length)) o.text.trim()].any((a) => a.isEmpty))) {
          if (mounted) showToast(context, 'People have answered, so no answer can be taken out. You can reword them or add new ones.');
          return;
        }
        await admin.save(
          'polls',
          editing.id,
          {
            'question': q,
            'options': answers,
            'closesAt': _closes,
            'showResults': _showResults,
            // Votes stay; new answers start at 0.
            'counts': [for (var i = 0; i < answers.length; i++) total > 0 && i < counts.length ? counts[i] : 0],
            'total': total,
            ..._push.fields(sendAgain: _sendAgain),
          },
          summary: 'Edited the poll “$q”',
        );
        if (!mounted) return;
        showToast(context, 'Saved.');
        Navigator.pop(context, true);
        return;
      }
      await admin.save(
        'polls',
        '',
        {
          'question': q,
          'options': answers,
          'closesAt': _closes,
          'showResults': _showResults,
          'counts': List<int>.filled(answers.length, 0),
          'total': 0,
          'createdAt': appNow(),
          ..._push.fields(),
        },
        summary: 'Asked the poll “$q”',
      );
      if (!mounted) return;
      showToast(context, 'Published. It’s on Home now.');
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
    return Scaffold(
      appBar: BethelAppBar(title: Text(_editing == null ? 'New poll' : 'Edit poll')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
          AdminField(
            label: 'Question',
            controller: _question,
            maxLength: 90,
            hint: 'Which Saturday for the picnic?',
            validator: (v) => requiredText(v, 'A question'),
          ),
          const AdminEyebrow('Answers · 2 to 5'),
          if (_answered > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AdminHint(
                '$_answered ${_answered == 1 ? 'person has' : 'people have'} answered. Fix spelling only, don’t change what an answer means: '
                'their choice stays with it. To ask something different, delete this poll and ask a new one.',
              ),
            ),
          for (final (i, c) in _options.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                Expanded(
                  child: TextFormField(
                    controller: c,
                    maxLength: 40,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(hintText: 'Answer ${i + 1}', counterText: ''),
                  ),
                ),
                if (_options.length > 2 && i >= _kept)
                  IconButton(
                    tooltip: 'Remove answer ${i + 1}',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => setState(() => _options.removeAt(i).dispose()),
                  ),
              ]),
            ),
          if (_options.length < 5)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _options.add(TextEditingController())),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add an answer'),
              ),
            ),
          AdminPickerField(label: 'Closes', value: _when(_closes), onTap: _pickClose),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Show results to members'),
            subtitle: const Text('After they answer'),
            value: _showResults,
            onChanged: (v) => setState(() => _showResults = v),
          ),
          Text('Members answer on Home. Only the totals are kept: nobody can see who chose what.', style: t.textTheme.bodySmall),
          NotifyPhonesSection(
            value: _push,
            onChanged: (v) => setState(() => _push = v),
            times: const [PushTime.now],
            previewTitle: 'A new poll',
            previewBody: '${_question.text.trim()} Tap to answer.'.trim(),
            sentNow: _sentNow && !_sendAgain,
            onSendAgain: () => setState(() => _sendAgain = true),
          ),
          AdminSaveButton(label: _editing == null ? 'Publish' : 'Save changes', busy: _busy, onPressed: _publish),
        ]),
      ),
    );
  }
}
