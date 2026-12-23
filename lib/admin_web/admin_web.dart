import 'dart:async';

import 'package:flutter/material.dart';

import '../admin/admin_store.dart' show adminChanges;
import '../admin/admins_admin.dart';
import '../admin/announcements_admin.dart';
import '../admin/app_control_admin.dart';
import '../admin/banner_admin.dart';
import '../admin/bethel_admin.dart';
import '../admin/birthdays_admin.dart';
import '../admin/church_details_admin.dart';
import '../admin/comments_admin.dart';
import '../admin/history_admin.dart';
import '../admin/pages_admin.dart';
import '../admin/polls_admin.dart';
import '../admin/prayer_admin.dart';
import '../admin/services_admin.dart';
import '../admin/song_searches_admin.dart';
import '../admin/songs_admin.dart';
import '../admin/uploads_admin.dart';
import '../admin/todays_songs_admin.dart';
import '../admin/trivia_admin.dart';
import '../admin/verse_admin.dart';
import '../admin/videos_admin.dart';
import '../app/app_state.dart';
import '../app/clock.dart';
import '../app/config.dart';
import '../app/log.dart';
import '../app/theme.dart';
import '../data/models.dart';
import '../home/meetings.dart';
import '../home/schedule.dart';
import '../screens/home_screen.dart';

// Bethel Admin (web): the canvas page "Web admin" (sign in, dashboard, side menu, live phone).
// Every section is the app's own Church admin screen, so the web and the phone can't drift apart;
// the server's rules and functions decide what each person may change.

const _gold = BethelColors.brassLight;

/// One part of the side menu.
class _Section {
  const _Section(this.group, this.icon, this.label, this.build);
  final String group;
  final IconData icon;
  final String label;
  final Widget Function() build;
}

final _sections = <_Section>[
  _Section('Overview', Icons.dashboard_outlined, 'Dashboard', () => const AdminDashboard()),
  _Section('Content', Icons.library_music_outlined, 'Songs', () => const SongsAdminScreen()),
  _Section('Content', Icons.queue_music_rounded, 'Today’s songs', () => const TodaysSongsAdminScreen()),
  _Section('Content', Icons.manage_search_rounded, 'Song searches', () => const SongSearchesScreen()),
  _Section('Content', Icons.photo_outlined, 'Banners & events', () => const BannerListScreen()),
  _Section('Content', Icons.schedule_rounded, 'Services', () => const ServicesAdminScreen()),
  _Section('Content', Icons.campaign_outlined, 'Announcements', () => const AnnouncementsScreen()),
  _Section('Content', Icons.how_to_vote_outlined, 'Quick polls', () => const PollsAdminScreen()),
  _Section('Content', Icons.menu_book_outlined, 'Verse of the day', () => const VerseAdminScreen()),
  _Section('Content', Icons.quiz_outlined, 'Trivia', () => const TriviaAdminScreen()),
  _Section('Content', Icons.upload_file_rounded, 'Uploads', () => const UploadsScreen()),
  _Section('Content', Icons.smart_display_outlined, 'Videos', () => const VideosAdminScreen()),
  _Section('Content', Icons.collections_outlined, 'Photos & pages', () => const PagesAdminScreen()),
  _Section('Care', Icons.cake_outlined, 'Birthdays', () => const BirthdaysAdminScreen()),
  _Section('Care', Icons.volunteer_activism_outlined, 'Prayer', () => const PrayerAdminScreen()),
  _Section('Care', Icons.forum_outlined, 'Comments', () => const CommentsAdminScreen()),
  _Section('Care', Icons.groups_outlined, 'Bethel members', () => const BethelMembersScreen()),
  _Section('Care', Icons.lock_outline_rounded, 'Bethel only', () => const BethelOnlyScreen()),
  _Section('App', Icons.dashboard_customize_outlined, 'Home layout', () => const HomeLayoutScreen()),
  _Section('App', Icons.notifications_none_rounded, 'Notifications', () => const NotificationCentreScreen()),
  _Section('App', Icons.toggle_on_outlined, 'Features', () => const FeaturesScreen()),
  _Section('Church', Icons.church_outlined, 'Church details', () => const ChurchDetailsScreen()),
  _Section('Church', Icons.admin_panel_settings_outlined, 'Admins & elders', () => const AdminsScreen()),
  _Section('Church', Icons.history_rounded, 'History', () => const HistoryScreen()),
  _Section('Church', Icons.delete_outline_rounded, 'Recently deleted', () => const DeletedScreen()),
];

