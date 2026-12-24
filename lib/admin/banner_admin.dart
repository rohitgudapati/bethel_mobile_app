import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../app/app_state.dart';
import '../app/clock.dart';
import '../app/config.dart';
import '../app/theme.dart';
import '../data/models.dart';
import '../events/event_banner.dart';
import '../home/schedule.dart';
import '../widgets/bethel_ui.dart';
import '../widgets/common.dart';
import '../widgets/bethel_app_bar.dart';
import '../app/log.dart';
import '../events/event_poster.dart';
import 'admin_store.dart';
import 'banner_crop.dart';
import 'schedule_text.dart';
import 'notify_phones.dart';
import 'rsvp_admin.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
String _date(DateTime d) => '${_days[d.weekday - 1]}, ${_months[d.month - 1]} ${d.day}, ${d.year}';
DateTime _midnight(DateTime d) => DateTime(d.year, d.month, d.day);

/// Admin › Banners and events: every event with a banner, whether it is showing, and Edit /
/// Delete. Only church admins see this (More › Admin); Firestore rules check it too.
class BannerListScreen extends StatefulWidget {
  const BannerListScreen({super.key});

  @override
  State<BannerListScreen> createState() => _BannerListScreenState();
}

class _BannerListScreenState extends State<BannerListScreen> {
  late Future<List<ChurchEvent>> _events = _load();

  Future<List<ChurchEvent>> _load() async =>
      (await AppScope.read(context).repo.events(drafts: true)).toList()..sort((a, b) => a.date.compareTo(b.date));

  void _reload() => setState(() { _events = _load(); });

  Future<void> _edit([ChurchEvent? e]) async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => AddBannerScreen(existing: e)));
    if (saved == true && mounted) _reload();
  }

  String _status(ChurchEvent e, DateTime now) {
    final from = e.showFrom ?? e.firstDay.subtract(const Duration(days: 14));
    if (e.draft) return 'Draft · members don’t see it yet';
    if (!e.onHome) return now.isAfter(e.lastDay.add(const Duration(days: 1))) ? 'Ended' : 'In the Calendar · not on Home';
    if (e.bannerHidden) return 'Taken off Home';
    if (e.bannerVisible(now)) return 'Showing on Home';
    if (now.isBefore(from)) return 'Shows from ${_date(from)}';
    return 'Ended';
  }

  /// Takes the banner off Home early (or puts it back). The event page and its songs stay.
  Future<void> _setHidden(ChurchEvent e, bool hidden) async {
    if (hidden &&
        !await _confirm('Take ${e.title} off Home?', 'The banner leaves Home now for everyone. Its event page stays, and you can show it again any time.',
            'Take off Home')) {
      return;
    }
    if (!mounted) return;
    try {
      await AppScope.read(context).repo.saveEvent(e.docId, {'bannerHidden': hidden});
      if (!mounted) return;
      showToast(context, hidden ? 'Taken off Home.' : 'Showing on Home again.');
      _reload();
    } catch (err) {
      if (mounted) showToast(context, '$err');
    }
  }

  Future<bool> _confirm(String title, String message, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
          ],
        ),
      ) ==
      true;

  Future<void> _delete(ChurchEvent e) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${e.title}?'),
        content: const Text('Its banner and event page leave the app for everyone. You can put it back from Recently deleted for 30 days.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep it')),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: BethelTokens.of(ctx).error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    try {
      await AppScope.read(context).repo.deleteEvent(e.docId);
      _reload();
    } catch (err) {
      if (mounted) showToast(context, '$err');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final now = appNow();
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Events')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add an event'),
      ),
      body: FutureBuilder<List<ChurchEvent>>(
        future: _events,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          final list = snap.data ?? const [];
          if (list.isEmpty) {
            return const BethelEmptyState(
              icon: Icons.photo_outlined,
              title: 'No events yet',
              message: 'Add one for Special Meetings, Christmas or New Year. It shows on Home for its dates.',
            );
          }
          return ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 96), children: [
            for (final e in list)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Material(
                  color: BethelTokens.of(context).card,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: BethelTokens.of(context).hairline)),
                  clipBehavior: Clip.antiAlias,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    AspectRatio(aspectRatio: 16 / 9, child: EventPoster(event: e, dates: eventDates(e))),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(e.title, style: t.textTheme.titleMedium),
                        Text('${eventDates(e)} · ${_status(e, now)}', style: t.textTheme.bodySmall),
                      ]),
                    ),
                    if (e.docId.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
                        child: Wrap(spacing: 4, children: [
                          if (e.onHome && !e.draft && !e.lastDay.isBefore(DateTime(now.year, now.month, now.day)))
                            TextButton.icon(
                              onPressed: () => _setHidden(e, !e.bannerHidden),
                              icon: Icon(e.bannerHidden ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18),
                              label: Text(e.bannerHidden ? 'Show on Home again' : 'Take off Home'),
                            ),
                          if (e.rsvp)
                            TextButton.icon(
                              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => RsvpAdminScreen(event: e))),
                              icon: const Icon(Icons.how_to_reg_outlined, size: 18),
                              label: Text('Who is coming${e.rsvpComing > 0 ? ' · ${e.rsvpComing}' : ''}'),
                            ),
                          TextButton.icon(onPressed: () => _edit(e), icon: const Icon(Icons.edit_outlined, size: 18), label: const Text('Edit')),
                          TextButton.icon(
                            onPressed: () => _delete(e),
                            style: TextButton.styleFrom(foregroundColor: BethelTokens.of(context).error),
                            icon: const Icon(Icons.delete_outline_rounded, size: 18),
                            label: const Text('Delete'),
                          ),
                        ]),
                      ),
                  ]),
                ),
              ),
          ]);
        },
      ),
    );
  }
}

