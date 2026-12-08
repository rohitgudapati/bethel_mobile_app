import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/theme.dart';
import '../widgets/bethel_app_bar.dart';
import '../widgets/bethel_ui.dart';
import 'bible_text.dart';
import 'books.dart';
import '../screens/bible_reader_screen.dart';
import '../app/log.dart';

/// You › Saved verses: verses saved from the Bible's verse menu, newest first. They're kept in the
/// member's account, so they're on every phone they sign in on. Tap opens the Bible there;
/// swipe left removes one.
class SavedVersesScreen extends StatefulWidget {
  const SavedVersesScreen({super.key});

  @override
  State<SavedVersesScreen> createState() => _SavedVersesScreenState();
}

class _SavedVersesScreenState extends State<SavedVersesScreen> {
  BibleData? _kjv = BibleText.ready(BibleVersion.kjv);

  @override
  void initState() {
    super.initState();
    if (_kjv == null) {
      BibleText.load(BibleVersion.kjv).then((d) {
        if (mounted) setState(() => _kjv = d);
      }, onError: (Object _) {});
    }
  }

  static (int, int, int)? _parse(String key) {
    final p = key.split(':');
    if (p.length != 3) return null;
    final b = int.tryParse(p[0]), c = int.tryParse(p[1]), v = int.tryParse(p[2]);
    if (b == null || c == null || v == null || b < 0 || b > 65) return null;
    return (b, c, v);
  }

  String? _text(int b, int c, int v) {
    try {
      return _kjv?[b][c - 1][v - 1];
    } catch (err, st) {
      logQuietly('saved_verses_screen:45', err, st);
      return null;
    }
  }

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static String _when(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    final now = DateTime.now();
    if (d.year == now.year && d.month == now.month && d.day == now.day) return 'Today';
    return '${_months[d.month - 1]} ${d.day}';
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final t = Theme.of(context);
    final saved = state.savedVerses.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return Scaffold(
      appBar: const BethelAppBar(title: Text('Saved verses')),
      body: saved.isEmpty
          ? const BethelEmptyState(
              icon: Icons.bookmark_border_rounded,
              title: 'No saved verses yet',
              message: 'In the Bible, tap a verse, then Save',
            )
          : ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 40), children: [
              Text('Saved in your account · on every phone you sign in on', style: t.textTheme.bodySmall),
              const SizedBox(height: 12),
              for (final e in saved)
                if (_parse(e.key) case (final b, final c, final v))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Dismissible(
                      key: ValueKey('saved-${e.key}'),
                      direction: DismissDirection.endToStart,
                      onDismissed: (_) => state.removeSavedVerse(e.key),
                      background: Container(
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.only(right: 20),
                        decoration: BoxDecoration(color: t.colorScheme.errorContainer, borderRadius: BorderRadius.circular(18)),
                        child: Icon(Icons.bookmark_remove_outlined, color: t.colorScheme.onErrorContainer),
                      ),
                      child: Material(
                        color: t.colorScheme.surface,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: t.dividerColor)),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: () {
                            state.openBible(b, c);
                            Navigator.push(context, MaterialPageRoute(builder: (_) => const BibleReaderScreen()));
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Row(children: [
                                Expanded(
                                  child: Text(bibleRef(b, c, verses: [v]),
                                      style: t.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700, color: BethelColors.brown)),
                                ),
                                Text(_when(e.value), style: t.textTheme.bodySmall),
                              ]),
                              const SizedBox(height: 6),
                              Text(
                                _text(b, c, v) == null ? '…' : '“${_text(b, c, v)}”',
                                style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 18, height: 1.4),
                              ),
                            ]),
                          ),
                        ),
                      ),
                    ),
                  ),
              Text('Tap to open in the Bible · swipe left to remove', textAlign: TextAlign.center, style: t.textTheme.bodySmall),
            ]),
    );
  }
}
