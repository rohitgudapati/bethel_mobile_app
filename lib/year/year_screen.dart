import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';

import '../app/app_state.dart';
import '../app/log.dart';
import '../app/theme.dart';
import '../widgets/bethel_app_bar.dart';
import '../widgets/common.dart';
import 'year_log.dart';

const _ivoryMuted = Color(0xC7F5F2EB);

/// Home, Dec 20 – Jan 6 (members with something to show): the way into Your year at Bethel.
class YearRecapCard extends StatelessWidget {
  const YearRecapCard({super.key, required this.year, required this.stats});
  final int year;
  final YearStats stats;

  @override
  Widget build(BuildContext context) {
    final days = stats.days.length;
    return Semantics(
      button: true,
      label: 'Your $year at Bethel. $days days in the Word. See your year',
      excludeSemantics: true,
      child: Material(
        color: BethelColors.forest,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => YearAtBethelScreen(year: year))),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 22, 18, 20),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('YOUR $year AT BETHEL',
                      style: const TextStyle(fontSize: 12, letterSpacing: 1.2, fontWeight: FontWeight.w600, color: BethelColors.brassLight)),
                  const SizedBox(height: 10),
                  Text(days == 1 ? '1 day in the Word' : '$days days in the Word',
                      style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 26, height: 1.15, color: BethelColors.ivory)),
                  const SizedBox(height: 4),
                  const Text('See your year', style: TextStyle(fontSize: 15, color: _ivoryMuted)),
                ]),
              ),
              const Icon(Icons.arrow_forward_rounded, color: BethelColors.ivory),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Your year at Bethel (wireframe AH6): a few quiet pages, tap to go on. Private: only the
/// member sees it; sharing is a picture they choose.
class YearAtBethelScreen extends StatefulWidget {
  const YearAtBethelScreen({super.key, required this.year});
  final int year;

  @override
  State<YearAtBethelScreen> createState() => _YearAtBethelScreenState();
}

class _YearAtBethelScreenState extends State<YearAtBethelScreen> {
  int _page = 0;
  int _bestStreak = 0;

  @override
  void initState() {
    super.initState();
    AppScope.read(context).repo.myTriviaStats().then((s) {
      if (mounted) setState(() => _bestStreak = s.bestStreak);
    }, onError: (Object err, StackTrace st) => logQuietly('year_screen:trivia', err, st));
  }

  List<({String eyebrow, String title, List<(String, String)> stats})> _pages(YearStats s) {
    final books = s.chapters.map((c) => c.split(':').first).toSet().length;
    final songsOpened = s.songs.values.fold(0, (a, b) => a + b);
    return [
      (
        eyebrow: 'YOUR ${widget.year} AT BETHEL',
        title: s.days.length == 1 ? 'You spent time with God’s Word on 1 day.' : 'You spent time with God’s Word on ${s.days.length} days.',
        stats: [if (s.longestRun > 1) ('${s.longestRun}', 'days in a row, your longest run')],
      ),
      if (s.chapters.isNotEmpty)
        (
          eyebrow: 'THE BIBLE',
          title: s.chapters.length == 1 ? 'You read 1 chapter.' : 'You read ${s.chapters.length} chapters.',
          stats: [('$books', books == 1 ? 'book of the Bible' : 'books of the Bible')],
        ),
      if (s.songs.isNotEmpty)
        (
          eyebrow: 'SONGS',
          title: 'The song you opened most:\n${s.topSong}',
          stats: [('$songsOpened', 'times you opened a song')],
        ),
      if (s.prayed.isNotEmpty || _bestStreak > 1)
        (
          eyebrow: 'TOGETHER',
          title: s.prayed.isEmpty ? 'You kept learning, day after day.' : 'You prayed for ${s.prayed.length} ${s.prayed.length == 1 ? 'request' : 'requests'} on the prayer wall.',
          stats: [if (_bestStreak > 1) ('$_bestStreak', 'days, your best trivia streak')],
        ),
      (
        eyebrow: 'THANK YOU',
        title: 'Thank you for being part of Bethel this year.',
        stats: const [],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).yearLog.of(widget.year);
    final pages = _pages(s);
    final p = pages[_page.clamp(0, pages.length - 1)];
    final last = _page >= pages.length - 1;
    void go(int d) => setState(() => _page = (_page + d).clamp(0, pages.length - 1));
    return Scaffold(
      backgroundColor: BethelColors.forest,
      body: SafeArea(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => go(d.localPosition.dx < MediaQuery.sizeOf(context).width / 3 ? -1 : 1),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                for (var i = 0; i < pages.length; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(
                    child: Container(
                      height: 3,
                      decoration: BoxDecoration(color: i <= _page ? BethelColors.ivory : const Color(0x40F5F2EB), borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                ],
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded, color: BethelColors.ivory),
                ),
              ]),
              const SizedBox(height: 28),
              Text(p.eyebrow, style: const TextStyle(fontSize: 13, letterSpacing: 1.4, fontWeight: FontWeight.w700, color: BethelColors.brassLight)),
              const SizedBox(height: 14),
              Text(p.title, style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 32, height: 1.2, color: BethelColors.ivory)),
              const SizedBox(height: 28),
              for (final (n, label) in p.stats) ...[
                Text(n, style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 54, height: 1, color: BethelColors.ivory)),
                const SizedBox(height: 4),
                Text(label, style: const TextStyle(fontSize: 15, color: _ivoryMuted)),
                const SizedBox(height: 22),
              ],
              const Spacer(),
              if (last)
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: BethelColors.ivory, foregroundColor: BethelColors.forest),
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ShareYearScreen(year: widget.year, stats: s))),
                  icon: const Icon(Icons.ios_share_rounded),
                  label: const Text('Share your year'),
                )
              else
                const Text('Tap to go on', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: _ivoryMuted)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Share your year (wireframe AH7): a picture the member chooses what goes on. Prayers and