class _Session {
  _Session(this.title, this.start);
  String title;
  DateTime start;
}

/// Add a banner (wireframe 11f): image, title, From / To, speaker, theme, song book,
/// schedule, when it starts showing, and whether to tell everyone. Edits an event too.
class AddBannerScreen extends StatefulWidget {
  const AddBannerScreen({super.key, this.existing});
  final ChurchEvent? existing;

  @override
  State<AddBannerScreen> createState() => _AddBannerScreenState();
}

class _AddBannerScreenState extends State<AddBannerScreen> {
  late final ChurchEvent? _e = widget.existing;
  /// The picture as chosen, and a smaller copy to crop on screen.
  Uint8List? _bytes;
  BannerSource? _source;
  BannerCrop _crop = const BannerCrop();
  bool _reading = false;
  late final _title = TextEditingController(text: _e?.title ?? '');
  late final _speakerTitle = TextEditingController(text: _e?.speakerTitle ?? 'Man of God');
  late final _speaker = TextEditingController(text: _e?.speakers.join(', ') ?? '');
  late final _theme = TextEditingController(text: _e?.theme ?? '');
  late DateTime _from = _e?.firstDay ?? _midnight(appNow().add(const Duration(days: 14)));
  late DateTime _to = _e?.lastDay ?? _from;
  late DateTime? _showFrom = _e?.showFrom;
  late final List<_Session> _sessions = [for (final s in _e?.sessions ?? const <EventSession>[]) _Session(s.title, s.start)];
  late String _albumId = _e?.albumId ?? '';
  /// Notify phones; a new event: when it shows on Home and the evening before.
  PushChoice _push = const PushChoice(appears: true, eveningBefore: true);
  bool _sentNow = false;
  bool _sendAgain = false;
  late bool _onHome = _e?.onHome ?? true;

  /// Instead of: regular services (by name) this event replaces on its first day.
  late final Set<String> _insteadOf = {...?_e?.insteadOf};
  late final Future<List<AdminDoc>> _services = AppScope.read(context).repo.admin.list('services', orderBy: 'order').catchError((Object _) => <AdminDoc>[]);

