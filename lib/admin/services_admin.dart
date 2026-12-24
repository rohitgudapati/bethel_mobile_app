import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../app/app_state.dart';
import '../data/models.dart';
import '../home/meetings.dart' show meetingKind;
import '../home/schedule.dart' show ScheduleRule;
import '../widgets/common.dart';
import 'admin_store.dart';
import 'admin_ui.dart';
import 'notify_phones.dart';
import 'schedule_text.dart';
import '../widgets/bethel_app_bar.dart';

/// Church admin › Services: the weekly meetings ("This week at Bethel", service pages,
/// reminders).
class ServicesAdminScreen extends StatefulWidget {
  const ServicesAdminScreen({super.key});

  @override
  State<ServicesAdminScreen> createState() => _ServicesAdminScreenState();
}

class _ServicesAdminScreenState extends State<ServicesAdminScreen> {
  late Future<List<AdminDoc>> _services = _load();

  Future<List<AdminDoc>> _load() => AppScope.read(context).repo.admin.list('services', orderBy: 'order');

  Future<void> _open([AdminDoc? d, int nextOrder = 0]) async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => ServiceEditScreen(existing: d, order: nextOrder)));
    if (saved == true && mounted) setState(() { _services = _load(); });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: BethelAppBar(title: const Text('Services')),
        body: FutureBuilder<List<AdminDoc>>(
          future: _services,
          builder: (context, snap) {
            if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(adminError(snap.error!))));
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final list = snap.data!;
            final next = list.isEmpty ? 0 : list.map((d) => d.integer('order')).reduce((a, b) => a > b ? a : b) + 1;
            return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 40), children: [
              Text('Times, repeats and reminders. Members see changes at once.', style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 12),
              AdminCard(children: [
                for (final (i, d) in list.indexed)
                  AdminRow(
                    icon: Icons.schedule_rounded,
                    title: d.str('name'),
                    subtitle: d.flag('paused')
                        ? 'Paused · not shown in the app'
                        : (ScheduleRule.ofService(d.data)?.isOver(DateTime.now()) ?? false)
                            ? 'Past · no longer in the app'
                            : (ScheduleSpec.from(d.data)?.text ?? d.str('schedule')),
                    onTap: () => _open(d, next),
                    last: i == list.length - 1,
                  ),
              ]),
              const SizedBox(height: 16),
              OutlinedButton.icon(onPressed: () => _open(null, next), icon: const Icon(Icons.add_rounded), label: const Text('Add a service')),
            ]);
          },
        ),
      );
}

enum _Where { church, online, phone, both }

const _platforms = {'zoom': 'Zoom', 'meet': 'Google Meet', 'whatsapp': 'WhatsApp', 'teams': 'Microsoft Teams', 'youtube': 'YouTube Live', 'other': 'Other'};

/// Wireframe 12e: pickers for every part of the schedule, so it can't be typed wrong.
class ServiceEditScreen extends StatefulWidget {
  const ServiceEditScreen({super.key, this.existing, this.order = 0});
  final AdminDoc? existing;
  final int order;

  @override
  State<ServiceEditScreen> createState() => _ServiceEditScreenState();
}

class _ServiceEditScreenState extends State<ServiceEditScreen> {
  final _form = GlobalKey<FormState>();
  AdminDoc? get _d => widget.existing;
  late final _name = TextEditingController(text: _d?.str('name') ?? '');
  late final _about = TextEditingController(text: _d?.str('description') ?? '');
  late final _zoom = TextEditingController(text: _d?.str('joinUrl') ?? '');
  late final _meetingId = TextEditingController(text: _d?.str('meetingId') ?? '');
  late final _passcode = TextEditingController(text: _d?.str('passcode') ?? '');
  late final _phone = TextEditingController(text: _d?.str('phone') ?? '');
  late final _pin = TextEditingController(text: _d?.str('pin') ?? '');
  late String _platform = _platforms.containsKey(_d?.str('platform')) ? _d!.str('platform') : 'zoom';
  late ScheduleSpec _spec = (widget.existing == null ? null : ScheduleSpec.from(widget.existing!.data)) ?? const ScheduleSpec();
  late _Where _where = switch (_d?.str('where')) {
    'online' => _Where.online,
    'phone' => _Where.phone,
    'both' => _Where.both,
    _ => (_d?.str('joinUrl') ?? '').isNotEmpty ? _Where.online : _Where.church,
  };
  late String _image = _d?.str('image') ?? '';
  late List<String> _reminders = ChurchService.readReminders(_d?.data['reminders']);

