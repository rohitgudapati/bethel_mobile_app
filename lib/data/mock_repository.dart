import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../admin/admin_store.dart';
import '../app/account_sync.dart';
import '../app/church_settings.dart';
import '../home/schedule.dart' show ScheduleRule, scheduleRules;
import '../app/clock.dart';
import '../prayer/prayer_safety.dart';
import '../prayer/private_prayer.dart';
import '../app/config.dart';
import '../home/home_videos.dart';
import '../app/launch.dart';
import 'church_content.dart';
import 'daily_verses.dart';
import 'models.dart';
import 'repository.dart';
import '../app/log.dart';

/// Sample content for demo mode. Dates are relative to "now" so the demo
/// always looks current. Scripture is KJV (public domain).
/// A poll document as members see it (shared with the tests).
Poll mockPoll(AdminDoc d, int? myChoice) => Poll(
      id: d.id,
      question: d.str('question'),
      options: d.strings('options'),
      closesAt: d.date('closesAt') ?? appNow(),
      counts: [for (final v in (d.data['counts'] is List ? d.data['counts'] as List : const [])) (v as num?)?.toInt() ?? 0],
      myChoice: myChoice,
      showResults: d.data['showResults'] != false,
    );

class MockRepository implements BethelRepository {
  @override
  BethelRepository? get phoneCopy => null;

  MockRepository() {
    adminChanges.addListener(_onAdminChange);
    _wall = [
      PrayerRequest(
        id: 1,
        name: 'Anonymous',
        request: 'Please pray for my mother\'s surgery next week, for the doctors and for a quick recovery.',
        category: 'Healing',
        createdAt: _now.subtract(const Duration(hours: 3)),
        prayedCount: 24,
      ),
      PrayerRequest(
        id: 2,
        name: 'Grace',
        request: 'Starting a new job on Monday. Praying for wisdom, peace and favor with my new team.',
        category: 'Work',
        createdAt: _now.subtract(const Duration(hours: 9)),
        prayedCount: 17,
      ),
      PrayerRequest(
        id: 3,
        name: 'Daniel',
        request: 'For our youth retreat this weekend, that hearts would be open and everyone travels safely.',
        category: 'Church',
        createdAt: _now.subtract(const Duration(days: 1)),
        prayedCount: 41,
      ),
      PrayerRequest(
        id: 4,
        name: 'Anonymous',
        request: 'Pray for restoration in my family and for my brother to come back to faith.',
        category: 'Family',
        createdAt: _now.subtract(const Duration(days: 2)),
        prayedCount: 33,
      ),
    ];
  }

  static DateTime get _now => appNow();
  static DateTime _day(int offset) => DateTime(_now.year, _now.month, _now.day).add(Duration(days: offset));
  static DateTime get _lastSunday => _day(-(_now.weekday % 7));
  static DateTime get _nextSunday => _day(7 - (_now.weekday % 7));

  late List<PrayerRequest> _wall;
  int _nextId = 100;

  Future<T> _delay<T>(T value) => Future.delayed(const Duration(milliseconds: 350), () => value);

  @override
  Future<UserProfile> signIn(String email, String password) {
    if (email.trim().isEmpty || password.isEmpty) {
      return Future.error('Please enter your email and password.');
    }
    final local = email.split('@').first;
    final name = local.isEmpty ? 'Friend' : '${local[0].toUpperCase()}${local.substring(1)}';
    return _delay(_current = UserProfile(name: name, email: email.trim()));
  }

  @override
  Future<UserProfile> signUp(String name, String email, String password) =>
      _delay(_current = UserProfile(name: name.trim(), email: email.trim()));

  String? _pendingPhone;

  /// Demo: no text is sent; any 6-digit code works.
  @override
  Future<void> sendPhoneCode(String phone) {
    final digits = phone.replaceAll(RegExp(r'\D'), '').length;
    if (digits < 8 || digits > 15) {
      return Future.error('Please enter a valid phone number.');
    }
    _pendingPhone = phone;
    return _delay(null);
  }

  @override
  Future<UserProfile> verifyPhoneCode(String code, {String name = ''}) {
    if (_pendingPhone == null) return Future.error('Please request a code first.');
    if (!RegExp(r'^\d{6}$').hasMatch(code.trim())) return Future.error('Enter the 6-digit code we texted you.');
    return _delay(_current = UserProfile(name: name.trim().isEmpty ? 'Friend' : name.trim(), email: '', phone: _pendingPhone!));
  }

  UserProfile? _current;

  final Set<String> _providersUsed = {};

  /// Demo: Apple and Google always succeed. The first time each is used after launch it acts as a
  /// new member (no name yet, so the card asks for one); after that, as a returning member.
  @override
  Future<UserProfile> signInWithProvider(String provider) {
    final email = provider == 'apple' ? 'samuel@icloud.com' : 'samuel@gmail.com';
    final isNew = _providersUsed.add(provider);
    return _delay(_current = UserProfile(name: isNew ? '' : 'Samuel Raju', email: email));
  }

  @override
  Future<void> sendPasswordReset(String email) {
    if (!email.contains('@')) return Future.error('Enter your email first.');
    return _delay(null);
  }

  @override
  Future<UserProfile> updateName(String name) {
    final u = _current;
    return _delay(_current = UserProfile(name: name.trim(), email: u?.email ?? '', phone: u?.phone ?? _pendingPhone ?? ''));
  }

  ProfileDetails _details = const ProfileDetails();

  @override
  // The demo member (Samuel) is married to Grace and has children on the family list.
  Future<ProfileDetails> profileDetails() => _delay(_details.copyWith(married: true, parent: true));

  @override
  Future<UserProfile> updateProfile({required String name, String email = '', DateTime? birthday, bool showOnLeaderboard = true}) {
    _details = ProfileDetails(
      email: email.trim(),
      birthday: birthday,
      showOnLeaderboard: showOnLeaderboard,
      celebrate: _details.celebrate,
      photoUrl: _details.photoUrl,
      celebrateAnniversary: _details.celebrateAnniversary,
      celebrateChildren: _details.celebrateChildren,
    );
    return updateName(name);
  }

  @override
  Future<void> setCelebrate(bool on) => setCelebration('celebrate', on);

  @override
  Future<void> setCelebration(String field, bool on) async => _details = switch (field) {
        'celebrateAnniversary' => _details.copyWith(celebrateAnniversary: on),
        'celebrateChildren' => _details.copyWith(celebrateChildren: on),
        _ => _details.copyWith(celebrate: on),
      };

  @override
  Future<String> setProfilePhoto(List<int>? jpeg) async {
    // The demo keeps no files: a stock picture stands in for the photo.
    final url = jpeg == null ? '' : 'assets/church.jpg';
    _details = ProfileDetails(
      email: _details.email,
      birthday: _details.birthday,
      showOnLeaderboard: _details.showOnLeaderboard,
      celebrate: _details.celebrate,
      photoUrl: url,
      celebrateAnniversary: _details.celebrateAnniversary,
      celebrateChildren: _details.celebrateChildren,
    );
    return url;
  }

  final Set<String> _thanked = {};

  /// The demo's member: their birthday and wedding anniversary on Dec 25, and two children on
  /// Dec 27: Jessie (10, no phone) and Sharon (14, her own phone).
  List<BirthdayPromise> _demoFamily(int year) {
    final me = (_current?.name ?? 'Samuel').split(' ').first;
    BirthdayPromise p(String key, String kind, int month, int day, {String forName = '', int? age, int? years, bool hasApp = true, required String ref, required String text, required String word}) =>
        BirthdayPromise(
          year: year,
          month: month,
          day: day,
          key: key,
          kind: kind,
          forName: forName,
          age: age,
          years: years,
          hasApp: hasApp,
          ref: ref,
          text: text,
          word: word,
          signed: 'Bro. Moses, for the elders',
          thanked: _thanked.contains(key),
        );
    return [
      p('$year', 'birthday', 12, 25,
          ref: 'Numbers 6:24–25',
          text: 'The LORD bless thee, and keep thee: the LORD make his face shine upon thee, and be gracious unto thee.',
          word: '$me, we thank God for your faithful service. Keep shining.'),
      if (_details.celebrateAnniversary)
        p('$year-a-demo', 'anniversary', 12, 25,
            forName: '$me & Grace',
            years: 20,
            ref: 'Ecclesiastes 4:9',
            text: 'Two are better than one; because they have a good reward for their labour.',
            word: 'Thank you for twenty years of serving together.'),
      if (_details.celebrateChildren) ...[
        p('$year-c-jessie', 'child', 12, 27,
            forName: 'Jessie',
            age: 10,
            hasApp: false,
            ref: 'Mark 10:14',
            text: 'Suffer the little children to come unto me, and forbid them not: for of such is the kingdom of God.',
            word: 'Jessie, we love hearing you sing on Sundays. Jesus loves you!'),
        p('$year-c-sharon', 'child', 12, 27,
            forName: 'Sharon',
            age: 14,
            ref: 'Jeremiah 29:11',
            text: 'For I know the thoughts that I think toward you, saith the LORD, thoughts of peace, and not of evil, to give you an expected end.',
            word: 'Sharon, keep walking with Him.'),
      ],
    ];
  }

  @override
  Future<List<BirthdayPromise>> celebrationsToday() async {
    // The demo's member (?member=1) has the family too; tests sign in to the repository.
    if (_current == null && !LaunchOptions.member) return const [];
    final now = appNow();
    return [
      for (final p in _demoFamily(now.year))
        if (p.isOn(now) && (p.kind != 'birthday' || _details.celebrate)) p,
    ]..sort((a, b) => a.order.compareTo(b.order));
  }

  @override
  Future<List<BirthdayPromise>> myPromises() async {
    if (_current == null && !LaunchOptions.member) return const [];
    final now = appNow();
    return [
      for (final y in [now.year, now.year - 1])
        for (final p in _demoFamily(y))
          if (!DateTime(p.year, p.month, p.day).isAfter(now)) p,
    ];
  }

  @override
  Future<void> thankPromise(String key) async => _thanked.add(key);

  @override
  String get deleteConfirmedBy => '';

  @override
  Future<void> deleteAccount() {
    _current = null;
    _details = const ProfileDetails();
    return _delay(null);
  }

  @override
  Future<DailyVerse> todayVerse() {
    // A different verse every day (see daily_verses.dart), with sample counts.
    final v = builtInVerse(appNow());
    return _delay(DailyVerse(
      id: v.id,
      date: v.date,
      text: v.text,
      reference: v.reference,
      likes: 40 + v.id % 90,
      shares: 10 + v.id % 30,
      views: 900 + v.id % 1000,
    ));
  }