/// The web admin app: sign in → admins only → the admin with its side menu.
class AdminWebApp extends StatelessWidget {
  const AdminWebApp({super.key, required this.state});
  final AppState state;

  static final _theme = BethelTheme.light();

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: MaterialApp(
        title: 'Bethel Admin',
        debugShowCheckedModeBanner: false,
        theme: _theme,
        home: const _Gate(),
      ),
    );
  }
}

/// Who may come in: signed out → sign in; signed in but not an admin → a polite stop; admins → the admin.
class _Gate extends StatefulWidget {
  const _Gate();

  @override
  State<_Gate> createState() => _GateState();
}

class _GateState extends State<_Gate> {
  String? _checkedFor;
  bool _checking = false;

  Future<void> _check(AppState s) async {
    final who = s.user?.contact ?? '';
    if (_checkedFor == who || _checking) return;
    _checking = true;
    try {
      await s.refreshAdmin();
    } catch (err, st) {
      logQuietly('admin_web:gate', err, st);
    }
    if (!mounted) return;
    setState(() {
      _checking = false;
      _checkedFor = who;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (s.user == null) {
      _checkedFor = null;
      return const AdminSignInPage();
    }
    final who = s.user!.contact;
    if (_checkedFor != who) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _check(s));
      return const Scaffold(backgroundColor: BethelColors.ivory, body: Center(child: CircularProgressIndicator()));
    }
    if (!s.isAdmin) return const _NotAdminPage();
    return const AdminShell();
  }
}

// ------------------------------------------------------------------ sign in (canvas A)

/// Sign in with the same account as in the Bethel app: Google, Apple or phone.
class AdminSignInPage extends StatefulWidget {
  const AdminSignInPage({super.key});

  @override
  State<AdminSignInPage> createState() => _AdminSignInPageState();
}

