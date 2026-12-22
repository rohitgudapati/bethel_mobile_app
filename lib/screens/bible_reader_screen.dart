import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../app/app_state.dart';
import '../app/clock.dart';
import '../app/theme.dart';
import '../bible/bible_search.dart';
import '../bible/bible_search_screen.dart';
import '../bible/bible_text.dart';
import '../bible/books.dart';
import '../bible/verse_counts.dart';
import '../widgets/common.dart';
import 'notes_screen.dart';
import 'reading_plan_screen.dart';
import '../widgets/bethel_app_bar.dart';
import '../widgets/sign_in_prompt.dart';

/// The Bible: one chapter at a time, KJV or Telugu, optionally both verse by verse.
/// Tap verses to highlight, copy, share or compare them.
class BibleReaderScreen extends StatefulWidget {
  const BibleReaderScreen({super.key, this.asTab = false});

  /// Shown as the Bible tab: no back button, and today's reading on top when a plan is due.
  final bool asTab;

  @override
  State<BibleReaderScreen> createState() => _BibleReaderScreenState();
}

class _BibleReaderScreenState extends State<BibleReaderScreen> {
  final Set<int> _selected = {};
  final _scroll = ScrollController();

  // After a search: the verse to bring into view and mark.
  int? _jumpVerse;
  final _jumpKey = GlobalKey();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _search(AppState s) async {
    final r = await Navigator.push<BibleJump>(context, MaterialPageRoute(builder: (_) => BibleSearchScreen(version: s.bibleVersion)));
    if (r == null || !mounted) return;
    if (r.version != s.bibleVersion && !s.bibleParallel) s.setBibleVersion(r.version);
    _go(s, r.book, r.chapter);
    _openAt(r.book, r.chapter, r.verse);
  }