  /// Notify phones: nothing unless an admin asks (reminders are separate, on each phone).
  late PushChoice _push = PushChoice.from(_d?.data);
  late final bool _sentNow = _d?.data['notices'] is Map && (_d!.data['notices'] as Map)['now'] == true;
  bool _sendAgain = false;

  static String _ordinal(int n) => const {1: '1st', 2: '2nd', 3: '3rd', 4: '4th'}[n] ?? '1st';

  Future<void> _pickDayOfMonth() async {
    final day = await showModalBottomSheet<int>(
      context: context,
      builder: (context) => SafeArea(
        child: GridView.count(
          crossAxisCount: 7,
          shrinkWrap: true,
          padding: const EdgeInsets.all(16),
          children: [
            for (var d = 1; d <= 31; d++)
              TextButton(key: ValueKey('day-$d'), onPressed: () => Navigator.pop(context, d), child: Text('$d')),
          ],
        ),
      ),
    );
    if (day != null) setState(() => _spec = _spec.copyWith(dayOfMonth: day));
  }

  Future<void> _pickStart() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _spec.rule.start!,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2),
      selectableDayPredicate: (d) => d.weekday == _spec.weekday,
    );
    if (d != null) setState(() => _spec = _spec.copyWith(start: d));
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _spec.date.isBefore(DateTime(now.year, now.month, now.day)) ? now : _spec.date,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 2),
    );
    if (d != null) setState(() => _spec = _spec.copyWith(onDate: d, weekday: d.weekday));
  }

  /// The other services, for "Instead of" (a one-time service that replaces the regular one).
  late final Future<List<AdminDoc>> _others = AppScope.read(context).repo.admin.list('services', orderBy: 'order').then(
        (l) => [for (final d in l) if (d.id != _d?.id && !d.flag('paused') && (ScheduleSpec.from(d.data)?.repeat ?? Repeat.weekly) != Repeat.once) d],
      );

  /// Services to skip on the one-time date (by id).
  final _insteadOf = <String>{};

  /// Monthly: the weekly services it replaces on its day (by name). Saved before build 20:
  /// the ones of the same kind, as the app guessed until now, so nothing changes on saving.
  late final Set<String> _monthlyInstead = {
    if (_d?.data['insteadOf'] is List) for (final x in _d!.data['insteadOf'] as List) '$x',
  };
  bool _guessed = false;

  Widget _monthlyInsteadSection() => FutureBuilder<List<AdminDoc>>(
        future: _others,
        builder: (context, snap) {
          final weekly = [
            for (final d in snap.data ?? const <AdminDoc>[])
              if (ScheduleSpec.from(d.data) case final spec? when spec.repeat == Repeat.weekly && (_spec.byDayOfMonth || spec.weekday == _spec.weekday)) d,
          ];
          if (weekly.isEmpty) return const SizedBox.shrink();
          if (!_guessed && _d != null && _d!.data['insteadOf'] is! List) {
            _guessed = true;
            final kind = meetingKind(_d!.str('name'));
            if (kind != null) _monthlyInstead.addAll([for (final d in weekly) if (meetingKind(d.str('name')) == kind) d.str('name')]);
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const AdminLabel('Instead of'),
            for (final d in weekly)
              CheckboxListTile(
                key: ValueKey('monthly-instead-${d.id}'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(d.str('name')),
                subtitle: const Text('Skip it on this meeting’s day'),
                value: _monthlyInstead.contains(d.str('name')),
                onChanged: (v) => setState(() => v == true ? _monthlyInstead.add(d.str('name')) : _monthlyInstead.remove(d.str('name'))),
              ),
            const AdminHint('Ticked: that day members see only this meeting. Nothing is skipped by guessing.'),
          ]);
        },
      );

  /// Regular services that happen on [day] (and aren't skipped already).
  static List<AdminDoc> _sameDay(List<AdminDoc> others, DateTime day) => [
        for (final d in others)
          if (ScheduleSpec.from(d.data) case final spec?)
            if (spec.rule.upcoming(day, count: 1).firstOrNull case (final on, _, false) when ScheduleRule.key(on) == ScheduleRule.key(day)) d,
      ];

  Widget _insteadOfSection(ThemeData t) => FutureBuilder<List<AdminDoc>>(
        future: _others,
        builder: (context, snap) {
          final same = _sameDay(snap.data ?? const [], _spec.date);
          if (same.isEmpty) return const SizedBox.shrink();
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const AdminLabel('Instead of'),
            for (final d in same)
              CheckboxListTile(
                key: ValueKey('instead-${d.id}'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(d.str('name')),
                subtitle: Text('${ScheduleSpec.from(d.data)?.text ?? d.str('schedule')} · skip it that day'),
                value: _insteadOf.contains(d.id),
                onChanged: (v) => setState(() => v == true ? _insteadOf.add(d.id) : _insteadOf.remove(d.id)),
              ),
            const AdminHint('Ticked: members see only this service that day. Leave it unticked if both happen.'),
          ]);
        },
      );

  Future<void> _editReminders() async {
    final next = await Navigator.push<List<String>>(
      context,
      MaterialPageRoute(builder: (_) => ServiceRemindersScreen(name: _name.text.trim(), spec: _spec, reminders: _reminders)),
    );
    if (next != null) setState(() => _reminders = next);
  }

  bool get _online => _where == _Where.online || _where == _Where.both;
  late bool _paused = _d?.flag('paused') ?? false;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_name, _about, _zoom, _meetingId, _passcode, _phone, _pin]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickTime({required bool end}) async {
    final t = await showTimePicker(
      context: context,
      initialTime: end && _spec.endHour != null
          ? TimeOfDay(hour: _spec.endHour!, minute: _spec.endMinute ?? 0)
          : TimeOfDay(hour: end ? (_spec.hour + 1) % 24 : _spec.hour, minute: _spec.minute),
    );
    if (t == null) return;
    setState(() => _spec = end ? _spec.copyWith(endHour: t.hour, endMinute: t.minute) : _spec.copyWith(hour: t.hour, minute: t.minute));
  }

  Future<void> _pickImage() async {
    try {
      final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 85);
      if (f == null || !mounted) return;
      setState(() => _busy = true);
      final url = await AppScope.read(context).repo.admin.upload('services', await f.readAsBytes(), f.name);
      if (mounted) setState(() => _image = url);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (!_spec.endIsValid) {
      showToast(context, 'The end time can’t be the start time.');
      return;
    }
    if (_spec.repeat == Repeat.once && _spec.onDate == null) {
      showToast(context, 'Choose the date.');
      return;
    }
    setState(() => _busy = true);
    final name = _name.text.trim();
    try {
      await AppScope.read(context).repo.admin.save(
        'services',
        _d?.id ?? '',
        {
          'name': name,
          'description': _about.text.trim(),
          'schedule': _spec.text,
          ..._spec.toMap(),
          'where': _where.name,
          'platform': _online ? _platform : '',
          'joinUrl': _online ? _zoom.text.trim() : '',
          'meetingId': _online ? _meetingId.text.trim() : '',
          'passcode': _online ? _passcode.text.trim() : '',
          'phone': _where == _Where.phone ? _phone.text.trim() : '',
          'pin': _where == _Where.phone ? _pin.text.trim() : '',
          if (_image.isNotEmpty) 'image': _image,
          'reminders': _reminders,
          'paused': _paused,
          // Explicit from now on (an empty list: replaces nothing).
          'insteadOf': _spec.repeat == Repeat.monthly ? (_monthlyInstead.toList()..sort()) : const <String>[],
          ..._push.copyWith(
            // The evening before and on the day only for a one-time service.
            eveningBefore: _spec.repeat == Repeat.once && _push.eveningBefore,
            onDay: _spec.repeat == Repeat.once && _push.onDay,
            appears: false,
          ).fields(sendAgain: _sendAgain),
          if (_d == null) 'order': widget.order,
          if (_d == null) 'icon': 'prayer',
        },
        summary: _d == null ? 'Added the service $name' : 'Changed $name',
      );
      // Instead of: skip each ticked regular service on that date.
      if (_spec.repeat == Repeat.once && _insteadOf.isNotEmpty && mounted) {
        final admin = AppScope.read(context).repo.admin;
        final day = ScheduleRule.key(_spec.date);
        for (final d in await _others) {
          if (!_insteadOf.contains(d.id)) continue;
          final spec = ScheduleSpec.from(d.data);
          if (spec == null) continue;
          final skipped = spec.copyWith(skips: {...spec.skips, day});
          await admin.save('services', d.id, {'schedule': skipped.text, ...skipped.toMap()}, summary: '${d.str('name')}: skipped $day for $name');
        }
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final name = _d!.str('name');
    if (!await adminConfirm(context,
        title: 'Delete $name?', message: 'It leaves the app. You can put it back from Recently deleted for 30 days.', action: 'Delete', destructive: true)) {
      return;
    }
    if (!mounted) return;
    try {
      await AppScope.read(context).repo.admin.remove('services', _d!.id, summary: 'Deleted the service $name');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: Text(_d == null ? 'Add a service' : 'Edit service')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
          AdminField(label: 'Name', controller: _name, capitalization: TextCapitalization.words, hint: 'Sister’s Meeting', validator: (v) => requiredText(v, 'A name')),
          AdminChoice<Repeat>(
            label: 'Repeats',
            options: const {Repeat.once: 'Once', Repeat.weekly: 'Weekly', Repeat.biweekly: '2 weeks', Repeat.monthly: 'Monthly'},
            value: _spec.repeat,
            onChanged: (v) => setState(() => _spec = _spec.copyWith(repeat: v)),
          ),
          if (_spec.repeat == Repeat.once)
            AdminPickerField(
              key: const ValueKey('once-date'),
              label: 'Date',
              value: _spec.onDate == null ? 'Choose a date' : _longDate(_spec.date),
              onTap: _pickDate,
            ),
          if (_spec.repeat == Repeat.monthly) ...[
            AdminChoice<int>(
              label: 'Dates',
              options: {
                1: 'On the ${_ordinal(_spec.nth == -1 ? 1 : _spec.nth)} ${weekdayNames[_spec.weekday - 1]}',
                2: 'On day ${_spec.dayOfMonth} of the month',
                3: 'On the last ${weekdayNames[_spec.weekday - 1]}',
              },
              value: _spec.byDayOfMonth ? 2 : (_spec.nth == -1 ? 3 : 1),
              onChanged: (v) => setState(() => _spec = switch (v) {
                    2 => _spec.copyWith(byDayOfMonth: true),
                    3 => _spec.copyWith(byDayOfMonth: false, nth: -1),
                    _ => _spec.copyWith(byDayOfMonth: false, nth: _spec.nth == -1 ? 1 : _spec.nth),
                  }),
            ),
            if (!_spec.byDayOfMonth && _spec.nth != -1)
              AdminChoice<int>(
                label: 'Which week',
                options: const {1: '1st', 2: '2nd', 3: '3rd', 4: '4th'},
                value: _spec.nth,
                onChanged: (v) => setState(() => _spec = _spec.copyWith(nth: v)),
              ),
            if (_spec.byDayOfMonth)
              AdminPickerField(label: 'Day of the month', value: 'Day ${_spec.dayOfMonth}', onTap: _pickDayOfMonth),
          ],
          if (_spec.repeat != Repeat.once && !(_spec.repeat == Repeat.monthly && _spec.byDayOfMonth))
          AdminChoice<int>(
            label: 'Day',
            options: {for (var i = 1; i <= 7; i++) i: weekdayNames[i - 1].substring(0, 3)},
            value: _spec.weekday,
            onChanged: (v) => setState(() => _spec = _spec.copyWith(weekday: v)),
          ),
          Row(children: [
            Expanded(child: AdminPickerField(label: 'Starts', value: ScheduleSpec.clock(_spec.hour, _spec.minute), onTap: () => _pickTime(end: false))),
            const SizedBox(width: 12),
            Expanded(
              child: AdminPickerField(
                label: 'Ends (optional)',
                value: _spec.endHour == null ? 'Not set' : ScheduleSpec.clock(_spec.endHour!, _spec.endMinute ?? 0),
                onTap: () => _pickTime(end: true),
                onClear: _spec.endHour == null ? null : () => setState(() => _spec = _spec.copyWith(clearEnd: true)),
              ),
            ),
          ]),
          if (_spec.repeat == Repeat.biweekly)
            AdminPickerField(label: 'Starting', value: _dateLabel(_spec.rule.start!), onTap: _pickStart),
          if (_spec.repeat == Repeat.monthly)
            AdminHint(_spec.byDayOfMonth
                ? (_spec.dayOfMonth > 28 ? 'Months without a day ${_spec.dayOfMonth} are skipped. Past dates never change.' : 'Past dates never change.')
                : _spec.nth == 4
                    ? 'Every month has a 4th ${weekdayNames[_spec.weekday - 1]}. Past dates never change.'
                    : 'Past dates never change.'),
          if (_spec.endsNextDay)
            AdminHint('Ends the next morning at ${ScheduleSpec.clock(_spec.endHour!, _spec.endMinute ?? 0)}.'),
          if (_spec.repeat == Repeat.once) ...[
            const AdminHint('It shows in the app until it ends, then leaves by itself.'),
            if (_spec.onDate != null) _insteadOfSection(t),
          ] else ...[
            _NextDates(spec: _spec, onChanged: (next) => setState(() => _spec = next)),
            if (_spec.repeat == Repeat.monthly) _monthlyInsteadSection(),
          ],
          AdminChoice<_Where>(
            label: 'Where does it happen?',
            options: const {_Where.church: 'In church', _Where.online: 'Online', _Where.phone: 'Phone call', _Where.both: 'Church and online'},
            value: _where,
            onChanged: (v) => setState(() => _where = v),
          ),
          if (_online) ...[
            AdminChoice<String>(label: 'Which app?', options: _platforms, value: _platform, onChanged: (v) => setState(() => _platform = v)),
            AdminField(
              label: 'Meeting link (optional)',
              controller: _zoom,
              keyboardType: TextInputType.url,
              capitalization: TextCapitalization.none,
              hint: 'https://…',
              help: 'No link yet? Save without it: members see “Link shared before it starts”.',
              validator: optionalUrl,
            ),
            Row(children: [
              Expanded(child: AdminField(label: 'Meeting ID (optional)', controller: _meetingId, capitalization: TextCapitalization.none)),
              const SizedBox(width: 12),
              Expanded(child: AdminField(label: 'Passcode (optional)', controller: _passcode, capitalization: TextCapitalization.none)),
            ]),
          ],
          if (_where == _Where.phone) ...[
            Row(children: [
              Expanded(flex: 3, child: AdminField(label: 'Phone number to call (optional)', controller: _phone, keyboardType: TextInputType.phone, hint: '+1 (630) 555-0142')),
              const SizedBox(width: 12),
              Expanded(flex: 2, child: AdminField(label: 'Access code (optional)', controller: _pin, keyboardType: TextInputType.phone)),
            ]),
            const AdminHint('Members tap “Call to join”. Leave the number empty if the leader calls everyone.'),
          ],
          AdminField(label: 'About (optional)', controller: _about, maxLines: 4, hint: 'What happens at this meeting'),
          const AdminLabel('Photo (optional)'),
          Row(children: [
            if (_image.isNotEmpty) ClipRRect(borderRadius: BorderRadius.circular(12), child: SizedBox(width: 88, height: 56, child: BethelImage(_image))),
            if (_image.isNotEmpty) const SizedBox(width: 12),
            Flexible(
              child: TextButton.icon(onPressed: _busy ? null : _pickImage, icon: const Icon(Icons.photo_outlined), label: Text(_image.isEmpty ? 'Choose a photo' : 'Change photo')),
            ),
          ]),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: t.colorScheme.primary.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(16)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('SHOWS IN THE APP AS', style: t.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: 1.2)),
              const SizedBox(height: 4),
              Text(_spec.text, key: const ValueKey('schedule-preview'), style: t.textTheme.titleMedium),
              if (!_spec.endIsValid) Text('The end time can’t be the start time.', style: TextStyle(color: t.colorScheme.error)),
            ]),
          ),
          const AdminLabel('Reminders'),
          AdminCard(children: [
            AdminRow(
              icon: Icons.notifications_none_rounded,
              title: reminderSummary(_reminders),
              subtitle: 'Sent to people who turned service reminders on',
              onTap: _editReminders,
              last: true,
            ),
          ]),
          NotifyPhonesSection(
            value: _push,
            onChanged: (v) => setState(() => _push = v),
            times: [PushTime.now, if (_spec.repeat == Repeat.once) ...[PushTime.eveningBefore, PushTime.onDay]],
            previewTitle: _name.text.trim().isEmpty ? '' : (_spec.repeat == Repeat.once ? '${_name.text.trim()} · ${_spec.text.split(' – ').first.replaceFirst(' · ', ' at ')}' : _name.text.trim()),
            previewBody: 'Tap for the details.',
            sentNow: _sentNow && !_sendAgain,
            onSendAgain: () => setState(() => _sendAgain = true),
          ),
          if (_d != null) ...[
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Paused'),
              subtitle: const Text('Hidden from the app (e.g. over the summer). Turn off to bring it back.'),
              value: _paused,
              onChanged: (v) => setState(() => _paused = v),
            ),
          ],
          AdminSaveButton(label: _d == null ? 'Add service' : 'Save service', busy: _busy, onPressed: _save),
          if (_d != null)
            TextButton(
              onPressed: _busy ? null : _delete,
              style: TextButton.styleFrom(foregroundColor: t.colorScheme.error),
              child: const Text('Delete this service'),
            ),
        ]),
      ),
    );
  }
}