class _AdminSignInPageState extends State<AdminSignInPage> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _codeSent = false;

  /// Phone (default) or email and password, for admins who signed up in the app with an email.
  bool _useEmail = false;
  String? _note;
  String? _busy;
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    _code.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(String what, Future<UserProfile?> Function() f) async {
    if (_busy != null) return;
    setState(() {
      _busy = what;
      _error = null;
    });
    final s = AppScope.read(context);
    try {
      final user = await f();
      if (user != null && mounted) s.signInAs(user);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  /// "(630) 555-0123" → "+16305550123"; numbers with a + are kept as typed.
  String get _e164 {
    final raw = _phone.text.trim();
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (raw.startsWith('+')) return '+$digits';
    return digits.length == 10 ? '+1$digits' : '+$digits';
  }

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.read(context).repo;
    final t = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final form = Container(
      width: 420,
      padding: const EdgeInsets.all(36),
      decoration: BoxDecoration(
        color: BethelColors.card,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: BethelColors.stone),
        boxShadow: const [BoxShadow(color: Color(0x1F203B36), blurRadius: 60, offset: Offset(0, 24))],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Sign in', style: TextStyle(fontFamily: BethelFonts.display, fontSize: 32)),
        const SizedBox(height: 6),
        Text('Use the same account as in the Bethel app.', style: t.textTheme.bodyMedium?.copyWith(color: BethelColors.muted)),
        const SizedBox(height: 24),
        OutlinedButton.icon(
          onPressed: () => _run('google', () => repo.signInWithProvider('google')),
          icon: _busy == 'google' ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.g_mobiledata_rounded),
          label: const Text('Continue with Google'),
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: () => _run('apple', () => repo.signInWithProvider('apple')),
          icon: _busy == 'apple' ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.apple),
          label: const Text('Continue with Apple'),
          style: FilledButton.styleFrom(backgroundColor: BethelColors.ink, minimumSize: const Size.fromHeight(52)),
        ),
        const SizedBox(height: 22),
        Row(children: [
          const Expanded(child: Divider()),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text('OR', style: t.textTheme.labelSmall)),
          const Expanded(child: Divider()),
        ]),
        const SizedBox(height: 14),
        SegmentedButton<bool>(
          key: const ValueKey('phone-or-email'),
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('Phone'), icon: Icon(Icons.phone_iphone_rounded, size: 18)),
            ButtonSegment(value: true, label: Text('Email'), icon: Icon(Icons.mail_outline_rounded, size: 18)),
          ],
          selected: {_useEmail},
          onSelectionChanged: (v) => setState(() {
            _useEmail = v.first;
            _error = null;
            _note = null;
          }),
        ),
        const SizedBox(height: 14),
        if (_useEmail) ...[
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            decoration: const InputDecoration(labelText: 'Email'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _password,
            obscureText: true,
            autofillHints: const [AutofillHints.password],
            decoration: const InputDecoration(labelText: 'Password'),
            onSubmitted: (_) => _run('email', () => repo.signIn(_email.text.trim(), _password.text)),
          ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: () => _run('email', () => repo.signIn(_email.text.trim(), _password.text)),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            child: Text(_busy == 'email' ? 'Signing in…' : 'Sign in'),
          ),
          TextButton(
            onPressed: () async {
              final email = _email.text.trim();
              if (!email.contains('@')) {
                setState(() => _error = 'Type your email first, then tap Forgot password.');
                return;
              }
              await _run('reset', () async {
                await repo.sendPasswordReset(email);
                if (mounted) setState(() => _note = 'We emailed a link to $email to choose a new password.');
                return null;
              });
            },
            child: const Text('Forgot password?'),
          ),
        ] else if (!_codeSent) ...[
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Phone number', hintText: '(630) 555-0123'),
            onSubmitted: (_) => _run('phone', () async {
              await repo.sendPhoneCode(_e164);
              if (mounted) setState(() => _codeSent = true);
              return null;
            }),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: () => _run('phone', () async {
              await repo.sendPhoneCode(_e164);
              if (mounted) setState(() => _codeSent = true);
              return null;
            }),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            child: Text(_busy == 'phone' ? 'Sending…' : 'Text me a code'),
          ),
        ] else ...[
          TextField(
            controller: _code,
            keyboardType: TextInputType.number,
            autofocus: true,
            decoration: InputDecoration(labelText: 'The 6-digit code sent to ${_phone.text.trim()}'),
            onSubmitted: (_) => _run('code', () => repo.verifyPhoneCode(_code.text.trim())),
          ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: () => _run('code', () => repo.verifyPhoneCode(_code.text.trim())),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            child: Text(_busy == 'code' ? 'Checking…' : 'Sign in'),
          ),
          TextButton(onPressed: () => setState(() => _codeSent = false), child: const Text('Use another number')),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: const TextStyle(color: BethelColors.rose)),
        ],
        if (_note != null) ...[
          const SizedBox(height: 12),
          Text(_note!, style: const TextStyle(color: BethelColors.forest)),
        ],
        const SizedBox(height: 18),
        Text(
          'Only church admins can open this. On a shared computer you’re signed out after 30 minutes without use.',
          style: t.textTheme.bodySmall?.copyWith(color: BethelColors.muted),
        ),
      ]),
    );
    return Scaffold(
      backgroundColor: BethelColors.ivory,
      body: Row(children: [
        if (wide) const Expanded(flex: 11, child: _WelcomePanel()),
        Expanded(flex: 10, child: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: form))),
      ]),
    );
  }
}

/// The forest panel beside sign in, with the app's faint rings.
class _WelcomePanel extends StatelessWidget {
  const _WelcomePanel();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: BethelColors.forest,
      child: Stack(children: [
        const Positioned(right: -260, bottom: -260, child: CustomPaint(size: Size(760, 760), painter: _Rings(alpha: 0.12))),
        Padding(
          padding: const EdgeInsets.fromLTRB(64, 56, 64, 56),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const _Logo(size: 52),
            const Spacer(),
            const Text('FOR CHURCH ADMINS', style: TextStyle(fontSize: 13, letterSpacing: 3, fontWeight: FontWeight.w700, color: _gold)),
            const SizedBox(height: 14),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540),
              child: const Text('Publish once. Every phone sees it the same.',
                  style: TextStyle(fontFamily: BethelFonts.display, fontSize: 54, height: 1.05, color: BethelColors.ivory)),
            ),
            const SizedBox(height: 16),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Text(
                'Songs, banners, services and announcements for ${AppConfig.churchName}, with a live preview of what members see.',
                style: const TextStyle(fontSize: 17, color: Color(0xBFF5F2EB)),
              ),
            ),
            const Spacer(),
            Container(
              constraints: const BoxConstraints(maxWidth: 460),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0x1FE2CFAE),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0x40E2CFAE)),
              ),
              child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('“Let all things be done decently and in order.”',
                    style: TextStyle(fontFamily: BethelFonts.display, fontSize: 19, height: 1.4, color: BethelColors.ivory)),
                SizedBox(height: 6),
                Text('1 Corinthians 14:40 · KJV', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _gold)),
              ]),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo({this.size = 40});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: _gold, borderRadius: BorderRadius.circular(size * 0.3)),
        child: Text('B', style: TextStyle(fontFamily: BethelFonts.display, fontSize: size * 0.58, color: BethelColors.forest)),
      ),
      const SizedBox(width: 12),
      Flexible(
        child: Text('Bethel Admin',
            maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: BethelFonts.display, fontSize: size * 0.48, color: BethelColors.ivory)),
      ),
    ]);
  }
}

