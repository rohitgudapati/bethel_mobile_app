import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';

import '../bethel/ask_to_join.dart';

import '../app/app_state.dart';
import '../app/clock.dart';
import '../data/models.dart';
import '../widgets/common.dart';
import '../widgets/motion.dart';
import '../widgets/bethel_app_bar.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _albumLine(GalleryAlbum a) => [
      if (!a.auto) '${_months[a.date.month - 1]} ${a.date.year}' else 'Everyday photos',
      '${a.photoCount} ${a.photoCount == 1 ? 'photo' : 'photos'}',
    ].join(' · ');

/// More › Photo gallery (wireframes 12k-2, 12k-3): this year's albums, then a folder for each
/// earlier year. Albums move into their year's folder by themselves when the year turns.
class GalleryScreen extends StatefulWidget {
  const GalleryScreen({super.key});

  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen> {
  late Future<BethelStatus> _status = AppScope.read(context).repo.bethelStatus();
  late final Future<List<GalleryAlbum>> _albums = _status.then((s) => s.galleryLocked ? const <GalleryAlbum>[] : AppScope.read(context).repo.galleryAlbums());

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Photo gallery')),
      // Church admin › Bethel only › Photos (wireframe AC1): people not on the list can ask to join.
      body: FutureBuilder<BethelStatus>(
        future: _status,
        builder: (context, st) {
          final status = st.data;
          if (status == null && !st.hasError) return const Center(child: CircularProgressIndicator());
          if (status != null && status.galleryLocked) {
            return BethelOnlyNotice(
              what: 'Church photos',
              asked: status.asked,
              onAsked: () {
                final next = AppScope.read(context).repo.bethelStatus();
                setState(() {
                  _status = next;
                });
              },
            );
          }
          return _albumsView(context);
        },
      ),
    );
  }

  Widget _albumsView(BuildContext context) {
    final t = Theme.of(context);
    return FutureBuilder<List<GalleryAlbum>>(
        future: _albums,
        builder: (context, snap) {
          if (snap.hasError) {
            return const BethelEmptyState(icon: Icons.wifi_off_rounded, title: 'Couldn’t load the photos', message: 'Check your connection and try again.');
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final all = snap.data!;
          if (all.isEmpty) {
            return const BethelEmptyState(icon: Icons.photo_library_outlined, title: 'No photos yet', message: 'Photos from church life appear here');
          }
          final year = appNow().year;
          final now = all.where((a) => a.year >= year).toList();
          final years = <int, List<GalleryAlbum>>{};
          for (final a in all.where((a) => a.year < year)) {
            years.putIfAbsent(a.year, () => []).add(a);
          }
          final earlier = years.keys.toList()..sort((a, b) => b.compareTo(a));
          return ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 40), children: [
            Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
              Expanded(child: Text('$year', style: t.textTheme.headlineMedium)),
              Flexible(
                child: Text(now.isEmpty ? 'This year' : 'This year · ${now.length} ${now.length == 1 ? 'album' : 'albums'}',
                    textAlign: TextAlign.end, style: t.textTheme.bodySmall),
              ),
            ]),
            const SizedBox(height: 12),
            if (now.isEmpty)
              Text('No albums yet this year.', style: t.textTheme.bodyMedium)
            else ...[
              AlbumCard(album: now.first, wide: true),
              if (now.length > 1) ...[
                const SizedBox(height: 16),
                _AlbumGrid(albums: now.skip(1).toList()),
              ],
            ],
            if (earlier.isNotEmpty) ...[
              const SizedBox(height: 28),
              Text('EARLIER YEARS', style: t.textTheme.labelSmall?.copyWith(letterSpacing: 1.6, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              for (final y in earlier)
                Padding(padding: const EdgeInsets.only(bottom: 14), child: YearFolder(year: y, albums: years[y]!)),
            ],
          ]);
        },
      );
  }
}

class _AlbumGrid extends StatelessWidget {
  const _AlbumGrid({required this.albums});
  final List<GalleryAlbum> albums;

  @override
  Widget build(BuildContext context) => GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 16,
        crossAxisSpacing: 12,
        childAspectRatio: 0.74,
        children: [for (final a in albums) AlbumCard(album: a)],
      );
}