/// "Thursday, December 31, 2026".
String _longDate(DateTime d) {
  const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
  return '${weekdayNames[d.weekday - 1]}, ${months[d.month - 1]} ${d.day}, ${d.year}';
}

String _dateLabel(DateTime d) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${days[d.weekday - 1]}, ${months[d.month - 1]} ${d.day}';
}

/// "30 minutes before", "Day before and 2 hours before"…
String reminderSummary(List<String> r) {
  const words = {'dayBefore': 'Day before', 'twoHours': '2 hours before', '30min': '30 minutes before', 'start': 'When it starts'};
  if (r.isEmpty) return 'No reminders';
  final parts = [for (final k in r) words[k]!];
  final s = parts.length == 1 ? parts.first : '${parts.sublist(0, parts.length - 1).join(', ')} and ${parts.last.toLowerCase()}';
  return s;
}

/// The next dates (wireframe AD2): tap one to skip it, move it to another day, or put it back.
class _NextDates extends StatelessWidget {
  const _NextDates({required this.spec, required this.onChanged});
  final ScheduleSpec spec;
  final ValueChanged<ScheduleSpec> onChanged;

  Future<void> _tap(BuildContext context, DateTime plain, bool skipped) async {
    final key = ScheduleRule.key(plain);
    final moved = spec.moves.containsKey(key);
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(_dateLabel(plain), style: Theme.of(context).textTheme.titleMedium)),
          if (skipped || moved)
            ListTile(leading: const Icon(Icons.undo_rounded), title: const Text('Back to normal'), onTap: () => Navigator.pop(context, 'reset'))
          else ...[
            ListTile(leading: const Icon(Icons.event_busy_outlined), title: const Text('Skip this date'), onTap: () => Navigator.pop(context, 'skip')),
            ListTile(leading: const Icon(Icons.edit_calendar_outlined), title: const Text('Move to another day'), onTap: () => Navigator.pop(context, 'move')),
          ],
        ]),
      ),
    );
    if (choice == null || !context.mounted) return;
    final skips = {...spec.skips}..remove(key);
    final moves = {...spec.moves}..remove(key);
    if (choice == 'skip') skips.add(key);
    if (choice == 'move') {
      final to = await showDatePicker(
        context: context,
        initialDate: plain.add(const Duration(days: 1)),
        firstDate: plain.subtract(const Duration(days: 6)),
        lastDate: plain.add(const Duration(days: 13)),
      );
      if (to == null) return;
      if (ScheduleRule.key(to) != key) moves[key] = ScheduleRule.key(to);
    }
    onChanged(spec.copyWith(skips: skips, moves: moves));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final now = DateTime.now();
    final dates = spec.rule.upcoming(DateTime(now.year, now.month, now.day), count: 4);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const AdminLabel('Next dates · tap one to skip or move'),
      AdminCard(children: [
        for (final (i, (on, plain, skipped)) in dates.indexed)
          AdminRow(
            key: ValueKey('date-${ScheduleRule.key(plain)}'),
            title: _dateLabel(plain),
            trailing: Text(
              skipped
                  ? 'Skipped'
                  : ScheduleRule.key(on) != ScheduleRule.key(plain)
                      ? 'Moved to ${_dateLabel(on).split(', ').last}'
                      : ScheduleSpec.clock(spec.hour, spec.minute),
              style: t.textTheme.bodySmall?.copyWith(color: skipped ? t.colorScheme.error : null),
            ),
            onTap: () => _tap(context, plain, skipped),
            last: i == dates.length - 1,
          ),
      ]),
    ]);
  }
}

