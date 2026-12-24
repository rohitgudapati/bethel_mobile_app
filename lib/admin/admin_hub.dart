import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/clock.dart';
import 'admin_store.dart';
import 'bethel_admin.dart';
import 'birthdays_admin.dart';
import 'admin_ui.dart';
import 'admins_admin.dart';
import 'announcements_admin.dart';
import 'app_control_admin.dart';
import 'banner_admin.dart';
import 'church_details_admin.dart';
import 'comments_admin.dart';
import 'history_admin.dart';
import 'pages_admin.dart';
import 'polls_admin.dart';
import 'prayer_admin.dart';
import 'services_admin.dart';
import 'songs_admin.dart';
import 'song_searches_admin.dart';
import 'todays_songs_admin.dart';
import 'trivia_admin.dart';
import 'uploads_admin.dart';
import 'verse_admin.dart';
import '../widgets/bethel_app_bar.dart';
import 'videos_admin.dart';

/// More › Church admin (wireframe 12a): everything an admin can change, in one place.
/// This library is loaded only when an admin opens it, so it costs members nothing.
class AdminHubScreen extends StatefulWidget {
  const AdminHubScreen({super.key});

  @override
  State<AdminHubScreen> createState() => _AdminHubScreenState();
}

class _AdminHubScreenState extends State<AdminHubScreen> {
  // Small counts for the subtitles, loaded in parallel; the screen never waits for them.
  // Loaded again after any admin change, so they never go stale.
  late Future<int> _showing, _services, _reported, _waiting, _comments, _asking;
  late Future<List<AdminDoc>> _alerts;

  @override
  void initState() {
    super.initState();
    _countAll();
    adminChanges.addListener(_changed);
  }

  @override
  void dispose() {
    adminChanges.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(_countAll);
  }

  void _countAll() {
    final repo = AppScope.read(context).repo;
    _showing = repo.events().then((l) => l.where((e) => e.bannerVisible(appNow())).length, onError: (_) => -1);
    _services = repo.admin.list('services').then((l) => l.where((d) => !d.flag('paused')).length, onError: (_) => -1);
    _reported = repo.admin.list('questionBank', where: {'status': 'reported'}).then((l) => l.length, onError: (_) => -1);
    _waiting = repo.admin.list('prayerRequests', where: {'needsReview': true}).then((l) => l.length, onError: (_) => -1);
    _comments = repo.admin.listGroup('comments', where: {'needsReview': true}).then((l) => l.length, onError: (_) => -1);
    _alerts = repo.admin.list('adminAlerts').catchError((Object _) => <AdminDoc>[]);
    _asking = repo.admin.list('joinRequests').then((l) => l.length, onError: (_) => -1);
  }

  Future<void> _go(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    // Members' actions (a new held prayer request) don't go through the admin store: count again.
    if (mounted) setState(_countAll);
  }