  @override
  Future<void> likeVerse(int id, bool liked) => _delay(null);

  @override
  Future<void> shareVerse(int id) => _delay(null);

  @override
  Future<List<DailyVerse>> verseArchive() =>
      _delay([for (var i = 0; i < 14; i++) builtInVerse(_day(-i))]);

  @override
  Future<ChurchInfo> churchInfo() async {
    final c = ChurchSettings.fromMap(await churchSettings());
    return _delay(ChurchInfo(name: c.name, address: c.address, country: 'United States', phone: c.phone, email: c.email));
  }

  /// The demo's Church admin: changes stay on this phone until the app restarts.
  @override
  late final AdminStore admin = MemoryAdminStore(me: 'You (demo)', admins: const [
    // Two demo elders, so the prayer form can say who reads a private request.
    AdminPerson(uid: 'pastor-john', name: 'Pastor John', contact: 'john@example.com', elder: true),
    AdminPerson(uid: 'samuel-raju', name: 'Samuel Raju', contact: 'samuel@example.com', elder: true),
  ], seeds: {
    'privatePrayers': () => [
          AdminDoc('pp-demo-1', {
            'uid': 'other',
            'name': 'Mary Thomas',
            'request': 'Please pray for my husband. He lost his job and we are struggling to pay rent this month.',
            'category': 'Family',
            'phone': '+1 630 555 0142',
            'audience': 'elders',
            'createdAt': _now.subtract(const Duration(hours: 2)),
          }),
          AdminDoc('pp-demo-2', {
            'uid': 'other',
            'name': 'Anonymous',
            'request': 'Struggling with anxiety and sleep. Please pray for peace.',
            'category': 'Healing',
            'audience': 'elders',
            'createdAt': _now.subtract(const Duration(days: 1)),
            'prayedBy': ['pastor-john'],
          }),
        ],
    'videos': () => [
          for (final v in _recentBase().take(30))
            AdminDoc(v.id, {
              'title': v.title,
              'thumbnail': v.thumbnail,
              'kind': v.type,
              'confidence': v.needsLabel ? 'unsure' : 'sure',
              'isStreamRecording': v.liveRecording,
              'publishedAt': v.published,
              'durationSec': videoLength(v.duration).inSeconds,
            }),
        ],
    'services': () => [
          for (final (i, s) in churchServices.indexed)
            AdminDoc('service-${s.id}', {
              'name': s.name,
              'description': s.description,
              'schedule': s.schedule,
              'image': s.image,
              'icon': s.icon.name,
              'joinUrl': s.joinUrl,
              'order': i,
            }),
        ],
    'prayerRequests': () => [
          for (final p in _wall)
            AdminDoc('p${p.id}', {
              'uid': 'other',
              'name': p.name,
              'request': p.request,
              'category': p.category,
              'createdAt': p.createdAt,
              'prayedCount': p.prayedCount,
              'public': true,
            }),
        ],
    'bethelMembers': () => [
          AdminDoc('b-anil', {'name': 'Anil Kumar', 'phone': '+1 630 555 0101', 'source': 'list', 'since': DateTime(2024, 1, 7)}),
          AdminDoc('b-moses', {'name': 'Bro. Moses', 'phone': '+1 630 555 0102', 'source': 'admin', 'role': 'Elder', 'since': DateTime(2023, 6, 4)}),
          AdminDoc('b-esther', {'name': 'Esther John', 'phone': '+1 630 555 0103', 'source': 'request', 'visitorUntil': '2027-03-01', 'since': DateTime(2026, 11, 29)}),
        ],
    'joinRequests': () => [
          AdminDoc('p-grace', {'name': 'Grace Paul', 'phone': '+1 512 555 0142', 'reason': 'I come on Sundays', 'at': appNow()}),
          AdminDoc('p-daniel', {'name': 'Daniel K', 'phone': '+1 630 555 0177', 'reason': 'My family attends', 'at': appNow().subtract(const Duration(days: 1))}),
        ],
    'birthdays': () => [
          AdminDoc('b-samuel', {'name': 'Samuel Raju', 'month': 12, 'day': 25, 'uid': 'me', 'phone': '+1 630 555 0101', 'celebrate': true, 'cake': {'2026': true}}),
          AdminDoc('b-grace', {'name': 'Grace Kumari', 'month': 12, 'day': 26, 'uid': 'g', 'celebrate': true}),
          AdminDoc('b-joel', {'name': 'Joel Kumari', 'month': 12, 'day': 27, 'child': true, 'celebrate': true, 'parentIds': ['b-grace']}),
          AdminDoc('b-ruth', {'name': 'Ruth Kumari', 'month': 1, 'day': 3, 'email': 'ruth.k@example.com', 'celebrate': true}),
          AdminDoc('b-david', {'name': 'David Paul', 'month': 1, 'day': 9, 'uid': 'd', 'celebrate': false}),
          // A family (user's example, Dec 23): Vinod and Madhavi; Jessie (10, no phone), Sharon and Nathan.
          AdminDoc('b-vinod', {'name': 'Vinod Kumar', 'month': 3, 'day': 2, 'uid': 'v', 'phone': '+1 630 555 0110', 'celebrate': true}),
          AdminDoc('b-madhavi', {'name': 'Madhavi Kumar', 'month': 4, 'day': 9, 'uid': 'm', 'celebrate': true}),
          AdminDoc('b-jessie', {'name': 'Jessie Kumar', 'month': 12, 'day': 30, 'year': 2016, 'child': true, 'celebrate': true, 'parentIds': ['b-vinod', 'b-madhavi']}),
          AdminDoc('b-sharon', {'name': 'Sharon Kumar', 'month': 1, 'day': 5, 'year': 2012, 'uid': 's', 'child': true, 'celebrate': true, 'parentIds': ['b-vinod', 'b-madhavi']}),
          AdminDoc('b-nathan', {'name': 'Nathan Kumar', 'month': 1, 'day': 20, 'year': 2000, 'uid': 'n', 'celebrate': true, 'parentIds': ['b-vinod', 'b-madhavi']}),
        ],
    'anniversaries': () => [
          AdminDoc('a-samuel-grace', {'personIds': ['b-samuel', 'b-grace'], 'month': 12, 'day': 25, 'year': 2006, 'celebrate': true}),
          AdminDoc('a-vinod-madhavi', {'personIds': ['b-vinod', 'b-madhavi'], 'month': 1, 'day': 2, 'year': 2001, 'celebrate': true}),
        ],
    'questionBank': () => [
          const AdminDoc('demo-q1', {
            'q': 'How many years did Solomon spend building the temple?',
            'type': 'one',
            'choices': ['Seven', 'Thirteen', 'Twenty', 'Forty'],
            'answer': 0,
            'ref': '1 Kings 6:38',
            'level': 'medium',
            'status': 'reported',
            'reportedReason': '“The answer looks wrong” · 2 reports',
          }),
        ],
    'ministries': () => [
          for (final (i, m) in churchMinistries.indexed)
            AdminDoc('ministry-${m.id}', {'name': m.name, 'info': m.info, 'image': m.image, 'meets': m.meets, 'order': i}),
        ],
    'elders': () => [
          for (final (i, e) in churchElders.indexed)
            AdminDoc('elder-${e.id}', {'name': e.name, 'role': e.role, 'bio': e.bio, 'image': e.image, 'phone': e.phone, 'order': i}),
        ],
    'books': () => [
          for (final (i, b) in _demoBooks.indexed)
            AdminDoc('book-${b.id}', {'title': b.title, 'author': b.author, 'image': b.image, 'description': b.description, 'order': i}),
        ],
    'galleryAlbums': () => [
          AdminDoc('church-family-2026', {'title': 'Church family photo', 'date': DateTime(2026, 9, 13), 'cover': 'assets/picture1.png', 'photoCount': 3}),
          AdminDoc('kids-camp-2026', {'title': 'Kids camp', 'date': DateTime(2026, 7, 18), 'cover': 'assets/ministriesimage.png', 'photoCount': 2}),
          AdminDoc('moments-2026', {'title': 'Moments 2026', 'date': DateTime(2026, 1, 1), 'cover': 'assets/pray.png', 'photoCount': 2, 'auto': true}),
          AdminDoc('worship-night-2025', {'title': 'Night of worship', 'date': DateTime(2025, 5, 10), 'cover': 'assets/live_event.jpeg', 'photoCount': 2}),
          AdminDoc('christmas-2025', {'title': 'Christmas Service', 'date': DateTime(2025, 12, 24), 'cover': 'assets/church/sanctuary.jpg', 'photoCount': 2}),
        ],
    'galleryPhotos': () => [
          for (final (i, (album, img)) in [
            ('church-family-2026', 'assets/picture1.png'),
            ('church-family-2026', 'assets/church/building.jpg'),
            ('church-family-2026', 'assets/church/worship.jpg'),
            ('kids-camp-2026', 'assets/ministriesimage.png'),
            ('kids-camp-2026', 'assets/church/worship.jpg'),
            ('moments-2026', 'assets/pray.png'),
            ('moments-2026', 'assets/church.jpg'),
            ('worship-night-2025', 'assets/live_event.jpeg'),
            ('worship-night-2025', 'assets/church/worship.jpg'),
            ('christmas-2025', 'assets/church/sanctuary.jpg'),
            ('christmas-2025', 'assets/church/building.jpg'),
          ].indexed)
            AdminDoc('photo-$i', {'albumId': album, 'url': img, 'order': i}),
        ],
    'songBooks': _seedSongBooks,
    'songs': _seedSongs,
    'albums': _seedAlbums,
    'pushStats': () => [
          for (var i = 0; i < 7; i++)
            AdminDoc(ScheduleRule.key(DateTime.now().subtract(Duration(days: i))), {'sent': 3 + i % 2, 'phones': 40 + 7 * i}),
        ],
    'church': () => [
          AdminDoc('info', {
            ...const ChurchSettings().toMap(),
            'phone': '(818) 610-9650 · (630) 854-7335',
            'email': 'info@bethelprayerhouse.org',
          }),
        ],
  });

  @override
  Future<Map<String, dynamic>> churchSettings() async => (await admin.get('church', 'info'))?.data ?? const {};

  // Comments live in the demo's admin store (videos/s{id}/comments), so Church admin ›
  // Video comments can list, hide and delete them like the live app.
  static String _commentsOf(int sermonId) => 'videos/s$sermonId/comments';
  bool _commentsSeeded = false;

