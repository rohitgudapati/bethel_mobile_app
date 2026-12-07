import 'dart:convert';

import 'package:flutter/material.dart';

import '../data/bible_facts.dart';
import '../data/firebase_repository.dart';
import '../data/mock_repository.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../bible/bible_text.dart';
import '../notes/note.dart';
import '../notifications/notification_service.dart';
import '../plan/plan_messages.dart';
import '../plan/reading_plan.dart';
import '../plan/reminder_planner.dart';
import '../home/meetings.dart';
import '../home/schedule.dart';
import 'config.dart';
import 'launch.dart';
import 'church_settings.dart';
import 'local_store.dart';

/// Small app-wide state: data source, signed-in user, theme and a few
/// personal toggles. Exposed to widgets through [AppScope].
class AppState extends ChangeNotifier {
  AppState({BethelRepository? repository, NotificationService? notifications})
      : notifications = notifications ?? RecordingNotificationService(),
        repo = repository ??
            (AppConfig.isFirebase ? FirebaseRepository() : MockRepository());

  final BethelRepository repo;

  /// Reminders and, later, push messages. See docs/firebase-setup.md.
  final NotificationService notifications;

  LocalStore _store = LocalStore.memory();

  /// Loads what was saved on this phone. Call once before the app starts.
  ///
  /// State is kept in two strict parts:
  ///  * this phone's: church details, notification switches, "asked for permission";
  ///  * each person's, under `u/<account>/…`: appearance, Bible place, highlights, notes,
  ///    reading plan, reminders, reports. Nothing personal is shared between people on one phone,
  ///    and signing out puts everything back to the defaults (see [signOut]).
  Future<void> restore([LocalStore? store]) async {
    _store = store ?? await LocalStore.open();
    // Church details as last seen on this phone: no waiting for the network at startup.
    final church = _store.read('church');
    if (church is Map) ChurchSettings.current = ChurchSettings.fromMap(church);
    final nf = _store.read('notify');
    if (nf is Map) {
      for (final k in notify.keys.toList()) {
        if (nf[k] is bool) notify[k] = nf[k] as bool;
      }
    }
    askedNotifications = _store.read('askedNotifications') == true;

    // Who was here last time: a member still signed in (checked with the sign-in service,
    // never trusted from the phone alone), a guest, or nobody.
    final session = _store.read('session');
    if (user != null) {
      _account = _accountFor(user!);
    } else if (guest || (session is Map && session['guest'] == true)) {
      guest = true;
      _account = _guestAccount;
    } else {
      try {
        final u = await repo.currentUser();
        if (u != null) {
          user = u;
          _account = _accountFor(u);
        }
      } catch (_) {}
    }
    if (_account != null) _loadAccount();
    if (user != null) refreshAdmin();
    await rescheduleReminders();
    notifyListeners();
  }

  // ------------------------------------------------------------ whose state

  static const _guestAccount = 'guest';

  /// Personal keys, saved under `u/<account>/`. Before Dec 2026 they were saved without a prefix.
  static const _personalKeys = [
    'appearance', 'bible', 'highlights', 'plan', 'planProgress', 'reminders', 'notes', 'facts',
    'eventReminders', 'reportedPrayers', 'reportedComments', 'library',
  ];

  /// The account the personal state belongs to: a member's id, [_guestAccount], or null (signed out:
  /// defaults, nothing saved).
  String? _account;

  String _accountFor(UserProfile p) {
    final id = repo.currentAccountId();
    if (id != null && id.isNotEmpty) return id;
    return p.contact.isNotEmpty ? p.contact.toLowerCase() : 'member:${p.name}';
  }

  String _key(String key) => 'u/$_account/$key';
  Object? _read(String key) => _account == null ? null : _store.read(_key(key));
  void _save(String key, Object? value) {
    if (_account != null) _store.write(_key(key), value);
  }

