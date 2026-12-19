import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../app/theme.dart';
import 'bible_text.dart';
import 'commentary.dart';

/// Opens the commentary on a chapter. With [verse], it scrolls to the part about that verse.
Future<void> showCommentary(BuildContext context, {required int book, required int chapter, int? verse}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: .88,
      minChildSize: .4,
      maxChildSize: 1,
      builder: (ctx, scroll) => CommentaryView(book: book, chapter: chapter, verse: verse, scroll: scroll),
    ),
  );
}

class CommentaryView extends StatefulWidget {
  const CommentaryView({super.key, required this.book, required this.chapter, this.verse, this.scroll});
  final int book;
  final int chapter;
  final int? verse;
  final ScrollController? scroll;

  @override
  State<CommentaryView> createState() => _CommentaryViewState();
}

class _CommentaryViewState extends State<CommentaryView> {
  late final Future<CommentaryChapter?> _future = Commentary.chapter(widget.book, widget.chapter);
  final _target = GlobalKey();
  bool _scrolled = false;

  void _scrollToTarget(bool first) {
    if (_scrolled || widget.verse == null || first) return;
    _scrolled = true;
    // After the sheet has finished opening, so the part's heading stays in view.
    Future.delayed(const Duration(milliseconds: 350), () {
      final ctx = _target.currentContext;
      if (mounted && ctx != null) Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 250));
    });
  }

  String _range(CommentarySection s) => s.from == s.to ? 'Verse ${s.from}' : 'Verses ${s.from}–${s.to}';

  Future<void> _share(CommentarySection s) async {
    final box = context.findRenderObject() as RenderBox?;
    final ref = bibleRef(widget.book, widget.chapter, verses: [for (var v = s.from; v <= s.to; v++) v]);
    await SharePlus.instance.share(ShareParams(
      text: '$ref\n\n${s.text}\n\n— ${Commentary.fullName}',
      sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    return FutureBuilder<CommentaryChapter?>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        final c = snap.data;
        if (c == null || c.sections.isEmpty) {
          return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('No commentary for this chapter.', style: t.textTheme.bodyMedium)));
        }
        final target = widget.verse == null ? null : c.sectionFor(widget.verse!);
        _scrollToTarget(identical(target, c.sections.first));
        final body = TextStyle(fontFamily: BethelFonts.display, fontSize: 17, height: 1.6, color: t.colorScheme.onSurface);
        return ListView(
          controller: widget.scroll,
          padding: EdgeInsets.fromLTRB(20, 0, 20, 32 + MediaQuery.paddingOf(context).bottom),
          children: [
            Row(children: [
              Expanded(
                child: Text('COMMENTARY · ${Commentary.name.toUpperCase()}',
                    style: t.textTheme.labelMedium?.copyWith(color: tk.brassText, letterSpacing: 1, fontWeight: FontWeight.w700)),
              ),
              IconButton(tooltip: 'Close', onPressed: () => Navigator.maybePop(context), icon: const Icon(Icons.close_rounded)),
            ]),
            Text(bibleRef(widget.book, widget.chapter), style: t.textTheme.headlineSmall),
            const SizedBox(height: 4),
            Row(children: [
              Icon(Icons.offline_bolt_outlined, size: 14, color: t.colorScheme.onSurfaceVariant),
              const SizedBox(width: 4),
              Text('Works without internet', style: t.textTheme.bodySmall),
            ]),
            if (c.outline.isNotEmpty) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: tk.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: tk.hairline)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('In this chapter', style: t.textTheme.titleSmall),
                  const SizedBox(height: 6),
                  for (final (line, range) in c.outline)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        SizedBox(width: 56, child: Text(range, style: t.textTheme.bodySmall?.copyWith(color: tk.brassText))),
                        Expanded(child: Text(line, style: t.textTheme.bodyMedium)),
                      ]),
                    ),
                ]),
              ),
            ],
            for (final s in c.sections)
              Container(
                key: identical(s, target) ? _target : null,
                margin: const EdgeInsets.only(top: 16),
                padding: identical(s, target) ? const EdgeInsets.all(12) : EdgeInsets.zero,
                decoration: identical(s, target)
                    ? BoxDecoration(color: BethelColors.brassSoft.withValues(alpha: t.brightness == Brightness.dark ? .12 : 1), borderRadius: BorderRadius.circular(14))
                    : null,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(
                      child: Text(_range(s), style: t.textTheme.titleSmall?.copyWith(color: t.colorScheme.primary, fontWeight: FontWeight.w700)),
                    ),
                    IconButton(
                      tooltip: 'Share ${_range(s)}',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _share(s),
                      icon: const Icon(Icons.ios_share_rounded, size: 20),
                    ),
                  ]),
                  for (final p in s.paragraphs) Padding(padding: const EdgeInsets.only(top: 10), child: Text(p, style: body)),
                ]),
              ),
            const SizedBox(height: 20),
            Text('${Commentary.fullName} (1706). Public domain.', style: t.textTheme.bodySmall),
          ],
        );
      },
    );
  }
}
