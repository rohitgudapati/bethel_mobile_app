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
      (await AppScope.read(context).repo.events()).where((e) => e.hasBanner).toList()..sort((a, b) => a.date.compareTo(b.date));

  void _reload() => setState(() { _events = _load(); });

  Future<void> _edit([ChurchEvent? e]) async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => AddBannerScreen(existing: e)));
    if (saved == true && mounted) _reload();
  }

  String _status(ChurchEvent e, DateTime now) {
    final from = e.showFrom ?? e.firstDay.subtract(const Duration(days: 14));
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
      appBar: BethelAppBar(title: const Text('Banners and events')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add a banner'),
      ),
      body: FutureBuilder<List<ChurchEvent>>(
        future: _events,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          final list = snap.data ?? const [];
          if (list.isEmpty) {
            return const BethelEmptyState(
              icon: Icons.photo_outlined,
              title: 'No banners yet',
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
                    AspectRatio(aspectRatio: 16 / 9, child: BethelImage(e.banner)),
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
                          if (!e.lastDay.isBefore(DateTime(now.year, now.month, now.day)))
                            TextButton.icon(
                              onPressed: () => _setHidden(e, !e.bannerHidden),
                              icon: Icon(e.bannerHidden ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18),
                              label: Text(e.bannerHidden ? 'Show on Home again' : 'Take off Home'),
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
  Uint8List? _bytes;
  String _fileName = 'banner.jpg';
  late final _title = TextEditingController(text: _e?.title ?? '');
  late final _speakerTitle = TextEditingController(text: _e?.speakerTitle ?? 'Man of God');
  late final _speaker = TextEditingController(text: _e?.speakers.join(', ') ?? '');
  late final _theme = TextEditingController(text: _e?.theme ?? '');
  late DateTime _from = _e?.firstDay ?? _midnight(appNow().add(const Duration(days: 14)));
  late DateTime _to = _e?.lastDay ?? _from;
  late DateTime? _showFrom = _e?.showFrom;
  late final List<_Session> _sessions = [for (final s in _e?.sessions ?? const <EventSession>[]) _Session(s.title, s.start)];
  late String _albumId = _e?.albumId ?? '';
  bool _notify = true;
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

  /// Default: two weeks before, or today if that has already passed.
  DateTime get _effectiveShowFrom {
    final d = _showFrom ?? _from.subtract(const Duration(days: 14));
    final today = _midnight(appNow());
    return d.isBefore(today) ? today : d;
  }

  Future<void> _pickImage() async {
    try {
      final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 2000, imageQuality: 88);
      if (f == null) return;
      final b = await f.readAsBytes();
      setState(() {
        _bytes = b;
        _fileName = f.name;
      });
    } catch (e) {
      if (mounted) showToast(context, 'Couldn’t open the photos: $e');
    }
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

  Future<void> _publish() async {
    final title = _title.text.trim();
    final hasImage = _bytes != null || (_e?.banner.isNotEmpty ?? false);
    final problem = !hasImage
        ? 'Choose the banner image first.'
        : title.isEmpty
            ? 'Give it a title.'
            : _to.isBefore(_from)
                ? '“To” can’t be before “From”.'
                : null;
    if (problem != null) {
      showToast(context, problem);
      return;
    }
    setState(() => _saving = true);
    final repo = AppScope.read(context).repo;
    try {
      final banner = _bytes != null ? await repo.uploadBanner(_bytes!, fileName: _fileName) : _e!.banner;
      _sessions.sort((a, b) => a.start.compareTo(b.start));
      final speakers = _speaker.text.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
      await repo.saveEvent(_e?.docId ?? '', {
        'title': title,
        'date': _from,
        'endDate': _to,
        'showFrom': _effectiveShowFrom,
        'banner': banner,
        'image': banner,
        'speakerTitle': speakers.isEmpty ? '' : _speakerTitle.text.trim(),
        'speakers': speakers,
        'theme': _theme.text.trim(),
        'albumId': _albumId,
        'sessions': [for (final s in _sessions) {'title': s.title, 'start': s.start}],
        'time': _sessions.isEmpty ? '' : clockTime(_sessions.first.start),
        'venue': AppConfig.churchName,
        'category': 'Special',
        'notify': _notify,
        if (_e == null) 'description': '',
      });
      if (!mounted) return;
      showToast(context, _e == null ? 'Published. It shows on Home from ${_date(_effectiveShowFrom)}.' : 'Saved.');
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
      appBar: BethelAppBar(title: Text(_e == null ? 'Add a banner' : 'Edit banner')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 40), children: [
        Text('CHURCH ADMINS ONLY', style: t.textTheme.labelSmall?.copyWith(color: tk.brassText, letterSpacing: 1.6, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        Material(
          color: tk.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: tk.hairline, width: 1.5)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: _pickImage,
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: _bytes != null
                  ? Image.memory(_bytes!, fit: BoxFit.cover)
                  : existingBanner.isNotEmpty
                      ? BethelImage(existingBanner)
                      : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Icon(Icons.add_photo_alternate_outlined, size: 32, color: t.colorScheme.onSurfaceVariant),
                          const SizedBox(height: 6),
                          Text('Choose the banner image', style: t.textTheme.titleSmall?.copyWith(color: t.colorScheme.primary)),
                          Text('Wide, 1600 × 900 works best', style: t.textTheme.bodySmall),
                        ]),
            ),
          ),
        ),
        if (_bytes != null || existingBanner.isNotEmpty)
          Align(alignment: Alignment.centerRight, child: TextButton(onPressed: _pickImage, child: const Text('Change image'))),
        label('Title'),
        TextField(controller: _title, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(hintText: 'Special Meetings 2026')),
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
        const SizedBox(height: 16),
        Material(
          color: tk.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: tk.hairline)),
          clipBehavior: Clip.antiAlias,
          child: SwitchListTile(
            contentPadding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
            title: Text('Tell everyone', style: t.textTheme.titleSmall),
            subtitle: const Text('When it appears, and the evening before it starts'),
            value: _notify,
            onChanged: (v) => setState(() => _notify = v),
          ),
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: _saving ? null : _publish,
          child: _saving
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(_e == null ? 'Publish banner' : 'Save changes'),
        ),
      ]),
    );
  }
}