/// Church admin › Services › Reminders (wireframe AD4): when people who turned service
/// reminders on hear about this one. The reminders are set on each phone, so they still come
/// with no signal.
class ServiceRemindersScreen extends StatefulWidget {
  const ServiceRemindersScreen({super.key, required this.name, required this.spec, required this.reminders});
  final String name;
  final ScheduleSpec spec;
  final List<String> reminders;

  @override
  State<ServiceRemindersScreen> createState() => _ServiceRemindersScreenState();
}

class _ServiceRemindersScreenState extends State<ServiceRemindersScreen> {
  late final _on = {...widget.reminders};

  static const _labels = {
    'dayBefore': ('Day before at 6:00 PM', null),
    'twoHours': ('2 hours before', null),
    '30min': ('30 minutes before', 'The usual one'),
    'start': ('When it starts', null),
  };

  String get _name => widget.name.isEmpty ? 'The service' : widget.name;

  /// What the first chosen reminder says, for the next date.
  String get _preview {
    final now = DateTime.now();
    final next = widget.spec.rule.next(now, Duration.zero)?.start ?? now;
    final service = ChurchService(id: 0, name: _name, description: '', image: '', reminders: [for (final k in ChurchService.reminderKinds) if (_on.contains(k)) k]);
    final r = AppState.serviceReminders(service, next);
    return r.isEmpty ? 'No reminders for this service.' : '${r.first.title}\n“${r.first.body}”';
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: Text('$_name reminders')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
        Text('Sent to people who turned service reminders on (More › Notifications).', style: t.textTheme.bodySmall),
        const AdminEyebrow('When'),
        AdminCard(children: [
          for (final e in _labels.entries)
            CheckboxListTile(
              key: ValueKey('reminder-${e.key}'),
              contentPadding: EdgeInsets.zero,
              title: Text(e.value.$1),
              subtitle: e.value.$2 == null ? null : Text(e.value.$2!),
              value: _on.contains(e.key),
              onChanged: (v) => setState(() => v == true ? _on.add(e.key) : _on.remove(e.key)),
            ),
        ]),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: t.colorScheme.primary.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('PREVIEW', style: t.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: 1.2)),
            const SizedBox(height: 4),
            Text(_preview, key: const ValueKey('reminder-preview'), style: t.textTheme.bodyMedium),
          ]),
        ),
        AdminSaveButton(
          label: 'Done',
          busy: false,
          onPressed: () => Navigator.pop(context, [for (final k in ChurchService.reminderKinds) if (_on.contains(k)) k]),
        ),
        const AdminHint('Saved with the service.'),
      ]),
    );
  }
}