  Future<void> _seedComments() async {
    if (_commentsSeeded) return;
    _commentsSeeded = true;
    await _store.put(_commentsOf(1), 'c-grace', {
      'uid': 'grace',
      'name': 'Grace',
      'text': 'This message was exactly what I needed this week. Thank you, Pastor!',
      'createdAt': _now.subtract(const Duration(days: 2)),
    });
    await _store.put(_commentsOf(1), 'c-daniel', {
      'uid': 'daniel',
      'name': 'Daniel',
      'text': 'Sharing this with my small group.',
      'createdAt': _now.subtract(const Duration(days: 1)),
    });
  }

  @override
  Future<List<SermonComment>> sermonComments(int sermonId) async {
    await _seedComments();
    final docs = await admin.list(_commentsOf(sermonId), orderBy: 'createdAt');
    return _delay([
      for (final d in docs)
        if (!d.flag('hidden'))
          SermonComment(
              id: d.id, name: d.str('name', 'Member'), text: d.str('text'), at: d.date('createdAt') ?? _now, isMine: d.str('uid') == 'me'),
    ]);
  }

  @override
  Future<void> addSermonComment(int sermonId, String text) async {
    await _seedComments();
    await _store.put(_commentsOf(sermonId), 'c${_nextId++}',
        {'uid': 'me', 'name': _current?.name ?? 'You', 'text': text, 'createdAt': DateTime.now()});
  }

  final Map<String, int> _commentReports = {};

  @override
  Future<void> reportSermonComment(int sermonId, String commentId) async {
    final n = _commentReports[commentId] = (_commentReports[commentId] ?? 0) + 1;
    await _store.put(_commentsOf(sermonId), commentId, {
      'reportCount': n,
      'needsReview': true,
      'videoTitle': 'Demo message',
      if (n >= reportsToHide) ...{'hidden': true, 'hiddenReason': 'Hidden after $n reports'},
    });
  }

  @override
  Future<void> hideSermonComment(int sermonId, SermonComment comment) => admin.save(
      _commentsOf(sermonId), comment.id, {'hidden': true, 'hiddenReason': 'Hidden by an admin', 'needsReview': false},
      summary: 'Hid a comment from ${comment.name}');

  @override
  Future<void> deleteSermonComment(int sermonId, SermonComment comment) =>
      admin.remove(_commentsOf(sermonId), comment.id, summary: 'Deleted a comment from ${comment.name}');

  @override
  Future<List<MediaItem>> shorts() => _delay(const [
        MediaItem(id: 1, title: 'A one-minute prayer for peace', image: 'assets/shortsimage.png', duration: '0:58'),
        MediaItem(id: 2, title: 'Why we pray together', image: 'assets/pray.png', duration: '0:45'),
        MediaItem(id: 3, title: 'Worship night moments', image: 'assets/live_event.jpeg', duration: '0:52'),
        MediaItem(id: 4, title: 'Verse for your week', image: 'assets/verse2.png', duration: '0:30'),
      ]);

  @override
  Future<List<MediaItem>> interviews() => _delay(const [
        MediaItem(
            id: 1,
            title: 'How Bethel began',
            info: 'Our founding members share the story of the first prayer meetings in Naperville.',
            image: 'assets/picture1.png',
            duration: '18 min'),
        MediaItem(
            id: 2,
            title: 'Raising kids in faith',
            info: 'A conversation with our children\'s ministry team.',
            image: 'assets/ministriesimage.png',
            duration: '22 min'),
      ]);

  @override
  Future<List<MediaItem>> testimonies() => _delay(const [
        MediaItem(
            id: 1,
            title: 'Healed and restored',
            info: 'A church member shares how God carried their family through illness.',
            image: 'assets/doe.png',
            duration: '9 min'),
        MediaItem(
            id: 2,
            title: 'From doubt to faith',
            info: 'A student\'s journey back to Jesus during college.',
            image: 'assets/sermon-hero.png',
            duration: '7 min'),
        MediaItem(
            id: 3,
            title: 'God provided a home',
            info: 'A new family to Naperville on finding a church home.',
            image: 'assets/picture1.png',
            duration: '6 min'),
      ]);

  @override
  Future<List<ChurchService>> services() async => _delay([
        for (final d in await admin.list('services', orderBy: 'order'))
          if (!d.flag('paused') && !(ScheduleRule.ofService(d.data)?.isOver(appNow()) ?? false) && _rule(d))
            ChurchService(
              id: int.tryParse(d.id.replaceAll(RegExp(r'\D'), '')) ?? d.id.hashCode,
              name: d.str('name'),
              description: d.str('description'),
              schedule: d.str('schedule'),
              image: d.str('image', 'assets/church.jpg'),
              icon: IconDataRef.values.firstWhere((i) => i.name == d.str('icon'), orElse: () => IconDataRef.prayer),
              joinUrl: d.str('joinUrl'),
              where: d.str('where'),
              platform: d.str('platform'),
              phone: d.str('phone'),
              pin: d.str('pin'),
              meetingId: d.str('meetingId'),
              passcode: d.str('passcode'),
              reminders: ChurchService.readReminders(d.data['reminders']),
              insteadOf: d.data['insteadOf'] is List ? [for (final x in d.data['insteadOf'] as List) '$x'] : null,
            ),
      ]);

  /// Registers the service's rule (every 2 weeks, skips, moves) for Home; always true.
  static bool _rule(AdminDoc d) {
    final rule = ScheduleRule.ofService(d.data);
    if (rule != null) scheduleRules[d.str('schedule')] = rule;
    return true;
  }

  @override
  Future<void> bookService(int serviceId, {required String name, required String phone, required String note}) =>
      _delay(null);

  static final _playlists = <VideoPlaylist>[
    const VideoPlaylist(id: 'PLsun', title: 'Sunday Services', thumbnail: 'assets/live_event.jpeg', count: 84),
    const VideoPlaylist(id: 'PLtel', title: 'Telugu Messages', thumbnail: 'assets/sermon-hero.png', count: 42),
    const VideoPlaylist(id: 'PLsp26', title: 'Special Meetings 2026', thumbnail: 'assets/church.jpg', count: 9),
    const VideoPlaylist(id: 'PLtest', title: 'Testimonies', thumbnail: 'assets/picture3.png', count: 27, kind: 'testimony'),
    const VideoPlaylist(id: 'PLkids', title: 'Kids and Youth', thumbnail: 'assets/ministriesimage.png', count: 18),
  ];

  static final _playlistVideos = <String, List<ChannelVideo>>{
    'PLsun': [
      ChannelVideo(liveRecording: true, id: 'svc1122', title: 'Sunday Worship Service', thumbnail: 'assets/live_event.jpeg', published: DateTime(2026, 11, 22, 15), duration: '2:14:05', preacher: 'Bro. Moses Polugari'),
      ChannelVideo(liveRecording: true, id: 'svc1115', title: 'Walking in the light', thumbnail: 'assets/sermon-hero.png', published: DateTime(2026, 11, 15, 15), duration: '1:58:40', preacher: 'Bro. Vinod Somepalli'),
      ChannelVideo(liveRecording: true, id: 'svc1108', title: 'Peace that guards your heart', thumbnail: 'assets/church.jpg', published: DateTime(2026, 11, 8, 15), duration: '2:02:11', preacher: 'Bro. Moses Polugari'),
      ChannelVideo(liveRecording: true, id: 'svc1101', title: 'Thanksgiving service', thumbnail: 'assets/picture3.png', published: DateTime(2026, 11, 1, 15), duration: '2:20:30'),
      ChannelVideo(liveRecording: true, id: 'svc1025', title: 'Communion Sunday', thumbnail: 'assets/ministriesimage.png', published: DateTime(2025, 10, 26, 15), duration: '2:05:10'),
    ],
    'PLtel': [
      ChannelVideo(id: 'tel1030', title: 'దేవుని ప్రేమ', thumbnail: 'assets/sermon-hero.png', published: DateTime(2026, 10, 30), duration: '48:12'),
      ChannelVideo(id: 'tel1012', title: 'విశ్వాసము', thumbnail: 'assets/church.jpg', published: DateTime(2026, 10, 12), duration: '51:03'),
    ],
    'PLsp26': [
      ChannelVideo(liveRecording: true, id: 'sp1', title: 'Special Meetings · Night 1', thumbnail: 'assets/church.jpg', published: DateTime(2026, 3, 6, 19), duration: '1:45:00'),
    ],
    'PLtest': [
      ChannelVideo(type: 'testimony', id: 'tst1', title: 'How God carried our family through 2025', thumbnail: 'assets/picture3.png', published: DateTime(2026, 9, 14), duration: '6:40'),
    ],
    'PLkids': [
      ChannelVideo(id: 'kid1', title: 'Christmas program 2025', thumbnail: 'assets/ministriesimage.png', published: DateTime(2025, 12, 21), duration: '38:20'),
    ],
  };

  @override
  Future<List<VideoPlaylist>> playlists() => _delay(_playlists);

  @override
  Future<List<ChannelVideo>> playlistVideos(String playlistId, {int limit = 50}) =>
      _delay((_playlistVideos[playlistId] ?? const <ChannelVideo>[]).take(limit).toList());

  @override
  Future<List<ChannelVideo>> liveRecordings({int limit = 60}) => _delay(_recordings().take(limit).toList());

  /// The demo's newest videos: the services, the uploads, and a new song released as a YouTube
  /// Premiere yesterday (YouTube marks a Premiere like a live stream; it must still say "New song").
  /// Church admin › Videos labels and hides are applied.
  List<ChannelVideo> _recentBase() {
    final now = appNow();
    final premiere = ChannelVideo(
      type: 'song',
      liveRecording: true,
      id: 'song-premiere',
      title: 'Nee Krupa · New Telugu worship song',
      thumbnail: 'assets/picture3.png',
      published: DateTime(now.year, now.month, now.day - 1, 18),
      duration: '5:10',
      preacher: 'Bethel Worship Team',
    );
    return [premiere, ..._recordings(), ..._uploads]..sort((a, b) => b.published.compareTo(a.published));
  }

  @override
  Future<List<ChannelVideo>> recentVideos({int limit = 12}) async {
    final labels = {for (final d in await admin.list('videos')) d.id: d};
    return _delay([
      for (final v in _recentBase().take(limit))
        if (labels[v.id]?.flag('hidden') != true)
          labels[v.id]?.str('typeOverride').isNotEmpty == true
              ? ChannelVideo(
                  id: v.id,
                  title: v.title,
                  thumbnail: v.thumbnail,
                  published: v.published,
                  duration: v.duration,
                  description: v.description,
                  preacher: v.preacher,
                  embeddable: v.embeddable,
                  type: labels[v.id]!.str('typeOverride'),
                  liveRecording: v.liveRecording,
                )
              : v,
    ]);
  }

