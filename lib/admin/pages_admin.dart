import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../app/app_state.dart';
import '../app/clock.dart';
import '../widgets/common.dart';
import 'admin_store.dart';
import 'admin_ui.dart';
import '../widgets/bethel_app_bar.dart';
import '../app/log.dart';

/// Church admin › Ministries, elders, books and photos (wireframes 12k, 12k-4, 12k-5).
class PagesAdminScreen extends StatelessWidget {
  const PagesAdminScreen({super.key});

  @override
  Widget build(BuildContext context) => const DefaultTabController(
        length: 4,
        child: Scaffold(
          appBar: _PagesAppBar(),
          body: TabBarView(children: [
            _DocList(kind: _Kind.ministries),
            _DocList(kind: _Kind.elders),
            _DocList(kind: _Kind.books),
            GalleryAdmin(),
          ]),
        ),
      );
}

class _PagesAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _PagesAppBar();

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight + kTextTabBarHeight);

  @override
  Widget build(BuildContext context) => BethelAppBar(
        title: const Text('Ministries, elders and photos'),
        bottom: const TabBar(isScrollable: true, tabs: [Tab(text: 'Ministries'), Tab(text: 'Elders'), Tab(text: 'Books'), Tab(text: 'Photos')]),
      );
}

/// What each list holds: its collection, fields, and words.
enum _Kind {
  ministries('ministries', 'ministry', 'name', [('name', 'Name', 1), ('meets', 'When it meets', 1), ('info', 'About', 5)], 'assets/church/logo.png'),
  elders('elders', 'elder', 'name', [('name', 'Name', 1), ('role', 'Role', 1), ('bio', 'About', 5), ('phone', 'Phone (shown to members)', 1)], 'assets/church/logo.png'),
  books('books', 'book', 'title', [('title', 'Title', 1), ('author', 'Author', 1), ('description', 'About the book', 5)], 'assets/church/logo.png');

  const _Kind(this.collection, this.one, this.titleField, this.fields, this.placeholder);
  final String collection;
  final String one;
  final String titleField;
  final List<(String, String, int)> fields;
  final String placeholder;
}

class _DocList extends StatefulWidget {
  const _DocList({required this.kind});
  final _Kind kind;

  @override
  State<_DocList> createState() => _DocListState();
}

class _DocListState extends State<_DocList> with AutomaticKeepAliveClientMixin {
  late Future<List<AdminDoc>> _docs = _load();

  @override
  bool get wantKeepAlive => true;

  Future<List<AdminDoc>> _load() async {
    final docs = await AppScope.read(context).repo.admin.list(widget.kind.collection);
    docs.sort((a, b) => a.integer('order', 999).compareTo(b.integer('order', 999)));
    return docs;
  }

  Future<void> _open([AdminDoc? d, int order = 0]) async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => _DocEditScreen(kind: widget.kind, existing: d, order: order)));
    if (saved == true && mounted) {
      setState(() {
        _docs = _load();
      });
    }
  }

  Future<void> _moveUp(List<AdminDoc> list, int i) async {
    final store = AppScope.read(context).repo.admin;
    final a = list[i], b = list[i - 1];
    try {
      await store.save(widget.kind.collection, a.id, {'order': i - 1}, summary: 'Moved ${a.str(widget.kind.titleField)} up');
      await store.save(widget.kind.collection, b.id, {'order': i}, summary: 'Moved ${b.str(widget.kind.titleField)} down');
      if (mounted) {
        setState(() {
          _docs = _load();
        });
      }
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final k = widget.kind;
    return FutureBuilder<List<AdminDoc>>(
      future: _docs,
      builder: (context, snap) {
        if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(adminError(snap.error!))));
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final list = snap.data!;
        return ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 40), children: [
          if (list.isNotEmpty)
            AdminCard(children: [
              for (final (i, d) in list.indexed)
                AdminRow(
                  title: d.str(k.titleField),
                  subtitle: d.str(k == _Kind.books ? 'author' : (k == _Kind.elders ? 'role' : 'meets')),
                  trailing: i == 0
                      ? null
                      : IconButton(tooltip: 'Move up', onPressed: () => _moveUp(list, i), icon: const Icon(Icons.arrow_upward_rounded, size: 18)),
                  onTap: () => _open(d, i),
                  last: i == list.length - 1,
                ),
            ]),
          const SizedBox(height: 16),
          OutlinedButton.icon(onPressed: () => _open(null, list.length), icon: const Icon(Icons.add_rounded), label: Text('Add a ${k.one}')),
        ]);
      },
    );
  }
}

