import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/church_settings.dart';
import '../app/theme.dart';
import '../home/schedule.dart';
import '../widgets/common.dart';
import 'admin_store.dart';
import 'admin_ui.dart';
import 'private_prayers_admin.dart';
import '../widgets/bethel_app_bar.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _when(DateTime? d) => d == null ? '' : '${_months[d.month - 1]} ${d.day} · ${clockTime(d)}';

/// Church admin › Prayer wall (wireframe 12g). Requests post right away; the ones held
/// automatically (links, phone numbers…) or hidden after reports wait here.
///
/// prayerRequests fields: public (on the wall), held + heldReason (waiting before it posts),
/// hidden + hiddenReason (taken down), needsReview (shown under "Needs a look").
///
/// Private requests are not here: they live in privatePrayers, which only the elders can read
/// (Private, in the bar, for elders: wireframe E3).
class PrayerAdminScreen extends StatefulWidget {
  const PrayerAdminScreen({super.key});

  @override
  State<PrayerAdminScreen> createState() => _PrayerAdminScreenState();
}

class _PrayerAdminScreenState extends State<PrayerAdminScreen> {
  late Future<List<AdminDoc>> _review = _load({'needsReview': true});
  late Future<List<AdminDoc>> _wall = _load({'public': true});
  late Future<List<AdminDoc>> _hidden = _load({'hidden': true});
  late bool _approval = ChurchSettings.current.prayerApproval;

  /// No elders yet: private requests go to the admins, so every admin gets the Private list.
  late final Future<bool> _noElders = AppScope.read(context).repo.prayerElders().then((n) => n.isEmpty, onError: (_) => false);

  Future<List<AdminDoc>> _load(Map<String, Object?> where) async {
    final docs = await AppScope.read(context).repo.admin.list('prayerRequests', where: where, limit: 100);
    docs.sort((a, b) => (b.date('createdAt') ?? DateTime(2000)).compareTo(a.date('createdAt') ?? DateTime(2000)));
    return docs;
  }

  void _reload() {
    setState(() {
      _review = _load({'needsReview': true});
      _wall = _load({'public': true});
      _hidden = _load({'hidden': true});
    });
  }

  Future<void> _set(AdminDoc d, Map<String, Object?> data, String summary) async {
    try {
      await AppScope.read(context).repo.admin.save('prayerRequests', d.id, data, summary: summary);
      if (mounted) _reload();
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    }
  }

  String _who(AdminDoc d) => d.str('name', 'Anonymous');

  Future<void> _post(AdminDoc d) =>
      _set(d, {'public': true, 'held': false, 'hidden': false, 'needsReview': false}, 'Posted a prayer request from ${_who(d)}');
  Future<void> _keepHidden(AdminDoc d) =>
      _set(d, {'public': false, 'held': false, 'hidden': true, 'needsReview': false}, 'Kept a prayer request from ${_who(d)} hidden');
  Future<void> _hide(AdminDoc d) =>
      _set(d, {'public': false, 'hidden': true, 'hiddenReason': 'Hidden by an admin', 'needsReview': false}, 'Hid a prayer request from ${_who(d)}');

  Future<void> _delete(AdminDoc d) async {
    if (!await adminConfirm(context,
        title: 'Delete this request?', message: 'You can put it back from Recently deleted for 30 days.', action: 'Delete', destructive: true)) {
      return;
    }
    if (!mounted) return;
    try {
      await AppScope.read(context).repo.admin.remove('prayerRequests', d.id, summary: 'Deleted a prayer request from ${_who(d)}');
      if (mounted) _reload();
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    }
  }

  Future<void> _setApproval(bool v) async {
    final state = AppScope.read(context);
    setState(() => _approval = v);
    try {
      await state.repo.admin.save('church', 'info', {'prayerApproval': v},
          summary: v ? 'Turned on: approve every prayer request first' : 'Turned off: approve every prayer request first');
      await state.refreshChurch();
    } catch (e) {
      if (!mounted) return;
      setState(() => _approval = !v);
      showToast(context, adminError(e));
    }
  }

