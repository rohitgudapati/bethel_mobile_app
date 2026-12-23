import 'package:flutter/material.dart';

import '../app/church_settings.dart';

import '../app/app_state.dart';
import '../app/config.dart';
import '../app/log.dart';
import '../app/theme.dart';
import '../data/models.dart';
import '../moderation/content_filter.dart';
import '../prayer/prayer_safety.dart';
import '../prayer/private_prayer.dart';
import '../widgets/common.dart';
import '../widgets/bethel_app_bar.dart';
import '../widgets/sign_in_prompt.dart';

const _monthsShort = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _asked(DateTime d) => '${_monthsShort[d.month - 1]} ${d.day}';

const prayerCategories = ['Healing', 'Family', 'Work', 'Church', 'Thanksgiving', 'Other'];

/// Opens the prayer request form (from Home, More or the prayer wall).
Future<void> openPrayerRequest(BuildContext context, {bool replace = false}) {
  if (needsSignIn(context, 'Sign in to ask for prayer', icon: Icons.volunteer_activism_outlined)) return Future.value();
  final route = MaterialPageRoute<void>(builder: (_) => const PrayerRequestScreen());
  return replace ? Navigator.pushReplacement(context, route) : Navigator.push(context, route);
}

/// Opens the prayer wall as its own screen.
Future<void> openPrayerWall(BuildContext context, {bool replace = false}) {
  // Church admin › Features can turn the wall off for everyone.
  if (!ChurchSettings.current.featureOn('prayerWall')) {
    showToast(context, 'The prayer wall is off for now. You can still send a prayer request.');
    return Future.value();
  }
  if (needsSignIn(context, 'Sign in to see the prayer wall', icon: Icons.volunteer_activism_outlined)) return Future.value();
  final route = MaterialPageRoute<void>(builder: (_) => const PrayerWallScreen());
  return replace ? Navigator.pushReplacement(context, route) : Navigator.push(context, route);
}

/// The prayer wall: Praying (everyone's shared requests), Answered, and Mine, with "I prayed".
class PrayerWallScreen extends StatefulWidget {
  const PrayerWallScreen({super.key});

  @override
  State<PrayerWallScreen> createState() => _PrayerWallScreenState();
}

class _PrayerWallScreenState extends State<PrayerWallScreen> {
  late Future<List<PrayerRequest>> _wall = AppScope.read(context).repo.prayerWall();
  /// 'praying', 'answered' or 'mine'.
  String _tab = 'praying';

  void _reload() {
    final wall = AppScope.read(context).repo.prayerWall();
    setState(() {
      _wall = wall;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (AppScope.of(context).guest) return const MembersOnly(title: 'Sign in to see the prayer wall', icon: Icons.volunteer_activism_outlined);
    final t = Theme.of(context);
    // Its own messenger, so toasts from the wall show in this Scaffold and push the
    // Request prayer button up instead of covering it.
    return ScaffoldMessenger(
      child: Scaffold(
        appBar: BethelAppBar(title: const Text('Prayer wall')),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () async {
            await openPrayerRequest(context);
            if (mounted) _reload();
          },
          elevation: 2,
          highlightElevation: 2,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          backgroundColor: t.filledButtonTheme.style?.backgroundColor?.resolve({}),
          foregroundColor: t.filledButtonTheme.style?.foregroundColor?.resolve({}),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Request prayer', style: TextStyle(fontSize: BethelType.body, fontWeight: FontWeight.w500)),
        ),
        body: RefreshIndicator(
          onRefresh: () async {
            _reload();
            await _wall.catchError((Object _) => <PrayerRequest>[]);
          },
          child: FutureBuilder<List<PrayerRequest>>(
            future: _wall,
            builder: (context, snap) {
              final all = snap.data ?? const <PrayerRequest>[];
              final st = AppScope.of(context);
              final visible = all.where((p) => !st.reportedPrayers.contains(p.id) && !st.isBlocked(p.authorId)).toList();
              final list = switch (_tab) {
                'mine' => visible.where((p) => p.isMine).toList(),
                'answered' => visible.where((p) => p.answered).toList()
                  ..sort((a, b) => (b.answeredAt ?? b.createdAt).compareTo(a.answeredAt ?? a.createdAt)),
                _ => visible.where((p) => !p.answered).toList(),
              };
              return ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 104), children: [
                Wrap(spacing: 8, children: [
                  for (final (id, name) in const [('praying', 'Praying'), ('answered', 'Answered'), ('mine', 'Mine')])
                    ChoiceChip(label: Text(name), selected: _tab == id, showCheckmark: false, onSelected: (_) => setState(() => _tab = id)),
                ]),
                const SizedBox(height: 12),
                if (snap.connectionState != ConnectionState.done)
                  const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
                else if (snap.hasError)
                  BethelEmptyState(
                    icon: Icons.error_outline_rounded,
                    title: 'Couldn’t load the prayer wall',
                    message: 'Check your connection and try again. You can still send a request.',
                    action: OutlinedButton(onPressed: _reload, child: const Text('Try again')),
                  )
                else if (list.isEmpty)
                  BethelEmptyState(
                    icon: Icons.favorite_border_rounded,
                    title: switch (_tab) {
                      'mine' => 'You haven’t shared a request yet',
                      'answered' => 'No answered prayers yet',
                      _ => 'The wall is quiet right now',
                    },
                    message: _tab == 'answered'
                        ? 'When someone marks their request answered, it shows here so the church remembers what God has done.'
                        : !AppConfig.isDemo && !AppConfig.isFirebase
                            ? 'Requests the church shares will appear here once the church server supports listing them.'
                            : 'Requests the church shares will appear here. Yours can be the first.',
                  )
                else ...[
                  for (final p in list) PrayerCard(prayer: p, onChanged: _reload),
                  if (_tab == 'answered')
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Text('Answered requests stay here so the church can remember what God has done.', style: t.textTheme.bodySmall),
                    ),
                ],
              ]);
            },
          ),
        ),
      ),
    );
  }
}

