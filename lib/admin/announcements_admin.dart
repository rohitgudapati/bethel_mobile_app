import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/clock.dart';
import '../app/config.dart';
import '../app/theme.dart';
import '../home/schedule.dart';
import '../widgets/common.dart';
import 'admin_store.dart';
import 'admin_ui.dart';
import '../widgets/bethel_app_bar.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
String _when(DateTime d) => '${_days[d.weekday - 1]}, ${_months[d.month - 1]} ${d.day} · ${clockTime(d)}';

/// Longest announcement message. A notification holds about 4,000 characters; this leaves room.
const announcementMaxLength = 1000;

/// Church admin › Announcements: what was sent, and a button to write a new one.
class AnnouncementsScreen extends StatefulWidget {
  const AnnouncementsScreen({super.key});

  @override
  State<AnnouncementsScreen> createState() => _AnnouncementsScreenState();
}

class _AnnouncementsScreenState extends State<AnnouncementsScreen> {
  late Future<List<AdminDoc>> _sent = _load();

  Future<List<AdminDoc>> _load() => AppScope.read(context).repo.admin.list('announcements', orderBy: 'createdAt', descending: true, limit: 30);

  /// Remove: a scheduled one is cancelled (never sent); a sent one leaves everyone's bell.
  /// Either way it goes to Recently deleted for 30 days.
  Future<void> _remove(AdminDoc d) async {
    final scheduled = d.str('status') == 'scheduled';
    final title = d.str('title');
    if (!await adminConfirm(
      context,
      title: scheduled ? 'Cancel “$title”?' : 'Remove “$title”?',
      message: scheduled
          ? 'It won’t be sent. You can put it back from Recently deleted for 30 days.'
          : 'It leaves the bell in everyone’s app. Phones that already showed the notification keep it until people swipe it away. You can put it back from Recently deleted for 30 days.',
      action: scheduled ? 'Cancel announcement' : 'Remove',
      destructive: true,
    )) {
      return;
    }
    if (!mounted) return;
    final store = AppScope.read(context).repo.admin;
    try {
      await removeAnnouncement(store, d);
      if (!mounted) return;
      showToast(context, scheduled ? 'Cancelled.' : 'Removed from the bell.');
      setState(() {
        _sent = _load();
      });
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    }
  }

  Future<void> _new() async {
    final sent = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const NewAnnouncementScreen()));
    if (sent == true && mounted) setState(() { _sent = _load(); });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: BethelAppBar(title: const Text('Announcements')),
        floatingActionButton: FloatingActionButton.extended(onPressed: _new, icon: const Icon(Icons.edit_outlined), label: const Text('New announcement')),
        body: FutureBuilder<List<AdminDoc>>(
          future: _sent,
          builder: (context, snap) {
            if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(adminError(snap.error!))));
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            if (snap.data!.isEmpty) {
              return const Padding(
                padding: EdgeInsets.all(32),
                child: Text('Nothing sent yet. An announcement reaches every phone with announcements turned on.', textAlign: TextAlign.center),
              );
            }
            return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 96), children: [
              AdminCard(children: [
                for (final (i, d) in snap.data!.indexed)
                  AdminRow(
                    title: d.str('title'),
                    subtitle: [
                      if (d.str('status') == 'scheduled' && d.date('sendAt') != null) 'Scheduled for ${_when(d.date('sendAt')!)}'
                      else if (d.date('createdAt') != null) 'Sent ${_when(d.date('createdAt')!)}',
                      if (d.str('updatedBy').isNotEmpty) 'by ${d.str('updatedBy')}',
                    ].join(' '),
                    trailing: TextButton(
                      key: Key('ann-remove-${d.id}'),
                      onPressed: () => _remove(d),
                      style: TextButton.styleFrom(foregroundColor: BethelTokens.of(context).error),
                      child: Text(d.str('status') == 'scheduled' ? 'Cancel' : 'Remove'),
                    ),
                    last: i == snap.data!.length - 1,
                  ),
              ]),
            ]);
          },
        ),
      );
}