  Widget _card(AdminDoc d, List<(String, VoidCallback, bool)> actions) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final reason = d.flag('held') ? d.str('heldReason') : (d.flag('hidden') ? d.str('hiddenReason') : '');
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AdminCard(padding: const EdgeInsets.all(14), children: [
        if (reason.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: [
              Icon(Icons.flag_outlined, size: 16, color: tk.brassText),
              const SizedBox(width: 6),
              Expanded(child: Text(reason, style: TextStyle(color: tk.brassText, fontWeight: FontWeight.w600, fontSize: 13))),
            ]),
          ),
        Row(children: [
          Expanded(child: Text(_who(d), style: t.textTheme.titleSmall)),
          Text(_when(d.date('createdAt')), style: t.textTheme.bodySmall),
        ]),
        const SizedBox(height: 6),
        Text(d.str('request'), style: t.textTheme.bodyMedium?.copyWith(height: 1.5)),
        const SizedBox(height: 10),
        Row(children: [
          for (final (i, (label, onTap, primary)) in actions.indexed) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(
              child: primary
                  ? FilledButton(onPressed: onTap, child: Text(label))
                  : OutlinedButton(onPressed: onTap, style: OutlinedButton.styleFrom(foregroundColor: t.colorScheme.error), child: Text(label)),
            ),
          ],
        ]),
      ]),
    );
  }

  Widget _list(Future<List<AdminDoc>> f, String empty, List<(String, VoidCallback, bool)> Function(AdminDoc) actions, {Widget? footer}) =>
      FutureBuilder<List<AdminDoc>>(
        future: f,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(adminError(snap.error!))));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          return ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 40), children: [
            if (snap.data!.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Text(empty, textAlign: TextAlign.center)),
            for (final d in snap.data!) _card(d, actions(d)),
            if (footer != null) footer,
          ]);
        },
      );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: BethelAppBar(
          title: const Text('Prayer wall'),
          actions: [
            FutureBuilder<bool>(
              future: _noElders,
              builder: (context, snap) => AppScope.of(context).isElder || snap.data == true
                  ? TextButton.icon(
                      onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PrivatePrayersScreen())),
                      icon: const Icon(Icons.lock_outline_rounded, size: 18),
                      label: const Text('Private'),
                    )
                  : const SizedBox.shrink(),
            ),
            const SizedBox(width: 8),
          ],
          bottom: const TabBar(tabs: [Tab(text: 'Needs a look'), Tab(text: 'On the wall'), Tab(text: 'Hidden')]),
        ),
        body: TabBarView(children: [
          _list(
            _review,
            'Nothing waiting. Requests go on the wall right away; only risky or reported ones come here.',
            (d) => d.flag('hidden') ? [('Put it back', () => _post(d), true), ('Delete', () => _delete(d), false)] : [('Post it', () => _post(d), true), ('Keep hidden', () => _keepHidden(d), false)],
            footer: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const AdminEyebrow('Safety nets'),
              Text(
                '• Anyone can tap Report; at two reports a request hides until you look.\n'
                '• Links, phone numbers, emails and bad words wait here instead of posting.\n'
                '• Only signed-in members can post (Anonymous only hides the name).',
                style: t.textTheme.bodySmall?.copyWith(height: 1.6),
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Approve every request first'),
                subtitle: const Text('Off: requests post right away. Turn on if spam becomes a problem.'),
                value: _approval,
                onChanged: _setApproval,
              ),
            ]),
          ),
          _list(_wall, 'No requests on the wall yet.', (d) => [('Hide', () => _hide(d), false)]),
          _list(_hidden, 'Nothing hidden.', (d) => [('Put it back', () => _post(d), true), ('Delete', () => _delete(d), false)]),
        ]),
      ),
    );
  }
}