  /// Reads this account's personal state. The first member to sign in after the update keeps
  /// what this phone had saved before (it belonged to the one person who used the app).
  void _loadAccount() {
    final account = _account;
    if (account == null) return;
    if (account != _guestAccount && _store.read('u/$account/_v') == null) {
      for (final k in _personalKeys) {
        final old = _store.read(k);
        if (old != null) {
          _store.write('u/$account/$k', old);
          _store.remove(k);
        }
      }
      _store.write('u/$account/_v', 1);
    }
    final b = _read('bible');
    if (b is Map) {
      bibleVersion = BibleVersion.fromName(b['version'] as String?);
      bibleBook = ((b['book'] as num?) ?? bibleBook).toInt().clamp(0, 65);
      bibleChapter = ((b['chapter'] as num?) ?? bibleChapter).toInt().clamp(1, 150);
      bibleParallel = b['parallel'] == true;
      bibleScale = ((b['scale'] as num?) ?? 1).toDouble().clamp(0.8, 1.6);
    }
    final h = _read('highlights');
    if (h is List) highlights.addAll(h.whereType<String>());
    plan = ReadingPlan.fromJson(_read('plan'));
    planProgress = PlanProgress.fromJson(_read('planProgress'));
    reminderPrefs = ReminderPrefs.fromJson(_read('reminders'));
    final n = _read('notes');
    if (n is List) notes.addAll(n.map(Note.fromJson).whereType<Note>());
    _loadLibrary(_read('library'));
    final f = _read('facts');
    if (f is Map) {
      factIndex = ((f['index'] as num?) ?? factIndex).toInt();
      factChoice = (f['choice'] as num?)?.toInt();
      factHistory.addAll(((f['history'] as List?) ?? const []).whereType<bool>());
      if (f['date'] != dateKey(DateTime.now()) && factChoice != null) {
        // A new day brings a new question.
        factIndex = (factIndex + 1) % bibleFacts.length;
        factChoice = null;
      }
    }
    final er = _read('eventReminders');
    if (er is List) eventReminders.addAll(er.whereType<String>());
    final look = _read('appearance');
    if (look is Map) {
      themeMode = ThemeMode.values.where((m) => m.name == look['theme']).firstOrNull ?? ThemeMode.system;
      final size = look['textSize'];
      textSize = size is num && textSizes.contains(size.toDouble()) ? size.toDouble() : 1.0;
      boldText = look['bold'] == true;
    }
    final rp = _read('reportedPrayers');
    if (rp is List) reportedPrayers.addAll(rp.whereType<int>());
    final rc = _read('reportedComments');
    if (rc is List) reportedComments.addAll(rc.whereType<String>());
  }

  /// Every personal value back to how a new install starts.
  void _resetAccount() {
    bibleVersion = BibleVersion.kjv;
    bibleBook = 42;
    bibleChapter = 3;
    bibleParallel = false;
    bibleScale = 1;
    highlights.clear();
    plan = null;
    planProgress = PlanProgress();
    reminderPrefs = const ReminderPrefs();
    notes.clear();
    factIndex = _todaysFact();
    factChoice = null;
    factHistory.clear();
    eventReminders.clear();
    themeMode = ThemeMode.system;
    textSize = 1.0;
    boldText = false;
    reportedPrayers.clear();
    reportedComments.clear();
    likedVerses.clear();
    savedSongs.clear();
    downloadedSongs.clear();
    recentSongs.clear();
    lyricsScale = 1;
    prayedFor.clear();
    rsvps.clear();
    readNotifications.clear();
    isAdmin = false;
  }

  /// Switches the personal state to [account] (or to nobody).
  void _switchAccount(String? account) {
    if (account == _account) return;
    // The phone's scheduled reminders belonged to the person leaving: cancel them.
    for (final key in eventReminders) {
      notifications.replaceGroup('event:$key', const []).catchError((Object _) {});
    }
    if (eventReminders.isNotEmpty) _save('eventReminders', const []);
    notifications.replaceGroup('trivia', const []).catchError((Object _) {});
    _resetAccount();
    _account = account;
    _loadAccount();
    rescheduleReminders().ignore();
  }