class _Rings extends CustomPainter {
  const _Rings({this.alpha = 0.07});
  final double alpha;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..color = _gold.withValues(alpha: alpha);
    final c = size.center(Offset.zero);
    for (var r = size.width * 0.08; r < size.width / 2; r += size.width * 0.042) {
      canvas.drawCircle(c, r, p);
    }
  }

  @override
  bool shouldRepaint(_Rings old) => old.alpha != alpha;
}

/// Signed in, but not a church admin.
class _NotAdminPage extends StatelessWidget {
  const _NotAdminPage();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      backgroundColor: BethelColors.ivory,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.lock_outline_rounded, size: 40, color: BethelColors.brassText),
            const SizedBox(height: 12),
            const Text('This page is for church admins', style: TextStyle(fontFamily: BethelFonts.display, fontSize: 28)),
            const SizedBox(height: 8),
            Text(
              'You’re signed in as ${s.user?.contact ?? ''}. An admin can add you in Church admin › Admins.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: BethelColors.muted),
            ),
            const SizedBox(height: 20),
            OutlinedButton(onPressed: s.signOut, child: const Text('Sign out')),
          ]),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ the admin (canvas B)

/// Side menu + the chosen section (each with its own back stack) + a live phone on wide screens.
class AdminShell extends StatefulWidget {
  const AdminShell({super.key});

  /// Signed out after this long without a click or key on a shared church computer.
  static const idleLimit = Duration(minutes: 30);

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  int _index = 0;
  final _navigators = <int, GlobalKey<NavigatorState>>{};
  Timer? _idle;

  @override
  void initState() {
    super.initState();
    _touch();
  }

  @override
  void dispose() {
    _idle?.cancel();
    super.dispose();
  }

  void _touch() {
    _idle?.cancel();
    _idle = Timer(AdminShell.idleLimit, () {
      if (mounted) AppScope.read(context).signOut();
    });
  }

  void _select(int i) {
    if (i == _index) {
      // Tapping the open section again goes back to its first screen.
      _navigators[i]?.currentState?.popUntil((r) => r.isFirst);
    }
    setState(() => _index = i);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final showPhone = width >= 1320;
    // Every admin sees every section; what's private (elders' prayers) is guarded inside it and by the rules.
    final visible = [for (var i = 0; i < _sections.length; i++) i];
    return Listener(
      onPointerDown: (_) => _touch(),
      onPointerSignal: (_) => _touch(),
      child: Focus(
        onKeyEvent: (_, __) {
          _touch();
          return KeyEventResult.ignored;
        },
        child: Scaffold(
          backgroundColor: BethelColors.ivory,
          body: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _SideMenu(visible: visible, selected: _index, onSelect: _select),
            Expanded(
              child: IndexedStack(index: visible.indexOf(_index).clamp(0, visible.length - 1), children: [
                for (final i in visible)
                  _SectionView(
                    key: ValueKey('section-$i'),
                    navigatorKey: _navigators.putIfAbsent(i, GlobalKey<NavigatorState>.new),
                    root: _sections[i].build,
                    wide: i == 0,
                  ),
              ]),
            ),
            if (showPhone && _index != 0)
              Container(
                width: 340,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFEFEAE0), BethelColors.ivory]),
                ),
                child: const Center(child: MemberPreview(label: 'What members see on Home')),
              ),
          ]),
        ),
      ),
    );
  }
}