  List<ChannelVideo> _recordings() {
    // The most recent Sunday service that has finished (3:02 PM, 2 h 10 min), by the demo clock.
    final now = appNow();
    var sunday = DateTime(now.year, now.month, now.day - (now.weekday % 7), 15, 2);
    if (sunday.add(const Duration(hours: 2, minutes: 10)).isAfter(now)) sunday = sunday.subtract(const Duration(days: 7));
    final latest = ChannelVideo(
      liveRecording: true,
      id: 'svc-latest',
      title: 'Sunday Worship Service',
      thumbnail: 'assets/church/worship.jpg',
      published: sunday,
      duration: '2:10:00',
      preacher: 'Bro. Moses Polugari',
    );
    final all = {
      latest.id: latest,
      for (final l in _playlistVideos.values)
        for (final v in l)
          if (v.liveRecording && v.published.isBefore(sunday)) v.id: v,
    }.values.toList()
      ..sort((a, b) => b.published.compareTo(a.published));
    return all;
  }

  static final _uploads = <ChannelVideo>[
    ChannelVideo(type: 'song', id: 'song01', title: 'Yesu Raja · Bethel Worship', thumbnail: 'assets/picture3.png', published: DateTime(2026, 11, 18), duration: '5:42'),
    ChannelVideo(type: 'testimony', id: 'tst2', title: 'Testimony · Sis. Grace, healed after surgery', thumbnail: 'assets/pray.png', published: DateTime(2026, 11, 10), duration: '8:15'),
    ChannelVideo(type: 'song', id: 'song02', title: 'నీ ప్రేమ · Telugu worship song', thumbnail: 'assets/church.jpg', published: DateTime(2026, 10, 28), duration: '4:58'),
    ChannelVideo(type: 'sermon', id: 'tel1030', title: 'దేవుని ప్రేమ', thumbnail: 'assets/sermon-hero.png', published: DateTime(2026, 10, 30), duration: '48:12'),
    ChannelVideo(type: 'testimony', id: 'tst1', title: 'How God carried our family through 2025', thumbnail: 'assets/picture3.png', published: DateTime(2026, 9, 14), duration: '6:40'),
    ChannelVideo(type: 'song', id: 'song03', title: 'Christmas carol · Youth choir', thumbnail: 'assets/ministriesimage.png', published: DateTime(2025, 12, 22), duration: '3:30'),
    ChannelVideo(type: 'short', id: 'sh01', title: 'One verse for your week', thumbnail: 'assets/videoimage.png', published: DateTime(2026, 11, 20), duration: '0:45'),
  ];

  @override
  Future<List<ChannelVideo>> uploads({int limit = 120}) =>
      _delay(([..._uploads]..sort((a, b) => b.published.compareTo(a.published))).take(limit).toList());

  @override
  Future<ChannelVideo?> latestService() => _delay(_playlistVideos['PLsun']!.first);

  @override
  Future<List<Sermon>> sermons() => _delay([
        Sermon(
          id: 1,
          title: 'Not Ashamed of the Gospel',
          preacher: 'Senior Pastor',
          date: _lastSunday,
          image: 'assets/videoimage.png',
          series: 'Romans: The Power of God',
          duration: '48 min',
          description: 'A walk through Romans 1:16-17 on the power of the gospel to change every life it touches, '
              'and what it means to live unashamed in Naperville and beyond.',
          videoUrl: AppConfig.youtubeChannelUrl,
        ),
        Sermon(
          id: 2,
          title: 'Peace That Guards Your Heart',
          preacher: 'Associate Pastor',
          date: _lastSunday.subtract(const Duration(days: 7)),
          image: 'assets/pray.png',
          series: 'Philippians',
          duration: '41 min',
          description: 'Philippians 4:6-7. Trading anxiety for prayer and thanksgiving.',
        ),
        Sermon(
          id: 3,
          title: 'The Good Shepherd',
          preacher: 'Guest Speaker',
          date: _lastSunday.subtract(const Duration(days: 14)),
          image: 'assets/church.jpg',
          series: 'Psalms for Every Season',
          duration: '52 min',
          description: 'Psalm 23 and the God who leads, restores and stays with us in every valley.',
        ),
        Sermon(
          id: 4,
          title: 'Faith That Lifts Its Hands',
          preacher: 'Worship Pastor',
          date: _lastSunday.subtract(const Duration(days: 21)),
          image: 'assets/shortsimage.png',
          series: 'Psalms for Every Season',
          duration: '37 min',
          description: 'Worship as a response to who God is, not only to what He has done.',
        ),
      ]);

  @override
  Future<List<ChurchEvent>> events({bool drafts = false}) async {
    // Deleted in Church admin and not put back from Recently deleted.
    final gone = {for (final id in _deletedEvents) if (await admin.get('events', id) == null) id};
    // Regular meetings from the church website, on their next dates.
    final nextFriday = _day(((5 - _now.weekday) % 7) == 0 ? 7 : (5 - _now.weekday) % 7);
    var firstFriday = DateTime(_now.year, _now.month, 1);
    while (firstFriday.weekday != DateTime.friday) {
      firstFriday = firstFriday.add(const Duration(days: 1));
    }
    if (firstFriday.isBefore(_day(0))) {
      firstFriday = DateTime(_now.year, _now.month + 1, 1);
      while (firstFriday.weekday != DateTime.friday) {
        firstFriday = firstFriday.add(const Duration(days: 1));
      }
    }
    return _delay(<ChurchEvent>[
      ChurchEvent(
        id: 1,
        title: 'Sunday Worship Service',
        date: _nextSunday,
        time: '3:00 PM',
        venue: AppConfig.churchName,
        description: 'Worship, a message from the Word, Sunday School for children, and a fellowship dinner together. '
            'Bring your family and friends. All are welcome!',
        image: 'assets/church/worship.jpg',
        speakers: const ['Bro. Moses Polugari', 'Bro. Vinod Somepalli'],
        category: 'Worship',
      ),
      ChurchEvent(
        id: 2,
        title: 'Church Prayer Meeting',
        date: nextFriday,
        time: '7:30 PM',
        venue: AppConfig.churchName,
        description: 'Corporate prayer and intercession for church and community needs.',
        image: 'assets/pray.png',
        category: 'Prayer',
      ),
      ChurchEvent(
        id: 4,
        title: 'All Night Prayer',
        date: firstFriday,
        time: '10:00 PM',
        venue: AppConfig.churchName,
        description: 'Extended time in God\'s presence: corporate intercession and worship, fellowship and renewal.',
        image: 'assets/church/building.jpg',
        category: 'Prayer',
      ),
      // Special Meetings 2026: a multi-day event with a banner on Home, sessions and its song book.
      ChurchEvent(
        id: 20,
        docId: 'special-meetings-2026',
        title: 'Special Meetings 2026',
        date: DateTime(2026, 12, 5),
        endDate: DateTime(2026, 12, 8),
        time: '7:00 PM',
        venue: AppConfig.churchName,
        description: 'Four sessions of worship and the Word. Everyone is welcome.',
        image: 'assets/events/special_meetings_2026.jpg',
        banner: 'assets/events/special_meetings_2026.jpg',
        showFrom: DateTime(2026, 11, 21),
        speakers: const ['Bro. David Aravindam'],
        speakerTitle: 'Man of God',
        theme: 'One thing I have desired of the Lord',
        category: 'Special',
        albumId: 'special-meetings-2026',
        sessions: [for (var n = 1; n <= 4; n++) EventSession(title: 'Session $n', start: DateTime(2026, 12, 4 + n, 19))],
      ),
      // Sample only (not real data): something for "Coming up" after this week.
      ChurchEvent(
        id: 30,
        title: 'Christmas Service',
        date: DateTime(_now.year, 12, 25).isBefore(_day(0)) ? DateTime(_now.year + 1, 12, 25) : DateTime(_now.year, 12, 25),
        time: '6:00 PM',
        venue: AppConfig.churchName,
        description: 'Carols, the Christmas story and a meal together. Bring your family and friends.',
        image: 'assets/church/building.jpg',
        category: 'Special',
        rsvp: true,
        rsvpComing: 82,
        rsvpMaybe: 11,
      ),
      ..._addedEvents,
    ]
        // Demo admin changes: edited built-in events are replaced, deleted ones leave,
        // and banners taken off Home stay off.
        .where((e) => e.docId.isEmpty || !gone.contains(e.docId))
        .where((e) => e.id >= 900 || e.docId.isEmpty || !_addedEvents.any((a) => a.docId == e.docId))
        .map((e) => _hiddenBanners.contains(e.docId) && e.docId.isNotEmpty ? e.withBannerHidden(true) : e)
        .where((e) => drafts || !e.draft)
        .toList()
      ..sort((a, b) => a.date.compareTo(b.date)));
  }

  @override

  /// Demo: live only during the Sunday service (3:00–5:30 PM), like the real
  /// YouTube check. Otherwise nothing is streaming and the app shows the next service.
  Future<List<LiveStream>> liveStreams() {
    final now = appNow();
    final start = DateTime(now.year, now.month, now.day, AppConfig.sundayServiceHour, AppConfig.sundayServiceMinute);
    final duringService = now.weekday == DateTime.sunday &&
        !now.isBefore(start) &&
        now.isBefore(start.add(const Duration(hours: 2, minutes: 30)));
    if (!duringService && !LaunchOptions.forceLive) return _delay(const <LiveStream>[]);
    return _delay([
      LiveStream(
        id: 1,
        title: 'Sunday Worship Service – Live',
        description: '87 watching now',
        image: 'assets/church/worship.jpg',
        youtubeUrl: '${AppConfig.youtubeChannelUrl}/live',
        isLive: true,
      ),
    ]);
  }

  @override
  Future<List<Ministry>> ministries() async => _delay([
        for (final d in await admin.list('ministries', orderBy: 'order'))
          Ministry(id: d.id.hashCode & 0x7fffffff, name: d.str('name'), info: d.str('info'), image: d.str('image', 'assets/ministriesimage.png'), meets: d.str('meets')),
      ]);

  @override
  Future<List<Elder>> elders() async => _delay([
        for (final d in await admin.list('elders', orderBy: 'order'))
          Elder(
            id: d.id.hashCode & 0x7fffffff,
            name: d.str('name'),
            role: d.str('role', 'Elder'),
            bio: d.str('bio'),
            image: d.str('image', 'assets/church/logo.png'),
            phone: d.str('phone'),
          ),
      ]);