  void _saveSession() {
    if (user != null) {
      _store.write('session', {'member': true});
    } else if (guest) {
      _store.write('session', {'guest': true});
    } else {
      _store.remove('session');
    }
  }

  // ------------------------------------------------------------ Bible
  BibleVersion bibleVersion = BibleVersion.kjv;
  int bibleBook = 42; // John
  int bibleChapter = 3;
  bool bibleParallel = false;
  double bibleScale = 1;

  /// Highlighted verses as "book:chapter:verse".
  final Set<String> highlights = {};

  void _saveBible() => _save('bible', {
        'version': bibleVersion.name,
        'book': bibleBook,
        'chapter': bibleChapter,
        'parallel': bibleParallel,
        'scale': bibleScale,
      });

  void openBible(int book, int chapter) {
    bibleBook = book;
    bibleChapter = chapter;
    _saveBible();
    notifyListeners();
  }

  void setBibleVersion(BibleVersion v) {
    bibleVersion = v;
    _saveBible();
    notifyListeners();
  }

  void setBibleParallel(bool on) {
    bibleParallel = on;
    _saveBible();
    notifyListeners();
  }

  /// [save] false while a slider is dragged: it's saved once, when the finger lifts.
  void setBibleScale(double s, {bool save = true}) {
    bibleScale = s;
    if (save) _saveBible();
    notifyListeners();
  }

  /// Highlights the verses, or removes the highlight if they all have one already.
  void toggleHighlights(Iterable<String> keys) {
    final all = keys.every(highlights.contains);
    all ? highlights.removeAll(keys) : highlights.addAll(keys);
    _save('highlights', highlights.toList());
    notifyListeners();
  }

  UserProfile? user = LaunchOptions.member ? const UserProfile(name: 'Samuel Raju', email: 'demo@bethel.example') : null;
  bool guest = LaunchOptions.skipWelcome && !LaunchOptions.member;
  /// Follows the phone's light or dark setting until the member picks one in More.
  ThemeMode themeMode = ThemeMode.system;
  final Set<int> likedVerses = {};
  final Set<int> savedSongs = {};
  final Set<int> downloadedSongs = {};
  final List<Song> recentSongs = [];
  double lyricsScale = 1;
  final Set<int> prayedFor = {};
  final Set<int> rsvps = {};

  // Saved on this phone for this person (u/<account>/library), so favourites, recent songs,
  // likes, RSVPs and the lyrics size survive closing the app. (Syncing them to the person's
  // account, so they follow them to another phone, comes with PR A.)
  void _saveLibrary() => _save('library', {
        'saved': savedSongs.toList(),
        'liked': likedVerses.toList(),
        'downloads': downloadedSongs.toList(),
        'rsvps': rsvps.toList(),
        'prayedFor': prayedFor.toList(),
        'read': readNotifications.toList(),
        'lyricsScale': lyricsScale,
        'recent': [
          for (final s in recentSongs)
            {
              'id': s.id,
              'number': s.number,
              'title': s.title,
              'altTitle': s.altTitle,
              'artist': s.artist,
              'image': s.image,
              'albumId': s.albumId,
              'albumTitle': s.albumTitle,
            },
        ],
      });