/// One section: its own back stack, the app's admin screen centred at a readable width.
class _SectionView extends StatelessWidget {
  const _SectionView({super.key, required this.navigatorKey, required this.root, this.wide = false});
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget Function() root;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final nav = Navigator(
      key: navigatorKey,
      onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => root()),
    );
    if (wide) return nav;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: ClipRect(child: nav),
      ),
    );
  }
}

class _SideMenu extends StatelessWidget {
  const _SideMenu({required this.visible, required this.selected, required this.onSelect});
  final List<int> visible;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final now = chicagoNow();
    final h = now.hour % 12 == 0 ? 12 : now.hour % 12;
    final time = '$h:${now.minute.toString().padLeft(2, '0')} ${now.hour < 12 ? 'AM' : 'PM'}';
    final items = <Widget>[];
    String? group;
    for (final i in visible) {
      final sec = _sections[i];
      if (sec.group != group) {
        group = sec.group;
        items.add(Padding(
          padding: const EdgeInsets.fromLTRB(14, 18, 0, 6),
          child: Text(group.toUpperCase(), style: const TextStyle(fontSize: 11, letterSpacing: 1.6, fontWeight: FontWeight.w600, color: Color(0xCCE2CFAE))),
        ));
      }
      final on = i == selected;
      items.add(Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Material(
          color: on ? _gold : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            key: ValueKey('menu-${sec.label}'),
            borderRadius: BorderRadius.circular(12),
            onTap: () => onSelect(i),
            child: SizedBox(
              height: 40,
              child: Row(children: [
                const SizedBox(width: 14),
                Icon(sec.icon, size: 18, color: on ? BethelColors.forest : const Color(0xD1F5F2EB)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(sec.label,
                      style: TextStyle(fontSize: 14, fontWeight: on ? FontWeight.w600 : FontWeight.w400, color: on ? BethelColors.forest : const Color(0xD1F5F2EB))),
                ),
              ]),
            ),
          ),
        ),
      ));
    }
    return Container(
      width: 260,
      color: BethelColors.forest,
      child: Stack(children: [
        const Positioned(right: -110, top: -90, child: CustomPaint(size: Size(260, 260), painter: _Rings())),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 22, 14, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Padding(padding: EdgeInsets.only(left: 6), child: _Logo()),
            Expanded(child: ListView(padding: EdgeInsets.zero, children: items)),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0x12F5F2EB), borderRadius: BorderRadius.circular(14)),
              child: Row(children: [
                CircleAvatar(
                  radius: 17,
                  backgroundColor: BethelColors.brassText,
                  child: Text(s.user?.initials ?? '', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: BethelColors.ivory)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.user?.name ?? '', maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: BethelColors.ivory)),
                    Text(s.isElder ? 'Admin · Elder' : 'Admin', style: const TextStyle(fontSize: 12, color: Color(0x99F5F2EB))),
                  ]),
                ),
                Text('Central\n$time', textAlign: TextAlign.right, style: const TextStyle(fontSize: 11, color: _gold)),
                IconButton(
                  tooltip: 'Sign out',
                  onPressed: s.signOut,
                  icon: const Icon(Icons.logout_rounded, size: 18, color: Color(0xB3F5F2EB)),
                ),
              ]),
            ),
          ]),
        ),
      ]),
    );
  }
}

// ------------------------------------------------------------------ the live phone

