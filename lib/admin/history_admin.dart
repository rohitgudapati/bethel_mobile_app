import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../home/schedule.dart';
import '../widgets/common.dart';
import 'admin_store.dart';
import 'admin_ui.dart';
import '../widgets/bethel_app_bar.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _at(DateTime? d) => d == null ? '' : '${_months[d.month - 1]} ${d.day} · ${clockTime(d)}';

/// Church admin › History: every change, who made it, when.
class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: BethelAppBar(title: const Text('History')),
        body: FutureBuilder<List<AdminDoc>>(
          future: AppScope.read(context).repo.admin.history(),
          builder: (context, snap) {
            if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(adminError(snap.error!))));
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final list = snap.data!;
            if (list.isEmpty) return const Center(child: Text('No changes yet.'));
            return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 40), children: [
              AdminCard(children: [
                for (final (i, d) in list.indexed)
                  AdminRow(title: d.str('summary'), subtitle: '${d.str('by')} · ${_at(d.date('at'))}', last: i == list.length - 1),
              ]),
            ]);
          },
        ),
      );
}

/// Church admin › Recently deleted: put anything back for 30 days.
class DeletedScreen extends StatefulWidget {
  const DeletedScreen({super.key});

  @override
  State<DeletedScreen> createState() => _DeletedScreenState();
}

class _DeletedScreenState extends State<DeletedScreen> {
  late Future<List<AdminDoc>> _items = AppScope.read(context).repo.admin.deleted();

  Future<void> _restore(AdminDoc d) async {
    final store = AppScope.read(context).repo.admin;
    try {
      await store.restore(d);
      if (!mounted) return;
      showToast(context, 'Put back.');
      setState(() { _items = store.deleted(); });
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: BethelAppBar(title: const Text('Recently deleted')),
        body: FutureBuilder<List<AdminDoc>>(
          future: _items,
          builder: (context, snap) {
            if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(adminError(snap.error!))));
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final list = snap.data!;
            if (list.isEmpty) return const Center(child: Padding(padding: EdgeInsets.all(32), child: Text('Nothing here. Deleted things stay for 30 days.')));
            return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 40), children: [
              Text('Deleted things stay here for 30 days, then they’re gone for good.', style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 12),
              AdminCard(children: [
                for (final (i, d) in list.indexed)
                  AdminRow(
                    title: d.str('summary'),
                    subtitle: '${d.str('by')} · ${_at(d.date('deletedAt'))}',
                    trailing: TextButton(onPressed: () => _restore(d), child: const Text('Put back')),
                    last: i == list.length - 1,
                  ),
              ]),
            ]);
          },
        ),
      );
}