  void _loadLibrary(Object? v) {
    if (v is! Map) return;
    Iterable<int> ints(Object? list) => list is List ? list.whereType<num>().map((n) => n.toInt()) : const [];
    savedSongs.addAll(ints(v['saved']));
    likedVerses.addAll(ints(v['liked']));
    downloadedSongs.addAll(ints(v['downloads']));
    rsvps.addAll(ints(v['rsvps']));
    prayedFor.addAll(ints(v['prayedFor']));
    readNotifications.addAll(ints(v['read']));
    final scale = v['lyricsScale'];
    if (scale is num) lyricsScale = scale.toDouble().clamp(0.8, 1.8);
    final recent = v['recent'];
    if (recent is List) {
      for (final m in recent.whereType<Map>()) {
        final id = m['id'];
        final title = m['title'];
        if (id is! num || title is! String) continue;
        recentSongs.add(Song(
          id: id.toInt(),
          number: (m['number'] as num?)?.toInt() ?? 0,
          title: title,
          altTitle: m['altTitle'] as String? ?? '',
          artist: m['artist'] as String? ?? '',
          image: m['image'] as String? ?? '',
          albumId: (m['albumId'] as num?)?.toInt(),
          albumTitle: m['albumTitle'] as String?,
        ));
      }
    }
  }

  // ------------------------------------------------------------ Did you know?
  int factIndex = _todaysFact();
  static int _todaysFact() => DateTime.now().difference(DateTime(DateTime.now().year)).inDays % bibleFacts.length;

  /// The answer picked for the current question, or null if not answered yet.
  int? factChoice;

  /// Right or wrong for recent answers, newest last.
  final List<bool> factHistory = [];

  BibleFact get fact => bibleFacts[factIndex % bibleFacts.length];

  void _saveFacts() => _save('facts', {
        'index': factIndex,
        'choice': factChoice,
        'history': factHistory.length > 20 ? factHistory.sublist(factHistory.length - 20) : factHistory,
        'date': dateKey(DateTime.now()),
      });

  void answerFact(int choice) {
    if (factChoice != null) return;
    factChoice = choice;
    factHistory.add(choice == fact.answer);
    _saveFacts();
    notifyListeners();
  }

  void nextFact() {
    factIndex = (factIndex + 1) % bibleFacts.length;
    factChoice = null;
    _saveFacts();
    notifyListeners();
  }

  // ------------------------------------------------------------ Reading plan
  ReadingPlan? plan;
  PlanProgress planProgress = PlanProgress();
  ReminderPrefs reminderPrefs = const ReminderPrefs();

  void _savePlan() {
    _save('plan', plan?.toJson());
    _save('planProgress', planProgress.toJson());
    _save('reminders', reminderPrefs.toJson());
  }

  Future<void> startPlan(ReadingPlan p, ReminderPrefs prefs) async {
    plan = p;
    planProgress = PlanProgress();
    reminderPrefs = prefs;
    _savePlan();
    notifyListeners();
    if (prefs.morning || prefs.partway || prefs.streak) await notifications.requestPermission();
    await rescheduleReminders();
  }

  void endPlan() {
    plan = null;
    planProgress = PlanProgress();
    _savePlan();
    notifyListeners();
    rescheduleReminders();
  }

  void setReminderPrefs(ReminderPrefs prefs) {
    reminderPrefs = prefs;
    _savePlan();
    notifyListeners();
    rescheduleReminders();
  }

  /// Ticks or unticks one reading. Returns the celebration when this finishes the day.
  PlanMessage? setReading(int day, int index, bool done, {DateTime? now}) {
    final p = plan;
    if (p == null) return null;
    final at = now ?? DateTime.now();
    final wasComplete = planProgress.dayComplete(p, day);
    done ? planProgress.done.add(PlanProgress.key(day, index)) : planProgress.done.remove(PlanProgress.key(day, index));
    final isComplete = planProgress.dayComplete(p, day);
    PlanMessage? message;
    if (isComplete && !wasComplete) {
      planProgress.completedOn[day] = dateKey(at);
      message = celebration(plan: p, progress: planProgress, day: day, now: at, name: user?.name ?? '');
      planProgress.lastMessage = message.id;
    } else if (!isComplete && wasComplete) {
      planProgress.completedOn.remove(day);
    }
    _savePlan();
    notifyListeners();
    rescheduleReminders(now: at);
    return message;
  }