/// Removes an announcement and its entry in the members' bell. New announcements share their
/// id with the bell entry; older ones are found by their title.
Future<void> removeAnnouncement(AdminStore store, AdminDoc d) async {
  final title = d.str('title');
  final what = d.str('status') == 'scheduled' ? 'Cancelled the announcement “$title”' : 'Removed the announcement “$title”';
  await store.remove('announcements', d.id, summary: what);
  // One for Bethel members only is in their own list.
  for (final bell in const ['notifications', 'bethelNotices']) {
    final inBell = {
      if (await store.get(bell, d.id) != null) d.id,
      if (title.isNotEmpty)
        for (final n in await store.list(bell, where: {'title': title, 'kind': 'announcement'})) n.id,
    };
    for (final id in inBell) {
      await store.remove(bell, id, summary: 'Took “$title” out of the bell');
    }
  }
}

/// Wireframe 12f: write, see exactly how it looks on a phone, confirm, send.
class NewAnnouncementScreen extends StatefulWidget {
  const NewAnnouncementScreen({super.key});

  @override
  State<NewAnnouncementScreen> createState() => _NewAnnouncementScreenState();
}

class _NewAnnouncementScreenState extends State<NewAnnouncementScreen> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _body = TextEditingController();
  String _route = 'home';
  DateTime? _sendAt;
  bool _busy = false;

  /// Who gets it (wireframe AC4): Bethel members' phones, or everyone with the app. Starts on
  /// Bethel members once Church admin › Bethel only › notifications is on.
  String _audience = 'everyone';
  int? _bethelCount;

  static const _routes = {'home': 'Home', 'watch': 'Watch', 'prayer': 'Prayer wall'};

  @override
  void initState() {
    super.initState();
    _title.addListener(() => setState(() {}));
    _body.addListener(() => setState(() {}));
    _loadAudience();
  }

  Future<void> _loadAudience() async {
    final admin = AppScope.read(context).repo.admin;
    try {
      final only = await admin.get('church', 'bethelOnly');
      final n = (await admin.list('bethelMembers', limit: 3000)).length;
      if (!mounted) return;
      setState(() {
        _bethelCount = n;
        if (only?.flag('notifications') ?? false) _audience = 'bethel';
      });
    } catch (_) {
      // The choice stays on Everyone.
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final now = appNow();
    final d = await showDatePicker(context: context, initialDate: now, firstDate: now, lastDate: now.add(const Duration(days: 60)));
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(now.add(const Duration(hours: 1))));
    if (t == null) return;
    final at = DateTime(d.year, d.month, d.day, t.hour, t.minute);
    if (!at.isAfter(now)) {
      if (mounted) showToast(context, 'Pick a time later than now.');
      return;
    }
    setState(() => _sendAt = at);
  }

  Future<void> _send() async {
    if (!_form.currentState!.validate()) return;
    final later = _sendAt != null;
    final ok = await adminConfirm(
      context,
      title: later ? 'Schedule this announcement?' : (_audience == 'bethel' ? 'Send to Bethel members now?' : 'Send to everyone now?'),
      message: [
        _audience == 'bethel' ? 'It goes to the phones of the people on the Bethel list' : 'It goes to every phone with announcements turned on',
        later ? ' at ${_when(_sendAt!)}. You can’t change it after it’s sent.' : '. You can’t take it back.',
      ].join(),
      action: later ? 'Schedule' : 'Send',
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    final title = _title.text.trim();
    try {
      await AppScope.read(context).repo.admin.save(
        'announcements',
        '',
        {
          'title': title,
          'body': _body.text.trim(),
          'route': _route,
          'audience': _audience,
          'createdAt': appNow(),
          'status': later ? 'scheduled' : 'queued',
          if (later) 'sendAt': _sendAt,
        },
        summary: later ? 'Scheduled the announcement “$title”' : 'Sent the announcement “$title”',
      );
      if (!mounted) return;
      showToast(context, later ? 'Scheduled.' : 'Sent.');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final title = _title.text.trim(), body = _body.text.trim();
    return Scaffold(
      appBar: BethelAppBar(title: const Text('New announcement')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
          AdminField(label: 'Title', controller: _title, maxLength: 65, hint: 'Short and clear', validator: (v) => requiredText(v, 'A title')),
          AdminField(
            label: 'Message',
            controller: _body,
            maxLines: 8,
            maxLength: announcementMaxLength,
            hint: 'Write it the way you would say it',
            help: 'The notification shows the first two or three lines (people can open it for the rest). The bell shows the whole message.',
            validator: (v) => requiredText(v, 'A message'),
          ),
          AdminChoice<String>(label: 'When they tap it, open', options: _routes, value: _route, onChanged: (v) => setState(() => _route = v)),
          AdminChoice<String>(
            label: 'Who gets it',
            options: const {'bethel': 'Bethel members', 'everyone': 'Everyone with the app'},
            value: _audience,
            onChanged: (v) => setState(() => _audience = v),
          ),
          AdminHint(_audience == 'bethel'
              ? '${_bethelCount == null ? 'The people on the Bethel list' : '$_bethelCount people'} · their phones only'
              : 'Members, family abroad, guests: every phone with announcements on'),
          AdminChoice<bool>(
            label: 'Send',
            options: const {false: 'Now', true: 'At a time…'},
            value: _sendAt != null,
            onChanged: (later) => later ? _pickTime() : setState(() => _sendAt = null),
          ),
          if (_sendAt != null) AdminHint('Sends ${_when(_sendAt!)} (within the hour).'),
          const AdminEyebrow('On the lock screen'),
          _LockScreenPreview(title: title, body: body),
          ..._previewNotes(title, body),
          const SizedBox(height: 8),
          Text('Goes to everyone who has announcements on. Between 9 PM and 7 AM it waits until 7 AM. It also appears in the app’s notifications list.',
              style: t.textTheme.bodySmall?.copyWith(color: BethelTokens.of(context).brassText)),
          AdminSaveButton(
              label: _sendAt != null ? 'Schedule' : (_audience == 'bethel' ? 'Send to Bethel members' : 'Send to everyone'), busy: _busy, onPressed: _send),
        ]),
      ),
    );
  }
}