/// The real member Home, drawn in a phone at iPhone size: what members see right now.
class MemberPreview extends StatelessWidget {
  const MemberPreview({super.key, required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    const screen = Size(390, 844);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: BethelColors.muted)),
      const SizedBox(height: 10),
      Container(
        width: 286,
        height: 600,
        padding: const EdgeInsets.all(9),
        decoration: BoxDecoration(
          color: const Color(0xFF0B0B0C),
          borderRadius: BorderRadius.circular(44),
          boxShadow: const [BoxShadow(color: Color(0x2E203B36), blurRadius: 50, offset: Offset(0, 20))],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(36),
          child: FittedBox(
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
            child: SizedBox.fromSize(
              size: screen,
              child: MediaQuery(
                data: MediaQuery.of(context).copyWith(size: screen, padding: const EdgeInsets.only(top: 47, bottom: 34), textScaler: TextScaler.noScaling),
                child: Navigator(onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => const Scaffold(body: HomeScreen()))),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}

// ------------------------------------------------------------------ dashboard (canvas B)

/// What needs an admin today, this week's meetings in Central time, and the live phone.
class AdminDashboard extends StatefulWidget {
  const AdminDashboard({super.key});

  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> {
  late Future<_Counts> _counts;
  late Future<List<({String day, String time, String name, String where})>> _week;

  @override
  void initState() {
    super.initState();
    _load();
    adminChanges.addListener(_changed);
  }

  @override
  void dispose() {
    adminChanges.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(_load);
  }

  void _load() {
    final repo = AppScope.read(context).repo;
    Future<int> count(Future<int> f) => f.catchError((Object e, StackTrace st) {
          logQuietly('admin_web:count', e, st);
          return -1;
        });
    _counts = Future.wait([
      count(repo.admin.list('prayerRequests', where: {'needsReview': true}).then((l) => l.length)),
      count(repo.admin.listGroup('comments', where: {'needsReview': true}).then((l) => l.length)),
      count(repo.admin.list('questionBank', where: {'status': 'reported'}).then((l) => l.length)),
      count(repo.events().then((l) => l.where((e) => e.bannerVisible(appNow())).length)),
    ]).then((v) => _Counts(prayers: v[0], comments: v[1], questions: v[2], banners: v[3]));
    _week = Future.wait([repo.services(), repo.events()]).then((v) {
      final services = v[0] as List<ChurchService>;
      final events = v[1] as List<ChurchEvent>;
      final now = appNow();
      const days = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
      final rows = <({DateTime at, String day, String time, String name, String where})>[];
      for (final s in services) {
        final o = nextOwnOccurrence(s, now, services, events, grace: Duration.zero);
        if (o == null || o.start.difference(now).inDays >= 7) continue;
        rows.add((at: o.start, day: days[o.start.weekday - 1], time: o.hasTime ? clockTime(o.start) : 'All day', name: s.name, where: s.placeLabel));
      }
      for (final e in events) {
        final at = eventStart(e);
        if (at.isBefore(now) || at.difference(now).inDays >= 7) continue;
        rows.add((at: at, day: days[at.weekday - 1], time: e.time.isEmpty ? 'All day' : e.time, name: e.title, where: e.venue));
      }
      rows.sort((a, b) => a.at.compareTo(b.at));
      return [for (final r in rows) (day: r.day, time: r.time, name: r.name, where: r.where)];
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final now = chicagoNow();
    const wd = ['MONDAY', 'TUESDAY', 'WEDNESDAY', 'THURSDAY', 'FRIDAY', 'SATURDAY', 'SUNDAY'];
    const mo = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
    final hello = now.hour < 12 ? 'Good morning' : (now.hour < 17 ? 'Good afternoon' : 'Good evening');
    final first = s.user?.name.split(' ').first ?? '';
    final wide = MediaQuery.sizeOf(context).width >= 1320;
    return Scaffold(
      backgroundColor: BethelColors.ivory,
      body: ListView(padding: const EdgeInsets.fromLTRB(36, 28, 36, 32), children: [
        Text('${wd[now.weekday - 1]}, ${mo[now.month - 1]} ${now.day} · CENTRAL TIME',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, letterSpacing: 0.4, color: BethelColors.brassText)),
        const SizedBox(height: 4),
        Text('$hello, $first', style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 34, height: 1.1)),
        const SizedBox(height: 24),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: FutureBuilder<_Counts>(
              future: _counts,
              builder: (context, snap) {
                final c = snap.data;
                String n(int? v) => v == null ? '…' : (v < 0 ? '–' : '$v');
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Wrap(spacing: 16, runSpacing: 16, children: [
                    _Stat(value: n(c?.prayers), label: 'Prayer requests waiting', sub: 'Held for a look before the wall', bg: BethelColors.forest, fg: BethelColors.ivory),
                    _Stat(value: n(c?.comments), label: 'Comments reported', sub: 'On sermon videos', bg: BethelColors.brown, fg: BethelColors.ivory),
                    _Stat(value: n(c?.questions), label: 'Trivia questions reported', sub: 'Check and fix or remove', bg: _gold, fg: BethelColors.verseInk),
                    _Stat(value: n(c?.banners), label: 'Banners on Home', sub: 'Showing to members now', bg: BethelColors.card, fg: BethelColors.ink, border: true),
                  ]),
                  const SizedBox(height: 20),
                  _Panel(
                    title: 'Needs your attention',
                    child: Column(children: [
                      if (c != null && c.prayers > 0) _Todo(icon: Icons.volunteer_activism_outlined, title: '${c.prayers} prayer requests to look at', sub: 'Approve for the wall or keep private', section: 'Prayer'),
                      if (c != null && c.comments > 0) _Todo(icon: Icons.flag_outlined, title: '${c.comments} reported comments', sub: 'Keep or hide', section: 'Comments'),
                      if (c != null && c.questions > 0) _Todo(icon: Icons.quiz_outlined, title: '${c.questions} reported trivia questions', sub: 'Fix the wording or remove', section: 'Trivia'),
                      if (c != null && c.prayers <= 0 && c.comments <= 0 && c.questions <= 0)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 18),
                          child: Row(children: [
                            Icon(Icons.check_circle_outline_rounded, color: BethelColors.forest),
                            SizedBox(width: 10),
                            Text('All caught up. Nothing is waiting for you.'),
                          ]),
                        ),
                      if (c == null) const Padding(padding: EdgeInsets.all(18), child: Center(child: CircularProgressIndicator())),
                    ]),
                  ),
                  const SizedBox(height: 20),
                  _Panel(
                    title: 'This week',
                    subtitle: 'All times Central (Chicago)',
                    child: FutureBuilder(
                      future: _week,
                      builder: (context, snap) {
                        final rows = snap.data;
                        if (rows == null) return const Padding(padding: EdgeInsets.all(18), child: Center(child: CircularProgressIndicator()));
                        if (rows.isEmpty) return const Padding(padding: EdgeInsets.all(18), child: Text('Nothing on the calendar in the next 7 days.'));
                        return Column(children: [
                          for (final r in rows)
                            Container(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: BethelColors.stone))),
                              child: Row(children: [
                                SizedBox(
                                  width: 92,
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Text(r.day, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1, color: BethelColors.brassText)),
                                    Text(r.time, style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 18)),
                                  ]),
                                ),
                                Expanded(
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Text(r.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                                    Text(r.where, style: const TextStyle(fontSize: 13, color: BethelColors.muted)),
                                  ]),
                                ),
                              ]),
                            ),
                        ]);
                      },
                    ),
                  ),
                ]);
              },
            ),
          ),
          if (wide) ...[
            const SizedBox(width: 24),
            Container(
              width: 320,
              padding: const EdgeInsets.symmetric(vertical: 20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFEFEAE0), BethelColors.ivory]),
              ),
              child: const MemberPreview(label: 'What members see on Home now'),
            ),
          ],
        ]),
      ]),
    );
  }
}