  /// Ticks every reading of a day.
  PlanMessage? markDay(int day, {DateTime? now}) {
    final p = plan;
    if (p == null) return null;
    final n = p.readingsFor(day).length;
    PlanMessage? message;
    for (var i = 0; i < n; i++) {
      if (!planProgress.isDone(day, i)) message = setReading(day, i, true, now: now) ?? message;
    }
    return message;
  }

  Future<void> rescheduleReminders({DateTime? now}) async {
    final p = plan;
    final items = p == null
        ? const <PlannedNotification>[]
        : planReminders(plan: p, progress: planProgress, prefs: reminderPrefs, now: now ?? DateTime.now(), name: user?.name ?? '');
    try {
      await notifications.replaceGroup('plan', items);
    } catch (_) {
      // A reminder that can't be scheduled must never break reading.
    }
  }

  // ------------------------------------------------------------ Notifications
  /// What the member wants (Settings › Notifications, wireframe 11d). Saved on this phone.
  /// `live`, `events` and `announcements` are push topics from the church; `prayer` is sent to
  /// this member's phones; `services` and `trivia` are reminders the phone schedules itself.
  final Map<String, bool> notify = {
    'live': true,
    'events': true,
    'announcements': true,
    'prayer': true,
    'services': true,
    'trivia': false,
  };
  static const pushTopics = ['live', 'events', 'announcements'];

  /// Events (by key) whose sessions this member asked to be reminded about.
  final Set<String> eventReminders = {};
  bool askedNotifications = false;

  /// A notification the member tapped, waiting for the app to open its screen.
  final ValueNotifier<String?> openRoute = ValueNotifier(null);

  List<ChurchService> _services = const [];
  List<ChurchEvent> _events = const [];
  DailyQuiz? _quiz;

  static String eventKey(ChurchEvent e) => e.docId.isNotEmpty ? e.docId : '${e.id}';

  /// Starts notifications on this phone: tapped notifications open their screen, and the
  /// church's topics follow the member's settings.
  Future<void> startNotifications() async {
    try {
      await notifications.init(onOpen: (route) => openRoute.value = route);
      await syncPush();
    } catch (_) {
      // Notifications must never stop the app from opening.
    }
  }

  /// Asks for permission once, the first time it's useful (Home, or a Remind me tap).
  Future<void> askNotificationsOnce() async {
    if (askedNotifications) return;
    askedNotifications = true;
    _store.write('askedNotifications', true);
    try {
      if (await notifications.requestPermission()) await syncPush();
    } catch (_) {}
  }

  /// More › Notifications "Turn on notifications": asks the phone (again) and, if allowed,
  /// registers this phone. Returns whether notifications are now allowed.
  Future<bool> turnOnNotifications() async {
    askedNotifications = true;
    _store.write('askedNotifications', true);
    var allowed = false;
    try {
      allowed = await notifications.requestPermission();
      if (allowed) await syncPush();
    } catch (_) {}
    notifyListeners();
    return allowed;
  }

  /// Admins: registers this phone, then asks the server to send it one test notification.
  Future<TestPushResult> sendTestNotification() async {
    try {
      await syncPush();
    } catch (_) {}
    return repo.sendTestPush();
  }

  /// Topics on or off as set, and this phone's push token saved for prayer updates.
  Future<void> syncPush() async {
    // The token first: on an iPhone, topics only work once it has one (the app tries again
    // every time it opens).
    final token = await notifications.pushToken();
    for (final t in pushTopics) {
      await notifications.setTopic(t, notify[t] ?? false);
    }
    if (token != null && user != null) {
      try {
        await repo.savePushToken(token, prayer: notify['prayer'] ?? true);
      } catch (_) {}
    }
  }

  void setNotify(String key, bool on) {
    notify[key] = on;
    _store.write('notify', notify);
    notifyListeners();
    if (pushTopics.contains(key)) notifications.setTopic(key, on).ignore();
    if (key == 'prayer') syncPush().ignore();
    if (key == 'services') scheduleServiceReminders(_services).ignore();
    if (key == 'trivia') scheduleTriviaReminder(_quiz).ignore();
  }

