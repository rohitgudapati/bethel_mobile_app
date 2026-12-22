import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../app/app_state.dart';
import '../data/models.dart';
import '../widgets/bethel_app_bar.dart';
import 'admin_store.dart';
import 'admin_ui.dart';

/// Totals from the answers, for the admin's page. Food is planned for everyone coming plus
/// half of those who said maybe (rounded up).
({int coming, int maybe, int no, int families, int plan}) rsvpSummary(List<AdminDoc> answers) {
  var coming = 0, maybe = 0, no = 0, families = 0;
  for (final a in answers) {
    final n = a.integer('people', 1).clamp(1, 20);
    switch (a.str('answer')) {
      case 'yes':
        coming += n;
        families++;
      case 'maybe':
        maybe += n;
      case 'no':
        no++;
    }
  }
  return (coming: coming, maybe: maybe, no: no, families: families, plan: coming + (maybe + 1) ~/ 2);
}

const _labels = {'yes': 'Coming', 'maybe': 'Maybe', 'no': 'Can’t come'};

/// Church admin › Banners and events › Who is coming (wireframe AG7): totals, a food estimate,
/// everyone's answer, and the list to share with the food team.
class RsvpAdminScreen extends StatefulWidget {
  const RsvpAdminScreen({super.key, required this.event});
  final ChurchEvent event;

  @override
  State<RsvpAdminScreen> createState() => _RsvpAdminScreenState();
}

class _RsvpAdminScreenState extends State<RsvpAdminScreen> {
  late final Future<List<AdminDoc>> _answers = AppScope.read(context).repo.admin.list(_path, orderBy: 'at', descending: true);
  String _query = '';

  String get _path => 'events/${widget.event.docId.isNotEmpty ? widget.event.docId : 'e${widget.event.id}'}/rsvps';

  void _share(List<AdminDoc> answers) {
    String cell(String v) => v.contains(RegExp(r'[",\n]')) ? '"${v.replaceAll('"', '""')}"' : v;
    final rows = [
      'Name,Answer,People',
      for (final a in answers) [cell(a.str('name', 'Member')), _labels[a.str('answer')] ?? '', a.str('answer') == 'no' ? '0' : '${a.integer('people', 1)}'].join(','),
    ];
    SharePlus.instance.share(ShareParams(text: rows.join('\n'), subject: '${widget.event.title}: who is coming'));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: Text(widget.event.title)),
      body: FutureBuilder<List<AdminDoc>>(
        future: _answers,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(adminError(snap.error!))));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final all = snap.data!;
          final s = rsvpSummary(all);
          final q = _query.trim().toLowerCase();
          final shown = q.isEmpty ? all : all.where((a) => a.str('name').toLowerCase().contains(q)).toList();
          Widget stat(int n, String label) => Expanded(
                child: AdminCard(padding: const EdgeInsets.fromLTRB(14, 12, 14, 12), children: [
                  Text('$n', style: t.textTheme.headlineSmall),
                  Text(label, style: t.textTheme.bodySmall),
                ]),
              );
          return ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 40), children: [
            Row(children: [stat(s.coming, 'coming'), const SizedBox(width: 8), stat(s.maybe, 'maybe'), const SizedBox(width: 8), stat(s.no, 'can’t come')]),
            const SizedBox(height: 12),
            if (all.isNotEmpty) AdminHint('Plan food for about ${s.plan} (everyone coming, plus half of maybe).'),
            AdminEyebrow('Families · ${s.families}'),
            if (all.length > 8)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TextField(
                  decoration: const InputDecoration(hintText: 'Search', prefixIcon: Icon(Icons.search_rounded)),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
            if (all.isEmpty)
              const AdminHint('No answers yet. Members see “Are you coming?” on the event page.')
            else
              AdminCard(children: [
                for (final (i, a) in shown.indexed)
                  AdminRow(
                    title: a.str('name').isEmpty ? 'Member' : a.str('name'),
                    subtitle: _labels[a.str('answer')] ?? '',
                    trailing: a.str('answer') == 'no' ? null : Text('${a.integer('people', 1)}', style: t.textTheme.titleMedium),
                    last: i == shown.length - 1,
                  ),
              ]),
            if (all.isNotEmpty) ...[
              const SizedBox(height: 12),
              AdminCard(children: [
                AdminRow(
                  icon: Icons.ios_share_rounded,
                  title: 'Share the list',
                  subtitle: 'Names and numbers, for the food team',
                  onTap: () => _share(all),
                  last: true,
                ),
              ]),
            ],
          ]);
        },
      ),
    );
  }
}