/// names are never on it.
class ShareYearScreen extends StatefulWidget {
  const ShareYearScreen({super.key, required this.year, required this.stats});
  final int year;
  final YearStats stats;

  @override
  State<ShareYearScreen> createState() => _ShareYearScreenState();
}

class _ShareYearScreenState extends State<ShareYearScreen> {
  final _card = GlobalKey();
  late final Map<String, bool> _show = {
    'Days': true,
    if (widget.stats.chapters.isNotEmpty) 'Chapters': true,
    if (widget.stats.longestRun > 1) 'Longest run': false,
    if (widget.stats.topSong.isNotEmpty) 'Top song': false,
  };
  bool _busy = false;

  Future<void> _share() async {
    setState(() => _busy = true);
    try {
      final box = _card.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await box.toImage(pixelRatio: 3);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) return;
      await SharePlus.instance.share(ShareParams(
        files: [XFile.fromData(png.buffer.asUint8List(), mimeType: 'image/png', name: 'my-${widget.year}-at-bethel.png')],
        text: 'My ${widget.year} at Bethel',
      ));
    } catch (err, st) {
      logQuietly('year_screen:share', err, st);
      if (mounted) showBethelToast(context, 'Couldn’t make the picture. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final s = widget.stats;
    final lines = [
      if (_show['Days'] == true) s.days.length == 1 ? '1 day in the Word' : '${s.days.length} days in the Word',
      if (_show['Chapters'] == true) s.chapters.length == 1 ? '1 chapter read' : '${s.chapters.length} chapters read',
      if (_show['Longest run'] == true) '${s.longestRun} days in a row',
      if (_show['Top song'] == true) 'Most opened song: ${s.topSong}',
    ];
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Share your year')),
      body: ListView(padding: const EdgeInsets.fromLTRB(36, 8, 36, 40), children: [
        RepaintBoundary(
          key: _card,
          child: AspectRatio(
            aspectRatio: 9 / 14,
            child: Container(
              padding: const EdgeInsets.all(26),
              decoration: BoxDecoration(color: BethelColors.forest, borderRadius: BorderRadius.circular(26)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('MY ${widget.year} AT BETHEL',
                    style: const TextStyle(fontSize: 12, letterSpacing: 1.4, fontWeight: FontWeight.w700, color: BethelColors.brassLight)),
                const SizedBox(height: 18),
                for (final l in lines) ...[
                  Text(l, style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 26, height: 1.2, color: BethelColors.ivory)),
                  const SizedBox(height: 12),
                ],
                const Spacer(),
                const Text('Bethel Prayer House', style: TextStyle(fontSize: 13, color: _ivoryMuted)),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text('Choose what to show. Prayers and names are never on the picture.', style: t.textTheme.bodySmall),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final k in _show.keys)
            FilterChip(label: Text(k), selected: _show[k]!, onSelected: (v) => setState(() => _show[k] = v)),
        ]),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: _busy || lines.isEmpty ? null : _share,
          icon: const Icon(Icons.ios_share_rounded),
          label: const Text('Share picture'),
        ),
      ]),
    );
  }
}
