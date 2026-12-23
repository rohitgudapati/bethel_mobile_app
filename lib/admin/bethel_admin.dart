import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/clock.dart';
import '../app/theme.dart';
import '../widgets/bethel_app_bar.dart';
import '../widgets/common.dart';
import 'admin_store.dart';
import 'admin_ui.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty && p != 'Bro.' && p != 'Sis.').toList();
  if (parts.isEmpty) return '?';
  return (parts.length == 1 ? parts.first[0] : '${parts.first[0]}${parts.last[0]}').toUpperCase();
}

/// "Visitor until Mar 1", "Elder", "Since Jan 2024 · from church list".
String bethelLine(AdminDoc d) {
  final until = DateTime.tryParse(d.str('visitorUntil'));
  if (until != null) return 'Visitor until ${_months[until.month - 1]} ${until.day}';
  if (d.str('role').isNotEmpty) return d.str('role');
  final since = d.date('since');
  final from = switch (d.str('source')) { 'list' => 'from church list', 'request' => 'asked to join', _ => 'added by an admin' };
  return since == null ? from : 'Since ${_months[since.month - 1]} ${since.year} · $from';
}

/// Church admin › Bethel members (wireframe AC3): who is asking, who is on the list, and the
/// people signed in who aren't. Adding someone opens church photos and Bethel notifications.
class BethelMembersScreen extends StatefulWidget {
  const BethelMembersScreen({super.key});

  @override
  State<BethelMembersScreen> createState() => _BethelMembersScreenState();
}

class _BethelMembersScreenState extends State<BethelMembersScreen> {
  late Future<(List<AdminDoc>, List<AdminDoc>, List<Map<String, dynamic>>)> _data = _load();
  final _search = TextEditingController();
  bool _showOthers = false;

  Future<(List<AdminDoc>, List<AdminDoc>, List<Map<String, dynamic>>)> _load() async {
    final admin = AppScope.read(context).repo.admin;
    final r = await Future.wait([
      admin.list('joinRequests', orderBy: 'at', descending: true),
      admin.list('bethelMembers', limit: 3000),
      admin.bethelPeople().catchError((Object _) => <Map<String, dynamic>>[]),
    ]);
    final members = (r[1] as List<AdminDoc>)..sort((a, b) => a.str('name').toLowerCase().compareTo(b.str('name').toLowerCase()));
    return (r[0] as List<AdminDoc>, members, r[2] as List<Map<String, dynamic>>);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _set(String uid, String name, {required bool on, DateTime? until}) async {
    if (!on &&
        !await adminConfirm(context,
            title: 'Take $name off the list?',
            message: 'They keep songs, Bible, sermons and trivia. Church photos and Bethel notifications stop at once.',
            action: 'Take off',
            destructive: true)) {
      return;
    }
    if (!mounted) return;
    try {
      await AppScope.read(context).repo.admin.setBethelMember(uid, on: on, visitorUntil: until);
      if (!mounted) return;
      showToast(context, on ? '$name is on the list.' : '$name is off the list.');
      setState(() {
        _data = _load();
      });
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    }
  }

  Future<void> _decline(AdminDoc d) async {
    try {
      await AppScope.read(context).repo.admin.remove('joinRequests', d.id, summary: 'Declined ${d.str('name')}’s request to join');
      if (mounted) setState(() {
        _data = _load();
      });
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    }
  }

  Future<void> _addVisitor(String uid, String name) async {
    final now = appNow();
    final d = await showDatePicker(
      context: context,
      helpText: 'Visitor until',
      initialDate: now.add(const Duration(days: 60)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (d != null) await _set(uid, name, on: true, until: d);
  }

  Widget _avatar(String name) {
    final t = Theme.of(context);
    return CircleAvatar(
      radius: 20,
      backgroundColor: const Color(0xFFE9D9B8),
      child: Text(_initials(name), style: t.textTheme.titleSmall?.copyWith(color: BethelColors.forest)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Bethel members')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: FutureBuilder(
            future: _data,
            builder: (context, snap) {
              if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(adminError(snap.error!))));
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final (asking, members, others) = snap.data!;
              final q = _search.text.trim().toLowerCase();
              final shown = q.isEmpty ? members : members.where((m) => '${m.str('name')} ${m.str('phone')} ${m.str('email')}'.toLowerCase().contains(q)).toList();
              Widget count(int n, String label) => Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      decoration: BoxDecoration(color: tk.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: tk.hairline)),
                      child: Column(children: [
                        Text('$n', style: t.textTheme.headlineSmall?.copyWith(color: t.colorScheme.primary)),
                        Text(label, textAlign: TextAlign.center, style: t.textTheme.bodySmall),
                      ]),
                    ),
                  );
              return ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
                Row(children: [
                  count(members.length, 'on the list'),
                  const SizedBox(width: 8),
                  count(asking.length, 'asking'),
                  const SizedBox(width: 8),
                  count(others.length, 'signed in, not on list'),
                ]),
                if (asking.isNotEmpty) ...[
                  const AdminEyebrow('Asking to join'),
                  AdminCard(children: [
                    for (final (i, d) in asking.indexed)
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(border: i == asking.length - 1 ? null : Border(bottom: BorderSide(color: tk.hairline))),
                        child: Row(children: [
                          _avatar(d.str('name')),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(d.str('name'), style: t.textTheme.titleSmall),
                              Text([d.str('reason'), if (d.str('phone').isNotEmpty) d.str('phone')].join(' · '), style: t.textTheme.bodySmall),
                            ]),
                          ),
                          TextButton(onPressed: () => _decline(d), child: const Text('Decline')),
                          FilledButton.tonal(onPressed: () => _set(d.id, d.str('name'), on: true), child: const Text('Add')),
                        ]),
                      ),
                  ]),
                ],
                const AdminEyebrow('On the list'),
                TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: 'Search ${members.length} people'),
                ),
                const SizedBox(height: 10),
                if (shown.isEmpty)
                  AdminHint(members.isEmpty ? 'Nobody yet. Add people from the requests, or from the people signed in below.' : 'Nobody matches “${_search.text.trim()}”.')
                else
                  AdminCard(children: [
                    for (final (i, m) in shown.take(300).indexed)
                      AdminRow(
                        title: m.str('name', 'Member'),
                        subtitle: bethelLine(m),
                        last: i == shown.take(300).length - 1,
                        trailing: PopupMenuButton<String>(
                          tooltip: 'More for ${m.str('name')}',
                          onSelected: (v) => v == 'off' ? _set(m.id, m.str('name'), on: false) : _addVisitor(m.id, m.str('name')),
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'visitor', child: Text('Visitor until…')),
                            PopupMenuItem(value: 'off', child: Text('Take off the list')),
                          ],
                        ),
                      ),
                  ]),
                const SizedBox(height: 12),
                if (others.isNotEmpty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setState(() => _showOthers = !_showOthers),
                      icon: Icon(_showOthers ? Icons.expand_less_rounded : Icons.expand_more_rounded),
                      label: Text('Signed in, not on the list · ${others.length}'),
                    ),
                  ),
                if (_showOthers)
                  AdminCard(children: [
                    for (final (i, p) in others.take(300).indexed)
                      AdminRow(
                        title: '${p['name']}',
                        subtitle: '${p['contact'] ?? ''}',
                        last: i == others.take(300).length - 1,
                        trailing: TextButton(onPressed: () => _set('${p['uid']}', '${p['name']}', on: true), child: const Text('Add')),
                      ),
                  ]),
                const SizedBox(height: 12),
                Text('Admins are always on the list. Adding someone opens church photos and Bethel notifications for them.',
                    style: t.textTheme.bodySmall, textAlign: TextAlign.center),
              ]);
            },
          ),
        ),
      ),
    );
  }
}