  @override
  Future<List<GalleryAlbum>> galleryAlbums() async {
    final docs = await admin.list('galleryAlbums', orderBy: 'date', descending: true);
    return _delay([
      for (final d in docs)
        if (!d.flag('hidden'))
          GalleryAlbum(
            id: d.id,
            title: d.str('title'),
            date: d.date('date') ?? DateTime.now(),
            cover: d.str('cover'),
            eventId: d.str('eventId'),
            photoCount: d.integer('photoCount'),
            auto: d.flag('auto'),
          ),
    ]);
  }

  @override
  Future<List<GalleryPhoto>> galleryPhotos(String albumId) async => _delay([
        for (final d in await admin.list('galleryPhotos', where: {'albumId': albumId}, orderBy: 'order'))
          GalleryPhoto(id: d.id, url: d.str('url'), thumb: d.str('thumb'), caption: d.str('caption')),
      ]);

  @override
  Future<List<Album>> albums() async => _delay([
        Album(
            id: 10,
            title: 'Songs of Zion',
            image: 'assets/church.jpg',
            artist: 'Telugu song book',
            language: 'Telugu',
            songCount: (await _zionSongs()).length,
            isSongBook: true),
        if ((await _bundledBook(_bethelEnglish)).isNotEmpty)
          Album(
              id: _bethelEnglish,
              title: 'Bethel English Songs',
              image: 'assets/church/worship.jpg',
              artist: 'English worship songs',
              language: 'English',
              songCount: (await _bundledBook(_bethelEnglish)).length,
              isSongBook: true),
        ...await _adminAlbums(),
      ]);

  static const _zion = 10;
  static const _bethelEnglish = 12;

  static const _songs = <Song>[
    // Songs of Zion: titles from the original app. Lyrics come from the song database (API).
    Song(
      id: 101,
      number: 1,
      title: 'Aadhaaram Naaku Aadhaaram',
      altTitle: 'ఆధారం నాకు ఆధారం',
      artist: 'Bethel Worship',
      lyricist: 'Bonigala Babu Rao',
      image: 'assets/church.jpg',
      albumId: _zion,
      albumTitle: 'Songs of Zion',
    ),
    Song(
      id: 102,
      number: 2,
      title: 'Aagi Mandimchu',
      artist: 'Manoju Varma, Karthik',
      lyricist: 'Manoju Varma',
      image: 'assets/godsplan.png',
      albumId: _zion,
      albumTitle: 'Songs of Zion',
    ),
  ];

  /// Song books bundled as JSON in assets/songs/ (git-ignored; see its README).
  /// Without the file, Songs of Zion falls back to the two sample titles above
  /// and other books are hidden.
  final Map<int, List<Song>> _bookCache = {};

  static const _bundledBooks = {
    _zion: ('assets/songs/songs_of_zion.json', 'Songs of Zion', 100000),
    _bethelEnglish: ('assets/songs/bethel_english.json', 'Bethel English Songs', 200000),
  };

  /// Set once an admin changes something: from then on members read the books from the demo's
  /// admin store (seeded from the bundled files), so added, edited and deleted songs show.
  bool _adminSongs = false;

  void _onAdminChange() {
    _adminSongs = true;
    _bookCache.clear();
    _recountBooks().ignore();
  }

  /// Keeps each book's song count right in Church admin (the live server does this).
  Future<void> _recountBooks() async {
    // Every book, so books an admin adds (and songs copied into them) are counted too.
    for (final b in await admin.list('songBooks')) {
      final n = (await admin.list('songs', where: {'bookId': b.id}, limit: 5000)).length;
      if (b.integer('songCount') != n) await (admin as MemoryAdminStore).put('songBooks', b.id, {'songCount': n});
    }
  }

  Future<List<Song>> _bundledBook(int bookId) async {
    final cached = _bookCache[bookId];
    if (cached != null) return cached;
    final (_, title, idBase) = _bundledBooks[bookId]!;
    if (_adminSongs) {
      final docs = await admin.list('songs', where: {'bookId': _bookDocIds[bookId]}, orderBy: 'number', limit: 5000);
      return _bookCache[bookId] = [
        for (final d in docs)
          Song(
            id: idBase + d.integer('number'),
            number: d.integer('number'),
            title: d.str('title'),
            altTitle: d.str('altTitle'),
            reference: d.str('reference'),
            artist: '',
            lyricist: d.str('lyricist'),
            image: 'assets/church/worship.jpg',
            albumId: bookId,
            albumTitle: title,
            lyrics: {for (final e in (d.data['lyrics'] is Map ? d.data['lyrics'] as Map : const {}).entries) '${e.key}': '${e.value}'},
          ),
      ];
    }
    return _bookCache[bookId] = await _fileBook(bookId);
  }

  final Map<int, List<Song>> _fileCache = {};

  /// A book exactly as bundled in assets/songs/ (what the demo's admin store is seeded from).
  Future<List<Song>> _fileBook(int bookId) async {
    final cached = _fileCache[bookId];
    if (cached != null) return cached;
    final (file, title, idBase) = _bundledBooks[bookId]!;
    List<Song> songs;
    try {
      final raw = jsonDecode(utf8.decode((await rootBundle.load(file)).buffer.asUint8List())) as List;
      const images = [
        'assets/church/worship.jpg',
        'assets/picture3.png',
        'assets/pray.png',
        'assets/doe.png',
        'assets/sermon-hero.png'
      ];
      songs = [
        for (final m in raw.cast<Map<String, dynamic>>())
          Song(
            id: idBase + (m['n'] as int),
            number: m['n'] as int,
            title: m['t'] as String,
            altTitle: (m['tt'] as String?) ?? '',
            reference: (m['r'] as String?) ?? '',
            artist: '',
            lyricist: (m['a'] as String?) ?? '',
            image: images[(m['n'] as int) % images.length],
            albumId: bookId,
            albumTitle: title,
            lyrics: {
              if ((m['te'] as String?)?.isNotEmpty ?? false) 'Telugu': m['te'] as String,
              if ((m['en'] as String?)?.isNotEmpty ?? false) 'English': m['en'] as String,
            },
          ),
      ];
    } catch (err, st) {
      logQuietly('mock_repository:901', err, st);
      songs = _songs.where((s) => s.albumId == bookId).toList();
    }
    return _fileCache[bookId] = songs;
  }

  Future<List<Song>> _zionSongs() => _bundledBook(_zion);

  @override
  Future<Map<String, List<Map<String, dynamic>>>> songTopics() async => const {};

  @override
  Future<List<Song>> trendingSongs() async {
    final zion = await _zionSongs();
    final english = await _bundledBook(_bethelEnglish);
    Song? pick(List<Song> book, int n) => book.where((s) => s.number == n).firstOrNull;
    return _delay([
      ...[pick(zion, 1), pick(english, 1), pick(zion, 500), pick(english, 30), pick(zion, 2), pick(english, 60)]
          .whereType<Song>(),
    ]);
  }

  // ---------------------------------------------------------------- demo albums
  // Albums live in the demo's admin store, so ones an admin adds or changes in Church admin
  // show in the Songs tab straight away (until the app restarts).

  static const _bookDocIds = {_zion: 'songs-of-zion', _bethelEnglish: 'bethel-english'};
  final Map<int, String> _albumDocIds = {};

  Future<List<Album>> _adminAlbums() async {
    final out = <Album>[];
    for (final d in await admin.list('albums')) {
      if (d.flag('hidden')) continue;
      final id = d.id.hashCode & 0x7fffffff;
      _albumDocIds[id] = d.id;
      final start = d.date('startDate'), end = d.date('endDate') ?? start;
      out.add(Album(
        id: id,
        docId: d.id,
        title: d.str('title'),
        image: d.str('image'),
        artist: d.str('subtitle'),
        songCount: d.strings('songIds').length,
        isNew: d.data['isNew'] as bool? ?? (end != null && appNow().isBefore(end.add(const Duration(days: 7)))),
        dates: start == null ? '' : _range(start, end ?? start),
        addedOn: d.date('addedOn'),
      ));
    }
    return out;
  }

  static const _monthNames = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static String _range(DateTime a, DateTime b) {
    final m1 = _monthNames[a.month - 1], m2 = _monthNames[b.month - 1];
    if (a.year == b.year && a.month == b.month) return a.day == b.day ? '$m1 ${a.day}, ${a.year}' : '$m1 ${a.day}–${b.day}, ${a.year}';
    if (a.year == b.year) return '$m1 ${a.day} – $m2 ${b.day}, ${a.year}';
    return '$m1 ${a.day}, ${a.year} – $m2 ${b.day}, ${b.year}';
  }

  /// An album's songs in order: book songs keep their usual ids (so Saved songs match);
  /// songs that live only in the album come from the admin store.
  Future<List<Song>> _albumSongs(String albumDocId) async {
    final ids = (await admin.get('albums', albumDocId))?.strings('songIds') ?? const [];
    final out = <Song>[];
    for (final id in ids) {
      Song? song;
      for (final e in _bookDocIds.entries) {
        final prefix = '${e.value}-';
        if (id.startsWith(prefix)) {
          final n = int.tryParse(id.substring(prefix.length));
          song = (await _bundledBook(e.key)).where((s) => s.number == n).firstOrNull;
        }
      }
      if (song == null) {
        final d = await admin.get('songs', id);
        if (d != null) {
          song = Song(
            id: id.hashCode & 0x7fffffff,
            number: d.integer('number'),
            title: d.str('title'),
            altTitle: d.str('altTitle'),
            artist: '',
            lyricist: d.str('lyricist'),
            reference: d.str('reference'),
            image: 'assets/church.jpg',
            lyrics: {
              for (final e in (d.data['lyrics'] is Map ? d.data['lyrics'] as Map : const {}).entries) '${e.key}': '${e.value}',
            },
          );
        }
      }
      if (song != null) out.add(song);
    }
    return out;
  }

  /// The demo's song books as admin documents (Church admin › Song books).
  Future<List<AdminDoc>> _seedSongBooks() async => [
        for (final (i, e) in _bookDocIds.entries.indexed)
          AdminDoc(e.value, {
            'title': _bundledBooks[e.key]!.$2,
            'language': e.key == _zion ? 'Telugu' : 'English',
            'order': i,
            'songCount': (await _fileBook(e.key)).length,
          }),
      ];

  Future<List<AdminDoc>> _seedSongs() async => [
        for (final e in _bookDocIds.entries)
          for (final s in await _fileBook(e.key))
            AdminDoc('${e.value}-${s.number}', {
              'bookId': e.value,
              'number': s.number,
              'title': s.title,
              'altTitle': s.altTitle,
              'lyricist': s.lyricist,
              'reference': s.reference,
              'lyrics': s.lyrics,
            }),
      ];