class _DocEditScreen extends StatefulWidget {
  const _DocEditScreen({required this.kind, this.existing, this.order = 0});
  final _Kind kind;
  final AdminDoc? existing;
  final int order;

  @override
  State<_DocEditScreen> createState() => _DocEditScreenState();
}

class _DocEditScreenState extends State<_DocEditScreen> {
  final _form = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _c = {
    for (final (key, _, _) in widget.kind.fields) key: TextEditingController(text: widget.existing?.str(key) ?? ''),
  };
  late String _image = widget.existing?.str('image') ?? '';
  bool _busy = false;

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pick() async {
    try {
      final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1200, imageQuality: 85);
      if (f == null || !mounted) return;
      setState(() => _busy = true);
      final url = await AppScope.read(context).repo.admin.upload(widget.kind.collection, await f.readAsBytes(), f.name);
      if (mounted) setState(() => _image = url);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final k = widget.kind;
    final title = _c[k.titleField]!.text.trim();
    try {
      await AppScope.read(context).repo.admin.save(
        k.collection,
        widget.existing?.id ?? '',
        {
          for (final e in _c.entries) e.key: e.value.text.trim(),
          if (_image.isNotEmpty) 'image': _image,
          if (widget.existing == null) 'order': widget.order,
        },
        summary: widget.existing == null ? 'Added the ${k.one} $title' : 'Changed the ${k.one} $title',
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final k = widget.kind;
    final title = widget.existing!.str(k.titleField);
    if (!await adminConfirm(context, title: 'Delete $title?', message: 'You can put it back from Recently deleted for 30 days.', action: 'Delete', destructive: true)) return;
    if (!mounted) return;
    try {
      await AppScope.read(context).repo.admin.remove(k.collection, widget.existing!.id, summary: 'Deleted the ${k.one} $title');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final k = widget.kind;
    return Scaffold(
      appBar: BethelAppBar(title: Text(widget.existing == null ? 'Add a ${k.one}' : 'Edit ${k.one}')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 40), children: [
          Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(k == _Kind.elders ? 40 : 12),
              child: SizedBox(width: 80, height: 80, child: BethelImage(_image.isEmpty ? k.placeholder : _image)),
            ),
            const SizedBox(width: 14),
            Flexible(
              child: TextButton.icon(onPressed: _busy ? null : _pick, icon: const Icon(Icons.photo_outlined), label: Text(_image.isEmpty ? 'Choose a photo' : 'Change photo')),
            ),
          ]),
          for (final (key, label, lines) in k.fields)
            AdminField(
              label: label,
              controller: _c[key]!,
              maxLines: lines,
              capitalization: key == 'name' || key == 'title' || key == 'author' || key == 'role' ? TextCapitalization.words : TextCapitalization.sentences,
              keyboardType: key == 'phone' ? TextInputType.phone : null,
              validator: key == k.titleField ? (v) => requiredText(v, label) : null,
            ),
          AdminSaveButton(label: 'Save', busy: _busy, onPressed: _save),
          if (widget.existing != null)
            TextButton(onPressed: _busy ? null : _delete, style: TextButton.styleFrom(foregroundColor: t.colorScheme.error), child: Text('Delete this ${k.one}')),
        ]),
      ),
    );
  }
}

// ------------------------------------------------------------------ photos

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// A small copy for grids: about 480 px on the long side. Made on the phone, off the main
/// thread, so the gallery downloads a fraction of the bytes.
Future<Uint8List> makeThumbnail(Uint8List bytes) => compute(_thumbnail, bytes);

Uint8List _thumbnail(Uint8List bytes) {
  final image = img.decodeImage(bytes);
  if (image == null) return bytes;
  final small = image.width >= image.height ? img.copyResize(image, width: 480) : img.copyResize(image, height: 480);
  return Uint8List.fromList(img.encodeJpg(small, quality: 72));
}

/// Admin › Photos: New album, Add photos (to "Moments <year>"), and albums by year.
class GalleryAdmin extends StatefulWidget {
  const GalleryAdmin({super.key});

  @override
  State<GalleryAdmin> createState() => _GalleryAdminState();
}

class _GalleryAdminState extends State<GalleryAdmin> with AutomaticKeepAliveClientMixin {
  late Future<List<AdminDoc>> _albums = _load();

  @override
  bool get wantKeepAlive => true;

  Future<List<AdminDoc>> _load() => AppScope.read(context).repo.admin.list('galleryAlbums', orderBy: 'date', descending: true);