class _Counts {
  const _Counts({required this.prayers, required this.comments, required this.questions, required this.banners});
  final int prayers, comments, questions, banners;
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label, required this.sub, required this.bg, required this.fg, this.border = false});
  final String value, label, sub;
  final Color bg, fg;
  final bool border;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 220,
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20), border: border ? Border.all(color: BethelColors.stone) : null),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(fontSize: 13, color: fg.withValues(alpha: 0.8))),
        const SizedBox(height: 6),
        Text(value, style: TextStyle(fontFamily: BethelFonts.display, fontSize: 44, height: 1.05, color: fg)),
        const SizedBox(height: 4),
        Text(sub, style: TextStyle(fontSize: 13, color: fg.withValues(alpha: 0.75))),
      ]),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, this.subtitle, required this.child});
  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(color: BethelColors.card, borderRadius: BorderRadius.circular(20), border: Border.all(color: BethelColors.stone)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title, style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 24)),
        if (subtitle != null) Text(subtitle!, style: const TextStyle(fontSize: 12, color: BethelColors.muted)),
        const SizedBox(height: 6),
        child,
      ]),
    );
  }
}

class _Todo extends StatelessWidget {
  const _Todo({required this.icon, required this.title, required this.sub, required this.section});
  final IconData icon;
  final String title, sub, section;

  @override
  Widget build(BuildContext context) {
    final shell = context.findAncestorStateOfType<_AdminShellState>();
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: BethelColors.stone))),
      child: Row(children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(color: BethelColors.stoneSoft, borderRadius: BorderRadius.circular(12)),
          child: Icon(icon, size: 18, color: BethelColors.forest),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(sub, style: const TextStyle(fontSize: 13, color: BethelColors.muted)),
          ]),
        ),
        TextButton(
          onPressed: shell == null ? null : () => shell._select(_sections.indexWhere((x) => x.label == section)),
          child: const Text('Open'),
        ),
      ]),
    );
  }
}