  Widget _insteadOfSection() => FutureBuilder<List<AdminDoc>>(
        future: _services,
        builder: (context, snap) {
          final day = _midnight(_from);
          final same = [
            for (final d in snap.data ?? const <AdminDoc>[])
              if (!d.flag('paused'))
                if (ScheduleSpec.from(d.data) case final spec? when spec.repeat != Repeat.once)
                  if (spec.rule.upcoming(day, count: 1).firstOrNull case (final on, _, false) when _midnight(on) == day) d,
          ];
          if (same.isEmpty) return const SizedBox.shrink();
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.only(top: 18, bottom: 2),
              child: Text('Instead of', style: Theme.of(context).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600)),
            ),
            for (final d in same)
              CheckboxListTile(
                key: ValueKey('event-instead-${d.id}'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(d.str('name')),
                subtitle: Text('${ScheduleSpec.from(d.data)?.text ?? ''} · skip it that day'),
                value: _insteadOf.contains(d.str('name')),
                onChanged: (v) => setState(() => v == true ? _insteadOf.add(d.str('name')) : _insteadOf.remove(d.str('name'))),
              ),
          ]);
        },
      );
  late bool _rsvp = _e?.rsvp ?? false;

  @override
  void initState() {
    super.initState();
    _loadSaved();
  }

  /// The saved notification choice (not part of the event the app reads).
  Future<void> _loadSaved() async {
    final e = _e;
    if (e == null || e.docId.isEmpty) return;
    try {
      final d = await AppScope.read(context).repo.admin.get('events', e.docId);
      if (d == null || !mounted) return;
      setState(() {
        _push = PushChoice.from(d.data);
        _sentNow = (d.data['notices'] is Map) && (d.data['notices'] as Map)['now'] == true;
      });
    } catch (err, st) {
      logQuietly('banner_admin:notify', err, st);
    }
  }
  bool _saving = false;
  late final Future<List<Album>> _albums = _loadAlbums();

  Future<List<Album>> _loadAlbums() async {
    try {
      return (await AppScope.read(context).repo.albums()).where((a) => a.docId.isNotEmpty).toList();
    } catch (err, st) {
      logQuietly('banner_admin:214', err, st);
      return const [];
    }
  }

  @override
  void dispose() {
    for (final c in [_title, _speakerTitle, _speaker, _theme]) {
      c.dispose();
    }
    super.dispose();
  }

  /// "Dec 25" or "Dec 26–28", for the notification preview.
  String _rangeLabel() {
    final a = _from, b = _to;
    if (a == b || (a.year == b.year && a.month == b.month && a.day == b.day)) return '${_months[a.month - 1]} ${a.day}';
    if (a.month == b.month) return '${_months[a.month - 1]} ${a.day}–${b.day}';
    return '${_months[a.month - 1]} ${a.day} – ${_months[b.month - 1]} ${b.day}';
  }

  /// Default: two weeks before, or today if that has already passed.
  DateTime get _effectiveShowFrom {
    final d = _showFrom ?? _from.subtract(const Duration(days: 14));
    final today = _midnight(appNow());
    return d.isBefore(today) ? today : d;
  }

  Future<void> _pickImage() async {
    try {
      // Full size: the editor crops it and saves at most 2400 × 1350.
      final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 4000, imageQuality: 95);
      if (f == null) return;
      setState(() => _reading = true);
      final b = await f.readAsBytes();
      final src = await prepareBanner(b);
      if (!mounted) return;
      setState(() {
        _bytes = b;
        _source = src;
        _crop = const BannerCrop();
      });
    } catch (e) {
      if (mounted) showToast(context, e is String ? e : 'Couldn’t open the picture: $e');
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  /// The cropped width in picture pixels (how sharp the banner will be).
  double? get _croppedWidth => _source == null ? null : _crop.rectIn(_source!.size).width;

  /// How many lines the title takes on a small iPhone at the largest text size.
  int _titleLines(String title) {
    if (title.isEmpty) return 0;
    final tp = TextPainter(
      text: TextSpan(text: title, style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 28, height: 1.18)),
      textDirection: TextDirection.ltr,
      textScaler: const TextScaler.linear(1.3),
    )..layout(maxWidth: 280);
    return tp.computeLineMetrics().length;
  }

  /// "Before you publish": what's fine and what to look at.
  List<BannerCheck> _checks() {
    final w = _croppedWidth;
    final title = _title.text.trim();
    final lines = _titleLines(title);
    return [
      if (w != null)
        switch (sharpnessOf(w)) {
          BannerSharpness.sharp => BannerCheck(state: 'ok', title: 'Sharp enough', detail: '${w.round()} px wide: clear on every phone'),
          BannerSharpness.soft => BannerCheck(state: 'warn', title: 'A little soft', detail: '${w.round()} px wide: zoom out, or choose a bigger picture'),
          BannerSharpness.tooSmall => BannerCheck(state: 'stop', title: 'Too small', detail: '${w.round()} px wide: choose a bigger picture (1600 px or more)'),
        }
      else if ((_e?.banner ?? '').isNotEmpty)
        const BannerCheck(state: 'ok', title: 'Picture', detail: 'The current banner stays. Choose a new one to crop it.')
      else
        const BannerCheck(state: 'ok', title: 'No picture', detail: 'Home shows a card with the title and dates. A picture is optional.'),
      const BannerCheck(state: 'ok', title: 'Words inside the dashed lines', detail: 'Phones may cut off the shaded edges: keep words inside'),
      if (title.isEmpty)
        const BannerCheck(state: 'stop', title: 'No title yet', detail: 'Give it a title')
      else if (lines > 2)
        BannerCheck(state: 'warn', title: 'Title is long on small phones', detail: 'At the largest text it takes $lines lines on an iPhone SE: shorten it, or keep it')
      else
        const BannerCheck(state: 'ok', title: 'Title fits', detail: 'Two lines or fewer on every phone'),
      if (_to.isBefore(_from)) const BannerCheck(state: 'stop', title: 'Dates', detail: '“To” can’t be before “From”'),
      const BannerCheck(state: 'ok', title: 'Times are Central', detail: 'Members abroad see their own time in reminders'),
    ];
  }

  Future<DateTime?> _pickDate(DateTime initial) => showDatePicker(
        context: context,
        initialDate: initial,
        firstDate: DateTime(appNow().year - 1),
        lastDate: DateTime(appNow().year + 3),
      );

  Future<void> _addSession() async {
    final last = _sessions.isEmpty ? null : _sessions.last.start;
    final day = last == null ? _from : _midnight(last).add(const Duration(days: 1));
    final start = DateTime(day.year, day.month, day.day, last?.hour ?? 19, last?.minute ?? 0);
    setState(() => _sessions.add(_Session('Session ${_sessions.length + 1}', start)));
  }

  Future<void> _editSession(_Session s) async {
    final d = await _pickDate(s.start);
    if (d == null || !mounted) return;
    final tm = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(s.start));
    if (tm == null) return;
    setState(() => s.start = DateTime(d.year, d.month, d.day, tm.hour, tm.minute));
  }

  Future<void> _publish({bool draft = false}) async {
    final title = _title.text.trim();
    final hasImage = _bytes != null || (_e?.banner.isNotEmpty ?? false);
    final w = _croppedWidth;
    final problem = title.isEmpty
            ? 'Give it a title.'
            : _to.isBefore(_from)
                ? '“To” can’t be before “From”.'
                : (hasImage && !draft && w != null && sharpnessOf(w) == BannerSharpness.tooSmall)
                    ? 'The picture is too small to look sharp. Zoom out or choose a bigger one.'
                    : null;
    if (problem != null) {
      showToast(context, problem);
      return;
    }
    setState(() => _saving = true);
    final repo = AppScope.read(context).repo;
    try {
      final banner = _bytes != null ? await repo.uploadBanner(await cropBanner(_bytes!, _crop), fileName: 'banner.jpg') : (_e?.banner ?? '');
      _sessions.sort((a, b) => a.start.compareTo(b.start));
      final speakers = _speaker.text.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
      await repo.saveEvent(_e?.docId ?? '', {
        'title': title,
        'date': _from,
        'endDate': _to,
        'showFrom': _effectiveShowFrom,
        'banner': banner,
        if (banner.isNotEmpty) 'image': banner,
        'onHome': _onHome,
        'insteadOf': _insteadOf.toList()..sort(),
        'speakerTitle': speakers.isEmpty ? '' : _speakerTitle.text.trim(),
        'speakers': speakers,
        'theme': _theme.text.trim(),
        'albumId': _albumId,
        'sessions': [for (final s in _sessions) {'title': s.title, 'start': s.start}],
        'time': _sessions.isEmpty ? '' : clockTime(_sessions.first.start),
        'venue': AppConfig.churchName,
        'category': 'Special',
        ..._push.fields(sendAgain: _sendAgain),
        'rsvp': _rsvp,
        'draft': draft,
        if (_e == null) 'description': '',
      });
      if (!mounted) return;
      showToast(
          context,
          draft
              ? 'Saved as a draft. Members don’t see it yet.'
              : (_e?.draft ?? true)
                  ? (_onHome ? 'Published. It shows on Home from ${_date(_effectiveShowFrom)}.' : 'Published. It’s in the Calendar.')
                  : 'Saved.');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToast(context, '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    Widget label(String s) => Padding(
          padding: const EdgeInsets.only(top: 18, bottom: 6),
          child: Text(s, style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
        );
    Widget dateField(String name, DateTime value, ValueChanged<DateTime> set) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            label(name),
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), alignment: Alignment.centerLeft),
              onPressed: () async {
                final d = await _pickDate(value);
                if (d != null) setState(() => set(d));
              },
              child: Text(_date(value), overflow: TextOverflow.ellipsis),
            ),
          ]),
        );
    final existingBanner = _e?.banner ?? '';
    return Scaffold(
      appBar: BethelAppBar(title: Text(_e == null ? 'Add an event' : 'Edit event')),
      body: LayoutBuilder(builder: (context, box) {
        final top = <Widget>[
        Text('CHURCH ADMINS ONLY', style: t.textTheme.labelSmall?.copyWith(color: tk.brassText, letterSpacing: 1.6, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        if (_source != null) ...[
          Row(children: [
            Expanded(child: Text('Crop · Home banner shape 16:9', style: t.textTheme.titleSmall)),
            Text('Drag to move · scroll or pinch to zoom', style: t.textTheme.bodySmall),
          ]),
          const SizedBox(height: 8),
          BannerCropper(source: _source!, crop: _crop, onChanged: (c) => setState(() => _crop = c)),
          Row(children: [
            const Icon(Icons.zoom_out_rounded, size: 18),
            Expanded(
              child: Slider(value: _crop.zoom.clamp(1.0, 4.0), min: 1, max: 4, onChanged: (v) => setState(() => _crop = _crop.copyWith(zoom: v).settled(_source!.size))),
            ),
            const Icon(Icons.zoom_in_rounded, size: 18),
            const SizedBox(width: 8),
            TextButton(onPressed: _pickImage, child: const Text('Change picture')),
          ]),
        ] else
          Material(
            color: tk.card,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: tk.hairline, width: 1.5)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: _reading ? null : _pickImage,
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: _reading
                    ? const Center(child: CircularProgressIndicator())
                    : existingBanner.isNotEmpty
                        ? BethelImage(existingBanner)
                        : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                            Icon(Icons.add_photo_alternate_outlined, size: 32, color: t.colorScheme.onSurfaceVariant),
                            const SizedBox(height: 6),
                            Text('Choose a picture (optional)', style: t.textTheme.titleSmall?.copyWith(color: t.colorScheme.primary)),
                            Text('Any size: you crop it next. Without one, Home shows a card with the title and dates.', textAlign: TextAlign.center, style: t.textTheme.bodySmall),
                          ]),
              ),
            ),
          ),
        if (_source == null && existingBanner.isNotEmpty)
          Align(alignment: Alignment.centerRight, child: TextButton(onPressed: _pickImage, child: const Text('Change picture'))),
        ];
        final rest = <Widget>[
        label('Title'),
        TextField(controller: _title, textCapitalization: TextCapitalization.words, onChanged: (_) => setState(() {}), decoration: const InputDecoration(hintText: 'Special Meetings 2026')),
        Row(children: [
          dateField('From', _from, (d) {
            _from = d;
            if (_to.isBefore(d)) _to = d;
          }),
          const SizedBox(width: 12),
          dateField('To', _to, (d) => _to = d),
        ]),
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              label('Speaker title'),
              TextField(controller: _speakerTitle, decoration: const InputDecoration(hintText: 'Man of God')),
            ]),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              label('Speaker'),
              TextField(controller: _speaker, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(hintText: 'Bro. David Aravindam')),
            ]),
          ),
        ]),
        label('Theme (optional)'),
        TextField(controller: _theme, decoration: const InputDecoration(hintText: 'One thing I have desired of the Lord')),
        label('Song book (optional)'),
        FutureBuilder<List<Album>>(
          future: _albums,
          builder: (context, snap) {
            final albums = snap.data ?? const <Album>[];
            final value = albums.any((a) => a.docId == _albumId) ? _albumId : '';
            return DropdownButtonFormField<String>(
              initialValue: value,
              isExpanded: true,
              items: [
                const DropdownMenuItem(value: '', child: Text('None')),
                for (final a in albums)
                  DropdownMenuItem(value: a.docId, child: Text(a.songCount > 0 ? '${a.title} · ${a.songCount} songs' : a.title)),
              ],
              onChanged: (v) => setState(() => _albumId = v ?? ''),
            );
          },
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('Shows “Songs for these meetings” on the event page.', style: t.textTheme.bodySmall),
        ),
        label('Schedule'),
        for (final s in _sessions)
          Container(
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tk.hairline))),
            child: Row(children: [
              Expanded(
                child: InkWell(
                  onTap: () => _editSession(s),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: s.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                      TextSpan(text: ' · ${_days[s.start.weekday - 1]}, ${_months[s.start.month - 1]} ${s.start.day} · ${clockTime(s.start)}'),
                    ])),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Remove',
                onPressed: () => setState(() => _sessions.remove(s)),
                icon: const Icon(Icons.close_rounded, size: 20),
              ),
            ]),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(onPressed: _addSession, icon: const Icon(Icons.add_rounded), label: const Text('Add a session')),
        ),
        _insteadOfSection(),
        SwitchListTile(
          key: const ValueKey('on-home'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Show on Home'),
          subtitle: const Text('As a banner. Off: only in the Calendar.'),
          value: _onHome,
          onChanged: (v) => setState(() => _onHome = v),
        ),
        if (_onHome) ...[
        label('Show on Home from'),
        OutlinedButton(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), alignment: Alignment.centerLeft),
          onPressed: () async {
            final d = await _pickDate(_effectiveShowFrom);
            if (d != null) setState(() => _showFrom = d);
          },
          child: Text(_date(_effectiveShowFrom)),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('Usually two weeks before. It disappears by itself after ${_date(_to)}.', style: t.textTheme.bodySmall),
        ),
        ],
        const SizedBox(height: 16),
        NotifyPhonesSection(
          value: _push,
          onChanged: (v) => setState(() => _push = v),
          times: [PushTime.now, if (_onHome) PushTime.appears, PushTime.eveningBefore, PushTime.onDay],
          previewTitle: _title.text.trim().isEmpty ? '' : '${_title.text.trim()} · ${_rangeLabel()}',
          previewBody: [
            if (_speaker.text.trim().isNotEmpty) '${_speakerTitle.text.trim().isEmpty ? '' : '${_speakerTitle.text.trim()}: '}${_speaker.text.trim()}',
            'Tap for the schedule.',
          ].join('. '),
          sentNow: _sentNow && !_sendAgain,
          onSendAgain: () => setState(() => _sendAgain = true),
        ),
        const SizedBox(height: 10),
        Material(
          color: tk.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: tk.hairline)),
          clipBehavior: Clip.antiAlias,
          child: SwitchListTile(
            contentPadding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
            title: Text('Ask who is coming', style: t.textTheme.titleSmall),
            subtitle: const Text('Members answer Coming, Maybe or Can’t come, and how many from their family'),
            value: _rsvp,
            onChanged: (v) => setState(() => _rsvp = v),
          ),
        ),
        const SizedBox(height: 24),
        Row(children: [
          if (_e?.draft ?? true) ...[
            Expanded(child: OutlinedButton(onPressed: _saving ? null : () => _publish(draft: true), child: const Text('Save draft'))),
            const SizedBox(width: 12),
          ],
          Expanded(
            flex: 2,
            child: FilledButton(
              onPressed: _saving ? null : _publish,
              child: _saving
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(_e?.draft ?? true ? 'Publish to Home' : 'Save changes'),
            ),
          ),
        ]),
        ];
        final side = _sidePanel(context);
        const pad = EdgeInsets.fromLTRB(20, 4, 20, 40);
        if (box.maxWidth >= 1000) {
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: ListView(padding: pad, children: [...top, ...rest])),
            SizedBox(width: 400, child: ListView(padding: const EdgeInsets.fromLTRB(0, 4, 24, 40), children: [side])),
          ]);
        }
        // On a phone the previews and checks come after the form, just before Publish.
        return ListView(padding: pad, children: [...top, ...rest.take(rest.length - 2), const SizedBox(height: 20), side, ...rest.skip(rest.length - 2)]);
      }),
    );
  }

  /// Phone previews (light and dark) and "Before you publish".
  Widget _sidePanel(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final title = _title.text.trim().isEmpty ? 'Your banner title' : _title.text.trim();
    final when = '${_days[_from.weekday - 1]}, ${_months[_from.month - 1]} ${_from.day}${_sessions.isEmpty ? '' : ' · ${clockTime(_sessions.first.start)}'}';
    Widget picture() => _source != null
        ? BannerCropper(source: _source!, crop: _crop, interactive: false, showSafeArea: false, radius: 12)
        : AspectRatio(aspectRatio: 16 / 9, child: BethelImage(_e?.banner ?? '', radius: 12));
    Widget phone({required bool dark}) {
      final bg = dark ? const Color(0xFF151816) : const Color(0xFFF5F2EB);
      final fg = dark ? const Color(0xFFECE9E1) : const Color(0xFF262824);
      return Container(
        width: 250,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: const Color(0xFF141413), borderRadius: BorderRadius.circular(34)),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 18, 12, 14),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(27)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text('Good morning', style: TextStyle(fontFamily: BethelFonts.display, fontSize: 18, color: fg)),
            const SizedBox(height: 10),
            picture(),
            const SizedBox(height: 8),
            Text(title, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: BethelFonts.display, fontSize: 16, height: 1.2, color: fg)),
            Text(when, style: TextStyle(fontSize: 11, color: fg.withValues(alpha: 0.7))),
          ]),
        ),
      );
    }

    final checks = _checks();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('WHAT MEMBERS SEE', textAlign: TextAlign.center, style: t.textTheme.labelSmall?.copyWith(letterSpacing: 1.2, fontWeight: FontWeight.w700)),
      const SizedBox(height: 10),
      Center(child: phone(dark: false)),
      const SizedBox(height: 12),
      Center(child: phone(dark: true)),
      const SizedBox(height: 16),
      Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        decoration: BoxDecoration(color: tk.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: tk.hairline)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Before you publish', style: t.textTheme.titleSmall),
          ...checks,
        ]),
      ),
    ]);
  }
}