  /// Scrolls until the searched verse is built, then lines it up near the top.
  void _bringIntoView(int verse, int count, int tries) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _jumpVerse != verse) return;
      final ctx = _jumpKey.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(ctx, alignment: .15, duration: const Duration(milliseconds: 250));
        return;
      }
      if (!_scroll.hasClients || tries > 6) return;
      final p = _scroll.position;
      _scroll.jumpTo((p.maxScrollExtent * (verse - 1) / count).clamp(0, p.maxScrollExtent));
      _bringIntoView(verse, count, tries + 1);
    });
  }

  String _key(AppState s, int verse) => '${s.bibleBook}:${s.bibleChapter}:$verse';

  void _go(AppState s, int book, int chapter) {
    setState(() {
      _selected.clear();
      _jumpVerse = null;
    });
    s.openBible(book, chapter);
  }

  (int, int)? _prev(AppState s) {
    if (s.bibleChapter > 1) return (s.bibleBook, s.bibleChapter - 1);
    if (s.bibleBook > 0) return (s.bibleBook - 1, bibleBooks[s.bibleBook - 1].chapters);
    return null;
  }

  (int, int)? _next(AppState s) {
    if (s.bibleChapter < bibleBooks[s.bibleBook].chapters) return (s.bibleBook, s.bibleChapter + 1);
    if (s.bibleBook < 65) return (s.bibleBook + 1, 1);
    return null;
  }

  Future<String> _selectedText(AppState s, BibleVersion v) async {
    final verses = await BibleText.chapter(v, s.bibleBook, s.bibleChapter);
    final nums = _selected.toList()..sort();
    final text = nums.map((n) => nums.length > 1 ? '$n ${verses[n - 1]}' : verses[n - 1]).join(' ');
    return '“$text”\n${bibleRef(s.bibleBook, s.bibleChapter, verses: nums, telugu: v.telugu)} · ${v.short}';
  }

  Future<void> _copy(AppState s) async {
    await Clipboard.setData(ClipboardData(text: await _selectedText(s, s.bibleVersion)));
    if (!mounted) return;
    setState(_selected.clear);
    showBethelToast(context, 'Copied', icon: Icons.check_rounded);
  }

  Future<void> _share(AppState s) async {
    final text = await _selectedText(s, s.bibleVersion);
    if (!mounted) return;
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(ShareParams(
      text: text,
      sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
    ));
  }

  Future<void> _compare(AppState s) async {
    final nums = _selected.toList()..sort();
    final texts = {for (final v in BibleVersion.values) v: await _selectedText(s, v)};
    if (!mounted) return;
    final t = Theme.of(context);
    showBethelSheet<void>(
      context,
      builder: (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(bibleRef(s.bibleBook, s.bibleChapter, verses: nums), style: t.textTheme.headlineSmall),
        for (final v in BibleVersion.values) ...[
          const SizedBox(height: 16),
          Text(v.name, style: t.textTheme.bodySmall),
          const SizedBox(height: 4),
          Text(texts[v]!.split('\n').first,
              style: TextStyle(
                  fontFamily: v.telugu ? BethelFonts.telugu : BethelFonts.display,
                  fontSize: v.telugu ? 17 : BethelType.lead,
                  height: v.telugu ? 1.7 : 1.5,
                  color: t.colorScheme.onSurface)),
        ],
        const SizedBox(height: 16),
      ]),
    );
  }

  void _versions(AppState s) {
    showBethelSheet<void>(context, builder: (_) => const _VersionSheet());
  }

  void _textSize() {
    showBethelSheet<void>(context, builder: (_) => const _TextSizeSheet());
  }

  Future<void> _pick(AppState s) async {
    final picked = await Navigator.push<BiblePlace>(
      context,
      MaterialPageRoute(builder: (_) => BiblePickerScreen(book: s.bibleBook, chapter: s.bibleChapter, recent: s.recentBible)),
    );
    if (picked == null || !mounted) return;
    _go(s, picked.book, picked.chapter);
    _openAt(picked.book, picked.chapter, picked.verse);
  }

  /// Brings [verse] into view and marks it (after a search or the passage picker).
  void _openAt(int book, int chapter, int? verse) {
    if (verse == null) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
      return;
    }
    setState(() {
      _jumpVerse = verse;
      _selected.add(verse);
    });
    _bringIntoView(verse, bibleVerseCounts[book][chapter - 1], 0);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final book = bibleBooks[s.bibleBook];
    final prev = _prev(s), next = _next(s);
    final telugu = s.bibleVersion.telugu;
    final plan = s.plan;
    final now = appNow();
    final day = plan?.dayFor(now) ?? 0;
    final dueToday = widget.asTab && plan != null && day >= 1 && day <= plan.days && !s.planProgress.dayComplete(plan, day);
    return Scaffold(
      appBar: BethelAppBar(
        automaticallyImplyLeading: !widget.asTab,
        titleSpacing: widget.asTab ? 16 : 0,
        title: Semantics(
          button: true,
          label: 'Choose book and chapter, now ${bibleRef(s.bibleBook, s.bibleChapter)}',
          excludeSemantics: true,
          onTap: () => _pick(s),
          child: InkWell(
          onTap: () => _pick(s),
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(
                child: Text(bibleRef(s.bibleBook, s.bibleChapter, telugu: telugu),
                    overflow: TextOverflow.ellipsis,
                    style: telugu ? t.appBarTheme.titleTextStyle?.copyWith(fontFamily: BethelFonts.telugu, fontSize: 18) : null),
              ),
              Icon(Icons.expand_more_rounded, size: 20, color: t.colorScheme.onSurfaceVariant),
            ]),
          ),
        ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: OutlinedButton(
              onPressed: () => _versions(s),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(s.bibleParallel ? 'KJV + తెలుగు' : s.bibleVersion.short,
                    style: const TextStyle(fontSize: BethelType.caption, fontFamilyFallback: [BethelFonts.telugu])),
                const Icon(Icons.expand_more_rounded, size: 16),
              ]),
            ),
          ),
          IconButton(tooltip: 'Search the Bible', onPressed: () => _search(s), icon: const Icon(Icons.search_rounded)),
          IconButton(tooltip: 'Text size', onPressed: _textSize, icon: const Icon(Icons.format_size_rounded)),
        ],
      ),
      body: Column(children: [
        if (dueToday)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Material(
              color: BethelColors.brassSoft,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => needsSignIn(context, 'Sign in to follow a reading plan', icon: Icons.menu_book_outlined)
                    ? null
                    : Navigator.push(context, MaterialPageRoute(builder: (_) => const ReadingPlanScreen())),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(children: [
                    const Icon(Icons.menu_book_outlined, size: 18, color: Color(0xFF3B2E18)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text('Today’s reading: ${plan.readingsFor(day).map((r) => r.label).join(', ')}',
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, color: Color(0xFF3B2E18))),
                    ),
                    const Text('Open', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF3B2E18))),
                  ]),
                ),
              ),
            ),
          ),
        Expanded(
          child: Builder(builder: (context) {
            final second = telugu ? BibleVersion.kjv : BibleVersion.te;
            final main = BibleText.ready(s.bibleVersion);
            final other = s.bibleParallel ? BibleText.ready(second) : null;
            if (main == null || (s.bibleParallel && other == null)) {
              return FutureBuilder<void>(
                future: Future.wait([BibleText.load(s.bibleVersion), if (s.bibleParallel) BibleText.load(second)]).then((_) {
                  if (mounted) setState(() {});
                }),
                builder: (context, snap) => snap.hasError
                    ? BethelEmptyState(
                        icon: Icons.menu_book_outlined,
                        title: 'Couldn’t open the Bible',
                        message: 'Close it and open it again',
                        action: OutlinedButton(onPressed: () => setState(() {}), child: const Text('Try again')),
                      )
                    : const Center(child: CircularProgressIndicator()),
              );
            }
            final verses = main[s.bibleBook][s.bibleChapter - 1];
            final others = other?[s.bibleBook][s.bibleChapter - 1];
            return ListView.builder(
              key: PageStorageKey('${s.bibleBook}:${s.bibleChapter}'),
              controller: _scroll,
              padding: EdgeInsets.fromLTRB(24, 8, 24, _selected.isEmpty ? 24 : 120),
              itemCount: verses.length + 1,
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 20),
                    child: Column(children: [
                      Text(telugu ? book.teName : book.name,
                          textAlign: TextAlign.center,
                          style: telugu ? const TextStyle(fontFamily: BethelFonts.telugu, fontSize: 24) : t.textTheme.headlineMedium),
                      const SizedBox(height: 4),
                      Text(telugu ? 'అధ్యాయము ${s.bibleChapter}' : 'Chapter ${s.bibleChapter}', style: t.textTheme.bodySmall),
                      const SizedBox(height: 12),
                      const BrassRule(width: 24),
                    ]),
                  );
                }
                final n = i;
                return _VerseBlock(
                  key: n == _jumpVerse ? _jumpKey : null,
                  number: n,
                  text: verses[n - 1],
                  telugu: telugu,
                  second: others?[n - 1],
                  scale: s.bibleScale,
                  selected: _selected.contains(n),
                  highlighted: s.highlights.contains(_key(s, n)),
                  onTap: () => setState(() => _selected.contains(n) ? _selected.remove(n) : _selected.add(n)),
                );
              },
            );
          }),
        ),
        if (_selected.isEmpty)
          Container(
            padding: EdgeInsets.fromLTRB(8, 4, 8, 4 + MediaQuery.paddingOf(context).bottom),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: tk.hairline))),
            child: Row(children: [
              TextButton.icon(
                onPressed: prev == null ? null : () => _go(s, prev.$1, prev.$2),
                icon: const Icon(Icons.chevron_left_rounded),
                label: Text(prev == null ? '' : bibleRef(prev.$1, prev.$2)),
              ),
              Expanded(
                child: Text('Chapter ${s.bibleChapter} of ${book.chapters}',
                    textAlign: TextAlign.center, style: t.textTheme.bodySmall),
              ),
              TextButton(
                onPressed: next == null ? null : () => _go(s, next.$1, next.$2),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(next == null ? '' : bibleRef(next.$1, next.$2)),
                  const Icon(Icons.chevron_right_rounded),
                ]),
              ),
            ]),
          )
        else
          _ActionBar(
            count: _selected.length,
            onHighlight: () {
              if (needsSignIn(context, 'Sign in to highlight verses', icon: Icons.border_color_outlined)) return;
              s.toggleHighlights(_selected.map((n) => _key(s, n)));
              setState(_selected.clear);
            },
            saved: _selected.isNotEmpty && _selected.every((n) => s.savedVerses.containsKey(_key(s, n))),
            onSave: () {
              if (needsSignIn(context, 'Sign in to save verses', icon: Icons.bookmark_border_rounded)) return;
              final keys = _selected.map((n) => _key(s, n)).toList();
              final removing = keys.every(s.savedVerses.containsKey);
              s.toggleSavedVerses(keys);
              setState(_selected.clear);
              showBethelToast(context, removing ? 'Removed from Saved verses' : 'Saved · in You › Saved verses',
                  icon: removing ? Icons.bookmark_remove_outlined : Icons.bookmark_rounded);
            },
            onNote: () {
              if (needsSignIn(context, 'Sign in to write notes', icon: Icons.edit_note_rounded)) return;
              final nums = _selected.toList()..sort();
              setState(_selected.clear);
              Navigator.push(context, MaterialPageRoute(builder: (_) => NoteEditScreen(passage: bibleRef(s.bibleBook, s.bibleChapter, verses: nums))));
            },
            onCopy: () => _copy(s),
            onShare: () => _share(s),
            onCompare: () => _compare(s),
            onClear: () => setState(_selected.clear),
          ),
      ]),
    );
  }
}