/// An album: its cover, name and how many photos.
class AlbumCard extends StatelessWidget {
  const AlbumCard({super.key, required this.album, this.wide = false});
  final GalleryAlbum album;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return PressScale(
      child: InkWell(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => GalleryAlbumScreen(album: album))),
        borderRadius: BorderRadius.circular(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: wide ? MainAxisSize.min : MainAxisSize.max, children: [
          // In a grid the picture takes whatever the name leaves, so it never overflows.
          if (wide)
            AspectRatio(aspectRatio: 16 / 10, child: Hero(tag: 'album-${album.id}', child: BethelImage(album.cover, radius: 16)))
          else
            Expanded(child: Hero(tag: 'album-${album.id}', child: SizedBox(width: double.infinity, child: BethelImage(album.cover, radius: 16)))),
          const SizedBox(height: 8),
          Text(album.title, style: t.textTheme.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(_albumLine(album), style: t.textTheme.bodySmall),
        ]),
      ),
    );
  }
}

/// An earlier year as a folder: a collage of its covers and the year in large italic.
class YearFolder extends StatelessWidget {
  const YearFolder({super.key, required this.year, required this.albums});
  final int year;
  final List<GalleryAlbum> albums;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final covers = [for (final a in albums) if (a.cover.isNotEmpty) a.cover];
    String cover(int i) => covers.isEmpty ? '' : covers[i % covers.length];
    final photos = albums.fold<int>(0, (s, a) => s + a.photoCount);
    return PressScale(
      child: Semantics(
        button: true,
        label: '$year, ${albums.length} albums',
        child: GestureDetector(
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => YearScreen(year: year, albums: albums))),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: SizedBox(
              height: 170,
              child: Stack(fit: StackFit.expand, children: [
                Row(children: [
                  Expanded(flex: 2, child: BethelImage(cover(0))),
                  const SizedBox(width: 2),
                  Expanded(
                    child: Column(children: [
                      Expanded(child: BethelImage(cover(1))),
                      const SizedBox(height: 2),
                      Expanded(child: BethelImage(cover(2))),
                    ]),
                  ),
                ]),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x0D141816), Color(0xC7141816)]),
                  ),
                ),
                Positioned(
                  left: 18,
                  right: 18,
                  bottom: 14,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text('$year',
                            style: t.textTheme.displayMedium?.copyWith(color: Colors.white, fontStyle: FontStyle.italic, height: 0.95, letterSpacing: -1)),
                        Text('${albums.length} ${albums.length == 1 ? 'album' : 'albums'} · $photos photos',
                            style: const TextStyle(color: Colors.white, fontSize: 13)),
                      ]),
                    ),
                    const CircleAvatar(radius: 18, backgroundColor: Color(0x33FFFFFF), child: Icon(Icons.chevron_right_rounded, color: Colors.white)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// One earlier year: "2025 · A year at Bethel", then its albums.
class YearScreen extends StatelessWidget {
  const YearScreen({super.key, required this.year, required this.albums});
  final int year;
  final List<GalleryAlbum> albums;

  @override
  Widget build(BuildContext context) {
    RouteTrail.name(context, '$year');
    final t = Theme.of(context);
    final photos = albums.fold<int>(0, (s, a) => s + a.photoCount);
    return Scaffold(
      body: CustomScrollView(slivers: [
        SliverAppBar(
          pinned: true,
          expandedHeight: 230,
          foregroundColor: Colors.white,
          backgroundColor: t.colorScheme.primary,
          flexibleSpace: FlexibleSpaceBar(
            titlePadding: const EdgeInsetsDirectional.only(start: 56, bottom: 14),
            title: Text('$year', style: const TextStyle(color: Colors.white, fontStyle: FontStyle.italic)),
            background: Stack(fit: StackFit.expand, children: [
              BethelImage(albums.first.cover),
              const DecoratedBox(
                decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x1A141816), Color(0xCC141816)])),
              ),
              Positioned(
                left: 20,
                bottom: 48,
                child: Text('A year at Bethel · ${albums.length} albums · $photos photos', style: const TextStyle(color: Colors.white, fontSize: 14)),
              ),
            ]),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
          sliver: SliverGrid.count(
            crossAxisCount: 2,
            mainAxisSpacing: 16,
            crossAxisSpacing: 12,
            childAspectRatio: 0.74,
            children: [for (final a in albums) AlbumCard(album: a)],
          ),
        ),
      ]),
    );
  }
}