  static List<AdminDoc> _seedAlbums() => [
        AdminDoc('special-meetings-2026', {
          'title': 'Special Meetings 2026',
          'subtitle': 'Bethel Prayer House',
          'image': '',
          'startDate': DateTime(2026, 12, 5),
          'endDate': DateTime(2026, 12, 8),
          'addedOn': DateTime(2026, 11, 20),
          'isNew': true,
          'songIds': ['songs-of-zion-1', 'songs-of-zion-2', 'bethel-english-1', 'bethel-english-2', 'bethel-english-3'],
        }),
        AdminDoc('sunday-praise', {
          'title': 'Sunday Praise',
          'subtitle': 'Bethel Worship',
          'image': 'assets/live_event.jpeg',
          'addedOn': DateTime(2026, 6, 1),
          'isNew': false,
          'songIds': [for (var n = 1; n <= 5; n++) 'bethel-english-$n'],
        }),
        AdminDoc('kids-worship', {
          'title': 'Kids Worship',
          'subtitle': 'Children’s Ministry',
          'image': 'assets/ministriesimage.png',
          'addedOn': DateTime(2026, 3, 1),
          'isNew': false,
          'songIds': [for (var n = 6; n <= 10; n++) 'bethel-english-$n'],
        }),
      ];

  @override
  Future<List<Song>> songsForAlbum(int albumId) async {
    if (_bundledBooks.containsKey(albumId)) return _delay(await _bundledBook(albumId));
    final albumDoc = _albumDocIds[albumId];
    if (albumDoc != null) return _delay(await _albumSongs(albumDoc));
    final list = _songs.where((s) => s.albumId == albumId).toList();
    // Albums that aren't song books reuse a few Bethel English songs in the demo.
    return _delay(list.isEmpty ? (await _bundledBook(_bethelEnglish)).take(5).toList() : list);
  }

  @override
  Future<Song> songDetail(Song song) async => _delay([
        ..._songs,
        ...await _zionSongs(),
        ...await _bundledBook(_bethelEnglish)
      ].firstWhere((s) => s.id == song.id, orElse: () => song));

  @override
  Future<List<Book>> books() async => _delay([
        for (final d in await admin.list('books', orderBy: 'order'))
          Book(id: d.id.hashCode & 0x7fffffff, title: d.str('title'), author: d.str('author'), image: d.str('image', 'assets/bookimage3.png'), description: d.str('description')),
      ]);

  static const _demoBooks = [
        Book(
            id: 1,
            title: 'Uncle John',
            author: 'G. J. Whyte-Melville',
            image: 'assets/bookimage3.png',
            description: 'A classic novel from 1898, available to read in the app.'),
        Book(
            id: 2,
            title: 'A Walk with John',
            author: 'F. E. Henderson',
            image: 'assets/bookimage2.png',
            description: 'A biography from the church library.'),
      ];

  @override
  Future<List<GalleryPicture>> pictures() => _delay(const [
        GalleryPicture(id: 1, image: 'assets/picture1.png', caption: 'Church family Sunday'),
        GalleryPicture(id: 2, image: 'assets/master4.png', caption: 'Anniversary celebration'),
        GalleryPicture(id: 3, image: 'assets/ministriesimage.png', caption: 'Kids camp'),
        GalleryPicture(id: 4, image: 'assets/live_event.jpeg', caption: 'Night of worship'),
        GalleryPicture(id: 5, image: 'assets/church.jpg', caption: 'Sanctuary'),
        GalleryPicture(id: 6, image: 'assets/pray.png', caption: 'Prayer meeting'),
      ]);

  // Demo trivia: the real questions come from the church's server.
  static const _demoQuiz = [
    ('Which judge of Israel was left-handed?', ['Gideon', 'Ehud', 'Jephthah', 'Othniel'], 1, 'Judges 3:15'),
    ('How old was Methuselah when he died?', ['930 years', '950 years', '969 years', '912 years'], 2, 'Genesis 5:27'),
    ('What was the name of the servant whose ear Peter cut off?', ['Malchus', 'Rhoda', 'Annas', 'Alexander'], 0, 'John 18:10'),
    ('How many years did Solomon spend building the temple?', ['Seven', 'Thirteen', 'Twenty', 'Forty'], 0, '1 Kings 6:38'),
    ('Which young man fell from a window while Paul preached?', ['Tychicus', 'Trophimus', 'Eutychus', 'Erastus'], 2, 'Acts 20:9'),
    ('Who killed Sisera with a tent nail?', ['Deborah', 'Jael', 'Rahab', 'Abigail'], 1, 'Judges 4:21'),
    ('Which disciple was also called Didymus?', ['Thomas', 'Bartholomew', 'Thaddaeus', 'James'], 0, 'John 11:16'),
    ('How many times did Naaman dip himself in the Jordan?', ['Three', 'Five', 'Seven', 'Twelve'], 2, '2 Kings 5:14'),
  ];
  static const _demoTrueFalse = [
    ('Ruth was one of the women of Moab.', 0, 'Ruth 1:4'),
    ('Shamgar slew six hundred Philistines with a jawbone.', 1, 'Judges 3:31'),
    ('Enoch walked with God after he begat Methuselah.', 0, 'Genesis 5:22'),
  ];
  static const _demoPickAll = [
    ('Which of these were sons of Leah?', ['Reuben', 'Joseph', 'Levi', 'Benjamin', 'Judah'], 0x15, 'Genesis 35:23'),
    ('Which of these were sons of Noah?', ['Shem', 'Enoch', 'Ham', 'Japheth'], 0xD, 'Genesis 6:10'),
  ];

  /// The demo's five for a day: one-answer questions with one true-or-false (2nd) and one
  /// pick-all (4th), so the first is always a one-answer question.
  List<(QuizType, String, List<String>, int, String)> _todaysPicks(DateTime now) {
    final day = now.difference(DateTime(2024)).inDays;
    final one = [for (var i = 0; i < 3; i++) _demoQuiz[(day * 3 + i) % _demoQuiz.length]];
    final tf = _demoTrueFalse[day % _demoTrueFalse.length];
    final pick = _demoPickAll[day % _demoPickAll.length];
    return [
      (QuizType.one, one[0].$1, one[0].$2, one[0].$3, one[0].$4),
      (QuizType.trueFalse, tf.$1, const ['True', 'False'], tf.$2, tf.$3),
      (QuizType.one, one[1].$1, one[1].$2, one[1].$3, one[1].$4),
      (QuizType.pickAll, pick.$1, pick.$2, pick.$3, pick.$4),
      (QuizType.one, one[2].$1, one[2].$2, one[2].$3, one[2].$4),
    ];
  }

  final Map<String, Map<int, QuizAnswer>> _quizAnswers = {};
  int _myPoints = 0;