class _VerseBlock extends StatelessWidget {
  const _VerseBlock({
    super.key,
    required this.number,
    required this.text,
    required this.telugu,
    required this.second,
    required this.scale,
    required this.selected,
    required this.highlighted,
    required this.onTap,
  });
  final int number;
  final String text;
  final bool telugu;
  final String? second;
  final double scale;
  final bool selected;
  final bool highlighted;
  final VoidCallback onTap;

  TextStyle _style(BuildContext context, bool te, {bool muted = false}) {
    final t = Theme.of(context);
    return TextStyle(
      fontFamily: te ? BethelFonts.telugu : BethelFonts.display,
      fontSize: (te ? 17 : BethelType.title) * scale,
      height: te ? 1.75 : 1.6,
      color: muted ? t.colorScheme.onSurfaceVariant : t.colorScheme.onSurface,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tk = BethelTokens.of(context);
    final bg = selected
        ? BethelColors.brass.withValues(alpha: 0.32)
        : highlighted
            ? BethelColors.brass.withValues(alpha: 0.16)
            : Colors.transparent;
    return Semantics(
      selected: selected,
      label: 'Verse $number',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(6),
            border: selected ? const Border(left: BorderSide(color: BethelColors.brass, width: 2)) : null,
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text.rich(TextSpan(children: [
              WidgetSpan(
                alignment: PlaceholderAlignment.top,
                child: Padding(
                  padding: const EdgeInsets.only(right: 4, top: 2),
                  child: Text('$number',
                      style: TextStyle(fontSize: BethelType.caption * scale.clamp(0.9, 1.3), color: tk.brassText, height: 1)),
                ),
              ),
              TextSpan(text: text, style: _style(context, telugu)),
            ])),
            if (second != null)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 6),
                child: Text(second!, style: _style(context, !telugu, muted: true).copyWith(fontSize: (!telugu ? 17 : 15.5) * scale)),
              ),
          ]),
        ),
      ),
    );
  }
}

