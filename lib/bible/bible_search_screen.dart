import 'dart:async';

import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../widgets/common.dart';
import 'bible_search.dart';
import 'bible_text.dart';
import 'books.dart';

/// What the reader should open after a search: a chapter, the verse to show, and the version.
typedef BibleJump = ({int book, int chapter, int? verse, BibleVersion version});

/// Search the Bible offline: words in KJV or Telugu, or a reference such as "john 3 16".
class BibleSearchScreen extends StatefulWidget {
  const BibleSearchScreen({super.key, required this.version});
  final BibleVersion version;

  @override
  State<BibleSearchScreen> createState() => _BibleSearchScreenState();
}

class _BibleSearchScreenState extends State<BibleSearchScreen> {
  // Kept while the app runs, newest first.
  static final List<String> _recent = [];

  final _field = TextEditingController();
  final _focus = FocusNode();
  late BibleVersion _version = widget.version;
  BibleScope _scope = BibleScope.all;
  int? _book;
  String _query = '';
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    BibleText.load(_version).then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 220), () {
      if (mounted) setState(() => _query = text.trim());
    });
  }

  void _set(String text) {
    _field.text = text;
    _field.selection = TextSelection.collapsed(offset: text.length);
    setState(() => _query = text.trim());
  }

  void _setVersion(BibleVersion v) {
    setState(() => _version = v);
    BibleText.load(v).then((_) {
      if (mounted) setState(() {});
    });
  }

  void _open(int book, int chapter, int? verse) {
    final q = _query;
    if (q.isNotEmpty) {
      _recent.remove(q);
      _recent.insert(0, q);
      if (_recent.length > 5) _recent.removeLast();
    }
    Navigator.pop<BibleJump>(context, (book: book, chapter: chapter, verse: verse, version: _version));
  }

  Future<void> _pickBook() async {
    final picked = await showBethelSheet<int>(
      context,
      builder: (ctx) => SizedBox(
        height: MediaQuery.sizeOf(ctx).height * .6,
        child: ListView(children: [
          for (final b in bibleBooks)
            ListTile(
              title: Text(_version.telugu ? b.teName : b.name,
                  style: _version.telugu ? const TextStyle(fontFamily: BethelFonts.telugu) : null),
              trailing: b.index == _book ? const Icon(Icons.check_rounded) : null,
              onTap: () => Navigator.pop(ctx, b.index),
            ),
        ]),
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _scope = BibleScope.book;
        _book = picked;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final data = BibleText.ready(_version);
    final ref = _query.isEmpty ? null : BibleSearch.reference(_query);
    final results = data == null || _query.isEmpty ? null : BibleSearch.words(data, _query, scope: _scope, book: _book);
    final teluguQuery = BibleSearch.isTelugu(_query);

    Widget chip(String label, bool on, VoidCallback onTap, {bool telugu = false, bool menu = false}) => Padding(
          padding: const EdgeInsets.only(right: 8, bottom: 8),
          child: ChoiceChip(
            label: Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: telugu ? const TextStyle(fontFamily: BethelFonts.telugu) : null)),
              if (menu) const Icon(Icons.expand_more_rounded, size: 18),
            ]),
            selected: on,
            onSelected: (_) => onTap(),
          ),
        );

    final scopes = Wrap(children: [
      chip('All', _scope == BibleScope.all, () => setState(() => _scope = BibleScope.all)),
      chip('Old Testament', _scope == BibleScope.oldTestament, () => setState(() => _scope = BibleScope.oldTestament)),
      chip('New Testament', _scope == BibleScope.newTestament, () => setState(() => _scope = BibleScope.newTestament)),
      chip(_scope == BibleScope.book && _book != null ? (_version.telugu ? bibleBooks[_book!].teName : bibleBooks[_book!].name) : 'Book',
          _scope == BibleScope.book, _pickBook, telugu: _version.telugu && _scope == BibleScope.book, menu: true),
    ]);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          controller: _field,
          focusNode: _focus,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onChanged: _changed,
          onSubmitted: (v) {
            _set(v);
            if (ref != null) _open(ref.book, ref.chapter, ref.verse);
          },
          decoration: InputDecoration(
            hintText: 'Words or a reference',
            border: InputBorder.none,
            suffixIcon: _field.text.isEmpty
                ? null
                : IconButton(tooltip: 'Clear', icon: const Icon(Icons.close_rounded), onPressed: () => _set('')),
          ),
        ),
      ),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(20, 8, 20, 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          Wrap(children: [
            for (final v in BibleVersion.values) chip(v.short, v == _version, () => _setVersion(v), telugu: v.telugu),
          ]),
          if (_query.isEmpty) ...[
            const SizedBox(height: 8),
            Text('TRY', style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant, letterSpacing: 1)),
            for (final (q, hint) in const [('john 3 16', 'goes to the verse'), ('love one another', 'finds the words'), ('ప్రేమ', 'Telugu words')])
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(q, style: const TextStyle(fontFamilyFallback: [BethelFonts.telugu])),
                trailing: Text(hint, style: t.textTheme.bodySmall),
                onTap: () => _set(q),
              ),
            if (_recent.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('RECENT', style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant, letterSpacing: 1)),
              for (final q in _recent)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.history_rounded),
                  title: Text(q, style: const TextStyle(fontFamilyFallback: [BethelFonts.telugu])),
                  onTap: () => _set(q),
                ),
            ],
            const SizedBox(height: 12),
            Row(children: [
              Icon(Icons.offline_bolt_outlined, size: 16, color: t.colorScheme.onSurfaceVariant),
              const SizedBox(width: 6),
              Text('Works without internet', style: t.textTheme.bodySmall),
            ]),
          ] else ...[
            if (ref != null) ...[
              Pressable(
                semanticLabel: 'Go to ${ref.label()}',
                onTap: () => _open(ref.book, ref.chapter, ref.verse),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: tk.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: tk.hairline)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('GO TO', style: t.textTheme.labelMedium?.copyWith(color: tk.brassText, letterSpacing: 1)),
                          Text(ref.label(telugu: _version.telugu),
                              style: TextStyle(
                                  fontFamily: _version.telugu ? BethelFonts.telugu : BethelFonts.display, fontSize: 22, color: t.colorScheme.onSurface)),
                        ]),
                      ),
                      CircleAvatar(
                        backgroundColor: t.colorScheme.primary,
                        foregroundColor: t.colorScheme.onPrimary,
                        child: const Icon(Icons.arrow_forward_rounded),
                      ),
                    ]),
                    if (ref.verse != null && data != null) ...[
                      const SizedBox(height: 8),
                      Text(data[ref.book][ref.chapter - 1][ref.verse! - 1], style: _verseStyle(t, _version.telugu)),
                    ],
                  ]),
                ),
              ),
              const SizedBox(height: 16),
            ],
            if (ref == null || (results != null && results.total > 0)) scopes,
            if (data == null)
              const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
            else if (results != null && results.total == 0 && ref == null)
              BethelEmptyState(
                icon: Icons.search_rounded,
                title: 'No verses found',
                message: teluguQuery == _version.telugu
                    ? 'Try fewer words, another spelling or All books'
                    : (teluguQuery ? 'Telugu words: switch to తెలుగు above' : 'English words: switch to KJV above'),
              )
            else if (results != null && results.total > 0) ...[
              Text(
                [
                  results.total == 1 ? '1 verse' : '${results.total} verses',
                  _version.short,
                  if (results.total > results.hits.length) 'showing the first ${results.hits.length}',
                ].join(' · '),
                style: t.textTheme.bodySmall?.copyWith(fontFamilyFallback: const [BethelFonts.telugu]),
              ),
              for (final h in results.hits)
                InkWell(
                  onTap: () => _open(h.book, h.chapter, h.verse),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tk.hairline))),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(bibleRef(h.book, h.chapter, verses: [h.verse], telugu: _version.telugu).toUpperCase(),
                          style: t.textTheme.labelMedium?.copyWith(
                              color: t.colorScheme.primary, fontWeight: FontWeight.w700, fontFamilyFallback: const [BethelFonts.telugu])),
                      const SizedBox(height: 2),
                      Text.rich(_highlighted(h.text, _query, t), style: _verseStyle(t, _version.telugu)),
                    ]),
                  ),
                ),
            ],
          ],
        ],
      ),
    );
  }

  static TextStyle _verseStyle(ThemeData t, bool telugu) => TextStyle(
        fontFamily: telugu ? BethelFonts.telugu : BethelFonts.display,
        fontSize: telugu ? 15 : 16,
        height: telugu ? 1.6 : 1.45,
        color: t.colorScheme.onSurface,
      );

  static TextSpan _highlighted(String text, String query, ThemeData t) {
    final ranges = BibleSearch.highlights(text, query);
    if (ranges.isEmpty) return TextSpan(text: text);
    final spans = <TextSpan>[];
    var at = 0;
    for (final (s, e) in ranges) {
      if (s > at) spans.add(TextSpan(text: text.substring(at, s)));
      spans.add(TextSpan(text: text.substring(s, e), style: const TextStyle(backgroundColor: BethelColors.brassLight, color: BethelColors.ink)));
      at = e;
    }
    if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
    return TextSpan(children: spans);
  }
}