/// One request on the wall: name and category, the request, and "I prayed".
class PrayerCard extends StatelessWidget {
  const PrayerCard({super.key, required this.prayer, this.onChanged});
  final PrayerRequest prayer;

  /// Called after the person who asked marks it answered, so the wall reloads.
  final VoidCallback? onChanged;

  Future<void> _markAnswered(BuildContext context) async {
    final note = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _AnsweredSheet(),
    );
    if (note == null || !context.mounted) return;
    try {
      await AppScope.read(context).repo.answerPrayer(prayer.id, note: note);
      if (!context.mounted) return;
      showBethelToast(context, 'Marked as answered. Everyone who prayed will hear.', icon: Icons.check_rounded);
      onChanged?.call();
    } catch (err, st) {
      logQuietly('prayer_screen:answer', err, st);
      if (context.mounted) showBethelToast(context, 'Couldn’t save. Check your connection and try again.');
    }
  }

  void _pray(BuildContext context) {
    final state = AppScope.read(context);
    state.prayFor(prayer.id);
    final anonymous = prayer.name.trim().isEmpty || prayer.name == 'Anonymous';
    showBethelToast(context, anonymous ? 'Thank you for praying' : '${prayer.name} will see that you prayed',
        icon: Icons.favorite_rounded);
  }

  Future<void> _report(BuildContext context) async {
    final name = prayer.name.trim().isEmpty ? 'this person' : prayer.name.trim();
    final canBlock = prayer.authorId.isNotEmpty;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Report this request?'),
        content: Text('It disappears for you now, and the church’s admins take a look. Thank you for helping keep the wall safe.'
            '${canBlock ? '\n\nYou can also block $name: you won’t see their prayer requests or comments.' : ''}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          if (canBlock) TextButton(onPressed: () => Navigator.pop(ctx, 'block'), child: const Text('Report and block')),
          TextButton(onPressed: () => Navigator.pop(ctx, 'report'), child: const Text('Report')),
        ],
      ),
    );
    if (choice == null || !context.mounted) return;
    final state = AppScope.read(context);
    if (choice == 'block') state.blockPerson(prayer.authorId, prayer.name);
    state.reportPrayer(prayer.id);
    showBethelToast(context, choice == 'block' ? 'Blocked. An admin will take a look.' : 'Thanks. An admin will take a look.');
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final prayed = state.prayedFor.contains(prayer.id);
    final count = prayer.prayedCount + (prayed ? 1 : 0);
    final color = prayed ? tk.brassText : t.colorScheme.primary;
    final onTap = prayed || prayer.isMine ? null : () => _pray(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tk.hairline))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text.rich(
          TextSpan(children: [
            TextSpan(
                text: prayer.name,
                style: TextStyle(fontSize: BethelType.body, fontWeight: FontWeight.w500, color: t.colorScheme.onSurface)),
            TextSpan(text: '  ·  ${prayer.category}'),
            if (prayer.isMine) const TextSpan(text: '  ·  Your request'),
          ]),
          style: t.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Text(prayer.request, style: t.textTheme.bodyMedium?.copyWith(height: 1.5)),
        const SizedBox(height: 4),
        if (prayer.answered) ...[
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: tk.raised, borderRadius: BorderRadius.circular(12)),
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: 'Answered', style: TextStyle(fontWeight: FontWeight.w600, color: tk.brassText)),
                if (prayer.answerNote.isNotEmpty) TextSpan(text: ' · ${prayer.answerNote}'),
              ]),
              style: t.textTheme.bodyMedium?.copyWith(height: 1.45),
            ),
          ),
          const SizedBox(height: 8),
          Text(count == 0 ? 'Asked ${_asked(prayer.createdAt)}' : 'Asked ${_asked(prayer.createdAt)} · $count prayed',
              style: t.textTheme.bodySmall),
        ] else if (prayer.isMine && prayer.held)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(children: [
              Icon(Icons.hourglass_top_rounded, size: 16, color: tk.brassText),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Waiting for a quick check before it’s shared. The church is already praying.',
                    style: TextStyle(fontSize: BethelType.caption, color: tk.brassText)),
              ),
            ]),
          )
        else
          Row(children: [
            Expanded(child: _prayButton(context, onTap, prayed, count, color)),
            if (prayer.isMine)
              TextButton.icon(
                onPressed: () => _markAnswered(context),
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('Mark as answered'),
              ),
            if (!prayer.isMine)
              TextButton(
                onPressed: () => _report(context),
                style: TextButton.styleFrom(foregroundColor: t.colorScheme.onSurfaceVariant, textStyle: const TextStyle(fontSize: 13)),
                child: const Text('Report'),
              ),
          ]),
      ]),
    );
  }

  Widget _prayButton(BuildContext context, VoidCallback? onTap, bool prayed, int count, Color color) {
    return Align(
      alignment: Alignment.centerLeft,
      child: 
        // The label replaces the button's own semantics, so the tap action is given here too.
        Semantics(
          button: onTap != null,
          label: prayer.isMine
              ? (count == 0 ? 'Your request is on the prayer wall' : count == 1 ? '1 person prayed for you' : '$count people prayed for you')
              : prayed
                  ? 'You prayed. $count praying'
                  : 'I prayed for ${prayer.name}. $count praying',
          onTap: onTap,
          excludeSemantics: true,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(prayed ? Icons.favorite_rounded : Icons.favorite_border_rounded, size: 16, color: color),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                  prayer.isMine
                      ? (count == 0 ? 'Shared on the prayer wall' : count == 1 ? '1 person prayed for you' : '$count people prayed for you')
                      : '${prayed ? 'You prayed' : 'I prayed'} · $count',
                  style: TextStyle(fontSize: BethelType.caption, fontWeight: FontWeight.w500, color: color),
                  ),
                ),
              ]),
            ),
          ),
        ),
    );
  }
}