class _ActionBar extends StatelessWidget {
  const _ActionBar({
    required this.count,
    required this.onHighlight,
    required this.saved,
    required this.onSave,
    required this.onNote,
    required this.onCopy,
    required this.onShare,
    required this.onCompare,
    required this.onClear,
  });
  final int count;

  /// Every selected verse is saved already: the button removes them.
  final bool saved;
  final VoidCallback onHighlight, onSave, onNote, onCopy, onShare, onCompare, onClear;

  @override
  Widget build(BuildContext context) {
    Widget action(IconData icon, String label, VoidCallback onTap) => Expanded(
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 20, color: BethelColors.ivory),
                const SizedBox(height: 4),
                Text(label, style: const TextStyle(fontSize: 11, color: BethelColors.ivory)),
              ]),
            ),
          ),
        );
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(color: BethelColors.ink, borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          action(Icons.border_color_outlined, 'Highlight', onHighlight),
          action(saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded, saved ? 'Saved' : 'Save', onSave),
          action(Icons.edit_note_rounded, 'Note', onNote),
          action(Icons.copy_rounded, 'Copy', onCopy),
          action(Icons.ios_share_rounded, 'Share', onShare),
          action(Icons.compare_arrows_rounded, 'Compare', onCompare),
          action(Icons.close_rounded, 'Clear', onClear),
        ]),
      ),
    );
  }
}

