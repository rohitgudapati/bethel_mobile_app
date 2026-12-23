import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/clock.dart';
import '../app/log.dart';
import '../app/theme.dart';
import '../data/models.dart';
import '../songs/catalog.dart';
import '../songs/todays_songs.dart';
import '../widgets/bethel_app_bar.dart';
import '../widgets/common.dart';
import 'admin_ui.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _days = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
String _day(DateTime d) => '${_days[d.weekday]}, ${_months[d.month - 1]} ${d.day}';
String setlistId(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Members see the list from 6 PM the evening before until the end of the service day.
({DateTime from, DateTime until}) setlistWindow(DateTime day) {
  final d = DateTime(day.year, day.month, day.day);
  return (from: d.subtract(const Duration(hours: 6)), until: d.add(const Duration(days: 1)));
}

/// Church admin › Today's songs (wireframe AH3): pick the service day, add songs by number or
/// name, put them in order, and show them to members from 6 PM the evening before.
class TodaysSongsAdminScreen extends StatefulWidget {
  const TodaysSongsAdminScreen({super.key});

  @override
  State<TodaysSongsAdminScreen> createState() => _TodaysSongsAdminScreenState();
}

class _TodaysSongsAdminScreenState extends State<TodaysSongsAdminScreen> {
  late DateTime _date = _nextSunday();
  final _title = TextEditingController(text: 'Sunday worship');
  final _search = TextEditingController();
  List<SetlistSong> _songs = [];
  bool _published = true;
  bool _loading = true;
  bool _saving = false;
  List<Song> _all = const [];

  static DateTime _nextSunday() {
    final now = appNow();
    final add = (DateTime.sunday - now.weekday) % 7;
    final d = now.add(Duration(days: add));
    return DateTime(d.year, d.month, d.day);
  }

  @override
  void initState() {
    super.initState();
    _load();
    SongCatalog.load(AppScope.read(context).repo).then((c) {
      if (mounted) setState(() => _all = c.allSongs);
    }, onError: (Object err, StackTrace st) => logQuietly('todays_songs_admin:catalog', err, st));
  }

  @override
  void dispose() {
    _title.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final d = await AppScope.read(context).repo.admin.get('setlists', setlistId(_date));
      if (!mounted) return;
      setState(() {
        _songs = d == null ? [] : (d.data['songs'] as List? ?? const []).map(SetlistSong.fromMap).whereType<SetlistSong>().toList();
        if (d != null) _title.text = d.str('title', 'Sunday worship');
        _published = d == null || d.flag('published');
      });
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickDate() async {
    final now = appNow();
    final d = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(now.year, now.month, now.day), lastDate: now.add(const Duration(days: 90)));
    if (d == null || !mounted) return;
    setState(() => _date = d);
    _load();
  }

  List<Song> get _matches {
    final q = _search.text.trim();
    if (q.isEmpty) return const [];
    final n = int.tryParse(q);
    final hits = n != null
        ? _all.where((s) => s.number == n)
        : _all.where((s) => s.title.toLowerCase().contains(q.toLowerCase()) || s.altTitle.toLowerCase().contains(q.toLowerCase()));
    return hits.take(8).toList();
  }

  void _add(Song s) {
    if (_songs.any((x) => x.songId == s.id && x.albumId == s.albumId)) {
      showToast(context, 'Already in the list.');
      return;
    }
    if (s.albumId == null) return;
    setState(() {
      _songs.add(SetlistSong(songId: s.id, albumId: s.albumId!, number: s.number, title: s.title, altTitle: s.altTitle));
      _search.clear();
    });
  }

  Future<void> _save() async {
    if (_songs.isEmpty && _published) {
      showToast(context, 'Add at least one song.');
      return;
    }
    setState(() => _saving = true);
    final w = setlistWindow(_date);
    try {
      await AppScope.read(context).repo.admin.save(
        'setlists',
        setlistId(_date),
        {
          'title': _title.text.trim().isEmpty ? 'Sunday worship' : _title.text.trim(),
          'date': _date,
          'showFrom': w.from,
          'showUntil': w.until,
          'songs': [for (final s in _songs) s.toMap()],
          'published': _published,
        },
        summary: 'Set today’s songs for ${_day(_date)} (${_songs.length})',
      );
      if (!mounted) return;
      showToast(
          context,
          !_published
              ? 'Saved. Members don’t see it yet.'
              : appNow().isBefore(w.from)
                  ? 'Published. Members see it from ${_day(w.from)} 6 PM.'
                  : 'Published. It’s on Home now.');
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final matches = _matches;
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Today’s songs')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
        AdminPickerField(label: 'Service day', value: _day(_date), onTap: _pickDate),
        AdminField(label: 'Service', controller: _title, maxLength: 40, hint: 'Sunday worship'),
        const AdminEyebrow('Songs in order'),
        if (_loading)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
        else if (_songs.isEmpty)
          const AdminHint('No songs yet. Add them below by number or name.')
        else
          ReorderableListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            onReorder: (a, b) => setState(() {
              final s = _songs.removeAt(a);
              _songs.insert(b > a ? b - 1 : b, s);
            }),
            children: [
              for (final (i, s) in _songs.indexed)
                Container(
                  key: ValueKey('${s.albumId}-${s.songId}'),
                  decoration: BoxDecoration(color: tk.card, border: Border(bottom: BorderSide(color: tk.hairline))),
                  child: ListTile(
                    contentPadding: const EdgeInsets.only(left: 4),
                    leading: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_indicator_rounded)),
                    title: Text('${s.number > 0 ? '${s.number} · ' : ''}${setlistTitle(s)}'),
                    trailing: IconButton(
                      tooltip: 'Take out ${setlistTitle(s)}',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => setState(() => _songs.removeAt(i)),
                    ),
                  ),
                ),
            ],
          ),
        const SizedBox(height: 12),
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: _all.isEmpty ? 'Loading the song books…' : 'Add a song: number or name',
            prefixIcon: const Icon(Icons.search_rounded),
          ),
        ),
        for (final s in matches)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${s.number > 0 ? '${s.number} · ' : ''}${s.altTitle.isNotEmpty ? s.altTitle : s.title}'),
            subtitle: Text([if (s.altTitle.isNotEmpty) s.title, if (s.albumTitle != null) s.albumTitle!].join(' · ')),
            trailing: const Icon(Icons.add_rounded),
            onTap: () => _add(s),
          ),
        const SizedBox(height: 12),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Show to members'),
          subtitle: Text('From ${_day(setlistWindow(_date).from)} 6 PM until the end of ${_day(_date)}'),
          value: _published,
          onChanged: (v) => setState(() => _published = v),
        ),
        Text('It shows on Home under the verse, and members can open each song.', style: t.textTheme.bodySmall),
        AdminSaveButton(label: _published ? 'Publish' : 'Save', busy: _saving, onPressed: _save),
      ]),
    );
  }
}