/// "How did God answer?": an optional line of thanks, then Mark as answered. Returns the line
/// ('' for none), or null when closed.
class _AnsweredSheet extends StatefulWidget {
  const _AnsweredSheet();

  @override
  State<_AnsweredSheet> createState() => _AnsweredSheetState();
}

class _AnsweredSheetState extends State<_AnsweredSheet> {
  final _note = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _save() {
    final note = _note.text.trim();
    final problem = hasBlockedWords(note)
        ? blockedWordsMessage
        : prayerHoldReason(note) != null
            ? 'Please leave out links, phone numbers and emails.'
            : null;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    Navigator.pop(context, note);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('How did God answer?', style: t.textTheme.headlineSmall),
        const SizedBox(height: 4),
        Text('Shown on the Answered list. You can leave it empty.', style: t.textTheme.bodySmall),
        const SizedBox(height: 16),
        TextField(
          controller: _note,
          autofocus: true,
          minLines: 2,
          maxLines: 5,
          maxLength: 300,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          decoration: InputDecoration(hintText: 'Thank you all for praying…', errorText: _error, errorMaxLines: 2),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: _save, icon: const Icon(Icons.check_rounded), label: const Text('Mark as answered')),
      ]),
    );
  }
}

/// "How can we pray for you?" sheet: category, request, share on the wall, then a sent state.
/// Members send under their account; guests add a name and a way to reach them.
/// "How can we pray for you?": the request form first, with a small link to the wall.
class PrayerRequestScreen extends StatefulWidget {
  const PrayerRequestScreen({super.key});

  @override
  State<PrayerRequestScreen> createState() => _PrayerRequestScreenState();
}

class _PrayerRequestScreenState extends State<PrayerRequestScreen> {
  final _request = TextEditingController();
  final _name = TextEditingController();
  final _contact = TextEditingController();
  String _category = prayerCategories.first;

  /// "Who sees it": the prayer wall (true) or "Private: only the elders" (false).
  bool _share = true;

