import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/clock.dart';
import '../app/theme.dart';
import '../widgets/bethel_app_bar.dart';
import 'admin_store.dart';
import 'admin_ui.dart';

/// One period of song searches, counted.
class SongSearchStats {
  SongSearchStats(List<(String, bool)> searches)
      : total = searches.length,
        found = searches.where((s) => s.$2).length,
        top = _count(searches.map((s) => s.$1)),
        missing = _count(searches.where((s) => !s.$2).map((s) => s.$1));

  final int total;
  final int found;

  /// Words and how often, most first.
  final List<(String, int)> top;
  final List<(String, int)> missing;

  int get foundPercent => total == 0 ? 0 : (found * 100 / total).round();

  static List<(String, int)> _count(Iterable<String> words) {
    final m = <String, int>{};
    for (final w in words) {
      m[w] = (m[w] ?? 0) + 1;
    }
    return m.entries.map((e) => (e.key, e.value)).toList()
      ..sort((a, b) {
        final c = b.$2.compareTo(a.$2);
        return c != 0 ? c : a.$1.compareTo(b.$1);
      });
  }
}

/// Church admin › Song searches (wireframe AB5): what members search for, and the searches
/// that found nothing (fix a title, or add a verse to a song). Only words and counts are kept.
class SongSearchesScreen extends StatefulWidget {
  const SongSearchesScreen({super.key});

  @override
  State<SongSearchesScreen> createState() => _SongSearchesScreenState();
}

class _SongSearchesScreenState extends State<SongSearchesScreen> {
  bool _month = false;
  late final Future<List<AdminDoc>> _all =
      AppScope.read(context).repo.admin.list('songSearches', orderBy: 'at', descending: true, limit: 10000);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Song searches')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: FutureBuilder<List<AdminDoc>>(
            future: _all,
            builder: (context, snap) {
              if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(adminError(snap.error!))));
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final since = appNow().subtract(Duration(days: _month ? 30 : 7));
              final stats = SongSearchStats([
                for (final d in snap.data!)
                  if (d.date('at')?.isAfter(since) ?? false) (d.str('q'), d.flag('found')),
              ]);
              Widget number(String value, String label) => Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      decoration: BoxDecoration(color: tk.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: tk.hairline)),
                      child: Column(children: [
                        Text(value, style: t.textTheme.headlineSmall?.copyWith(color: t.colorScheme.primary)),
                        Text(label, style: t.textTheme.bodySmall),
                      ]),
                    ),
                  );
              Widget list(List<(String, int)> rows) => AdminCard(children: [
                    for (final (i, (w, n)) in rows.take(15).indexed)
                      Container(
                        constraints: const BoxConstraints(minHeight: 48),
                        decoration: BoxDecoration(border: i == rows.take(15).length - 1 ? null : Border(bottom: BorderSide(color: tk.hairline))),
                        child: Row(children: [
                          Expanded(child: Text(w, style: t.textTheme.bodyLarge)),
                          Text('$n', style: t.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                        ]),
                      ),
                  ]);
              return ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
                AdminChoice<bool>(
                  label: '',
                  options: const {false: 'This week', true: 'Month'},
                  value: _month,
                  onChanged: (v) => setState(() => _month = v),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  number('${stats.total}', stats.total == 1 ? 'search' : 'searches'),
                  const SizedBox(width: 10),
                  number('${stats.foundPercent}%', 'found a song'),
                ]),
                if (stats.total == 0) const AdminHint('No searches yet in this time.'),
                if (stats.top.isNotEmpty) ...[const AdminEyebrow('Top searches'), list(stats.top)],
                if (stats.missing.isNotEmpty) ...[const AdminEyebrow('No results · fix a title or add a verse'), list(stats.missing)],
                const SizedBox(height: 16),
                Text('Only words and counts are kept. No names.', textAlign: TextAlign.center, style: t.textTheme.bodySmall),
              ]);
            },
          ),
        ),
      ),
    );
  }
}