  Widget _count(Future<int> f, String Function(int) text) => FutureBuilder<int>(
        future: f,
        builder: (context, s) => Text(s.hasData && s.data! >= 0 ? text(s.data!) : ' ', style: Theme.of(context).textTheme.bodySmall),
      );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Church admin')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
        Text('Only admins see this. Changes show in the app within seconds, with no new release.', style: t.textTheme.bodySmall),
        // Running low on daily verses or trivia questions (functions/src/stock.ts).
        FutureBuilder<List<AdminDoc>>(
          future: _alerts,
          builder: (context, snap) {
            final alerts = snap.data ?? const <AdminDoc>[];
            if (alerts.isEmpty) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 16),
              child: AdminCard(children: [
                for (final (i, a) in alerts.indexed)
                  AdminRow(
                    icon: Icons.warning_amber_rounded,
                    title: a.id == 'verses' ? 'Daily verses running low' : 'Trivia questions running low',
                    subtitle: a.str('message'),
                    onTap: () => _go(UploadsScreen(kind: a.id == 'verses' ? UploadKind.verses : UploadKind.trivia)),
                    last: i == alerts.length - 1,
                  ),
              ]),
            );
          },
        ),
        const AdminEyebrow('Content'),
        AdminCard(children: [
          AdminRow(icon: Icons.event_outlined, title: 'Events', subtitle: 'Add an event, show it on Home, notify phones', trailing: _count(_showing, (n) => '$n showing'), onTap: () => _go(const BannerListScreen())),
          AdminRow(icon: Icons.library_music_outlined, title: 'Song books and albums', subtitle: 'Add songs, build meeting albums', onTap: () => _go(const SongsAdminScreen())),
          AdminRow(icon: Icons.queue_music_rounded, title: 'Today’s songs', subtitle: 'The songs for Sunday, on Home', onTap: () => _go(const TodaysSongsAdminScreen())),
          AdminRow(icon: Icons.manage_search_rounded, title: 'Song searches', subtitle: 'What members look for, and what finds nothing', onTap: () => _go(const SongSearchesScreen())),
          AdminRow(icon: Icons.schedule_rounded, title: 'Services', trailing: _count(_services, (n) => '$n · repeats'), onTap: () => _go(const ServicesAdminScreen())),
          AdminRow(icon: Icons.smart_display_outlined, title: 'Videos', subtitle: 'What each YouTube video is: service, song…', onTap: () => _go(const VideosAdminScreen())),
          AdminRow(icon: Icons.menu_book_outlined, title: 'Verse of the day', subtitle: 'Pick the verse for any day', onTap: () => _go(const VerseAdminScreen())),
          AdminRow(
            icon: Icons.quiz_outlined,
            title: 'Trivia',
            trailing: _count(_reported, (n) => n == 0 ? '' : '$n reported'),
            subtitle: 'Reported questions, insights, new questions',
            onTap: () => _go(const TriviaAdminScreen()),
          ),
          AdminRow(
            icon: Icons.upload_file_rounded,
            title: 'Uploads',
            subtitle: 'Daily verses and trivia questions, with how long they last',
            onTap: () => _go(const UploadsScreen()),
            last: true,
          ),
        ]),
        const AdminEyebrow('People'),
        AdminCard(children: [
          AdminRow(
            icon: Icons.cake_outlined,
            title: 'Birthdays',
            subtitle: 'The next 30 days, cake and the elders’ promise',
            onTap: () => _go(const BirthdaysAdminScreen()),
          ),
          AdminRow(
            icon: Icons.volunteer_activism_outlined,
            title: 'Prayer wall',
            trailing: _count(_waiting, (n) => n == 0 ? '' : '$n waiting'),
            subtitle: 'Approve or hide requests',
            onTap: () => _go(const PrayerAdminScreen()),
          ),
          AdminRow(
            icon: Icons.chat_bubble_outline_rounded,
            title: 'Video comments',
            trailing: _count(_comments, (n) => n == 0 ? '' : '$n reported'),
            subtitle: 'Reported comments: keep, hide or delete',
            onTap: () => _go(const CommentsAdminScreen()),
          ),
          AdminRow(icon: Icons.campaign_outlined, title: 'Announcements', subtitle: 'Send a notification to everyone', onTap: () => _go(const AnnouncementsScreen())),
          AdminRow(icon: Icons.how_to_vote_outlined, title: 'Quick polls', subtitle: 'Ask members something on Home', onTap: () => _go(const PollsAdminScreen())),
          AdminRow(
            icon: Icons.groups_outlined,
            title: 'Bethel members',
            trailing: _count(_asking, (n) => n == 0 ? '' : '$n asking'),
            subtitle: 'Who worships at Bethel: photos and Bethel notifications',
            onTap: () => _go(const BethelMembersScreen()),
          ),
          AdminRow(icon: Icons.lock_outline_rounded, title: 'Bethel only', subtitle: 'What only Bethel members see', onTap: () => _go(const BethelOnlyScreen())),
          AdminRow(icon: Icons.admin_panel_settings_outlined, title: 'Admins', subtitle: 'Who can change things', onTap: () => _go(const AdminsScreen()), last: true),
        ]),
        const AdminEyebrow('App'),
        AdminCard(children: [
          AdminRow(icon: Icons.dashboard_customize_outlined, title: 'Home layout', subtitle: 'Order and show or hide tiles', onTap: () => _go(const HomeLayoutScreen())),
          AdminRow(icon: Icons.notifications_none_rounded, title: 'Notifications', subtitle: 'Times, quiet hours, history', onTap: () => _go(const NotificationCentreScreen())),
          AdminRow(icon: Icons.toggle_on_outlined, title: 'Features', subtitle: 'Turn parts of the app on or off', onTap: () => _go(const FeaturesScreen()), last: true),
        ]),
        const AdminEyebrow('Church'),
        AdminCard(children: [
          AdminRow(
            icon: Icons.church_outlined,
            title: 'Church details',
            subtitle: 'Address, links, Give funds, service time',
            onTap: () => _go(const ChurchDetailsScreen()),
          ),
          AdminRow(
            icon: Icons.photo_library_outlined,
            title: 'Ministries, elders and photos',
            subtitle: 'Pages, books and the photo gallery',
            onTap: () => _go(const PagesAdminScreen()),
            last: true,
          ),
        ]),
        const SizedBox(height: 16),
        AdminCard(children: [
          AdminRow(icon: Icons.history_rounded, title: 'History', subtitle: 'Every change, who made it, when', onTap: () => _go(const HistoryScreen())),
          AdminRow(icon: Icons.delete_outline_rounded, title: 'Recently deleted', subtitle: 'Put anything back for 30 days', onTap: () => _go(const DeletedScreen()), last: true),
        ]),
      ]),
    );
  }
}