class _VersionSheet extends StatelessWidget {
  const _VersionSheet();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final t = Theme.of(context);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Version', style: t.textTheme.headlineSmall),
      const SizedBox(height: 8),
      for (final v in BibleVersion.values)
        HairlineRow(
          leading: SizedBox(
            width: 56,
            child: Text(v.short,
                style: TextStyle(
                    fontFamily: v.telugu ? BethelFonts.telugu : BethelFonts.display,
                    fontSize: v.telugu ? 15 : BethelType.lead,
                    fontWeight: FontWeight.w500,
                    color: t.colorScheme.onSurface)),
          ),
          title: v.name,
          subtitle: 'Works offline',
          showChevron: false,
          trailing: s.bibleVersion == v ? Icon(Icons.check_rounded, color: t.colorScheme.primary) : null,
          onTap: () {
            s.setBibleVersion(v);
            Navigator.pop(context);
          },
        ),
      const SizedBox(height: 4),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Show both, verse by verse'),
        subtitle: const Text('English and Telugu together'),
        value: s.bibleParallel,
        onChanged: s.setBibleParallel,
      ),
      Text('More versions (NKJV, NASB) are coming later.', style: t.textTheme.bodySmall),
      const SizedBox(height: 8),
    ]);
  }
}

class _TextSizeSheet extends StatelessWidget {
  const _TextSizeSheet();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final t = Theme.of(context);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Text size', style: t.textTheme.titleLarge),
      const SizedBox(height: 12),
      Row(children: [
        const Text('A', style: TextStyle(fontFamily: BethelFonts.display, fontSize: 15)),
        Expanded(
          child: Slider(
              value: s.bibleScale,
              min: 0.8,
              max: 1.6,
              divisions: 8,
              onChanged: (v) => s.setBibleScale(v, save: false),
              onChangeEnd: s.setBibleScale),
        ),
        const Text('A', style: TextStyle(fontFamily: BethelFonts.display, fontSize: 26)),
      ]),
      const SizedBox(height: 8),
      FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
    ]);
  }
}

/// What the passage picker returns: a chapter, and the verse to open at (null = from the start).
typedef BiblePlace = ({int book, int chapter, int? verse});

