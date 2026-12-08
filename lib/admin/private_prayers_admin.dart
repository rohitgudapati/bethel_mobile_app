import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/theme.dart';
import '../home/schedule.dart';
import '../prayer/private_prayer.dart';
import '../widgets/bethel_app_bar.dart';
import '../widgets/common.dart';
import 'admin_ui.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _when(DateTime d) => '${_months[d.month - 1]} ${d.day} · ${clockTime(d)}';

/// Church admin › Prayer › Private (wireframe E3): private prayer requests, for the elders.
///
/// The list comes from `privatePrayers`, which the rules keep to the person who sent a request
/// and the elders. Admins who aren't elders see only requests sent while the church had no
/// elders (audience `admins`).
class PrivatePrayersScreen extends StatefulWidget {
  const PrivatePrayersScreen({super.key});

  @override
  State<PrivatePrayersScreen> createState() => _PrivatePrayersScreenState();
}

class _PrivatePrayersScreenState extends State<PrivatePrayersScreen> {
  late Future<List<PrivatePrayer>> _list = AppScope.read(context).repo.privatePrayers();

  /// "I prayed" taps waiting for the server, so the button answers at once.
  final Map<String, bool> _prayed = {};

  void _reload() {
    final list = AppScope.read(context).repo.privatePrayers();
    setState(() => _list = list);
  }

  Future<void> _togglePrayed(PrivatePrayer p) async {
    final next = !(_prayed[p.id] ?? p.prayedByMe);
    setState(() => _prayed[p.id] = next);
    try {
      await AppScope.read(context).repo.setPrivatePrayed(p.id, next);
    } catch (e) {
      if (!mounted) return;
      setState(() => _prayed.remove(p.id));
      showToast(context, adminError(e));
    }
  }

  Widget _card(PrivatePrayer p) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final prayed = _prayed[p.id] ?? p.prayedByMe;
    final count = p.prayedCount + (prayed == p.prayedByMe ? 0 : (prayed ? 1 : -1));
    final tel = p.phone.replaceAll(RegExp(r'[^0-9+]'), '');
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AdminCard(padding: const EdgeInsets.all(14), children: [
        Row(children: [
          Expanded(child: Text(p.name, style: t.textTheme.titleSmall)),
          Text(_when(p.createdAt), style: t.textTheme.bodySmall),
        ]),
        const SizedBox(height: 2),
        Text(count > 0 ? '${p.category} · $count prayed' : p.category, style: t.textTheme.bodySmall),
        const SizedBox(height: 8),
        Text(p.request, style: t.textTheme.bodyMedium?.copyWith(height: 1.5)),
        if (tel.isNotEmpty) ...[
          const SizedBox(height: 8),
          Row(children: [
            Icon(Icons.phone_outlined, size: 16, color: tk.brassText),
            const SizedBox(width: 6),
            Text(p.phone, style: TextStyle(color: tk.brassText, fontWeight: FontWeight.w600, fontSize: 13)),
          ]),
        ],
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: prayed
                ? FilledButton.icon(
                    onPressed: () => _togglePrayed(p),
                    icon: const Icon(Icons.favorite_rounded, size: 18),
                    label: const Text('I prayed'),
                  )
                : OutlinedButton.icon(
                    onPressed: () => _togglePrayed(p),
                    icon: const Icon(Icons.favorite_border_rounded, size: 18),
                    label: const Text('I prayed'),
                  ),
          ),
          if (tel.isNotEmpty) ...[
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => openLink(context, 'tel:$tel'),
                icon: const Icon(Icons.call_outlined, size: 18),
                label: const Text('Call'),
              ),
            ),
          ],
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final elder = AppScope.of(context).isElder;
    return Scaffold(
      appBar: BethelAppBar(
        title: const Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.lock_outline_rounded, size: 20),
          SizedBox(width: 8),
          Flexible(child: Text('Private requests', overflow: TextOverflow.ellipsis)),
        ]),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          _reload();
          await _list.catchError((Object _) => <PrivatePrayer>[]);
        },
        child: FutureBuilder<List<PrivatePrayer>>(
          future: _list,
          builder: (context, snap) {
            return ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 40), children: [
              Text(
                elder
                    ? 'Only elders see this list · Church admin › Prayer › Private'
                    : 'Sent while the church had no elders, so the church admins see these · Church admin › Prayer › Private',
                style: t.textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              if (snap.connectionState != ConnectionState.done)
                const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
              else if (snap.hasError)
                BethelEmptyState(
                  icon: Icons.error_outline_rounded,
                  title: 'Couldn’t load private requests',
                  message: adminError(snap.error!),
                  action: OutlinedButton(onPressed: _reload, child: const Text('Try again')),
                )
              else if (snap.data!.isEmpty)
                const BethelEmptyState(
                  icon: Icons.lock_outline_rounded,
                  title: 'No private requests',
                  message: 'When someone asks the elders to pray, it shows here and you get a notification.',
                )
              else
                for (final p in snap.data!) _card(p),
            ]);
          },
        ),
      ),
    );
  }
}