  /// 30 minutes before each service in the next week (Home calls this with the services).
  /// On a day a monthly meeting or a same-kind event replaces a weekly service (first Friday:
  /// All Night Prayer), the weekly one gets no reminder that day (meetings.dart).
  Future<void> scheduleServiceReminders(List<ChurchService> services, {List<ChurchEvent>? events, DateTime? now}) async {
    _services = services;
    if (events != null) _events = events;
    final at = now ?? DateTime.now();
    final items = <PlannedNotification>[];
    if (notify['services'] ?? false) {
      for (final s in services) {
        for (final start in upcomingStarts(s.schedule, at, days: 7)) {
          if (replacementOn(s, start, services, _events) != null) continue;
          items.add(PlannedNotification(
            id: items.length,
            when: start.subtract(const Duration(minutes: 30)),
            title: '${s.name} in 30 minutes',
            body: s.isOnline ? 'Tap to join on Zoom.' : 'See you at Bethel.',
            route: s.isOnline ? 'services' : 'home',
          ));
        }
      }
    }
    try {
      await notifications.replaceGroup('services', items);
    } catch (_) {}
  }

  /// 7 PM today, only while today's trivia isn't finished.
  Future<void> scheduleTriviaReminder(DailyQuiz? quiz, {DateTime? now}) async {
    _quiz = quiz;
    final at = now ?? DateTime.now();
    final seven = DateTime(at.year, at.month, at.day, 19);
    final want = (notify['trivia'] ?? false) && quiz != null && !quiz.finished && at.isBefore(seven);
    try {
      await notifications.replaceGroup('trivia', [
        if (want)
          PlannedNotification(id: 0, when: seven, title: 'Your streak ends at midnight', body: 'Today’s 5 trivia questions are waiting.', route: 'trivia'),
      ]);
    } catch (_) {}
  }

  /// Remind me (banner and event page): 30 minutes before each session of the event.
  Future<void> setEventReminder(ChurchEvent e, bool on) async {
    final key = eventKey(e);
    on ? eventReminders.add(key) : eventReminders.remove(key);
    _save('eventReminders', eventReminders.toList());
    notifyListeners();
    if (on) await askNotificationsOnce();
    final sessions = e.sessions.isNotEmpty ? e.sessions : [EventSession(title: e.title, start: e.date)];
    try {
      await notifications.replaceGroup('event:$key', [
        if (on)
          for (var i = 0; i < sessions.length; i++)
            PlannedNotification(
              id: i,
              when: sessions[i].start.subtract(const Duration(minutes: 30)),
              title: '${e.title}: ${sessions[i].title} at ${_clock(sessions[i].start)}',
              body: e.speakers.isEmpty ? 'Starting in 30 minutes.' : 'Starting in 30 minutes with ${e.speakers.first}.',
              route: 'event:$key',
            ),
      ]);
    } catch (_) {}
  }

  static String _clock(DateTime d) {
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
  }

  // ------------------------------------------------------------ Admin
  /// Fetches the latest church details (address, links, Give funds, service time) in the
  /// background and keeps a copy on the phone for the next start.
  Future<void> refreshChurch() async {
    try {
      final m = await repo.churchSettings();
      final next = ChurchSettings.fromMap(m);
      if (jsonEncode(next.toMap()) == jsonEncode(ChurchSettings.current.toMap())) return;
      ChurchSettings.current = next;
      _store.write('church', next.toMap());
      notifyListeners();
    } catch (_) {
      // Offline: keep what we have.
    }
  }

  /// Church admins (custom claim `admin`, set with `npm run make-admin`) see the Admin section.
  bool isAdmin = false;