/// Lines a notice takes on an iPhone lock screen (about 300 points wide for the text).
int _lockLines(String text, {required bool bold}) {
  if (text.isEmpty) return 0;
  final tp = TextPainter(
    text: TextSpan(text: text, style: TextStyle(fontSize: 15, fontWeight: bold ? FontWeight.w600 : FontWeight.w400)),
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: 300);
  return tp.computeLineMetrics().length;
}

/// What the phone will cut off: the title shows on one line, the message on up to four.
List<Widget> _previewNotes(String title, String body) => [
      if (_lockLines(title, bold: true) > 1) const AdminHint('The title is cut off on the lock screen: the end shows as “…”. Shorten it so it fits on one line.'),
      if (_lockLines(body, bold: false) > 4) const AdminHint('The message is cut off after four lines on the lock screen. Members see all of it when they open it.'),
    ];

/// The announcement as it lands on an iPhone lock screen, cut off where the phone cuts it off.
class _LockScreenPreview extends StatelessWidget {
  const _LockScreenPreview({required this.title, required this.body});
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        key: const ValueKey('announcement-preview'),
        width: 340,
        padding: const EdgeInsets.fromLTRB(14, 18, 14, 18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF2D4A44), Color(0xFF1A2B28)]),
        ),
        child: Column(children: [
          const Text('9:41', style: TextStyle(fontSize: 44, fontWeight: FontWeight.w300, color: Colors.white, height: 1)),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0x33FFFFFF), borderRadius: BorderRadius.circular(18)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: BethelColors.forest, borderRadius: BorderRadius.circular(8)),
                child: const Text('B', style: TextStyle(fontSize: 18, color: BethelColors.ivory, fontWeight: FontWeight.w600)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DefaultTextStyle(
                  style: const TextStyle(color: Colors.white),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(AppConfig.churchName.toUpperCase(), style: const TextStyle(fontSize: 11, letterSpacing: .4, color: Color(0xCCFFFFFF)))),
                      const Text('now', style: TextStyle(fontSize: 11, color: Color(0xCCFFFFFF))),
                    ]),
                    const SizedBox(height: 2),
                    Text(title.isEmpty ? 'Your title' : title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                    Text(body.isEmpty ? 'Your message' : body, maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15)),
                  ]),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