  String _dateKey(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  Future<DailyQuiz?> dailyQuiz() {
    final now = appNow();
    final picks = _todaysPicks(now);
    return _delay(DailyQuiz(
      date: _dateKey(now),
      week: 'demo',
      items: [
        for (var i = 0; i < picks.length; i++) QuizItem(id: 'demo$i', question: picks[i].$2, choices: picks[i].$3, type: picks[i].$1),
      ],
      answers: Map.of(_quizAnswers[_dateKey(now)] ?? const {}),
      players: 38,
    ));
  }

  /// Reports sent in the demo, as "date#index: reason".
  final List<String> reports = [];

  @override
  Future<void> reportQuestion(DailyQuiz quiz, int index, String reason) {
    reports.add('${quiz.date}#$index: $reason');
    return _delay(null);
  }

  @override
  Future<QuizAnswer> answerQuiz(DailyQuiz quiz, int index, int choice) {
    final q = _todaysPicks(appNow())[index];
    final correct = choice == q.$4;
    final done = (_quizAnswers[quiz.date]?.length ?? 0) + 1;
    final pts = (correct ? 10 : 0) + (done >= quiz.total ? 4 : 0);
    final a = QuizAnswer(choice: choice, correct: correct, answer: q.$4, ref: q.$5, points: pts, rightPercent: 30 + (index * 13) % 50);
    (_quizAnswers[quiz.date] ??= {})[index] = a;
    _myPoints += pts;
    // Checked right here on the phone: the result shows at once, like the real call at its best.
    return Future.value(a);
  }

  @override
  Future<Champion?> champion() async =>
      // The monthly boards start with 2.1: the first champion is December 2026's, on Jan 1.
      appNow().day <= 2 && !appNow().isBefore(DateTime(2027))
          ? Champion(
              month: 'last',
              monthName: const ['December', 'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November'][appNow().month - 1],
              name: 'Anil Kumar',
              points: 455,
              days: 29)
          : null;

  @override
  Future<Leaderboard> leaderboard({int limit = 10, bool lastWeek = false, BoardPeriod period = BoardPeriod.week}) {
    if (period != BoardPeriod.week) {
      final x = period == BoardPeriod.month ? 1 : 6;
      final others = [
        LeaderboardEntry(uid: 'b', name: 'Anil Kumar', points: 455 * x, correct: 41 * x, streak: 9, days: 29 * x),
        LeaderboardEntry(uid: 'a', name: 'Esther Paul', points: 412 * x, correct: 38 * x, streak: 6, days: 27 * x),
        LeaderboardEntry(uid: 'c', name: 'Grace Polugari', points: 398 * x, correct: 36 * x, streak: 7, days: 26 * x),
        LeaderboardEntry(uid: 'd', name: 'Daniel Raju', points: 371 * x, correct: 33 * x, streak: 4, days: 25 * x),
        LeaderboardEntry(uid: 'e', name: 'Mary Joseph', points: 340 * x, correct: 31 * x, streak: 3, days: 22 * x),
      ];
      final me = _current == null ? null : LeaderboardEntry(uid: 'me', name: _current!.name, points: 352 * x + _myPoints, correct: 32 * x, streak: 3, days: 24 * x);
      final all = [...others, if (me != null) me]..sort((a, b) => b.points.compareTo(a.points));
      return _delay(Leaderboard(week: period.name, top: all.take(limit).toList(), me: me, myRank: me == null ? null : all.indexOf(me) + 1));
    }
    final others = lastWeek
        ? [
            const LeaderboardEntry(uid: 'a', name: 'Grace Polugari', points: 212, correct: 19, streak: 7),
            const LeaderboardEntry(uid: 'b', name: 'Samuel Somepalli', points: 180, correct: 16, streak: 6),
            const LeaderboardEntry(uid: 'c', name: 'Ruth Kumar', points: 154, correct: 14, streak: 5),
            const LeaderboardEntry(uid: 'd', name: 'Daniel Raju', points: 120, correct: 11, streak: 3),
          ]
        : [
            const LeaderboardEntry(uid: 'a', name: 'Grace Polugari', points: 72, correct: 6, streak: 6),
            const LeaderboardEntry(uid: 'b', name: 'Samuel Somepalli', points: 58, correct: 5, streak: 4),
            const LeaderboardEntry(uid: 'c', name: 'Ruth Kumar', points: 44, correct: 4, streak: 2),
            const LeaderboardEntry(uid: 'd', name: 'Daniel Raju', points: 30, correct: 3, streak: 1),
            const LeaderboardEntry(uid: 'e', name: 'Esther Paul', points: 20, correct: 2, streak: 1),
          ];
    final me = _current == null
        ? null
        : LeaderboardEntry(uid: 'me', name: _current!.name, points: (lastWeek ? 96 : 38) + (lastWeek ? 0 : _myPoints), correct: 3, streak: 3);
    final all = [...others, if (me != null) me]..sort((a, b) => b.points.compareTo(a.points));
    return _delay(Leaderboard(week: 'demo', top: all.take(limit).toList(), me: me, myRank: me == null ? null : all.indexOf(me) + 1));
  }

  @override
  Future<List<PrayerRequest>> prayerWall() async {
    final docs = await admin.list('prayerRequests');
    final out = [
      for (final d in docs)
        if (d.flag('public') || d.str('uid') == 'me')
          PrayerRequest(
            id: int.tryParse(d.id.substring(1)) ?? d.id.hashCode,
            name: d.str('name', 'Anonymous'),
            request: d.str('request'),
            category: d.str('category', 'Other'),
            createdAt: d.date('createdAt') ?? DateTime.now(),
            prayedCount: d.integer('prayedCount'),
            isMine: d.str('uid') == 'me',
            held: d.flag('held') && !d.flag('public'),
            answered: d.flag('answered'),
            answeredAt: d.date('answeredAt'),
            answerNote: d.str('answerNote'),
          ),
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return _delay(out);
  }

  MemoryAdminStore get _store => admin as MemoryAdminStore;

  String _eventKey(ChurchEvent e) => e.docId.isNotEmpty ? e.docId : 'e${e.id}';

  @override
  Future<Rsvp?> myRsvp(ChurchEvent event) async {
    final d = await admin.get('events/${_eventKey(event)}/rsvps', 'me');
    if (d == null) return null;
    return _delay(Rsvp(answer: d.str('answer'), people: d.integer('people', 1)));
  }

  @override
  Future<void> saveRsvp(ChurchEvent event, Rsvp rsvp) async {
    await _store.put('events/${_eventKey(event)}/rsvps', 'me', {
      'answer': rsvp.answer,
      'people': rsvp.answer == 'no' ? 0 : rsvp.people,
      'name': _current?.name ?? 'You',
      'at': appNow(),
    });
  }

  @override
  Future<Poll?> openPoll() async {
    final now = appNow();
    final open = (await admin.list('polls')).where((d) => d.date('closesAt')?.isAfter(now) == true).toList()
      ..sort((a, b) => (b.date('createdAt') ?? now).compareTo(a.date('createdAt') ?? now));
    if (open.isEmpty) return null;
    return _delay(mockPoll(open.first, _pollVotes[open.first.id]));
  }

  final Map<String, int> _pollVotes = {};

  @override
  Future<void> votePoll(String pollId, int choice) async {
    final d = await admin.get('polls', pollId);
    if (d == null || d.date('closesAt')?.isAfter(appNow()) != true) throw StateError('This poll has closed');
    final p = mockPoll(d, _pollVotes[pollId]).answered(choice);
    _pollVotes[pollId] = choice;
    await _store.put('polls', pollId, {'counts': p.counts});
  }

  @override
  Future<Setlist?> todaysSongs() async {
    final now = appNow();
    for (final d in await admin.list('setlists')) {
      if (!d.flag('published')) continue;
      final s = Setlist(
        id: d.id,
        title: d.str('title', 'Sunday worship'),
        date: d.date('date') ?? now,
        showFrom: d.date('showFrom') ?? now,
        showUntil: d.date('showUntil') ?? now,
        songs: (d.data['songs'] as List? ?? const []).map(SetlistSong.fromMap).whereType<SetlistSong>().toList(),
      );
      if (s.showing(now)) return _delay(s);
    }
    return null;
  }

  @override
  Future<PrayerRequest> submitPrayer({
    required String name,
    required String email,
    required String phone,
    required String request,
    required String category,
    required bool shareOnWall,
  }) {
    if (!shareOnWall) {
      // "Private: only the elders" (or the admins while there are none), never on the wall.
      final p = PrayerRequest(id: _nextId++, name: name.trim().isEmpty ? 'Anonymous' : name.trim(), request: request.trim(), category: category, createdAt: DateTime.now(), isMine: true);
      _store.put('privatePrayers', 'pp${p.id}', {
        'uid': 'me',
        'name': p.name,
        'request': p.request,
        'category': category,
        if (phone.trim().isNotEmpty) 'phone': phone.trim(),
        'audience': _store.elderNames().isEmpty ? 'admins' : 'elders',
        'createdAt': p.createdAt,
      });
      return _delay(p);
    }
    final reason = ChurchSettings.current.prayerApproval ? 'Waiting for approval' : prayerHoldReason(request);
    final p = PrayerRequest(
      id: _nextId++,
      name: shareOnWall && name.trim().isNotEmpty ? name.trim().split(RegExp(r'\s+')).first : 'Anonymous',
      request: request.trim(),
      category: category,
      createdAt: DateTime.now(),
      isMine: true,
      held: reason != null,
    );
    _store.put('prayerRequests', 'p${p.id}', {
      'uid': 'me',
      'name': p.name,
      'request': p.request,
      'category': p.category,
      'createdAt': p.createdAt,
      'prayedCount': 0,
      'public': shareOnWall && reason == null,
      if (reason != null) ...{'held': true, 'heldReason': reason, 'needsReview': true},
    });
    return _delay(p);
  }

  @override
  Future<List<String>> prayerElders() async => _delay(_store.elderNames());

  @override
  Future<bool> isElder() async => AppConfig.demoAdmin && _store.isElder('me');

  /// The same as the rules: elders read requests for the elders and for the admins; other
  /// admins only those sent when there were no elders.
  @override
  Future<List<PrivatePrayer>> privatePrayers() async {
    final elder = await isElder();
    final canAdmin = await isAdmin();
    final out = [
      for (final d in await admin.list('privatePrayers'))
        if ((elder && d.str('audience') == 'elders') || (canAdmin && d.str('audience') == 'admins'))
          PrivatePrayer(
            id: d.id,
            name: d.str('name', 'Anonymous'),
            request: d.str('request'),
            category: d.str('category', 'Other'),
            createdAt: d.date('createdAt') ?? DateTime.now(),
            phone: d.str('phone'),
            audience: d.str('audience') == 'admins' ? PrivateAudience.admins : PrivateAudience.elders,
            prayedByMe: d.strings('prayedBy').contains('me'),
            prayedCount: d.strings('prayedBy').length,
          ),
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return _delay(out);
  }

  @override
  Future<void> setPrivatePrayed(String id, bool prayed) async {
    final d = await admin.get('privatePrayers', id);
    if (d == null) return;
    final by = d.strings('prayedBy')..remove('me');
    await _store.put('privatePrayers', id, {'prayedBy': [...by, if (prayed) 'me']});
  }

  @override
  Future<void> prayFor(int prayerId) async {
    final d = await admin.get('prayerRequests', 'p$prayerId');
    if (d != null) await _store.put('prayerRequests', d.id, {'prayedCount': d.integer('prayedCount') + 1});
  }

  /// Admins count as Bethel members (as on the server); tests turn it off to see a member's view.
  bool adminsAreBethel = true;

  @override
  Future<BethelStatus> bethelStatus() async {
    final switches = await admin.get('church', 'bethelOnly');
    final me = await admin.get('bethelMembers', 'me');
    final asked = await admin.get('joinRequests', 'me');
    return _delay(BethelStatus(
      member: me != null || (adminsAreBethel && await isAdmin()),
      asked: asked != null,
      photosLocked: switches?.flag('photos') ?? false,
    ));
  }

  @override
  Future<void> askToJoin({required String name, required String phone, required String reason}) =>
      _store.put('joinRequests', 'me', {'name': name, 'phone': phone, 'reason': reason, 'at': appNow()});

  @override
  Future<void> logSongSearch(String words, {required bool found}) async =>
      _store.put('songSearches', 's${_nextId++}', {'q': words, 'found': found, 'at': appNow()});

  @override
  Future<void> answerPrayer(int prayerId, {String note = ''}) async {
    final d = await admin.get('prayerRequests', 'p$prayerId');
    if (d == null || d.str('uid') != 'me') throw StateError('Only the person who asked can mark it answered');
    await _store.put('prayerRequests', d.id, {'answered': true, 'answeredAt': DateTime.now(), 'answerNote': note.trim()});
  }

  final Map<int, int> _reports = {};

  @override
  Future<void> reportPrayer(int prayerId) async {
    final n = _reports[prayerId] = (_reports[prayerId] ?? 0) + 1;
    if (n >= reportsToHide) {
      await _store.put('prayerRequests', 'p$prayerId', {'public': false, 'hidden': true, 'needsReview': true, 'hiddenReason': 'Hidden after $n reports'});
    }
  }

  @override
  Future<MyTriviaStats> myTriviaStats() async => _delay(const MyTriviaStats(
        points: 1240,
        answered: 312,
        right: 253,
        streak: 5,
        bestStreak: 21,
        weekRank: 4,
        weekPoints: 86,
        lastDays: [true, false, true, true, true, true, true],
        parts: [
          TriviaPart('Gospels', 54, 60),
          TriviaPart('Law (Gen–Deut)', 42, 50),
          TriviaPart('Psalms & wisdom', 23, 30),
          TriviaPart('Letters', 25, 40),
          TriviaPart('Prophets', 22, 40),
        ],
      ));

  @override
  Future<List<BiblePassage>> readingPlan() => _delay(const [
        BiblePassage(reference: 'Psalm 23', title: 'The Lord is my shepherd', verses: [
          'The LORD is my shepherd; I shall not want.',
          'He maketh me to lie down in green pastures: he leadeth me beside the still waters.',
          'He restoreth my soul: he leadeth me in the paths of righteousness for his name\'s sake.',
          'Yea, though I walk through the valley of the shadow of death, I will fear no evil: for thou art with me; thy rod and thy staff they comfort me.',
          'Thou preparest a table before me in the presence of mine enemies: thou anointest my head with oil; my cup runneth over.',
          'Surely goodness and mercy shall follow me all the days of my life: and I will dwell in the house of the LORD for ever.',
        ]),
        BiblePassage(reference: 'John 3:16–17', title: 'God so loved the world', verses: [
          'For God so loved the world, that he gave his only begotten Son, that whosoever believeth in him should not perish, but have everlasting life.',
          'For God sent not his Son into the world to condemn the world; but that the world through him might be saved.',
        ]),
        BiblePassage(reference: 'Romans 1:16', title: 'Not ashamed of the gospel', verses: [
          'For I am not ashamed of the gospel of Christ: for it is the power of God unto salvation to every one that believeth; to the Jew first, and also to the Greek.',
        ]),
        BiblePassage(reference: 'Philippians 4:6–7', title: 'The peace of God', verses: [
          'Be careful for nothing; but in every thing by prayer and supplication with thanksgiving let your requests be made known unto God.',
          'And the peace of God, which passeth all understanding, shall keep your hearts and minds through Christ Jesus.',
        ]),
        BiblePassage(reference: 'Isaiah 40:31', title: 'Renewed strength', verses: [
          'But they that wait upon the LORD shall renew their strength; they shall mount up with wings as eagles; they shall run, and not be weary; and they shall walk, and not faint.',
        ]),
      ]);

  @override
  Future<List<NotificationItem>> notifications() async {
    final now = appNow();
    // Announcements sent from Church admin show here too (as they do in the live app).
    final sent = [
      for (final d in await admin.list('announcements'))
        if (d.str('status') != 'scheduled' || !(d.date('sendAt')?.isAfter(now) ?? false))
          NotificationItem(
            id: stableNoticeId(d.id),
            title: d.str('title'),
            detail: d.str('body'),
            at: d.date('sendAt') ?? d.date('createdAt') ?? now,
            kind: 'announcement',
            route: d.str('route'),
          ),
    ]..removeWhere((n) => now.difference(n.at).inDays >= notificationDays);
    // Church-wide sample messages, worded from today's date (nothing personal: guests see these too).
    final friday = now.add(Duration(days: (DateTime.friday - now.weekday) % 7 == 0 ? 7 : (DateTime.friday - now.weekday) % 7));
    final daysToFriday = DateTime(friday.year, friday.month, friday.day).difference(DateTime(now.year, now.month, now.day)).inDays;
    final when = daysToFriday == 1 ? 'is tomorrow' : 'is on Friday';
    return _delay([
      ...sent..sort((a, b) => b.at.compareTo(a.at)),
      NotificationItem(id: 1, title: 'Church Prayer Meeting $when', detail: 'Fri · 7:30 PM', at: now.subtract(const Duration(hours: 1)), kind: 'event'),
      NotificationItem(id: 2, title: 'New message: Peace That Guards Your Heart', detail: 'Associate Pastor', at: now.subtract(const Duration(hours: 3)), kind: 'sermon'),
      NotificationItem(id: 5, title: 'Sunday Worship Service starts in 1 hour', detail: 'Sunday · 3:00 PM', at: now.subtract(const Duration(days: 4)), kind: 'service'),
    ]);
  }

  // ------------------------------------------------------------ notifications and admin (demo)
  @override
  Future<void> savePushToken(String token, {bool prayer = true}) async {}

  @override
  Future<TestPushResult> sendTestPush() async => const TestPushResult(sent: 1);

  /// In the demo every signed-in member is an admin, so the Admin section can be tried.
  @override
  Future<bool> isAdmin() async => AppConfig.demoAdmin;

  @override
  String? currentAccountId() => null;

  /// The demo's "accounts": kept in memory, by account, so a second phone (a second AppState on
  /// the same repository) sees the same notes and favourites.
  final Map<String, Map<String, Object?>> _accountLibrary = {};
  final Map<String, Map<String, Map<String, Object?>>> _accountNotes = {};

  @override
  Future<AccountData?> loadAccountData(String account) async {
    if (account == 'guest') return null;
    return AccountData(
      library: _accountLibrary[account] == null ? null : Map.of(_accountLibrary[account]!),
      notes: [for (final n in (_accountNotes[account] ?? const {}).values) Map.of(n)],
    );
  }

  @override
  Future<void> saveAccountLibrary(String account, Map<String, Object?> library) async {
    if (account != 'guest') _accountLibrary[account] = Map.of(library);
  }

  @override
  Future<void> saveAccountNote(String account, Map<String, Object?> note) async {
    if (account != 'guest') (_accountNotes[account] ??= {})['${note['id']}'] = Map.of(note);
  }

  @override
  Future<UserProfile?> currentUser() async => null;

  @override
  Future<void> signOut({String? pushToken}) async {}

  @override
  Future<String> uploadBanner(List<int> bytes, {required String fileName}) async => 'assets/events/special_meetings_2026.jpg';

  final List<ChurchEvent> _addedEvents = [];

  final Set<String> _deletedEvents = {};
  final Set<String> _hiddenBanners = {};

  @override
  Future<String> saveEvent(String docId, Map<String, Object?> data) async {
    // "Take off Home" / "Show on Home again" only changes that one flag.
    if (data.keys.every((k) => k == 'bannerHidden')) {
      final hide = data['bannerHidden'] == true;
      hide ? _hiddenBanners.add(docId) : _hiddenBanners.remove(docId);
      final title = await _eventTitle(docId);
      // Through the admin store, so it shows in History like it does live.
      await admin.save('events', docId, {'title': title, 'bannerHidden': hide}, summary: hide ? 'Took $title off Home' : 'Put $title back on Home');
      return docId;
    }
    final id = docId.isEmpty ? 'demo-${_addedEvents.length + 1}' : docId;
    await admin.save('events', id, {...data, 'title': '${data['title'] ?? 'Event'}'},
        summary: '${docId.isEmpty ? 'Added' : 'Changed'} the banner ${data['title'] ?? ''}'.trim());
    _addedEvents.removeWhere((e) => e.docId == id);
    DateTime d(Object? v) => v is DateTime ? v : DateTime.now();
    _addedEvents.add(ChurchEvent(
      id: 900 + _addedEvents.length,
      docId: id,
      title: '${data['title'] ?? 'Event'}',
      date: d(data['date']),
      endDate: data['endDate'] as DateTime?,
      showFrom: data['showFrom'] as DateTime?,
      time: '${data['time'] ?? ''}',
      venue: AppConfig.churchName,
      description: '${data['description'] ?? ''}',
      image: '${data['banner'] ?? ''}',
      banner: '${data['banner'] ?? ''}',
      speakers: [for (final x in (data['speakers'] as List? ?? const [])) '$x'],
      speakerTitle: '${data['speakerTitle'] ?? ''}',
      theme: '${data['theme'] ?? ''}',
      albumId: '${data['albumId'] ?? ''}',
      category: 'Special',
      draft: data['draft'] == true,
      bannerHidden: data['bannerHidden'] == true,
      rsvp: data['rsvp'] == true,
      onHome: data['onHome'] is bool ? data['onHome'] as bool : null,
      insteadOf: data['insteadOf'] is List ? [for (final x in data['insteadOf'] as List) '$x'] : null,
      sessions: [
        for (final x in (data['sessions'] as List? ?? const []))
          if (x is Map) EventSession(title: '${x['title']}', start: d(x['start'])),
      ],
    ));
    adminChanged();
    return id;
  }

  Future<String> _eventTitle(String docId) async =>
      (await admin.get('events', docId))?.str('title') ??
      _addedEvents.where((e) => e.docId == docId).firstOrNull?.title ??
      (docId == 'special-meetings-2026' ? 'Special Meetings 2026' : 'the banner');

  /// Goes to Recently deleted (and History) like it does live; putting it back brings it back.
  @override
  Future<void> deleteEvent(String docId) async {
    final title = await _eventTitle(docId);
    await (admin as MemoryAdminStore).put('events', docId, {'title': title});
    _deletedEvents.add(docId);
    await admin.remove('events', docId, summary: 'Deleted the banner $title');
  }

  // ------------------------------------------------------------ giving (demo)
  // A little history so My giving has something to show; new demo gifts are added on top.
  late final List<Gift> _gifts = [
    Gift(id: 'g3', amountCents: 10000, fund: 'Tithe', method: 'Visa ending 4242', date: _now.subtract(const Duration(days: 29)), monthly: true),
    Gift(id: 'g2', amountCents: 4000, fund: 'Offering', method: 'Apple Pay', date: _now.subtract(const Duration(days: 37))),
    Gift(id: 'g1', amountCents: 20000, fund: 'Missions', method: 'Visa ending 4242', date: _now.subtract(const Duration(days: 72))),
  ];
  late final List<MonthlyGift> _monthly = [
    MonthlyGift(id: 'm1', amountCents: 10000, fund: 'Tithe', method: 'Visa ending 4242', nextDate: DateTime(_now.year, _now.month + 1, 1)),
  ];
  int _giftSeq = 0;

  @override
  Future<GiftCheckout> startGift({required int amountCents, required String fund, required bool monthly}) =>
      _delay(GiftCheckout(id: 'demo_${++_giftSeq}', clientSecret: 'demo', needsEmail: false, demo: true));

  @override
  Future<void> giftCompleted(GiftCheckout checkout, {required int amountCents, required String fund, required bool monthly}) async {
    _gifts.insert(0, Gift(id: checkout.id, amountCents: amountCents, fund: fund, method: 'Visa ending 4242', date: _now, monthly: monthly));
    if (monthly) {
      _monthly.add(MonthlyGift(
          id: 'm${checkout.id}', amountCents: amountCents, fund: fund, method: 'Visa ending 4242', nextDate: DateTime(_now.year, _now.month + 1, _now.day.clamp(1, 28))));
    }
  }

  @override
  Future<List<Gift>> myGifts() => _delay(List.of(_gifts));

  @override
  Future<List<MonthlyGift>> myMonthlyGifts() => _delay(_monthly.where((m) => m.status != MonthlyStatus.canceled).toList());

  @override
  Future<void> manageMonthlyGift(String id, String action, {int? amountCents}) async {
    final i = _monthly.indexWhere((m) => m.id == id);
    if (i < 0) return;
    final m = _monthly[i];
    _monthly[i] = MonthlyGift(
      id: m.id,
      amountCents: action == 'amount' && amountCents != null ? amountCents : m.amountCents,
      fund: m.fund,
      method: m.method,
      nextDate: m.nextDate,
      status: switch (action) { 'pause' => MonthlyStatus.paused, 'cancel' => MonthlyStatus.canceled, 'resume' => MonthlyStatus.active, _ => m.status },
    );
  }
}