/// An album's photos as a grid of small copies; tap one to see it full screen.
class GalleryAlbumScreen extends StatefulWidget {
  const GalleryAlbumScreen({super.key, required this.album});
  final GalleryAlbum album;

  @override
  State<GalleryAlbumScreen> createState() => _GalleryAlbumScreenState();
}

class _GalleryAlbumScreenState extends State<GalleryAlbumScreen> {
  late final Future<List<GalleryPhoto>> _photos = AppScope.read(context).repo.galleryPhotos(widget.album.id);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: Text(widget.album.title)),
      body: FutureBuilder<List<GalleryPhoto>>(
        future: _photos,
        builder: (context, snap) {
          if (snap.hasError) return const BethelEmptyState(icon: Icons.wifi_off_rounded, title: 'Couldn’t load the photos', message: 'Check your connection and try again.');
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final photos = snap.data!;
          if (photos.isEmpty) return const BethelEmptyState(icon: Icons.photo_outlined, title: 'No photos yet', message: 'They’ll appear here soon.');
          return CustomScrollView(slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Text(_albumLine(widget.album), style: t.textTheme.bodySmall),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(2, 0, 2, 40),
              sliver: SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 2, crossAxisSpacing: 2),
                itemCount: photos.length,
                itemBuilder: (context, i) => GestureDetector(
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PhotoViewer(photos: photos, start: i))),
                  child: Hero(tag: 'photo-${photos[i].id}', child: SizedBox.expand(child: BethelImage(photos[i].small, decodeWidth: 140))),
                ),
              ),
            ),
          ]);
        },
      ),
    );
  }
}

/// Full screen: swipe between photos, pinch to zoom.
class PhotoViewer extends StatefulWidget {
  const PhotoViewer({super.key, required this.photos, required this.start});
  final List<GalleryPhoto> photos;
  final int start;

  @override
  State<PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<PhotoViewer> {
  late int _i = widget.start;
  late final _pages = PageController(initialPage: widget.start);

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Widget _arrow(Alignment a, IconData icon, String label, int step) => Align(
        alignment: a,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: IconButton.filledTonal(
            tooltip: label,
            onPressed: () => _pages.animateToPage(_i + step, duration: const Duration(milliseconds: 250), curve: Curves.easeOut),
            icon: Icon(icon),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = widget.photos[_i];
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: BethelAppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('${_i + 1} of ${widget.photos.length}', style: const TextStyle(color: Colors.white, fontSize: 16)),
      ),
      body: Column(children: [
        Expanded(
          child: Stack(children: [
            PageView.builder(
              controller: _pages,
              itemCount: widget.photos.length,
              onPageChanged: (i) => setState(() => _i = i),
              itemBuilder: (context, i) => InteractiveViewer(
                maxScale: 4,
                child: Center(child: Hero(tag: 'photo-${widget.photos[i].id}', child: BethelImage(widget.photos[i].url, fit: BoxFit.contain))),
              ),
            ),
            // On a computer there's no swipe: arrows (and the keyboard's arrow keys) move between photos.
            if (kIsWeb || !(defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.android)) ...[
              if (_i > 0) _arrow(Alignment.centerLeft, Icons.chevron_left_rounded, 'Previous photo', -1),
              if (_i < widget.photos.length - 1) _arrow(Alignment.centerRight, Icons.chevron_right_rounded, 'Next photo', 1),
            ],
          ]),
        ),
        if (p.caption.isNotEmpty)
          SafeArea(
            top: false,
            child: Padding(padding: const EdgeInsets.all(16), child: Text(p.caption, style: const TextStyle(color: Colors.white, fontSize: 15))),
          ),
      ]),
    );
  }
}