  Future<void> refreshAdmin() async {
    final who = _account;
    final asking = user;
    var admin = false;
    try {
      admin = asking != null && await repo.isAdmin();
    } catch (_) {
      admin = false;
    }
    // The answer belongs to whoever asked: if they signed out (or someone else signed in)
    // meanwhile, drop it, so admin can never carry over to the next person.
    if (who != _account || !identical(asking, user)) return;
    if (admin != isAdmin) {
      isAdmin = admin;
      notifyListeners();
    }
  }

  // ------------------------------------------------------------ Notes
  /// Saved on the phone; they'll sync to the member's account once Firebase is set up.
  final List<Note> notes = [];

  void _saveNotes() => _save('notes', [for (final n in notes) n.toJson()]);

  /// Adds or replaces a note. Empty notes are removed.
  void saveNote(Note note) {
    notes.removeWhere((n) => n.id == note.id);
    if (!note.isEmpty) notes.add(note.copyWith(updated: DateTime.now()));
    _saveNotes();
    notifyListeners();
  }

  void deleteNote(String id) {
    notes.removeWhere((n) => n.id == id);
    _saveNotes();
    notifyListeners();
  }

  Note? noteForSermon(int sermonId) => notes.where((n) => n.sermonId == sermonId).firstOrNull;

  /// Speakers used in notes, most used first.
  List<String> get noteSpeakers {
    final counts = <String, int>{};
    for (final n in notes) {
      if (n.speaker.trim().isNotEmpty) counts[n.speaker] = (counts[n.speaker] ?? 0) + 1;
    }
    return counts.keys.toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  }

  static String newNoteId() => '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${notesSeq++}';
  static int notesSeq = 0;
  final Set<int> readNotifications = {};

  bool get signedIn => user != null || guest;

  void signInAs(UserProfile profile) {
    user = profile;
    guest = false;
    _switchAccount(_accountFor(profile));
    _saveSession();
    notifyListeners();
    refreshAdmin();
    syncPush().ignore();
  }

  void continueAsGuest() {
    user = null;
    guest = true;
    _switchAccount(_guestAccount);
    _saveSession();
    notifyListeners();
  }

  /// After "Delete my account": also forget what this person kept on the phone.
  void forgetPersonalData() {
    final account = _account;
    if (account != null) {
      for (final k in _store.keysStartingWith('u/$account/').toList()) {
        _store.remove(k);
      }
    }
    notes.clear();
    _saveNotes();
    savedSongs.clear();
    recentSongs.clear();
    prayedFor.clear();
    reportedPrayers.clear();
    _save('reportedPrayers', const []);
    reportedComments.clear();
    _save('reportedComments', const []);
    notifyListeners();
  }

  /// Signs out completely: the sign-in ends (so nothing more is read or written as this person),
  /// this phone stops getting their prayer updates, their reminders are cancelled, a guest's
  /// settings are deleted, and every personal value goes back to the default. The Welcome screen
  /// then looks like a new install: default text size, not bold, matching the phone's theme.
  Future<void> signOut() async {
    final wasGuest = guest;
    user = null;
    guest = false;
    _switchAccount(null);
    if (wasGuest) {
      for (final k in _store.keysStartingWith('u/$_guestAccount/').toList()) {
        _store.remove(k);
      }
    }
    _saveSession();
    notifyListeners();
    String? token;
    try {
      token = await notifications.pushToken();
    } catch (_) {}
    try {
      await repo.signOut(pushToken: token);
    } catch (_) {}
  }

  void setThemeMode(ThemeMode mode) {
    themeMode = mode;
    _saveAppearance();
    notifyListeners();
  }

  /// Text size steps (Default, Large, Larger, Largest), on top of the phone's own setting.
  static const textSizes = [1.0, 1.15, 1.3, 1.5];
  static const textSizeNames = ['Default', 'Large', 'Larger', 'Largest'];

  /// For readers who need bigger text: multiplies the phone's own text size, everywhere in the app.
  double textSize = 1.0;

  /// Thicker letters everywhere in the app.
  bool boldText = false;