/// Choose a passage in three steps: Book → Chapter → Verse. Type "jn 3 16" to jump,
/// or tap one of the recent places.
class BiblePickerScreen extends StatefulWidget {
  const BiblePickerScreen({super.key, required this.book, required this.chapter, this.recent = const []});
  final int book;
  final int chapter;
  final List<(int, int)> recent;

  @override
  State<BiblePickerScreen> createState() => _BiblePickerScreenState();
}

class _BiblePickerScreenState extends State<BiblePickerScreen> {
  late bool _old = bibleBooks[widget.book].oldTestament;
  late int _book = widget.book;
  int? _chapter;
  int _step = 0; // 0 book, 1 chapter, 2 verse
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _done(int book, int chapter, [int? verse]) => Navigator.pop<BiblePlace>(context, (book: book, chapter: chapter, verse: verse));

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final typed = _query.text.trim();
    final ref = typed.isEmpty ? null : BibleSearch.reference(typed);
    final b = bibleBooks[_book];
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Choose a passage')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 32), children: [
        TileField(
          controller: _query,
          hint: 'Type a book or “jn 3 16”',
          label: 'Type a book or a reference',
          textInputAction: TextInputAction.go,
          onChanged: (_) => setState(() => _step = 0),
          onSubmitted: (_) {
            if (ref != null) _done(ref.book, ref.chapter, ref.verse);
          },
          trailing: typed.isEmpty
              ? null
              : IconButton(tooltip: 'Clear', icon: const Icon(Icons.close_rounded), onPressed: () => setState(_query.clear)),
        ),
        if (ref != null) ...[
          const SizedBox(height: 8),
          HairlineRow(
            leading: const Icon(Icons.arrow_forward_rounded),
            title: 'Go to ${bibleRef(ref.book, ref.chapter, verses: ref.verse == null ? const [] : [ref.verse!])}',
            onTap: () => _done(ref.book, ref.chapter, ref.verse),
          ),
        ],
        if (typed.isEmpty && widget.recent.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('RECENT', style: t.textTheme.labelMedium?.copyWith(color: BethelTokens.of(context).brassText, letterSpacing: 1.3, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final p in widget.recent) ActionChip(label: Text(bibleRef(p.$1, p.$2)), onPressed: () => _done(p.$1, p.$2)),
          ]),
        ],
        const SizedBox(height: 16),
        _Steps(
          step: _step,
          book: _step > 0 ? b.name : null,
          chapter: _step > 1 ? '$_chapter' : null,
          onStep: (i) => setState(() => _step = i),
        ),
        const SizedBox(height: 16),
        ...switch (_step) {
          0 => _books(t, typed),
          1 => [
              Text('${b.name} · ${b.chapters} ${b.chapters == 1 ? 'chapter' : 'chapters'}', style: t.textTheme.bodySmall),
              const SizedBox(height: 10),
              _NumberGrid(
                count: b.chapters,
                selected: _book == widget.book ? widget.chapter : null,
                label: (n) => '${b.name} chapter $n',
                onTap: (c) => setState(() {
                  _chapter = c;
                  _step = 2;
                }),
              ),
            ],
          _ => [
              Text('${bibleRef(_book, _chapter!)} · ${bibleVerseCounts[_book][_chapter! - 1]} verses', style: t.textTheme.bodySmall),
              const SizedBox(height: 10),
              _NumberGrid(
                count: bibleVerseCounts[_book][_chapter! - 1],
                label: (n) => '${bibleRef(_book, _chapter!)} verse $n',
                onTap: (v) => _done(_book, _chapter!, v),
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () => _done(_book, _chapter!),
                  icon: const Icon(Icons.menu_book_outlined, size: 18),
                  label: const Text('Whole chapter'),
                ),
              ),
            ],
        },
      ]),
    );
  }

  List<Widget> _books(ThemeData t, String typed) {
    final tk = BethelTokens.of(context);
    // Typing a book name filters both testaments; otherwise one testament at a time.
    final filter = typed.isEmpty || BibleSearch.reference(typed) != null ? null : typed.toLowerCase();
    final books = filter == null
        ? bibleBooks.where((b) => b.oldTestament == _old).toList()
        : bibleBooks.where((b) => b.name.toLowerCase().contains(filter) || b.teName.contains(typed) || BibleSearch.bookFor(typed) == b.index).toList();
    return [
      if (filter == null) ...[
        UnderlineTabs(labels: const ['Old Testament', 'New Testament'], selected: _old ? 0 : 1, onSelected: (i) => setState(() => _old = i == 0)),
        const SizedBox(height: 12),
      ],
      if (books.isEmpty) Text('No book called “$typed”', style: t.textTheme.bodySmall),
      GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 3.1 / textScaleOf(context).clamp(1.0, 1.6),
        children: [
          for (final b in books)
            Semantics(
              button: true,
              selected: b.index == widget.book,
              label: '${b.name}, ${b.chapters} chapters',
              excludeSemantics: true,
              child: Material(
                color: b.index == widget.book ? t.colorScheme.primary : tk.raised,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => setState(() {
                    _book = b.index;
                    _step = 1;
                    FocusScope.of(context).unfocus();
                  }),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(b.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: BethelType.body, color: b.index == widget.book ? t.colorScheme.onPrimary : t.colorScheme.onSurface)),
                      Text(b.teName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontFamily: BethelFonts.telugu,
                              fontSize: 12,
                              color: b.index == widget.book ? t.colorScheme.onPrimary.withValues(alpha: .75) : t.colorScheme.onSurfaceVariant)),
                    ]),
                  ),
                ),
              ),
            ),
        ],
      ),
    ];
  }
}

