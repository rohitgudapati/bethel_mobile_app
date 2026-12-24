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
import 'clock.dart';
import 'account_sync.dart';
import 'local_store.dart';
import 'log.dart';
import 'resume_home.dart';
import '../year/year_log.dart';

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
    updateNeeded.value = versionBelow(appVersion, ChurchSettings.current.minVersion);
    final nf = _store.read('notify');
    if (nf is Map) {
      for (final k in notify.keys.toList()) {
        if (nf[k] is bool) notify[k] = nf[k] as bool;
      }
    }
    askedNotifications = _store.read('askedNotifications') == true;
    final muted = _store.read('mutedServices');
    if (muted is List) mutedServices = {for (final x in muted) '$x'};
    final cal = _store.read('calendar');
    calendarChoice = cal is String && (cal == 'apple' || cal == 'google') ? cal : null;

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
      } catch (err, st) {
        logQuietly('app_state:74', err, st);
      }
    }
    if (_account != null) _loadAccount();
    if (user != null) {
      refreshAdmin();
      syncAccount().ignore();
    }
    await rescheduleReminders();
    notifyListeners();
  }

  // ------------------------------------------------------------ whose state

  static const _guestAccount = 'guest';

  /// Personal keys, saved under `u/<account>/`. Before Dec 2026 they were saved without a prefix.
  static const _personalKeys = [
    'appearance', 'bible', 'highlights', 'plan', 'planProgress', 'reminders', 'notes', 'facts',
    'eventReminders', 'reportedPrayers', 'reportedComments', 'library', 'blockedPeople',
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

  /// Which tab a song book opens on: 'number' (default), 'az' or 'topics'. The last one used.
  String get songBookView {
    final v = _read('songBookView');
    return v is String && const ['number', 'az', 'topics'].contains(v) ? v : 'number';
  }

  void setSongBookView(String view) => _save('songBookView', view);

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
    recentBible = _places(_read('bibleRecent'));
    continuePlace = ContinuePlace.fromMap(_read('continue'));
    photoUrl = _read('photo') is String ? _read('photo') as String : '';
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
    final bp = _read('blockedPeople');
    if (bp is Map) {
      bp.forEach((k, v) {
        if (k is String && v is String) blockedPeople[k] = v;
      });
    }
  }

  /// Every personal value back to how a new install starts.
  void _resetAccount() {
    bibleVersion = BibleVersion.kjv;
    bibleBook = 42;
    bibleChapter = 3;
    bibleParallel = false;
    bibleScale = 1;
    photoUrl = '';
    highlights.clear();
    continuePlace = null;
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
    blockedPeople.clear();
    likedVerses.clear();
    savedSongs.clear();
    savedVerses.clear();
    noteGroups.clear();
    _libStamp = 0;
    _libSeen = null;
    _libAgain = false;
    downloadedSongs.clear();
    recentSongs.clear();
    lyricsScale = 1;
    prayedFor.clear();
    rsvps.clear();
    yearLog = YearLog();
    readNotifications.clear();
    hiddenNotifications.clear();
    notificationsClearedAt = 0;
    isAdmin = false;
    isElder = false;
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
    _rememberPlace(book, chapter);
    if (!guest) {
      yearLog.openedChapter(book, chapter, appNow());
      _saveLibrary();
    }
    notifyListeners();
  }

  /// Where the member was when a long time away brought them back to Home (Home's
  /// "Continue reading" chip). Null when there's nothing to offer.
  ContinuePlace? continuePlace;

  void setContinue(ContinuePlace? p) {
    continuePlace = p;
    _save('continue', p?.toMap());
    notifyListeners();
  }

  /// True the first time this is asked on a day of celebrations (the welcome shows once that
  /// day, however many birthdays and anniversaries fall on it).
  bool firstCelebrationOpen(DateTime day) {
    final key = 'celebration-${day.year}-${day.month}-${day.day}';
    if (_celebrationsShown.contains(key) || _read(key) == true) return false;
    _celebrationsShown.add(key);
    _save(key, true);
    return true;
  }

  /// Also kept for this run, for a phone not yet tied to an account.
  final Set<String> _celebrationsShown = {};

  /// The profile photo (You › tap your photo), kept on the phone so Home shows it at once.
  String photoUrl = '';

  /// Takes a photo's bytes (a small JPEG) or null to remove it.
  Future<void> setPhoto(List<int>? jpeg) async {
    photoUrl = await repo.setProfilePhoto(jpeg);
    _save('photo', photoUrl);
    notifyListeners();
  }

  /// The photo saved in the account (another phone may have changed it).
  Future<void> refreshPhoto() async {
    if (user == null) return;
    try {
      final d = await repo.profileDetails();
      if (d.photoUrl != photoUrl) {
        photoUrl = d.photoUrl;
        _save('photo', photoUrl);
        notifyListeners();
      }
    } catch (_) {
      // Offline: the phone's copy stays.
    }
  }

  /// The last five chapters opened, newest first (shown as "Recent" in the passage picker).
  List<(int, int)> recentBible = [];

  static List<(int, int)> _places(Object? r) => [
        if (r is List)
          for (final e in r)
            if (e is List && e.length == 2 && e[0] is int && e[1] is int && (e[0] as int) >= 0 && (e[0] as int) < 66) (e[0] as int, e[1] as int),
      ];

  void _rememberPlace(int book, int chapter) {
    recentBible = [(book, chapter), ...recentBible.where((p) => p != (book, chapter))].take(5).toList();
    _save('bibleRecent', [for (final p in recentBible) [p.$1, p.$2]]);
  }

  void setBibleVersion(BibleVersion v) {
    bibleVersion = v;
    _saveBible();
    _saveLibrary(); // follows the member to their other phones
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
    _saveLibrary(); // highlights follow the member to their other phones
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

  /// What this member did each year, for Your year at Bethel (lib/year/year_log.dart).
  YearLog yearLog = YearLog();

  /// Verses saved from the Bible's verse menu ("book:chapter:verse" → when, in ms).
  final Map<String, int> savedVerses = {};

  /// Note groups, in the order they were made.
  final List<NoteGroup> noteGroups = [];

  /// When the library last changed on this phone, and the account's stamp it last matched.
  int _libStamp = 0;
  int? _libSeen;

  /// A save to the account is under way; [_libAgain]: something changed meanwhile, save again after.
  Future<void>? _libPushing;
  bool _libAgain = false;

  // Saved on this phone for this person (u/<account>/library), so favourites, recent songs,
  // likes, RSVPs and the lyrics size survive closing the app; a member's are also saved to their
  // account (account_sync.dart), so they follow them to another phone.
  void _saveLibrary({bool fromAccount = false}) {
    if (!fromAccount) _libStamp = DateTime.now().millisecondsSinceEpoch;
    _save('library', {
      'saved': savedSongs.toList(),
      'liked': likedVerses.toList(),
      'savedVerses': savedVerses,
      'noteGroups': [for (final g in noteGroups) g.toJson()],
      'downloads': downloadedSongs.toList(),
      'rsvps': rsvps.toList(),
      'prayedFor': prayedFor.toList(),
      'read': readNotifications.toList(),
      'notesHidden': hiddenNotifications.toList(),
      'notesCleared': notificationsClearedAt,
      'lyricsScale': lyricsScale,
      'recent': _recentJson(),
      'year': yearLog.toJson(),
      'stamp': _libStamp,
      if (_libSeen != null) 'seen': _libSeen,
    });
    if (!fromAccount) _pushLibrarySoon();
  }

  List<Map<String, Object?>> _recentJson() => [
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
      ];

  /// The part of the library kept in the member's account.
  Map<String, Object?> _accountLibrary() => {
        'saved': savedSongs.toList(),
        'liked': likedVerses.toList(),
        'savedVerses': Map.of(savedVerses),
        'highlights': highlights.toList(),
        'rsvps': rsvps.toList(),
        'prayedFor': prayedFor.toList(),
        'recent': _recentJson(),
        'year': yearLog.toJson(),
        'noteGroups': [for (final g in noteGroups) g.toJson()],
        'plan': plan?.toJson(),
        'planProgress': planProgress.toJson(),
        'notesHidden': hiddenNotifications.toList(),
        'notesCleared': notificationsClearedAt,
        'settings': _settingsJson(),
      };

  /// Settings that follow the member to their other phones: theme, text size, bold, Bible
  /// version, lyrics size. (Notification switches stay per phone: each phone asks iOS itself.)
  Map<String, Object?> _settingsJson() => {
        'theme': themeMode.name,
        'textSize': textSize,
        'bold': boldText,
        'bibleVersion': bibleVersion.name,
        'lyricsScale': lyricsScale,
      };

  void _applySettings(Object? m) {
    if (m is! Map) return;
    themeMode = ThemeMode.values.where((x) => x.name == m['theme']).firstOrNull ?? themeMode;
    final size = m['textSize'];
    if (size is num && textSizes.contains(size.toDouble())) textSize = size.toDouble();
    if (m['bold'] is bool) boldText = m['bold'] as bool;
    if (m['bibleVersion'] is String) bibleVersion = BibleVersion.fromName(m['bibleVersion'] as String);
    final ls = m['lyricsScale'];
    if (ls is num) lyricsScale = ls.toDouble().clamp(0.8, 1.8);
    _save('appearance', {'theme': themeMode.name, 'textSize': textSize, 'bold': boldText});
    _saveBible();
  }

  /// Takes the account's library (replacing what follows the member; this phone's downloads and
  /// read marks stay).
  void _applyAccountLibrary(Map<String, Object?> m) {
    Iterable<int> ints(Object? list) => list is List ? list.whereType<num>().map((n) => n.toInt()) : const [];
    savedSongs
      ..clear()
      ..addAll(ints(m['saved']));
    likedVerses
      ..clear()
      ..addAll(ints(m['liked']));
    rsvps
      ..clear()
      ..addAll(ints(m['rsvps']));
    prayedFor
      ..clear()
      ..addAll(ints(m['prayedFor']));
    hiddenNotifications
      ..clear()
      ..addAll(ints(m['notesHidden']));
    if (m['notesCleared'] is num) notificationsClearedAt = (m['notesCleared'] as num).toInt();
    highlights
      ..clear()
      ..addAll(((m['highlights'] as List?) ?? const []).whereType<String>());
    savedVerses.clear();
    if (m.containsKey('year')) yearLog = YearLog.fromJson(m['year']);
    final v = m['savedVerses'];
    if (v is Map) {
      for (final e in v.entries) {
        if (e.value is num) savedVerses['${e.key}'] = (e.value as num).toInt();
      }
    }
    noteGroups
      ..clear()
      ..addAll(((m['noteGroups'] as List?) ?? const []).map(NoteGroup.fromJson).whereType<NoteGroup>());
    final recent = m['recent'];
    if (recent is List) {
      recentSongs.clear();
      _loadLibrary({'recent': recent});
    }
    _save('highlights', highlights.toList());
    if (m.containsKey('settings')) _applySettings(m['settings']);
    // The reading plan (started or ticked on another phone).
    // (Saved from build 8 had no plan: then keep this phone's.)
    final hadPlan = plan?.toJson().toString();
    if (m.containsKey('plan')) plan = ReadingPlan.fromJson(m['plan']);
    if (m.containsKey('planProgress')) planProgress = PlanProgress.fromJson(m['planProgress']);
    _save('plan', plan?.toJson());
    _save('planProgress', planProgress.toJson());
    if (plan?.toJson().toString() != hadPlan) rescheduleReminders().ignore();
  }

  /// Saves the library to the account; quick changes in a row (several likes) share one save.
  void _pushLibrarySoon() {
    if (user == null || _account == null) return;
    if (_libPushing != null) {
      _libAgain = true;
      return;
    }
    _libPushing = _pushLibrary().whenComplete(() {
      _libPushing = null;
      if (_libAgain) {
        _libAgain = false;
        _pushLibrarySoon();
      }
    });
  }

  Future<void> _pushLibrary() async {
    final account = _account;
    if (user == null || account == null) return;
    final stamp = _libStamp;
    try {
      await repo.saveAccountLibrary(account, {..._accountLibrary(), 'stamp': stamp});
      if (account == _account) {
        _libSeen = stamp;
        _saveLibrary(fromAccount: true);
      }
    } catch (err, st) {
      logQuietly('app_state:431', err, st);
      // Offline: the next change or app start tries again.
    }
  }

  void _pushNote(Map<String, Object?> json) {
    final account = _account;
    if (user == null || account == null) return;
    repo.saveAccountNote(account, json).catchError((Object _) {});
  }

  /// Brings this phone and the member's account together: on sign-in and at every app start.
  /// The phone's copy shows at once; this updates it a moment later.
  Future<void> syncAccount() async {
    final account = _account;
    if (user == null || account == null) return;
    AccountData? cloud;
    try {
      cloud = await repo.loadAccountData(account);
    } catch (err, st) {
      logQuietly('app_state:450', err, st);
      return; // offline: the phone's copy stays, and the next start tries again
    }
    if (cloud == null || account != _account) return;

    // Notes: newer wins; a deleted marker removes the note.
    final merged = mergeNotes([for (final n in notes) n.toJson()], cloud.notes);
    notes
      ..clear()
      ..addAll(merged.keep.map(Note.fromJson).whereType<Note>());
    _saveNotes();
    for (final n in merged.upload) {
      _pushNote(n);
    }

    // The library.
    final lib = cloud.library;
    final accountStamp = (lib?['stamp'] as num?)?.toInt();
    switch (libraryStep(phoneStamp: _libStamp, seenStamp: _libSeen, accountStamp: accountStamp)) {
      case LibraryStep.keepPhone:
        break;
      case LibraryStep.takeAccount:
        _applyAccountLibrary(lib!);
        _libSeen = accountStamp;
        _libStamp = accountStamp!;
        _saveLibrary(fromAccount: true);
      case LibraryStep.merge:
        _applyAccountLibrary(mergeLibraries(_accountLibrary(), lib!));
        _saveLibrary();
        await _pushLibrary();
      case LibraryStep.pushPhone:
        if (_accountLibrary().values.any((v) => (v is List && v.isNotEmpty) || (v is Map && v.isNotEmpty))) await _pushLibrary();
    }
    notifyListeners();
  }

  /// Saves the verses, or removes them if they're all saved already.
  void toggleSavedVerses(Iterable<String> keys) {
    final all = keys.every(savedVerses.containsKey);
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final k in keys) {
      all ? savedVerses.remove(k) : savedVerses[k] = now;
    }
    _saveLibrary();
    notifyListeners();
  }

  void removeSavedVerse(String key) {
    if (savedVerses.remove(key) == null) return;
    _saveLibrary();
    notifyListeners();
  }

  void _loadLibrary(Object? v) {
    if (v is! Map) return;
    Iterable<int> ints(Object? list) => list is List ? list.whereType<num>().map((n) => n.toInt()) : const [];
    savedSongs.addAll(ints(v['saved']));
    likedVerses.addAll(ints(v['liked']));
    downloadedSongs.addAll(ints(v['downloads']));
    rsvps.addAll(ints(v['rsvps']));
    prayedFor.addAll(ints(v['prayedFor']));
    readNotifications.addAll(ints(v['read']));
    hiddenNotifications.addAll(ints(v['notesHidden']));
    if (v['notesCleared'] is num) notificationsClearedAt = (v['notesCleared'] as num).toInt();
    final scale = v['lyricsScale'];
    if (scale is num) lyricsScale = scale.toDouble().clamp(0.8, 1.8);
    final sv = v['savedVerses'];
    if (sv is Map) {
      for (final e in sv.entries) {
        if (e.value is num) savedVerses['${e.key}'] = (e.value as num).toInt();
      }
    }
    final groups = v['noteGroups'];
    if (groups is List) noteGroups.addAll(groups.map(NoteGroup.fromJson).whereType<NoteGroup>());
    if (v.containsKey('year')) yearLog = YearLog.fromJson(v['year']);
    if (v['stamp'] is num) _libStamp = (v['stamp'] as num).toInt();
    if (v['seen'] is num) _libSeen = (v['seen'] as num).toInt();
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
    _saveLibrary(); // the plan and ticked days follow the member to their other phones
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
    } catch (err, st) {
      logQuietly('app_state:656', err, st);
      // A reminder that can't be scheduled must never break reading.
    }
  }

  // ------------------------------------------------------------ Notifications
  /// What the member wants (Settings › Notifications, wireframe 11d). Saved on this phone.
  /// `live`, `events`, `announcements`, `verse` (6 AM) and `morningTrivia` (7 AM) are push topics
  /// from the church; `prayer` is sent to this member's phones; `services` and `trivia` (the
  /// evening streak reminder) are reminders the phone schedules itself.
  final Map<String, bool> notify = {
    'live': true,
    'events': true,
    'announcements': true,
    'verse': true,
    'morningTrivia': true,
    'prayer': true,
    'services': true,
    'trivia': false,
  };
  static const pushTopics = ['live', 'events', 'announcements', 'verse', 'morningTrivia'];

  /// Events (by key) whose sessions this member asked to be reminded about.
  final Set<String> eventReminders = {};
  bool askedNotifications = false;

  /// Where "Add to calendar" puts events on this phone: 'apple', 'google', or null to ask each time.
  String? calendarChoice;

  void setCalendarChoice(String? choice) {
    calendarChoice = choice;
    _store.write('calendar', choice);
    notifyListeners();
  }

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
    } catch (err, st) {
      logQuietly('app_state:694', err, st);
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
    } catch (err, st) {
      logQuietly('app_state:706', err, st);
    }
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
    } catch (err, st) {
      logQuietly('app_state:718', err, st);
    }
    notifyListeners();
    return allowed;
  }

  /// Admins: registers this phone, then asks the server to send it one test notification.
  Future<TestPushResult> sendTestNotification() async {
    try {
      await syncPush();
    } catch (err, st) {
      logQuietly('app_state:727', err, st);
    }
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
    // Every phone: what the elders mark Important (Notify phones) reaches it.
    await notifications.setTopic('all', true);
    if (token != null && user != null) {
      try {
        await repo.savePushToken(token, prayer: notify['prayer'] ?? true);
      } catch (err, st) {
        logQuietly('app_state:742', err, st);
      }
    }
  }

  /// Services this member wants no reminders for (by name), e.g. the youth meeting.
  Set<String> mutedServices = {};

  /// The services the phone knows (for the per-service switches in Notifications).
  List<ChurchService> get knownServices => List.unmodifiable(_services);

  void setServiceMuted(String name, bool muted) {
    muted ? mutedServices.add(name) : mutedServices.remove(name);
    _store.write('mutedServices', mutedServices.toList()..sort());
    notifyListeners();
    scheduleServiceReminders(_services).ignore();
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
        if (mutedServices.contains(s.name)) continue;
        for (final start in upcomingStarts(s.schedule, at, days: 7)) {
          if (replacementOn(s, start, services, _events) != null) continue;
          for (final r in serviceReminders(s, start)) {
            if (!r.when.isAfter(at)) continue;
            items.add(PlannedNotification(id: items.length, when: r.when, title: r.title, body: r.body, route: s.isRemote ? 'services' : 'home'));
          }
        }
      }
    }
    try {
      await notifications.replaceGroup('services', items);
    } catch (err, st) {
      logQuietly('app_state:780', err, st);
    }
  }

  /// The reminders for one time of [s] (Church admin › Services › Reminders, AD4).
  static List<({DateTime when, String title, String body})> serviceReminders(ChurchService s, DateTime start) {
    final how = s.isPhone
        ? (s.canJoin ? 'Tap to call in.' : 'The leader will call you.')
        : s.isOnline
            ? (s.canJoin ? 'Tap to join on ${s.platformName}.' : 'Online on ${s.platformName}.')
            : 'See you at Bethel.';
    final at = _clock(start);
    return [
      for (final k in s.reminders)
        switch (k) {
          'dayBefore' => (
              when: DateTime(start.year, start.month, start.day - 1, 18),
              title: '${s.name} tomorrow',
              body: '${s.name} tomorrow, $at${s.isRemote ? '' : ' at Bethel'}. See you there!',
            ),
          'twoHours' => (when: start.subtract(const Duration(hours: 2)), title: '${s.name} at $at', body: 'In 2 hours. $how'),
          'start' => (when: start, title: '${s.name} is starting', body: how),
          _ => (when: start.subtract(const Duration(minutes: 30)), title: '${s.name} in 30 minutes', body: how),
        },
    ];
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
    } catch (err, st) {
      logQuietly('app_state:794', err, st);
    }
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
    } catch (err, st) {
      logQuietly('app_state:817', err, st);
    }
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
      updateNeeded.value = versionBelow(appVersion, next.minVersion);
      _store.write('church', next.toMap());
      notifyListeners();
    } catch (err, st) {
      logQuietly('app_state:836', err, st);
      // Offline: keep what we have.
    }
  }

  /// Church admin › Features › Lowest app version is newer than this app: "Please update".
  final updateNeeded = ValueNotifier<bool>(false);

  /// Church admins (custom claim `admin`, set with `npm run make-admin`) see the Admin section.
  bool isAdmin = false;

  /// Elders (custom claim `elder`, Church admin › Admins › Elder) see private prayer requests.
  bool isElder = false;

  Future<void> refreshAdmin() async {
    final who = _account;
    final asking = user;
    var admin = false;
    var elder = false;
    try {
      admin = asking != null && await repo.isAdmin();
    } catch (err, st) {
      logQuietly('app_state:854', err, st);
      admin = false;
    }
    try {
      elder = admin && await repo.isElder();
    } catch (err, st) {
      logQuietly('app_state:859', err, st);
      elder = false;
    }
    // The answer belongs to whoever asked: if they signed out (or someone else signed in)
    // meanwhile, drop it, so admin can never carry over to the next person.
    if (who != _account || !identical(asking, user)) return;
    if (admin != isAdmin || elder != isElder) {
      isAdmin = admin;
      isElder = elder;
      notifyListeners();
    }
  }

  // ------------------------------------------------------------ Notes
  /// Saved on the phone; they'll sync to the member's account once Firebase is set up.
  final List<Note> notes = [];

  void _saveNotes() => _save('notes', [for (final n in notes) n.toJson()]);

  /// Adds or replaces a note. Empty notes are removed.
  /// [quiet]: saving while the person types (auto-save): no redraw, so the cursor stays put.
  void saveNote(Note note, {bool quiet = false}) {
    final had = notes.any((n) => n.id == note.id);
    notes.removeWhere((n) => n.id == note.id);
    if (!note.isEmpty) {
      final saved = note.copyWith(updated: DateTime.now());
      notes.add(saved);
      _pushNote(saved.toJson());
    } else if (had) {
      _pushNote(_deletedNote(note.id));
    }
    _saveNotes();
    if (!quiet) notifyListeners();
  }

  // Note groups (e.g. "Youth Retreat 2026" holding Day 1, Day 2, Day 3). Kept with the library,
  // so they follow the member to their other phones.

  NoteGroup? noteGroup(String? id) => id == null ? null : noteGroups.where((g) => g.id == id).firstOrNull;

  NoteGroup addNoteGroup(String name) {
    final g = NoteGroup(id: 'g${newNoteId()}', name: name.trim());
    noteGroups.add(g);
    _saveLibrary();
    notifyListeners();
    return g;
  }

  void renameNoteGroup(String id, String name) {
    final i = noteGroups.indexWhere((g) => g.id == id);
    if (i < 0 || name.trim().isEmpty) return;
    noteGroups[i] = NoteGroup(id: id, name: name.trim());
    _saveLibrary();
    notifyListeners();
  }

  /// Removes the group; its notes stay, outside any group.
  void deleteNoteGroup(String id) {
    noteGroups.removeWhere((g) => g.id == id);
    for (final n in notes.where((n) => n.groupId == id).toList()) {
      saveNote(n.copyWith(noGroup: true), quiet: true);
    }
    _saveLibrary();
    notifyListeners();
  }

  void deleteNote(String id, {bool quiet = false}) {
    notes.removeWhere((n) => n.id == id);
    _pushNote(_deletedNote(id)); // other phones drop it too
    _saveNotes();
    if (!quiet) notifyListeners();
  }

  /// Redraws screens showing notes (after a quiet save).
  void notesChanged() => notifyListeners();

  static Map<String, Object?> _deletedNote(String id) => {'id': id, 'deleted': true, 'updated': DateTime.now().toIso8601String()};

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

  /// Notifications this member swiped away, and the moment they last pressed Clear all
  /// (ms since epoch; 0: never). Both follow the member to their other phones.
  final Set<int> hiddenNotifications = {};
  int notificationsClearedAt = 0;

  bool get signedIn => user != null || guest;

  void signInAs(UserProfile profile) {
    user = profile;
    guest = false;
    _switchAccount(_accountFor(profile));
    _saveSession();
    notifyListeners();
    refreshAdmin();
    syncPush().ignore();
    syncAccount().ignore();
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
    } catch (err, st) {
      logQuietly('app_state:1012', err, st);
    }
    try {
      await repo.signOut(pushToken: token);
    } catch (err, st) {
      logQuietly('app_state:1015', err, st);
    }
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

  void _saveAppearance() {
    _save('appearance', {'theme': themeMode.name, 'textSize': textSize, 'bold': boldText});
    _saveLibrary(); // follows the member to their other phones
  }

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
    if (!guest) {
      final name = song.altTitle.isNotEmpty ? song.altTitle : song.title;
      yearLog.openedSong(song.id, song.number > 0 ? '${song.number} · $name' : name, appNow());
    }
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
    } catch (err, st) {
      logQuietly('app_state:1109', err, st);
      // The report didn't reach the church; it stays hidden on this phone.
    }
  }

  /// People this member blocked (account id → name): their comments and prayer requests are
  /// hidden on this member's phone. Unblock from You › Blocked people.
  final Map<String, String> blockedPeople = {};

  bool isBlocked(String authorId) => authorId.isNotEmpty && blockedPeople.containsKey(authorId);

  void blockPerson(String authorId, String name) {
    if (authorId.isEmpty) return;
    blockedPeople[authorId] = name.trim().isEmpty ? 'Member' : name.trim();
    _save('blockedPeople', Map<String, String>.of(blockedPeople));
    notifyListeners();
  }

  void unblockPerson(String authorId) {
    if (blockedPeople.remove(authorId) == null) return;
    _save('blockedPeople', Map<String, String>.of(blockedPeople));
    notifyListeners();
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
    yearLog.prayed(id, appNow());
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

  /// What the bell shows: not swiped away, and newer than the last Clear all.
  List<NotificationItem> visibleNotifications(List<NotificationItem> all) => [
        for (final n in all)
          if (!hiddenNotifications.contains(n.id) && n.at.millisecondsSinceEpoch > notificationsClearedAt) n,
      ];

  /// Swipe to remove one notification from this member's bell.
  void hideNotification(int id) {
    hiddenNotifications.add(id);
    // Only the newest few hundred matter: older ones have left the bell anyway (30 days).
    if (hiddenNotifications.length > 300) hiddenNotifications.remove(hiddenNotifications.first);
    readNotifications.add(id);
    _saveLibrary();
    notifyListeners();
  }

  /// Clear all: empties the bell up to now. New notifications show up as usual.
  void clearNotifications() {
    notificationsClearedAt = DateTime.now().millisecondsSinceEpoch;
    hiddenNotifications.clear();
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