  void setTextSize(double v, {bool save = true}) {
    textSize = v;
    if (save) _saveAppearance();
    notifyListeners();
  }

  void setBoldText(bool v) {
    boldText = v;
    _saveAppearance();
    notifyListeners();
  }

  void _saveAppearance() => _save('appearance', {
        'theme': themeMode.name,
        'textSize': textSize,
        'bold': boldText,
      });

  bool isVerseLiked(int id) => likedVerses.contains(id);

  void toggleVerseLike(int id) {
    final liked = likedVerses.add(id);
    if (!liked) likedVerses.remove(id);
    repo.likeVerse(id, liked).ignore();
    _saveLibrary();
    notifyListeners();
  }

  void openedSong(Song song) {
    recentSongs.removeWhere((s) => s.id == song.id);
    recentSongs.insert(0, song);
    if (recentSongs.length > 12) recentSongs.removeLast();
    _saveLibrary();
    notifyListeners();
  }

  void clearRecentSongs() {
    recentSongs.clear();
    _saveLibrary();
    notifyListeners();
  }

  void toggleDownload(int id) {
    downloadedSongs.contains(id) ? downloadedSongs.remove(id) : downloadedSongs.add(id);
    _saveLibrary();
    notifyListeners();
  }

  void setLyricsScale(double v, {bool save = true}) {
    lyricsScale = v.clamp(0.8, 1.8);
    if (save) _saveLibrary();
    notifyListeners();
  }

  void toggleSavedSong(int id) {
    savedSongs.contains(id) ? savedSongs.remove(id) : savedSongs.add(id);
    _saveLibrary();
    notifyListeners();
  }

  void toggleRsvp(int id) {
    rsvps.contains(id) ? rsvps.remove(id) : rsvps.add(id);
    _saveLibrary();
    notifyListeners();
  }

  /// Requests this member reported: hidden from them straight away.
  final Set<int> reportedPrayers = {};

  Future<void> reportPrayer(int id) async {
    if (!reportedPrayers.add(id)) return;
    _save('reportedPrayers', reportedPrayers.toList());
    notifyListeners();
    try {
      await repo.reportPrayer(id);
    } catch (_) {
      // The report didn't reach the church; it stays hidden on this phone.
    }
  }

  /// Video comments this member reported: hidden from them straight away.
  final Set<String> reportedComments = {};

  /// Reports a comment and hides it on this phone. Throws when the report didn't reach the church.
  Future<void> reportComment(int sermonId, String commentId) async {
    if (!reportedComments.add(commentId)) return;
    _save('reportedComments', reportedComments.toList());
    notifyListeners();
    await repo.reportSermonComment(sermonId, commentId);
  }

  Future<void> prayFor(int id) async {
    if (prayedFor.contains(id)) return;
    prayedFor.add(id);
    _saveLibrary();
    notifyListeners();
    await repo.prayFor(id);
  }

  /// The sermon page's inline note, kept as a Note with the sermon's speaker and date so it
  /// shows up and filters in Notes.
  void setSermonNote({required int sermonId, required String title, required String speaker, required DateTime date, required String body}) {
    final existing = noteForSermon(sermonId);
    final note = (existing ??
            Note(id: newNoteId(), title: title, body: '', date: date, speaker: speaker, sermonId: sermonId, updated: DateTime.now()))
        .copyWith(body: body);
    notes.removeWhere((n) => n.id == note.id);
    if (body.trim().isNotEmpty) notes.add(note.copyWith(updated: DateTime.now()));
    _saveNotes();
    // No notifyListeners: the note field owns its text, and rebuilding while typing would move the caret.
  }

  void markNotificationsRead(Iterable<int> ids) {
    readNotifications.addAll(ids);
    _saveLibrary();
    notifyListeners();
  }

  String get greetingName => user?.name.split(' ').first ?? 'friend';
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);

  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// Read without subscribing to changes (for callbacks).
  static AppState read(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