/// Book · Chapter · Verse: where you are in the picker. Tap an earlier step to go back.
class _Steps extends StatelessWidget {
  const _Steps({required this.step, required this.onStep, this.book, this.chapter});
  final int step;
  final String? book;
  final String? chapter;
  final ValueChanged<int> onStep;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    const names = ['Book', 'Chapter', 'Verse'];
    final values = [book, chapter, null];
    return Row(children: [
      for (var i = 0; i < 3; i++) ...[
        if (i > 0) const SizedBox(width: 8),
        Expanded(
          child: Semantics(
            button: i < step,
            selected: i == step,
            label: values[i] == null ? names[i] : '${names[i]} ${values[i]}',
            excludeSemantics: true,
            child: Material(
              color: i == step ? t.colorScheme.primary : tk.raised,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: i < step ? () => onStep(i) : null,
                child: SizedBox(
                  height: 44,
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text.rich(
                        TextSpan(children: [
                          if (values[i] != null) TextSpan(text: '${names[i]} ', style: TextStyle(fontSize: 12, color: t.colorScheme.onSurfaceVariant)),
                          TextSpan(text: values[i] ?? names[i]),
                        ]),
                        style: TextStyle(
                            fontSize: BethelType.body,
                            fontWeight: i == step ? FontWeight.w600 : FontWeight.w400,
                            color: i == step ? t.colorScheme.onPrimary : t.colorScheme.onSurface),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ]);
  }
}

/// A grid of chapter or verse numbers.
class _NumberGrid extends StatelessWidget {
  const _NumberGrid({required this.count, required this.onTap, required this.label, this.selected});
  final int count;
  final int? selected;
  final ValueChanged<int> onTap;
  final String Function(int) label;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    return GridView.count(
      crossAxisCount: 6,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      children: [
        for (var n = 1; n <= count; n++)
          Semantics(
            button: true,
            selected: n == selected,
            label: label(n),
            excludeSemantics: true,
            child: Material(
              color: n == selected ? t.colorScheme.primary : tk.raised,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => onTap(n),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('$n', style: TextStyle(fontSize: BethelType.body, color: n == selected ? t.colorScheme.onPrimary : t.colorScheme.onSurface)),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