  Future<void> _open(AdminDoc? d, {bool pickNow = false}) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => GalleryAlbumEditScreen(existing: d, pickNow: pickNow)));
    if (mounted) {
      setState(() {
        _albums = _load();
      });
    }
  }

  /// "Add photos" with no album: this year's Moments album, made if it isn't there yet.
  Future<void> _addToMoments() async {
    final store = AppScope.read(context).repo.admin;
    final year = appNow().year;
    try {
      final id = 'moments-$year';
      var d = await store.get('galleryAlbums', id);
      if (d == null) {
        await store.save('galleryAlbums', id, {'title': 'Moments $year', 'date': DateTime(year), 'auto': true, 'photoCount': 0, 'cover': ''},
            summary: 'Started Moments $year');
        d = await store.get('galleryAlbums', id);
      }
      if (mounted && d != null) await _open(d, pickNow: true);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final t = Theme.of(context);
    return FutureBuilder<List<AdminDoc>>(
      future: _albums,
      builder: (context, snap) {
        if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(adminError(snap.error!))));
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final byYear = <int, List<AdminDoc>>{};
        for (final a in snap.data!) {
          byYear.putIfAbsent((a.date('date') ?? DateTime(2000)).year, () => []).add(a);
        }
        return ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 40), children: [
          Row(children: [
            Expanded(child: FilledButton.icon(onPressed: () => _open(null), icon: const Icon(Icons.add_rounded), label: const Text('New album'))),
            const SizedBox(width: 10),
            Expanded(child: OutlinedButton.icon(onPressed: _addToMoments, icon: const Icon(Icons.photo_outlined), label: const Text('Add photos'))),
          ]),
          const SizedBox(height: 8),
          Text('“Add photos” without an album puts them in Moments ${appNow().year}. On Jan 1 a new one starts by itself.', style: t.textTheme.bodySmall),
          for (final y in byYear.keys.toList()..sort((a, b) => b.compareTo(a))) ...[
            AdminEyebrow('$y'),
            AdminCard(children: [
              for (final (i, a) in byYear[y]!.indexed)
                AdminRow(
                  title: a.str('title'),
                  subtitle: [
                    if (!a.flag('auto') && a.date('date') != null) '${_months[a.date('date')!.month - 1]} $y',
                    '${a.integer('photoCount')} photos',
                    if (a.flag('auto')) 'automatic',
                  ].join(' · '),
                  trailing: a.str('cover').isEmpty ? null : BethelImage(a.str('cover'), width: 44, height: 44, radius: 8),
                  onTap: () => _open(a),
                  last: i == byYear[y]!.length - 1,
                ),
            ]),
          ],
        ]);
      },
    );
  }
}

/// New album, or an album's photos: upload many at once, set the cover, captions, delete.
class GalleryAlbumEditScreen extends StatefulWidget {
  const GalleryAlbumEditScreen({super.key, this.existing, this.pickNow = false});
  final AdminDoc? existing;

  /// Opens the photo picker straight away ("Add photos").
  final bool pickNow;

  @override
  State<GalleryAlbumEditScreen> createState() => _GalleryAlbumEditScreenState();
}

class _GalleryAlbumEditScreenState extends State<GalleryAlbumEditScreen> {
  final _form = GlobalKey<FormState>();
  late String _id = widget.existing?.id ?? '';
  late final _title = TextEditingController(text: widget.existing?.str('title') ?? '');
  late DateTime _date = widget.existing?.date('date') ?? DateTime(appNow().year, appNow().month, appNow().day);
  late String _eventId = widget.existing?.str('eventId') ?? '';
  late String _cover = widget.existing?.str('cover') ?? '';
  late final bool _auto = widget.existing?.flag('auto') ?? false;
  List<AdminDoc> _photos = [];
  List<AdminDoc> _events = [];
  bool _busy = false;
  bool _notify = false;
  (int, int)? _progress; // done, total