/// Church admin › Bethel only (wireframe AC5): turn on when the list is ready. People not on
/// it keep everything else: songs, Bible, sermons, verse, trivia.
class BethelOnlyScreen extends StatefulWidget {
  const BethelOnlyScreen({super.key});

  @override
  State<BethelOnlyScreen> createState() => _BethelOnlyScreenState();
}

class _BethelOnlyScreenState extends State<BethelOnlyScreen> {
  late Future<(AdminDoc?, int, int)> _data = _load();

  Future<(AdminDoc?, int, int)> _load() async {
    final admin = AppScope.read(context).repo.admin;
    final r = await Future.wait([
      admin.get('church', 'bethelOnly'),
      admin.list('bethelMembers', limit: 3000).then((l) => l.length),
      admin.bethelPeople().then((l) => l.length).catchError((Object _) => -1),
    ]);
    return (r[0] as AdminDoc?, r[1] as int, r[2] as int);
  }

  Future<void> _switch(String key, bool on, String what) async {
    if (on &&
        !await adminConfirm(context,
            title: 'Turn on “$what”?',
            message: 'People not on the Bethel list will see “Ask to join” instead. You can turn it off any time.',
            action: 'Turn on')) {
      return;
    }
    if (!mounted) return;
    try {
      await AppScope.read(context).repo.admin.save('church', 'bethelOnly', {key: on}, summary: '${on ? 'Turned on' : 'Turned off'} “$what”');
      if (mounted) setState(() {
        _data = _load();
      });
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Bethel only')),
      body: FutureBuilder<(AdminDoc?, int, int)>(
        future: _data,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(adminError(snap.error!))));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final (doc, onList, notOn) = snap.data!;
          bool on(String k) => doc?.flag(k) ?? false;
          return ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
            Text('Turn on when the list is ready. People not on it keep everything else: songs, Bible, sermons, verse, trivia.', style: t.textTheme.bodyMedium),
            const SizedBox(height: 12),
            AdminCard(children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Photos for Bethel members only'),
                subtitle: const Text('The photo gallery’s albums'),
                value: on('photos'),
                onChanged: (v) => _switch('photos', v, 'Photos for Bethel members only'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Church notifications to Bethel members'),
                subtitle: const Text('Events and announcements (each announcement can still go to everyone)'),
                value: on('notifications'),
                onChanged: (v) => _switch('notifications', v, 'Church notifications to Bethel members'),
              ),
              const ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Prayer wall and comments'),
                subtitle: Text('Already members only'),
                trailing: Icon(Icons.check_rounded),
              ),
            ]),
            const AdminEyebrow('Before you turn it on'),
            AdminCard(children: [
              AdminRow(title: 'People on the list', trailing: Text('$onList', style: t.textTheme.titleMedium)),
              AdminRow(
                title: 'Signed in, not on the list',
                subtitle: 'They will see “Ask to join”',
                trailing: Text(notOn < 0 ? '–' : '$notOn', style: t.textTheme.titleMedium),
              ),
              const AdminRow(title: 'Elders and admins', subtitle: 'Always on the list', trailing: Icon(Icons.check_rounded), last: true),
            ]),
          ]);
        },
      ),
    );
  }
}