  /// The elders' names for the private option; empty when the church has none yet (then a
  /// private request goes to the church admins, and the form says so). Null until loaded.
  List<String>? _elderNames;

  @override
  void initState() {
    super.initState();
    AppScope.read(context).repo.prayerElders().then((n) {
      if (mounted) setState(() => _elderNames = n);
    }, onError: (Object _) {
      if (mounted) setState(() => _elderNames = const []);
    });
  }

  /// The church has no elders yet: a private request goes to the church admins.
  bool get _noElders => _elderNames != null && _elderNames!.isEmpty;

  bool _showName = true;
  bool _busy = false;
  bool _sent = false;

  /// Held for a quick look by an admin (a phone number or link, or approval is on).
  bool _held = false;
  String? _requestError;
  String? _nameError;
  String? _error;

  @override
  void dispose() {
    _request.dispose();
    _name.dispose();
    _contact.dispose();
    super.dispose();
  }

  String _firstName(String name) => name.trim().split(RegExp(r'\s+')).first;

  Future<void> _send() async {
    final user = AppScope.read(context).user;
    setState(() {
      _requestError = _request.text.trim().length < 5
          ? 'Write a few words so the team knows how to pray'
          : (_share && (hasBlockedWords(_request.text) || hasBlockedWords(_name.text)) ? blockedWordsMessage : null);
      _nameError = user == null && _name.text.trim().isEmpty ? 'Add your name' : null;
      _error = null;
    });
    if (_requestError != null || _nameError != null) return;
    setState(() => _busy = true);
    try {
      final contact = _contact.text.trim();
      final sent = await AppScope.read(context).repo.submitPrayer(
            // Private: the elders see the full name (and can call back); the wall shows a first name only.
            name: !_share || _showName ? (user?.name ?? _name.text.trim()) : 'Anonymous',
            email: user?.email ?? (contact.contains('@') ? contact : ''),
            phone: user?.phone ?? (contact.contains('@') ? '' : contact),
            request: _request.text.trim(),
            category: _category,
            shareOnWall: _share,
          );
      if (mounted) {
        setState(() {
          _sent = true;
          _held = sent.held;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Couldn’t send your request. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (AppScope.of(context).guest) return const MembersOnly(title: 'Sign in to ask for prayer', icon: Icons.volunteer_activism_outlined);
    final t = Theme.of(context);
    final user = AppScope.of(context).user;
    return Scaffold(
      appBar: BethelAppBar(title: Text(_sent ? '' : 'Request prayer')),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(24, 4, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: _sent ? _sentView(t, user) : _form(t, user),
      ),
    );
  }

  Widget _sentView(ThemeData t, UserProfile? user) {
    final who = _firstName(user?.name ?? _name.text);
    final where = _share && _held
        ? 'It goes on the prayer wall after a quick check by the church.'
        : _share
        ? (!_showName || who.isEmpty ? 'It’s on the prayer wall, without your name.' : 'It’s on the wall as $who.')
        : _noElders
        ? 'Only the church admins see it.'
        : 'Only the elders see it.';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 8),
      Center(
        child: Container(
          width: 64,
          height: 64,
          decoration: const BoxDecoration(color: BethelColors.forest, shape: BoxShape.circle),
          child: const Icon(Icons.check_rounded, size: 28, color: BethelColors.ivory),
        ),
      ),
      const SizedBox(height: 20),
      Text('We’re praying with you', textAlign: TextAlign.center, style: t.textTheme.headlineSmall),
      const SizedBox(height: 8),
      Text('Our prayer team will be praying with you this week. $where',
          textAlign: TextAlign.center, style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
      const SizedBox(height: 24),
      if (_share) ...[
        FilledButton(onPressed: () => openPrayerWall(context, replace: true), child: const Text('See the prayer wall')),
        const SizedBox(height: 10),
        OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
      ] else
        FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
    ]);
  }

  /// "WHO SEES IT" (wireframe E2): the prayer wall, or only the elders.
  Widget _whoSeesIt(ThemeData t) {
    final names = joinNames(_elderNames ?? const []);
    return Semantics(
      label: 'Who sees it',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('WHO SEES IT',
            style: t.textTheme.labelSmall?.copyWith(color: BethelTokens.of(context).brassText, letterSpacing: 1.6, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        _audienceCard(
          t,
          selected: _share,
          icon: Icons.favorite_border_rounded,
          title: 'Prayer wall',
          detail: 'The church sees it and can pray. First name only.',
          onTap: () => setState(() => _share = true),
        ),
        const SizedBox(height: 10),
        _audienceCard(
          t,
          selected: !_share,
          icon: Icons.lock_outline_rounded,
          title: _noElders ? 'Private: only the church admins' : 'Private: only the elders',
          detail: _noElders
              ? 'No elders are set yet, so the church admins read it. Not on the wall.'
              : '${names.isEmpty ? '' : '$names. '}Not on the wall, not other admins.',
          onTap: () => setState(() => _share = false),
        ),
      ]),
    );
  }

  Widget _audienceCard(ThemeData t,
      {required bool selected, required IconData icon, required String title, required String detail, required VoidCallback onTap}) {
    final tk = BethelTokens.of(context);
    final accent = t.colorScheme.primary;
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      button: true,
      child: Material(
        color: selected ? accent.withValues(alpha: 0.06) : tk.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: selected ? accent : tk.hairline, width: selected ? 2 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: _busy ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(selected ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                  size: 22, color: selected ? accent : t.colorScheme.onSurfaceVariant),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(child: Text(title, style: t.textTheme.titleSmall)),
                    const SizedBox(width: 6),
                    Icon(icon, size: 16, color: t.colorScheme.onSurfaceVariant),
                  ]),
                  const SizedBox(height: 2),
                  Text(detail, style: t.textTheme.bodySmall?.copyWith(height: 1.4)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _form(ThemeData t, UserProfile? user) {
    final tk = BethelTokens.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('How can we pray for you?', style: t.textTheme.headlineSmall),
      const SizedBox(height: 4),
      Text('Our prayer team reads every request', style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
      const SizedBox(height: 20),
      Semantics(
        label: 'Category',
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in prayerCategories)
            ChoiceChip(
              label: Text(c),
              selected: _category == c,
              showCheckmark: false,
              onSelected: _busy ? null : (_) => setState(() => _category = c),
            ),
        ]),
      ),
      const SizedBox(height: 20),
      TextField(
        controller: _request,
        enabled: !_busy,
        minLines: 4,
        maxLines: 8,
        textCapitalization: TextCapitalization.sentences,
        style: const TextStyle(fontSize: BethelType.lead, height: 1.45),
        onChanged: (_) {
          if (_requestError != null) setState(() => _requestError = null);
        },
        decoration: InputDecoration(
          hintText: 'Your prayer request',
          errorText: _requestError,
          errorMaxLines: 2,
          enabledBorder: _requestError == null
              ? null
              : OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: tk.error, width: 2)),
        ),
      ),
      if (user == null) ...[
        const SizedBox(height: 12),
        TileField(
          controller: _name,
          label: 'Your name',
          hint: 'Your name',
          errorText: _nameError,
          onChanged: (_) {
            if (_nameError != null) setState(() => _nameError = null);
          },
        ),
        const SizedBox(height: 12),
        TileField(
          controller: _contact,
          label: 'Phone or email',
          hint: 'Phone or email (optional)',
          keyboardType: TextInputType.emailAddress,
        ),
      ],
      const SizedBox(height: 20),
      _whoSeesIt(t),
      if (_share) ...[
        const SizedBox(height: 16),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(user == null ? 'Show my name' : 'Post as ${_firstName(user.name)}', style: t.textTheme.titleSmall),
              const SizedBox(height: 4),
              Text('Turn off to post anonymously. The prayer team still knows it’s you.', style: t.textTheme.bodySmall),
            ]),
          ),
          const SizedBox(width: 16),
          Switch(value: _showName, onChanged: _busy ? null : (v) => setState(() => _showName = v)),
        ]),
      ],
      if (_error != null) ...[
        const SizedBox(height: 12),
        Text(_error!, style: t.textTheme.bodyMedium?.copyWith(color: tk.error)),
      ],
      const SizedBox(height: 20),
      FilledButton(
        onPressed: _busy ? null : _send,
        child: _busy
            ? Row(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: t.filledButtonTheme.style?.foregroundColor?.resolve({})),
                ),
                const SizedBox(width: 12),
                const Text('Sending'),
              ])
            : Text(_share ? 'Send prayer request' : (_noElders ? 'Send to the church admins' : 'Send to the elders')),
      ),
      const SizedBox(height: 24),
      Material(
        color: tk.raised,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => openPrayerWall(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              Icon(Icons.favorite_border_rounded, color: t.colorScheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('See the prayer wall', style: t.textTheme.titleSmall),
                  Text('Pray for others in the church', style: t.textTheme.bodySmall),
                ]),
              ),
              Icon(Icons.chevron_right_rounded, color: t.colorScheme.onSurfaceVariant),
            ]),
          ),
        ),
      ),
    ]);
  }
}