  @override
  void initState() {
    super.initState();
    _loadPhotos();
    _loadEvents();
    if (widget.pickNow) WidgetsBinding.instance.addPostFrameCallback((_) => _addPhotos());
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _loadPhotos() async {
    if (_id.isEmpty) return;
    final p = await AppScope.read(context).repo.admin.list('galleryPhotos', where: {'albumId': _id}, orderBy: 'order', limit: 2000);
    if (mounted) setState(() => _photos = p);
  }

  Future<void> _loadEvents() async {
    try {
      final e = await AppScope.read(context).repo.admin.list('events');
      if (mounted) setState(() => _events = e);
    } catch (err, st) {
      logQuietly('pages_admin:404', err, st);
    }
  }

  /// Saves the album's details; returns its id (new albums get one here).
  Future<String?> _saveDetails({bool quiet = false}) async {
    if (!_auto && !(_form.currentState?.validate() ?? false)) return null;
    final store = AppScope.read(context).repo.admin;
    final title = _title.text.trim();
    _id = await store.save(
      'galleryAlbums',
      _id,
      {
        'title': title,
        'date': _date,
        'eventId': _eventId,
        'cover': _cover,
        'photoCount': _photos.length,
        if (_auto) 'auto': true,
      },
      summary: widget.existing == null && !quiet ? 'Added the album $title' : 'Changed the album $title',
    );
    return _id;
  }

  Future<void> _addPhotos() async {
    List<XFile> files;
    try {
      files = await ImagePicker().pickMultiImage(maxWidth: 2000, imageQuality: 85);
    } catch (e) {
      if (mounted) showToast(context, 'Couldn’t open the photos: $e');
      return;
    }
    if (files.isEmpty || !mounted) return;
    setState(() => _busy = true);
    final store = AppScope.read(context).repo.admin;
    try {
      final id = await _saveDetails(quiet: true);
      if (id == null) return;
      final docs = <Map<String, Object?>>[];
      setState(() => _progress = (0, files.length));
      for (final (i, f) in files.indexed) {
        final bytes = await f.readAsBytes();
        final url = await store.upload('gallery', bytes, f.name);
        final thumb = await store.upload('gallery', await makeThumbnail(bytes), 'thumb.jpg');
        docs.add({'albumId': id, 'url': url, 'thumb': thumb, 'caption': '', 'order': _photos.length + i, 'addedAt': appNow()});
        if (mounted) setState(() => _progress = (i + 1, files.length));
      }
      await store.addAll('galleryPhotos', docs, summary: 'Added ${docs.length} photos to ${_title.text.trim()}');
      if (_cover.isEmpty && docs.isNotEmpty) _cover = '${docs.first['thumb']}';
      await _loadPhotos();
      await store.save('galleryAlbums', id, {'photoCount': _photos.length, 'cover': _cover}, summary: 'Updated ${_title.text.trim()}');
      if (_notify) {
        await store.save('announcements', '', {
          'title': 'New photos: ${_title.text.trim()}',
          'body': '${docs.length} photos added to the gallery.',
          'route': 'home',
          'createdAt': appNow(),
          'status': 'queued',
        }, summary: 'Told everyone about the new photos in ${_title.text.trim()}');
      }
      if (mounted) showToast(context, 'Added ${docs.length} photos.');
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
        });
      }
    }
  }

  Future<void> _photoMenu(AdminDoc p) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.star_outline_rounded), title: const Text('Make it the cover'), onTap: () => Navigator.pop(ctx, 'cover')),
          ListTile(leading: const Icon(Icons.short_text_rounded), title: const Text('Caption'), onTap: () => Navigator.pop(ctx, 'caption')),
          ListTile(leading: const Icon(Icons.delete_outline_rounded), title: const Text('Delete'), onTap: () => Navigator.pop(ctx, 'delete')),
        ]),
      ),
    );
    if (!mounted || choice == null) return;
    final store = AppScope.read(context).repo.admin;
    final title = _title.text.trim();
    try {
      switch (choice) {
        case 'cover':
          _cover = p.str('thumb').isEmpty ? p.str('url') : p.str('thumb');
          await store.save('galleryAlbums', _id, {'cover': _cover}, summary: 'New cover for $title');
          setState(() {});
        case 'caption':
          final c = TextEditingController(text: p.str('caption'));
          final text = await showDialog<String>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Caption'),
              content: TextField(controller: c, autofocus: true, maxLength: 120),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                TextButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Save')),
              ],
            ),
          );
          c.dispose();
          if (text != null) {
            await store.save('galleryPhotos', p.id, {'caption': text}, summary: 'Caption in $title');
            await _loadPhotos();
          }
        case 'delete':
          if (!await adminConfirm(context, title: 'Delete this photo?', message: 'You can put it back from Recently deleted for 30 days.', action: 'Delete', destructive: true)) {
            return;
          }
          await store.remove('galleryPhotos', p.id, summary: 'Deleted a photo from $title');
          await _loadPhotos();
          await store.save('galleryAlbums', _id, {'photoCount': _photos.length}, summary: 'Updated $title');
      }
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    }
  }

  /// Deletes the album and its photos. Each goes to Recently deleted, so it can be put back.
  Future<void> _deleteAlbum() async {
    final title = _title.text.trim().isEmpty ? 'this album' : _title.text.trim();
    final n = _photos.length;
    if (!await adminConfirm(
      context,
      title: 'Delete $title?',
      message: 'The album and its ${n == 1 ? '1 photo' : '$n photos'} leave the gallery for everyone. '
          'You can put them back from Recently deleted for 30 days (the album first, then its photos).',
      action: 'Delete album',
      destructive: true,
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    final store = AppScope.read(context).repo.admin;
    try {
      for (final p in _photos) {
        await store.remove('galleryPhotos', p.id, summary: 'Deleted a photo with the album $title');
      }
      await store.remove('galleryAlbums', _id, summary: 'Deleted the album $title ($n photos)');
      if (mounted) {
        showToast(context, 'Deleted $title.');
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      if (await _saveDetails() != null && mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final eventOptions = {'': 'None', for (final e in _events) e.id: e.str('title')};
    return Scaffold(
      appBar: BethelAppBar(title: Text(widget.existing == null ? 'New album' : _title.text.isEmpty ? 'Album' : _title.text)),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
          if (!_auto) ...[
            AdminField(label: 'Album name', controller: _title, capitalization: TextCapitalization.words, hint: 'Special Meetings 2026', validator: (v) => requiredText(v, 'A name')),
            AdminPickerField(
              label: 'Date',
              value: '${_months[_date.month - 1]} ${_date.day}, ${_date.year}',
              help: 'This decides the year folder: it goes in ${_date.year}, even if photos are added later.',
              onTap: () async {
                final d = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2000), lastDate: DateTime(appNow().year + 1, 12, 31));
                if (d != null) setState(() => _date = d);
              },
            ),
            if (_events.isNotEmpty)
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const AdminLabel('Link to an event (optional)'),
                DropdownButtonFormField<String>(
                  initialValue: eventOptions.containsKey(_eventId) ? _eventId : '',
                  isExpanded: true,
                  items: [for (final e in eventOptions.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
                  onChanged: (v) => setState(() => _eventId = v ?? ''),
                ),
                const AdminHint('Its event page shows “Photos from these meetings”.'),
              ]),
          ] else
            Padding(padding: const EdgeInsets.only(top: 12), child: Text('Photos added without an album. A new one starts every January.', style: t.textTheme.bodySmall)),
          const SizedBox(height: 18),
          Row(children: [
            Expanded(
              child: Text(
                _progress == null ? 'Photos · ${_photos.length}' : 'Uploading ${_progress!.$1} of ${_progress!.$2}…',
                style: t.textTheme.labelLarge,
              ),
            ),
            TextButton.icon(onPressed: _busy ? null : _addPhotos, icon: const Icon(Icons.add_photo_alternate_outlined), label: const Text('Add photos')),
          ]),
          if (_progress != null) LinearProgressIndicator(value: _progress!.$2 == 0 ? null : _progress!.$1 / _progress!.$2),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            children: [
              for (final p in _photos)
                GestureDetector(
                  onTap: () => _photoMenu(p),
                  onLongPress: () => _photoMenu(p),
                  child: Stack(fit: StackFit.expand, children: [
                    BethelImage(p.str('thumb').isEmpty ? p.str('url') : p.str('thumb'), radius: 8, width: 90),
                    if (_cover.isNotEmpty && (_cover == p.str('thumb') || _cover == p.str('url')))
                      const Positioned(right: 4, top: 4, child: Icon(Icons.star_rounded, color: Colors.white, size: 18)),
                  ]),
                ),
            ],
          ),
          if (_photos.isNotEmpty) const AdminHint('Tap a photo to make it the cover, add a caption or delete it.'),
          const AdminHint('Uploads are resized to save space; your originals stay on your phone.'),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Tell everyone'),
            subtitle: const Text('“New photos” notification when the upload finishes'),
            value: _notify,
            onChanged: (v) => setState(() => _notify = v),
          ),
          if (!_auto) AdminSaveButton(label: 'Save album', busy: _busy, onPressed: _save),
          if (_id.isNotEmpty) ...[
            const SizedBox(height: 12),
            Center(
              child: TextButton(
                key: const Key('delete-album'),
                onPressed: _busy ? null : _deleteAlbum,
                style: TextButton.styleFrom(foregroundColor: t.colorScheme.error),
                child: const Text('Delete this album'),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}
