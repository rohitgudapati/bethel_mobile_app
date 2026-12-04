import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/theme.dart';
import '../home/schedule.dart';
import '../widgets/bethel_app_bar.dart';
import '../widgets/common.dart';
import 'admin_store.dart';
import 'admin_ui.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _when(DateTime? d) => d == null ? '' : '${_months[d.month - 1]} ${d.day} · ${clockTime(d)}';

/// Church admin › Video comments. Members can report a comment under a video; reported ones
/// wait here, and at two reports they hide until an admin looks. Admins keep, hide, put back
/// or delete them (delete goes to Recently deleted for 30 days).
///
/// Comment fields (videos/{id}/comments/{id}): needsReview + reportCount + videoTitle (set by
/// onCommentReported), hidden + hiddenReason (taken down).
class CommentsAdminScreen extends StatefulWidget {
  const CommentsAdminScreen({super.key});

  @override
  State<CommentsAdminScreen> createState() => _CommentsAdminScreenState();
}

class _CommentsAdminScreenState extends State<CommentsAdminScreen> {
  late Future<List<AdminDoc>> _reported = _load({'needsReview': true});
  late Future<List<AdminDoc>> _hidden = _load({'hidden': true});

  Future<List<AdminDoc>> _load(Map<String, Object?> where) async {
    final docs = await AppScope.read(context).repo.admin.listGroup('comments', where: where, limit: 100);
    docs.sort((a, b) => (b.date('createdAt') ?? DateTime(2000)).compareTo(a.date('createdAt') ?? DateTime(2000)));
    return docs;
  }

  void _reload() {
    setState(() {
      _reported = _load({'needsReview': true});
      _hidden = _load({'hidden': true});
    });
  }

  String _who(AdminDoc d) => d.str('name', 'Member');

  Future<void> _set(AdminDoc d, Map<String, Object?> data, String summary) async {
    try {
      await AppScope.read(context).repo.admin.save(d.str('_collection'), d.id, data, summary: summary);
      if (mounted) _reload();
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    }
  }

  Future<void> _keep(AdminDoc d) => _set(d, {'hidden': false, 'needsReview': false}, 'Kept a reported comment from ${_who(d)}');
  Future<void> _hide(AdminDoc d) =>
      _set(d, {'hidden': true, 'hiddenReason': 'Hidden by an admin', 'needsReview': false}, 'Hid a comment from ${_who(d)}');

  Future<void> _delete(AdminDoc d) async {
    if (!await adminConfirm(context,
        title: 'Delete this comment?', message: 'You can put it back from Recently deleted for 30 days.', action: 'Delete', destructive: true)) {
      return;
    }
    if (!mounted) return;
    try {
      await AppScope.read(context).repo.admin.remove(d.str('_collection'), d.id, summary: 'Deleted a comment from ${_who(d)}');
      if (mounted) _reload();
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    }
  }

  Widget _card(AdminDoc d, List<(String, VoidCallback, bool)> actions) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final reports = d.integer('reportCount');
    final reason = d.flag('hidden') ? d.str('hiddenReason') : (reports > 0 ? (reports == 1 ? 'Reported once' : 'Reported $reports times') : '');
    final video = d.str('videoTitle');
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
        if (video.isNotEmpty) Text('On “$video”', style: t.textTheme.bodySmall),
        const SizedBox(height: 6),
        Text(d.str('text'), style: t.textTheme.bodyMedium?.copyWith(height: 1.5)),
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
      length: 2,
      child: Scaffold(
        appBar: BethelAppBar(
          title: const Text('Video comments'),
          bottom: const TabBar(tabs: [Tab(text: 'Reported'), Tab(text: 'Hidden')]),
        ),
        body: TabBarView(children: [
          _list(
            _reported,
            'Nothing reported. Comments members report come here.',
            (d) => d.flag('hidden')
                ? [('Put it back', () => _keep(d), true), ('Delete', () => _delete(d), false)]
                : [('Keep it', () => _keep(d), true), ('Hide', () => _hide(d), false), ('Delete', () => _delete(d), false)],
            footer: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const AdminEyebrow('Safety nets'),
              Text(
                '• Anyone signed in can tap ··· › Report on a comment; it disappears for them at once.\n'
                '• At two reports a comment hides for everyone until you look.\n'
                '• Admins can also hide or delete a comment from ··· under the video.',
                style: t.textTheme.bodySmall?.copyWith(height: 1.6),
              ),
            ]),
          ),
          _list(_hidden, 'Nothing hidden.', (d) => [('Put it back', () => _keep(d), true), ('Delete', () => _delete(d), false)]),
        ]),
      ),
    );
  }
}
