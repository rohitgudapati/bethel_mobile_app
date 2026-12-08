import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../app/app_state.dart';
import '../widgets/common.dart';
import 'admin_store.dart';
import 'admin_ui.dart';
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
              AdminCard(children: [
                for (final (i, d) in list.indexed)
                  AdminRow(
                    icon: Icons.schedule_rounded,
                    title: d.str('name'),
                    subtitle: d.flag('paused') ? 'Paused · not shown in the app' : (ScheduleSpec.from(d.data)?.text ?? d.str('schedule')),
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

enum _Where { church, online, both }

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
  late ScheduleSpec _spec = (widget.existing == null ? null : ScheduleSpec.from(widget.existing!.data)) ?? const ScheduleSpec();
  late _Where _where = switch (_d?.str('where')) {
    'online' => _Where.online,
    'both' => _Where.both,
    _ => (_d?.str('joinUrl') ?? '').isNotEmpty ? _Where.both : _Where.church,
  };
  late String _image = _d?.str('image') ?? '';
  late bool _paused = _d?.flag('paused') ?? false;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_name, _about, _zoom]) {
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
      showToast(context, 'The end time must be after the start.');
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
          'joinUrl': _where == _Where.church ? '' : _zoom.text.trim(),
          if (_image.isNotEmpty) 'image': _image,
          'paused': _paused,
          if (_d == null) 'order': widget.order,
          if (_d == null) 'icon': 'prayer',
        },
        summary: _d == null ? 'Added the service $name' : 'Changed $name',
      );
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
            options: const {Repeat.weekly: 'Every week', Repeat.monthly: 'Once a month'},
            value: _spec.repeat,
            onChanged: (v) => setState(() => _spec = _spec.copyWith(repeat: v)),
          ),
          if (_spec.repeat == Repeat.monthly)
            AdminChoice<int>(
              label: 'Which week',
              options: const {1: 'First', 2: 'Second', 3: 'Third', 4: 'Fourth', -1: 'Last'},
              value: _spec.nth,
              onChanged: (v) => setState(() => _spec = _spec.copyWith(nth: v)),
            ),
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
          AdminChoice<_Where>(
            label: 'Where',
            options: const {_Where.church: 'At church', _Where.online: 'Online (Zoom)', _Where.both: 'Both'},
            value: _where,
            onChanged: (v) => setState(() => _where = v),
          ),
          if (_where != _Where.church)
            AdminField(
              label: 'Zoom link',
              controller: _zoom,
              keyboardType: TextInputType.url,
              capitalization: TextCapitalization.none,
              hint: 'https://zoom.us/j/…',
              validator: (v) => v.isEmpty ? 'Online services need the link people tap to join.' : optionalUrl(v),
            ),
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
              if (!_spec.endIsValid) Text('The end time must be after the start.', style: TextStyle(color: t.colorScheme.error)),
            ]),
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
