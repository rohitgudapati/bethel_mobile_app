import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart' show TargetPlatform, compute, debugPrint, defaultTargetPlatform, kIsWeb;
import 'package:google_sign_in/google_sign_in.dart';

import '../admin/admin_store.dart';
import '../admin/firebase_admin_store.dart';
import '../app/app_check.dart';
import '../app/church_settings.dart';
import '../home/schedule.dart' show ScheduleRule, scheduleRules;
import '../app/clock.dart';
import '../app/config.dart';
import '../prayer/prayer_safety.dart';
import '../app/account_sync.dart';
import '../prayer/private_prayer.dart';
import 'trivia_stats.dart';
import 'daily_verses.dart';
import 'models.dart';
import 'repository.dart';
import '../app/log.dart';
import '../firebase_options.dart';

/// Reads and writes church content in Firebase (see `backend/`).
///
/// Collections: church, videos (synced from YouTube), events, services,
/// ministries, songBooks, songs, verses, prayerRequests, prayerContacts,
/// serviceRequests, books, pictures, readingPlan, users.
///
/// The UI models use `int` ids, so each Firestore document id is mapped to a
/// stable int ([_key]) and remembered here to turn it back into a document id.
class FirebaseRepository implements BethelRepository {
  FirebaseRepository({FirebaseFirestore? db, FirebaseAuth? auth})
      : _db = db ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance,
        _ids = {},
        _opts = const GetOptions();

  /// Reads answered from Firestore's copy on the phone only (see [phoneCopy]); shares the ids.
  FirebaseRepository._onPhone(FirebaseRepository live)
      : _db = live._db,
        _auth = live._auth,
        _ids = live._ids,
        _opts = const GetOptions(source: Source.cache);

  /// Server first (the default), or the phone's copy only.
  final GetOptions _opts;
  bool get _onPhoneOnly => _opts.source == Source.cache;

  @override
  BethelRepository? get phoneCopy => _onPhoneOnly ? this : (_phone ??= FirebaseRepository._onPhone(this));
  FirebaseRepository? _phone;

  final FirebaseFirestore _db;
  final FirebaseAuth _auth;
  final Map<int, String> _ids;

  /// Stable 31-bit FNV-1a hash of a document id.
  int _key(String docId) {
    var h = 0x811c9dc5;
    for (final c in docId.codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0x7fffffff;
    }
    _ids[h] = docId;
    return h;
  }

  String _doc(int key) {
    final id = _ids[key];
    if (id == null) throw StateError('Unknown item. Please refresh and try again.');
    return id;
  }

  /// Guests get an anonymous account so they can post prayer requests.
  Future<String> _uid() async {
    final u = _auth.currentUser ?? (await _auth.signInAnonymously()).user!;
    return u.uid;
  }

  static String _s(Map<String, dynamic> m, String k, [String fallback = '']) {
    final v = m[k];
    return v == null ? fallback : '$v';
  }

  /// A server date as the church's wall-clock time (clock.dart [appNow]), so it compares with now.
  static DateTime _date(Object? v) {
    final d = v is Timestamp ? v.toDate() : (v is DateTime ? v : DateTime.now());
    return churchClock ? toChicago(d) : d;
  }

  static String _duration(int sec) {
    if (sec <= 0) return '';
    if (sec < 60) return '0:${sec.toString().padLeft(2, '0')}';
    if (sec < 3600) return sec < 600 ? '${sec ~/ 60}:${(sec % 60).toString().padLeft(2, '0')}' : '${sec ~/ 60} min';
    return '${sec ~/ 3600}h ${(sec % 3600) ~/ 60}m';
  }

  static String _watchUrl(String id) => 'https://www.youtube.com/watch?v=$id';

  // ------------------------------------------------------------------ auth

  UserProfile _profile(User u) => UserProfile(
        name: u.displayName?.isNotEmpty == true ? u.displayName! : (u.email ?? 'Friend').split('@').first,
        email: u.email ?? '',
      );

  @override
  Future<UserProfile> signIn(String email, String password) async {
    try {
      final cred = await _auth.signInWithEmailAndPassword(email: email.trim(), password: password);
      return _profile(cred.user!);
    } on FirebaseAuthException catch (e) {
      throw _authMessage(e);
    }
  }

  @override
  Future<UserProfile> signUp(String name, String email, String password) async {
    try {
      final cred = await _auth.createUserWithEmailAndPassword(email: email.trim(), password: password);
      await cred.user!.updateDisplayName(name.trim());
      await _db.doc('users/${cred.user!.uid}').set({
        'name': name.trim(),
        'email': email.trim(),
        'createdAt': FieldValue.serverTimestamp(),
      });
      return UserProfile(name: name.trim(), email: email.trim());
    } on FirebaseAuthException catch (e) {
      throw _authMessage(e);
    }
  }

  // Phone sign-in. The web uses reCAPTCHA + ConfirmationResult; Android/iOS use a verification id.
  ConfirmationResult? _webConfirmation;
  String? _verificationId;
  String _pendingPhone = '';

  @override
  Future<void> sendPhoneCode(String phone) async {
    _pendingPhone = phone;
    _webConfirmation = null;
    _verificationId = null;
    try {
      if (kIsWeb) {
        _webConfirmation = await _auth.signInWithPhoneNumber(phone);
        return;
      }
      final sent = Completer<void>();
      await _auth.verifyPhoneNumber(
        phoneNumber: phone,
        // Android can read the SMS itself and sign in straight away.
        verificationCompleted: (cred) async {
          await _auth.signInWithCredential(cred);
          if (!sent.isCompleted) sent.complete();
        },
        verificationFailed: (e) {
          if (!sent.isCompleted) sent.completeError(_authMessage(e));
        },
        codeSent: (id, _) {
          _verificationId = id;
          if (!sent.isCompleted) sent.complete();
        },
        codeAutoRetrievalTimeout: (id) => _verificationId ??= id,
      );
      await sent.future;
    } on FirebaseAuthException catch (e) {
      throw _authMessage(e);
    }
  }

  @override
  Future<UserProfile> verifyPhoneCode(String code, {String name = ''}) async {
    try {
      final UserCredential cred;
      if (_webConfirmation != null) {
        cred = await _webConfirmation!.confirm(code.trim());
      } else if (_verificationId != null) {
        cred = await _auth
            .signInWithCredential(PhoneAuthProvider.credential(verificationId: _verificationId!, smsCode: code.trim()));
      } else if (_auth.currentUser?.phoneNumber != null) {
        return await _phoneProfile(_auth.currentUser!, name); // auto-verified on Android
      } else {
        throw 'Please request a code first.';
      }
      return await _phoneProfile(cred.user!, name);
    } on FirebaseAuthException catch (e) {
      throw _authMessage(e);
    }
  }

  /// iPhone: Google's own sign-in (asks for google.com, not firebaseapp.com). Android and the
  /// web keep Firebase's Google sign-in.
  static bool get _nativeGoogle => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  static Future<void>? _googleInit;

  /// A Firebase credential from Google's own sign-in sheet.
  Future<AuthCredential> _googleCredential() async {
    final g = GoogleSignIn.instance;
    try {
      await (_googleInit ??= g.initialize(clientId: DefaultFirebaseOptions.ios.iosClientId));
      final account = await g.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null) throw 'Sign in with Google failed. Please try again.';
      return GoogleAuthProvider.credential(idToken: idToken);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) throw 'Sign in with Google was cancelled.';
      logQuietly('firebase_repository:googleNative', e, StackTrace.current);
      throw 'Sign in with Google failed. Please try again.';
    }
  }

  @override
  Future<UserProfile> signInWithProvider(String provider) async {
    // Firebase console: enable Apple and Google under Authentication > Sign-in method.
    // iOS: add the "Sign in with Apple" capability in Xcode.
    // Apple shares the email and name only when asked for, and only the first time someone
    // signs in to the app with Apple. (People can still choose "Hide My Email".)
    final AuthProvider p = provider == 'apple'
        ? (AppleAuthProvider()
          ..addScope('email')
          ..addScope('name'))
        : GoogleAuthProvider();
    try {
      final cred = kIsWeb
          ? await _auth.signInWithPopup(p)
          : (provider == 'google' && _nativeGoogle
              ? await _auth.signInWithCredential(await _googleCredential())
              : await _auth.signInWithProvider(p));
      final u = cred.user!;
      await _db.doc('users/${u.uid}').set(
          {'email': u.email ?? '', 'provider': provider, 'lastSignIn': FieldValue.serverTimestamp()}, SetOptions(merge: true));
      // New members have no display name yet; the sign-in card then asks for it.
      return UserProfile(name: u.displayName ?? '', email: u.email ?? '');
    } on FirebaseAuthException catch (e) {
      throw _authMessage(e);
    }
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (e) {
      throw _authMessage(e);
    }
  }

  @override
  Future<UserProfile> updateName(String name) async {
    final u = _auth.currentUser;
    if (u == null) throw 'Please sign in again.';
    await u.updateDisplayName(name.trim());
    await _db.doc('users/${u.uid}').set({'name': name.trim()}, SetOptions(merge: true));
    return UserProfile(name: name.trim(), email: u.email ?? '', phone: u.phoneNumber ?? '');
  }

  @override
  Future<ProfileDetails> profileDetails() async {
    final u = _auth.currentUser;
    if (u == null) return const ProfileDetails();
    final d = (await _db.doc('users/${u.uid}').get()).data() ?? const <String, dynamic>{};
    final b = d['birthday'];
    return ProfileDetails(
      email: (d['email'] as String?) ?? u.email ?? '',
      birthday: b is Timestamp ? b.toDate() : (b is String ? DateTime.tryParse(b) : null),
      showOnLeaderboard: d['showOnLeaderboard'] != false,
      celebrate: d['celebrate'] != false,
      photoUrl: (d['photoUrl'] as String?) ?? '',
      celebrateAnniversary: d['celebrateAnniversary'] != false,
      celebrateChildren: d['celebrateChildren'] != false,
      married: d['family'] is Map && (d['family'] as Map)['married'] == true,
      parent: d['family'] is Map && (d['family'] as Map)['parent'] == true,
    );
  }

  @override
  Future<void> setCelebrate(bool on) => setCelebration('celebrate', on);

  @override
  Future<void> setCelebration(String field, bool on) async {
    if (!const ['celebrate', 'celebrateAnniversary', 'celebrateChildren'].contains(field)) throw ArgumentError(field);
    final uid = await _uid();
    await _db.doc('users/$uid').set({field: on, 'updatedAt': FieldValue.serverTimestamp()}, SetOptions(merge: true));
  }

  @override
  Future<String> setProfilePhoto(List<int>? jpeg) async {
    final u = _auth.currentUser;
    if (u == null) throw 'Sign in first.';
    final bucket = Firebase.app().options.storageBucket;
    if (bucket == null || bucket.isEmpty) throw 'Firebase Storage is not set up yet.';
    final userDoc = _db.doc('users/${u.uid}');
    final old = '${(await userDoc.get()).data()?['photoUrl'] ?? ''}';
    final auth = {'Authorization': 'Firebase ${await u.getIdToken()}'};
    var url = '';
    if (jpeg != null) {
      // A new name each time, so phones never show a stale copy (storage.rules: users/{uid}/photo-N.jpg).
      final name = 'users/${u.uid}/photo-${DateTime.now().millisecondsSinceEpoch}.jpg';
      final res = await http
          .post(Uri.https('firebasestorage.googleapis.com', '/v0/b/$bucket/o', {'name': name}), headers: {...auth, 'Content-Type': 'image/jpeg'}, body: jpeg)
          .timeout(const Duration(seconds: 60));
      if (res.statusCode != 200) throw 'The photo could not be uploaded (${res.statusCode}).';
      final token = '${(jsonDecode(res.body) as Map<String, dynamic>)['downloadTokens'] ?? ''}'.split(',').first;
      url = 'https://firebasestorage.googleapis.com/v0/b/$bucket/o/${Uri.encodeComponent(name)}?alt=media&token=$token';
    }
    await userDoc.set({'photoUrl': url.isEmpty ? null : url, 'photoUpdated': FieldValue.serverTimestamp()}, SetOptions(merge: true));
    // The old photo goes for good.
    final oldName = RegExp(r'/o/([^?]+)').firstMatch(old)?.group(1);
    if (oldName != null && Uri.decodeComponent(oldName).startsWith('users/${u.uid}/')) {
      await http.delete(Uri.parse('https://firebasestorage.googleapis.com/v0/b/$bucket/o/$oldName'), headers: auth).catchError((Object _) => http.Response('', 0));
    }
    return url;
  }

  BirthdayPromise _promise(String id, Map<String, dynamic> m) => BirthdayPromise(
        year: int.tryParse(id.split('-').first) ?? appNow().year,
        month: (m['month'] as num?)?.toInt() ?? 1,
        day: (m['day'] as num?)?.toInt() ?? 1,
        ref: '${m['ref'] ?? ''}',
        text: '${m['text'] ?? ''}',
        word: '${m['word'] ?? ''}',
        signed: '${m['signed'] ?? ''}',
        thanked: m['thanked'] == true,
        key: id,
        kind: const ['child', 'anniversary'].contains(m['kind']) ? '${m['kind']}' : 'birthday',
        forName: '${m['forName'] ?? ''}',
        age: (m['age'] as num?)?.toInt(),
        years: (m['years'] as num?)?.toInt(),
        photoUrls: [for (final u in (m['photoUrls'] is List ? m['photoUrls'] as List : const [])) if (u is String && u.isNotEmpty) u],
        hasApp: m['hasApp'] != false,
      );

  @override
  Future<List<BirthdayPromise>> celebrationsToday() async {
    final u = _auth.currentUser;
    if (u == null || u.isAnonymous) return const [];
    final now = appNow();
    // This year's copies only (ids start with the year), then those for today.
    final snap = await _db
        .collection('users/${u.uid}/promises')
        .where(FieldPath.documentId, isGreaterThanOrEqualTo: '${now.year}')
        .where(FieldPath.documentId, isLessThan: '${now.year + 1}')
        .get(_opts);
    return [
      for (final d in snap.docs)
        if (_promise(d.id, d.data()) case final p when p.year == now.year && p.isOn(now)) p,
    ]..sort((a, b) => a.order != b.order ? a.order.compareTo(b.order) : a.forName.compareTo(b.forName));
  }

  @override
  Future<List<BirthdayPromise>> myPromises() async {
    final u = _auth.currentUser;
    if (u == null || u.isAnonymous) return const [];
    final snap = await _db.collection('users/${u.uid}/promises').get(_opts);
    final now = appNow();
    return [
      for (final d in snap.docs)
        if (_promise(d.id, d.data()) case final p when p.hasPromise && !DateTime(p.year, p.month, p.day).isAfter(now)) p,
    ]..sort((a, b) => b.year.compareTo(a.year));
  }

  @override
  Future<void> thankPromise(String key) async {
    final uid = await _uid();
    await _db.doc('users/$uid/promises/$key').update({'thanked': true});
  }

  @override
  Future<UserProfile> updateProfile({required String name, String email = '', DateTime? birthday, bool showOnLeaderboard = true}) async {
    final u = _auth.currentUser;
    if (u == null) throw 'Please sign in again.';
    final clean = name.trim();
    if (clean != (u.displayName ?? '')) await u.updateDisplayName(clean);
    // answerQuiz (and onQuizAnswer for older builds) reads the name from here; onUserProfileWritten keeps this week's board in step.
    await _db.doc('users/${u.uid}').set({
      'name': clean,
      'email': email.trim(),
      'birthday': birthday == null
          ? FieldValue.delete()
          : '${birthday.year.toString().padLeft(4, '0')}-${birthday.month.toString().padLeft(2, '0')}-${birthday.day.toString().padLeft(2, '0')}',
      'showOnLeaderboard': showOnLeaderboard,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    return UserProfile(name: clean, email: u.email ?? '', phone: u.phoneNumber ?? '');
  }

  @override
  String get deleteConfirmedBy {
    final ids = {for (final p in _auth.currentUser?.providerData ?? const <UserInfo>[]) p.providerId};
    if (ids.contains('apple.com') && !kIsWeb) return 'apple';
    if (ids.contains('google.com')) return 'google';
    return '';
  }

  @override
  Future<void> deleteAccount() async {
    final u = _auth.currentUser;
    if (u == null) throw 'Please sign in again.';
    final providers = {for (final p in u.providerData) p.providerId};
    try {
      // Sign in with Apple: Apple requires apps to disconnect the account from the person's
      // Apple ID when it is deleted. Confirming with Apple once gives a fresh code to revoke it,
      // and the recent sign-in Firebase needs for deleting.
      if (providers.contains('apple.com') && !kIsWeb) {
        final cred = await u.reauthenticateWithProvider(AppleAuthProvider());
        final code = cred.additionalUserInfo?.authorizationCode;
        if (code != null && code.isNotEmpty) {
          try {
            await _auth.revokeTokenWithAuthorizationCode(code);
          } catch (e) {
            // Never leave the person stuck with an account they asked to delete.
            debugPrint('Apple token revoke failed: $e');
          }
        }
      }
      // Deleting the sign-in also runs onUserDeleted on the server, which removes the
      // member's profile, trivia scores, answers and prayer requests.
      await u.delete();
    } on FirebaseAuthException catch (e) {
      if (e.code == 'requires-recent-login' && providers.contains('google.com')) {
        // Confirm with Google once, then delete.
        final p = GoogleAuthProvider();
        try {
          if (kIsWeb) {
            await u.reauthenticateWithPopup(p);
          } else if (_nativeGoogle) {
            await u.reauthenticateWithCredential(await _googleCredential());
          } else {
            await u.reauthenticateWithProvider(p);
          }
          await u.delete();
          return;
        } on FirebaseAuthException catch (e2) {
          throw _authMessage(e2);
        }
      }
      if (e.code == 'requires-recent-login') {
        // Phone or email sign-in from a while ago: the server deletes it (Apple wants deleting
        // to work without signing in again).
        await _callable('deleteMyAccount', const {});
        await _auth.signOut();
        return;
      }
      if (e.code == 'canceled' || e.code == 'web-context-canceled' || e.code == 'user-cancelled') {
        throw 'Your account was not deleted.';
      }
      throw _authMessage(e);
    }
  }

  Future<UserProfile> _phoneProfile(User u, String name) async {
    final phone = u.phoneNumber ?? _pendingPhone;
    if (name.trim().isNotEmpty && (u.displayName ?? '').isEmpty) {
      await u.updateDisplayName(name.trim());
      await _db.doc('users/${u.uid}').set(
          {'name': name.trim(), 'phone': phone, 'createdAt': FieldValue.serverTimestamp()}, SetOptions(merge: true));
    }
    final display = (u.displayName ?? '').isNotEmpty ? u.displayName! : name.trim();
    return UserProfile(name: display.isEmpty ? 'Friend' : display, email: u.email ?? '', phone: phone);
  }

  String _authMessage(FirebaseAuthException e) => switch (e.code) {
        'invalid-phone-number' => 'Please enter a valid phone number, including the country code.',
        'invalid-verification-code' => 'That code isn\'t right. Please check the text and try again.',
        'session-expired' || 'code-expired' => 'That code has expired. Please send a new one.',
        'too-many-requests' => 'Too many attempts. Please wait a little and try again.',
        'invalid-credential' || 'wrong-password' || 'user-not-found' => 'That email and password don\'t match.',
        'email-already-in-use' => 'An account with this email already exists. Try signing in.',
        'weak-password' => 'Please choose a password with at least 6 characters.',
        'invalid-email' => 'Please enter a valid email address.',
        'network-request-failed' => 'No internet connection. Please try again.',
        _ => e.message ?? 'Sign in failed.',
      };

  // ------------------------------------------------------------------ church

  @override
  Future<Map<String, dynamic>> churchSettings() async => (await _db.doc('church/info').get()).data() ?? const {};

  @override
  late final AdminStore admin = FirebaseAdminStore(_db, _auth, uploadFile: uploadFile, call: _callable);

  @override
  Future<ChurchInfo> churchInfo() async {
    final m = (await _db.doc('church/info').get()).data() ?? const {};
    return ChurchInfo(
      name: _s(m, 'name', AppConfig.churchName),
      address: _s(m, 'address', AppConfig.churchCity),
      country: _s(m, 'country', 'United States'),
      phone: _s(m, 'phone'),
      email: _s(m, 'email'),
    );
  }

  DailyVerse _verse(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data()!;
    return DailyVerse(
      id: _key(d.id),
      date: _date(m['date']),
      text: m['text'] as String?,
      reference: m['reference'] as String?,
      image: m['image'] as String?,
      likes: (m['likes'] as num?)?.toInt() ?? 0,
      shares: (m['shares'] as num?)?.toInt() ?? 0,
      views: (m['views'] as num?)?.toInt() ?? 0,
    );
  }

  /// The verse an admin published for today, otherwise the built-in verse for today's
  /// date (daily_verses.dart). Either way it changes every day by itself.
  @override
  Future<DailyVerse> todayVerse() async {
    // The church's day (Chicago), so every member sees the same verse wherever they are.
    final now = chicagoNow();
    final start = DateTime(now.year, now.month, now.day);
    final from = chicagoDayStart(start.year, start.month, start.day);
    final to = chicagoDayStart(start.year, start.month, start.day + 1);
    final q = await _db
        .collection('verses')
        .where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(from))
        .where('date', isLessThan: Timestamp.fromDate(to))
        .limit(1)
        .get(_opts);
    if (q.docs.isNotEmpty) return _verse(q.docs.first);

    // Likes for the built-in verse are stored under verses/day-YYYY-MM-DD.
    final dayId = 'day-${start.year}-${start.month.toString().padLeft(2, '0')}-${start.day.toString().padLeft(2, '0')}';
    final counts = (await _db.doc('verses/$dayId').get(_opts)).data() ?? const {};
    final v = builtInVerse(now);
    return DailyVerse(
      id: _key(dayId),
      date: v.date,
      text: v.text,
      reference: v.reference,
      likes: (counts['likes'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  /// The last 30 days, newest first: the verse a pastor set for that day, otherwise the list's verse.
  Future<List<DailyVerse>> verseArchive() async {
    final now = chicagoNow();
    final today = DateTime(now.year, now.month, now.day);
    final from = today.subtract(const Duration(days: 29));
    final q = await _db
        .collection('verses')
        .where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(chicagoDayStart(from.year, from.month, from.day)))
        .where('date', isLessThan: Timestamp.fromDate(chicagoDayStart(today.year, today.month, today.day + 1)))
        .get();
    final set = {
      for (final v in q.docs.map(_verse))
        () {
          final c = toChicago(v.date);
          return DateTime(c.year, c.month, c.day);
        }(): v,
    };
    return [
      for (var i = 0; i < 30; i++)
        () {
          final day = today.subtract(Duration(days: i));
          return set[day] ?? builtInVerse(day);
        }(),
    ];
  }

  @override
  Future<void> likeVerse(int id, bool liked) async {
    final ref = _db.doc('verses/${_doc(id)}/likes/${await _uid()}');
    liked ? await ref.set({}) : await ref.delete();
  }

  @override
  Future<void> shareVerse(int id) async {}

  // ------------------------------------------------------------------ YouTube videos

  @override
  Future<List<LiveStream>> liveStreams() async {
    final m = (await _db.doc('church/live').get(_opts)).data();
    if (m == null || m['status'] == 'none' || m['videoId'] == null) return const [];
    final id = m['videoId'] as String;
    final parsed = m['scheduledStart'] == null ? null : DateTime.tryParse('${m['scheduledStart']}');
    final start = parsed == null ? null : (churchClock ? toChicago(parsed) : parsed);
    return [
      LiveStream(
        id: _key('live-$id'),
        title: _s(m, 'title', 'Live service'),
        description: m['status'] == 'live'
            ? (m['viewers'] != null ? '${m['viewers']} watching now' : 'Live now')
            : (start == null ? 'Starting soon' : 'Starts ${_when(start.toLocal())}'),
        image: _s(m, 'thumbnail', 'assets/church.jpg'),
        youtubeUrl: _watchUrl(id),
        youtubeId: id,
        isLive: m['status'] == 'live',
        scheduledStart: start,
      ),
    ];
  }

  static String _when(DateTime d) {
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return '${days[d.weekday - 1]} at $h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
  }

  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> _videos(String kind, {int limit = 50}) async {
    final q = await _db
        .collection('videos')
        .where('kind', isEqualTo: kind)
        .orderBy('publishedAt', descending: true)
        .limit(limit)
        .get();
    return q.docs.where((d) => d.data()['hidden'] != true && d.data()['removed'] != true).toList();
  }

  @override
  Future<List<VideoPlaylist>> playlists() async {
    final q = await _db.collection('playlists').where('removed', isEqualTo: false).orderBy('position').get(_opts);
    return [
      for (final d in q.docs)
        if (d.data()['hidden'] != true && ((d.data()['itemCount'] as num?) ?? 0) > 0)
          VideoPlaylist(
            id: d.id,
            title: _s(d.data(), 'title', 'Playlist'),
            thumbnail: _s(d.data(), 'thumbnail'),
            count: ((d.data()['itemCount'] as num?) ?? 0).toInt(),
            kind: _s(d.data(), 'kind', 'series'),
          ),
    ];
  }

  ChannelVideo _video(QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data();
    return ChannelVideo(
      id: d.id,
      title: _s(m, 'title'),
      thumbnail: _s(m, 'thumbnail'),
      published: _date(m['publishedAt']),
      duration: _duration((m['durationSec'] as num?)?.toInt() ?? 0),
      description: _s(m, 'description'),
      preacher: _s(m, 'preacher'),
      embeddable: m['embeddable'] != false,
      // An admin's label wins at once (the sync copies it into `kind` on its next run).
      type: _s(m, 'typeOverride', _s(m, 'kind', _s(m, 'type', 'sermon'))),
      liveRecording: m['isStreamRecording'] == true,
      needsLabel: m['confidence'] == 'unsure' && _s(m, 'typeOverride').isEmpty,
    );
  }

  @override
  Future<List<ChannelVideo>> recentVideos({int limit = 12}) async {
    final q = await _db.collection('videos').orderBy('publishedAt', descending: true).limit(limit).get(_opts);
    return [for (final d in q.docs) if (d.data()['hidden'] != true && d.data()['removed'] != true) _video(d)];
  }

  Future<List<ChannelVideo>> _byRecording(bool live, int limit) async {
    final q = await _db
        .collection('videos')
        .where('isStreamRecording', isEqualTo: live)
        .orderBy('publishedAt', descending: true)
        .limit(limit)
        .get();
    return [for (final d in q.docs) if (d.data()['hidden'] != true && d.data()['removed'] != true) _video(d)];
  }

  @override
  Future<List<ChannelVideo>> liveRecordings({int limit = 60}) => _byRecording(true, limit);

  @override
  Future<List<ChannelVideo>> uploads({int limit = 120}) => _byRecording(false, limit);

  @override
  Future<List<ChannelVideo>> playlistVideos(String playlistId, {int limit = 50}) async {
    final q = await _db
        .collection('videos')
        .where('playlistIds', arrayContains: playlistId)
        .orderBy('publishedAt', descending: true)
        .limit(limit)
        .get();
    return [for (final d in q.docs) if (d.data()['hidden'] != true && d.data()['removed'] != true) _video(d)];
  }

  @override
  Future<ChannelVideo?> latestService() async {
    final q = await _db
        .collection('videos')
        .where('isStreamRecording', isEqualTo: true)
        .orderBy('publishedAt', descending: true)
        .limit(5)
        .get();
    final docs = q.docs.where((d) => d.data()['hidden'] != true && d.data()['removed'] != true);
    return docs.isEmpty ? null : _video(docs.first);
  }

  @override
  Future<List<Sermon>> sermons() async => (await _videos('sermon')).map((d) {
        final m = d.data();
        return Sermon(
          id: _key(d.id),
          title: _s(m, 'title', 'Sermon'),
          preacher: _s(m, 'preacher'),
          date: _date(m['publishedAt']),
          image: _s(m, 'thumbnail', 'assets/sermon-hero.png'),
          videoUrl: _watchUrl(d.id),
          youtubeId: d.id,
          description: _s(m, 'description'),
          series: (m['seriesOverride'] ?? m['series']) as String?,
          duration: _duration((m['durationSec'] as num?)?.toInt() ?? 0),
        );
      }).toList();

  Future<List<MediaItem>> _media(String kind) async => (await _videos(kind)).map((d) {
        final m = d.data();
        return MediaItem(
          id: _key(d.id),
          title: _s(m, 'title'),
          info: _s(m, 'description').split('\n').first,
          image: _s(m, 'thumbnail', 'assets/videoimage.png'),
          videoUrl: _watchUrl(d.id),
          youtubeId: d.id,
          duration: _duration((m['durationSec'] as num?)?.toInt() ?? 0),
        );
      }).toList();

  @override
  Future<List<MediaItem>> shorts() => _media('short');

  @override
  Future<List<MediaItem>> interviews() => _media('interview');

  @override
  Future<List<MediaItem>> testimonies() => _media('testimony');

  @override
  Future<List<SermonComment>> sermonComments(int sermonId) async {
    final q = await _db.collection('videos/${_doc(sermonId)}/comments').orderBy('createdAt').limit(200).get();
    final me = _auth.currentUser?.uid;
    return q.docs
        // Hidden by an admin or after reports: kept for Church admin, not shown in the app.
        .where((d) => d.data()['hidden'] != true)
        .map((d) => SermonComment(
            id: d.id,
            name: _s(d.data(), 'name', 'Member'),
            text: _s(d.data(), 'text'),
            at: _date(d.data()['createdAt']),
            isMine: me != null && d.data()['uid'] == me,
            authorId: _s(d.data(), 'uid')))
        .toList();
  }

  @override
  Future<void> addSermonComment(int sermonId, String text) async {
    final u = _auth.currentUser;
    if (u == null || u.isAnonymous) throw 'Sign in to leave a comment.';
    await _db.collection('videos/${_doc(sermonId)}/comments').add({
      'uid': u.uid,
      'name': _profile(u).name,
      'text': text.trim(),
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> reportSermonComment(int sermonId, String commentId) async {
    final u = _auth.currentUser;
    if (u == null || u.isAnonymous) throw 'Sign in to report a comment.';
    await _db.doc('videos/${_doc(sermonId)}/comments/$commentId/reports/${u.uid}').set({'at': FieldValue.serverTimestamp()});
  }

  @override
  Future<void> hideSermonComment(int sermonId, SermonComment comment) => admin.save(
        'videos/${_doc(sermonId)}/comments',
        comment.id,
        {'hidden': true, 'hiddenReason': 'Hidden by an admin', 'needsReview': false},
        summary: 'Hid a comment from ${comment.name}',
      );

  @override
  Future<void> deleteSermonComment(int sermonId, SermonComment comment) =>
      admin.remove('videos/${_doc(sermonId)}/comments', comment.id, summary: 'Deleted a comment from ${comment.name}');

  // ------------------------------------------------------------------ church life

  @override
  Future<List<ChurchEvent>> events({bool drafts = false}) async {
    final today = DateTime.now();
    // A month back, so a multi-day event that started earlier is still found while it runs.
    final from = DateTime(today.year, today.month, today.day).subtract(const Duration(days: 31));
    final q = await _db.collection('events').where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(from)).orderBy('date').limit(80).get(_opts);
    final midnight = DateTime(today.year, today.month, today.day);
    return q.docs.map((d) => eventFromDoc(d.id, d.data())).where((e) => !e.lastDay.isBefore(midnight) && (drafts || !e.draft)).toList();
  }

  /// One `events` document. Banner fields are optional; see backend/README.md › Event banners.
  ChurchEvent eventFromDoc(String id, Map<String, dynamic> m) {
    DateTime? opt(String k) => m[k] == null ? null : _date(m[k]);
    return ChurchEvent(
      id: _key(id),
      docId: id,
      title: _s(m, 'title', 'Event'),
      date: _date(m['date']),
      time: _s(m, 'time'),
      venue: _s(m, 'venue'),
      description: _s(m, 'description'),
      image: _s(m, 'image', _s(m, 'banner', 'assets/church.jpg')),
      speakers: List<String>.from(m['speakers'] as List? ?? const []),
      category: _s(m, 'category', 'Event'),
      endDate: opt('endDate'),
      banner: _s(m, 'banner'),
      showFrom: opt('showFrom'),
      speakerTitle: _s(m, 'speakerTitle'),
      theme: _s(m, 'theme'),
      albumId: _s(m, 'albumId'),
      bannerHidden: m['bannerHidden'] == true,
      draft: m['draft'] == true,
      rsvp: m['rsvp'] == true,
      onHome: m['onHome'] is bool ? m['onHome'] as bool : null,
      insteadOf: m['insteadOf'] is List ? [for (final x in m['insteadOf'] as List) '$x'] : null,
      rsvpComing: ((m['rsvpCounts'] as Map?)?['coming'] as num?)?.toInt() ?? 0,
      rsvpMaybe: ((m['rsvpCounts'] as Map?)?['maybe'] as num?)?.toInt() ?? 0,
      sessions: [
        for (final x in (m['sessions'] as List? ?? const []))
          if (x is Map && x['start'] != null) EventSession(title: '${x['title'] ?? ''}', start: _date(x['start'])),
      ]..sort((a, b) => a.start.compareTo(b.start)),
    );
  }

  @override
  Future<List<ChurchService>> services() async {
    final q = await _db.collection('services').orderBy('order').get(_opts);
    // Paused services (e.g. over the summer) stay in Church admin but leave the app.
    // A one-time service leaves the app once it's over.
    final now = appNow();
    return q.docs
        .where((d) => d.data()['paused'] != true && !(ScheduleRule.ofService(d.data())?.isOver(now) ?? false))
        .map((d) {
      final m = d.data();
      final rule = ScheduleRule.ofService(m);
      if (rule != null) scheduleRules[_s(m, 'schedule')] = rule;
      return ChurchService(
        id: _key(d.id),
        name: _s(m, 'name'),
        description: _s(m, 'description'),
        schedule: _s(m, 'schedule'),
        image: _s(m, 'image', 'assets/church.jpg'),
        icon: IconDataRef.values.firstWhere((i) => i.name == m['icon'], orElse: () => IconDataRef.prayer),
        joinUrl: _s(m, 'joinUrl', _s(m, 'zoomUrl')),
        where: _s(m, 'where'),
        platform: _s(m, 'platform'),
        phone: _s(m, 'phone'),
        pin: _s(m, 'pin'),
        meetingId: _s(m, 'meetingId'),
        passcode: _s(m, 'passcode'),
        reminders: ChurchService.readReminders(m['reminders']),
        insteadOf: m['insteadOf'] is List ? [for (final x in m['insteadOf'] as List) '$x'] : null,
      );
    }).toList();
  }

  @override
  Future<void> bookService(int serviceId, {required String name, required String phone, required String note}) async {
    await _db.collection('serviceRequests').add({
      'uid': await _uid(),
      'serviceId': _doc(serviceId),
      'name': name,
      'phone': phone,
      'note': note,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<List<Ministry>> ministries() async {
    final q = await _db.collection('ministries').orderBy('order').get();
    return q.docs
        .map((d) => Ministry(
              id: _key(d.id),
              name: _s(d.data(), 'name'),
              info: _s(d.data(), 'info'),
              image: _s(d.data(), 'image', 'assets/ministriesimage.png'),
              meets: _s(d.data(), 'meets'),
            ))
        .toList();
  }

  @override
  Future<List<Elder>> elders() async {
    final q = await _db.collection('elders').orderBy('order').get();
    return q.docs
        .map((d) => Elder(
              id: _key(d.id),
              name: _s(d.data(), 'name'),
              role: _s(d.data(), 'role', 'Elder'),
              bio: _s(d.data(), 'bio'),
              image: _s(d.data(), 'image', 'assets/church/logo.png'),
              phone: _s(d.data(), 'phone'),
            ))
        .toList();
  }

  @override
  Future<List<Book>> books() async {
    final q = await _db.collection('books').get();
    return q.docs
        .map((d) => Book(
              id: _key(d.id),
              title: _s(d.data(), 'title'),
              author: _s(d.data(), 'author'),
              image: _s(d.data(), 'image', 'assets/bookimage3.png'),
              description: _s(d.data(), 'description'),
            ))
        .toList();
  }

  @override
  Future<List<GalleryAlbum>> galleryAlbums() async {
    final q = await _db.collection('galleryAlbums').orderBy('date', descending: true).limit(300).get();
    if (q.docs.isEmpty) {
      // Before albums: the old flat pictures, as one album.
      final pics = await pictures();
      if (pics.isEmpty) return const [];
      return [GalleryAlbum(id: 'legacy', title: 'Photos', date: DateTime.now(), cover: pics.first.image, photoCount: pics.length)];
    }
    return [
      for (final d in q.docs)
        if (d.data()['hidden'] != true)
          GalleryAlbum(
            id: d.id,
            title: _s(d.data(), 'title'),
            date: _date(d.data()['date']),
            cover: _s(d.data(), 'cover'),
            eventId: _s(d.data(), 'eventId'),
            photoCount: (d.data()['photoCount'] as num?)?.toInt() ?? 0,
            auto: d.data()['auto'] == true,
          ),
    ];
  }

  @override
  Future<List<GalleryPhoto>> galleryPhotos(String albumId) async {
    if (albumId == 'legacy') {
      return [for (final p in await pictures()) GalleryPhoto(id: '${p.id}', url: p.image, caption: p.caption)];
    }
    final q = await _db.collection('galleryPhotos').where('albumId', isEqualTo: albumId).orderBy('order').get();
    return [
      for (final d in q.docs) GalleryPhoto(id: d.id, url: _s(d.data(), 'url'), thumb: _s(d.data(), 'thumb'), caption: _s(d.data(), 'caption')),
    ];
  }

  @override
  Future<List<GalleryPicture>> pictures() async {
    final q = await _db.collection('pictures').orderBy('order').get();
    return q.docs
        .map((d) => GalleryPicture(id: _key(d.id), image: _s(d.data(), 'image'), caption: _s(d.data(), 'caption')))
        .toList();
  }

  // ------------------------------------------------------------------ songs

  /// Albums that aren't song books (special meetings, a youth camp), kept apart from book ids.
  final Set<int> _albumKeys = {};

  @override
  Future<List<Album>> albums() async {
    // Song books and albums at the same time (they used to load one after the other).
    final albumsQuery = _db.collection('albums').get().then<QuerySnapshot<Map<String, dynamic>>?>((q) => q, onError: (_) => null);
    final books = await _db.collection('songBooks').orderBy('order').get();
    for (final d in books.docs) {
      final url = d.data()['catalogUrl'], v = d.data()['catalogVersion'];
      if (url is String && url.isNotEmpty && v is num) _catalogs[d.id] = (url, v.toInt());
      _bookTitles[d.id] = _s(d.data(), 'title'); // so loading each book needs no extra read for its title
    }
    // The books' topics come with the same read: songTopics() uses them instead of reading
    // the song books a second time.
    _topicsFromBooks = _topicsOf(books.docs);
    final out = <Album>[
      for (final d in books.docs)
        Album(
          id: _key(d.id),
          title: _s(d.data(), 'title'),
          image: _s(d.data(), 'image', 'assets/church.jpg'),
          artist: d.data()['language'] == null ? '' : '${d.data()['language']} song book',
          language: _s(d.data(), 'language'),
          songCount: (d.data()['songCount'] as num?)?.toInt() ?? 0,
          isSongBook: true,
        ),
    ];
    try {
      final albums = await albumsQuery;
      if (albums == null) return out;
      final now = DateTime.now();
      for (final d in albums.docs) {
        final m = d.data();
        if (m['hidden'] == true) continue;
        final start = m['startDate'] == null ? null : _date(m['startDate']);
        final end = m['endDate'] == null ? start : _date(m['endDate']);
        final added = m['addedOn'] == null ? start : _date(m['addedOn']);
        final key = _key('album:${d.id}');
        _albumKeys.add(key);
        out.add(Album(
          id: key,
          docId: d.id,
          title: _s(m, 'title'),
          image: _s(m, 'image', 'assets/church.jpg'),
          artist: _s(m, 'subtitle'),
          songCount: (m['songIds'] as List?)?.length ?? 0,
          // New until a week after the meetings end (or 60 days after it was added).
          isNew: m['isNew'] as bool? ??
              (end != null ? now.isBefore(end.add(const Duration(days: 7))) : added != null && now.difference(added).inDays < 60),
          dates: _s(m, 'dates', start == null ? '' : _dateRange(start, end ?? start)),
          addedOn: added,
        ));
      }
    } catch (err, st) {
      logQuietly('firebase_repository:858', err, st);
      // No albums collection yet, or rules not deployed: show the song books only.
    }
    return out;
  }

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static String _dateRange(DateTime a, DateTime b) {
    final m1 = _months[a.month - 1], m2 = _months[b.month - 1];
    if (a.year == b.year && a.month == b.month) return a.day == b.day ? '$m1 ${a.day}, ${a.year}' : '$m1 ${a.day}–${b.day}, ${a.year}';
    if (a.year == b.year) return '$m1 ${a.day} – $m2 ${b.day}, ${a.year}';
    return '$m1 ${a.day}, ${a.year} – $m2 ${b.day}, ${b.year}';
  }

  @override
  Future<Map<String, List<Map<String, dynamic>>>> songTopics() async {
    final known = _topicsFromBooks;
    if (known != null) {
      _topicsFromBooks = null; // once: a later reload reads fresh
      return known;
    }
    return _topicsOf((await _db.collection('songBooks').get()).docs);
  }

  /// Topics kept from the last albums() read (see there).
  Map<String, List<Map<String, dynamic>>>? _topicsFromBooks;

  Map<String, List<Map<String, dynamic>>> _topicsOf(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) => {
        for (final d in docs)
          if (d.data()['topics'] is List && (d.data()['topics'] as List).isNotEmpty)
            _s(d.data(), 'title'): [for (final t in d.data()['topics'] as List) if (t is Map) Map<String, dynamic>.from(t)],
      };

  Song _song(DocumentSnapshot<Map<String, dynamic>> d, {String? bookTitle}) {
    final m = d.data()!;
    return Song(
      id: _key(d.id),
      number: (m['number'] as num?)?.toInt() ?? 0,
      title: _s(m, 'title'),
      altTitle: _s(m, 'altTitle'),
      reference: _s(m, 'reference'),
      refs: [for (final v in (m['refs'] is List ? m['refs'] as List : const [])) '$v'],
      artist: _s(m, 'artist'),
      lyricist: _s(m, 'lyricist'),
      image: _s(m, 'image', 'assets/church.jpg'),
      albumId: m['bookId'] == null ? null : _key(m['bookId'] as String),
      albumTitle: bookTitle ?? _s(m, 'bookTitle'),
      lyrics: Map<String, String>.from(m['lyrics'] as Map? ?? const {}),
      chordKey: m['chordKey'] as String?,
      chords: m['chords'] as String?,
      audioUrl: m['audioUrl'] as String?,
    );
  }

  final Map<String, String> _bookTitles = {};

  Future<String?> _bookTitle(String bookId) async {
    if (bookId.isEmpty) return null;
    if (_bookTitles.containsKey(bookId)) return _bookTitles[bookId];
    final t = (await _db.doc('songBooks/$bookId').get()).data()?['title'] as String?;
    if (t != null) _bookTitles[bookId] = t;
    return t;
  }

  @override
  Future<List<Song>> songsForAlbum(int albumId) async {
    if (_albumKeys.contains(albumId)) return _albumSongs(_doc(albumId).substring('album:'.length));
    final bookId = _doc(albumId);
    final title = await _bookTitle(bookId);
    final fromCatalog = await _catalogSongs(bookId, title);
    if (fromCatalog != null) return fromCatalog;
    final q = await _db.collection('songs').where('bookId', isEqualTo: bookId).orderBy('number').get();
    return q.docs.map((d) => _song(d, bookTitle: title)).toList();
  }

  /// Song books the server has packed into one file: (url, version).
  final Map<String, (String, int)> _catalogs = {};
  final Map<String, List<Song>> _catalogMemo = {};

  /// A whole song book from its catalog file, kept on the phone until the book changes
  /// (one small download instead of hundreds of document reads). Null to read Firestore.
  Future<List<Song>?> _catalogSongs(String bookId, String? title) async {
    final c = _catalogs[bookId];
    if (c == null) return null;
    final memoKey = '$bookId@${c.$2}';
    final memo = _catalogMemo[memoKey];
    if (memo != null) return memo;
    try {
      final url = c.$1;
      final String body;
      if (kIsWeb) {
        body = (await http.get(Uri.parse(url)).timeout(const Duration(seconds: 30))).body;
      } else {
        final file = await DefaultCacheManager().getSingleFile(url, key: 'catalog-$memoKey');
        body = await file.readAsString();
      }
      // A big book is a big file: read it in the background so the screen never stutters.
      final list = await compute(_decodeCatalog, body);
      final songs = [
        for (final m in list.whereType<Map>())
          Song(
            id: _key('${m['id']}'),
            number: (m['n'] as num?)?.toInt() ?? 0,
            title: '${m['t'] ?? ''}',
            altTitle: '${m['tt'] ?? ''}',
            reference: '${m['r'] ?? ''}',
            refs: [for (final v in (m['v'] is List ? m['v'] as List : const [])) '$v'],
            artist: '',
            lyricist: '${m['a'] ?? ''}',
            image: 'assets/church.jpg',
            albumId: _key(bookId),
            albumTitle: title,
            lyrics: {
              if (m['te'] is String) 'Telugu': m['te'] as String,
              if (m['en'] is String) 'English': m['en'] as String,
            },
            chordKey: m['k'] as String?,
            chords: m['c'] as String?,
            audioUrl: m['au'] as String?,
          ),
      ];
      return _catalogMemo[memoKey] = songs;
    } catch (err, st) {
      logQuietly('firebase_repository:978', err, st);
      return null; // fall back to Firestore
    }
  }

  /// An album lists its songs by document id (`songIds`), in the order they're sung.
  Future<List<Song>> _albumSongs(String albumId) async {
    final ids = List<String>.from((await _db.doc('albums/$albumId').get()).data()?['songIds'] as List? ?? const []);
    final found = <String, Song>{};
    for (var i = 0; i < ids.length; i += 30) {
      final chunk = ids.sublist(i, i + 30 > ids.length ? ids.length : i + 30);
      final q = await _db.collection('songs').where(FieldPath.documentId, whereIn: chunk).get();
      for (final d in q.docs) {
        found[d.id] = _song(d, bookTitle: await _bookTitle(d.data()['bookId'] as String? ?? ''));
      }
    }
    return [for (final id in ids) if (found[id] != null) found[id]!];
  }

  @override
  Future<List<Song>> trendingSongs() async {
    final q = await _db.collection('songs').orderBy('trendingScore', descending: true).limit(8).get();
    return [
      for (final d in q.docs) _song(d, bookTitle: await _bookTitle(d.data()['bookId'] as String? ?? '')),
    ];
  }

  @override
  Future<Song> songDetail(Song song) async {
    // Songs from a book's catalog already carry their lyrics: no extra read.
    if (song.lyrics.isNotEmpty) return song;
    final id = _ids[song.id];
    if (id == null) return song;
    final d = await _db.doc('songs/$id').get();
    return d.exists ? _song(d, bookTitle: song.albumTitle) : song;
  }

  // ------------------------------------------------------------------ prayer

  PrayerRequest _prayer(DocumentSnapshot<Map<String, dynamic>> d, String? myUid) {
    final m = d.data()!;
    return PrayerRequest(
      id: _key(d.id),
      name: _s(m, 'name', 'Anonymous'),
      request: _s(m, 'request'),
      category: _s(m, 'category', 'Other'),
      createdAt: _date(m['createdAt']),
      prayedCount: (m['prayedCount'] as num?)?.toInt() ?? 0,
      isMine: myUid != null && m['uid'] == myUid,
      held: m['held'] == true && m['public'] != true,
      authorId: _s(m, 'uid'),
      answered: m['answered'] == true,
      answeredAt: m['answeredAt'] == null ? null : _date(m['answeredAt']),
      answerNote: _s(m, 'answerNote'),
    );
  }

  // ------------------------------------------------------------ daily questions

  /// Today's quiz, read once and shared: Home asks for it 2–3 times at once (the trivia card,
  /// the leaderboard, last week's winners on Mondays). Kept for a minute.
  Future<Map<String, dynamic>?> _todaysQuiz() {
    final at = _quizReadAt;
    final shared = _quizRead;
    if (shared != null && at != null && DateTime.now().difference(at) < const Duration(minutes: 1)) return shared;
    final f = _readTodaysQuiz();
    _quizRead = f;
    _quizReadAt = DateTime.now();
    // A failed read isn't kept: the next ask tries again.
    f.then<void>((_) {}, onError: (Object _) {
      if (identical(_quizRead, f)) _quizRead = null;
    });
    return f;
  }

  Future<Map<String, dynamic>?>? _quizRead;
  DateTime? _quizReadAt;

  Future<Map<String, dynamic>?> _readTodaysQuiz() async {
    final now = Timestamp.now();
    final q = await _db.collection('quiz').where('opensAt', isLessThanOrEqualTo: now).orderBy('opensAt', descending: true).limit(1).get(_opts);
    if (q.docs.isEmpty) return null;
    final data = q.docs.first.data();
    final closes = data['closesAt'];
    if (closes is Timestamp && closes.compareTo(now) <= 0) return null;
    return data;
  }

  QuizAnswer _answer(Map<String, dynamic> m, Map<String, dynamic>? stats) {
    final i = (m['index'] as num?)?.toInt() ?? 0;
    int? pct;
    final answered = (stats?['answered'] as Map?)?['$i'] as num?;
    final right = (stats?['right'] as Map?)?['$i'] as num?;
    if (answered != null && answered > 0) pct = ((right ?? 0) * 100 / answered).round();
    return QuizAnswer(
      choice: (m['choice'] as num?)?.toInt() ?? 0,
      correct: m['correct'] as bool?,
      answer: (m['answer'] as num?)?.toInt(),
      ref: _s(m, 'ref'),
      points: (m['points'] as num?)?.toInt() ?? 0,
      rightPercent: pct,
    );
  }

  @override
  Future<DailyQuiz?> dailyQuiz() async {
    final data = await _todaysQuiz();
    if (data == null) return null;
    final date = _s(data, 'date');
    final items = [
      for (final q in (data['questions'] as List? ?? const []))
        if (q is Map)
          QuizItem(
            id: '${q['id']}',
            question: '${q['q']}',
            type: QuizType.parse(q['type']),
            choices: [for (final c in (q['choices'] as List? ?? const [])) '$c'],
          ),
    ];
    // The church's stats and my answers at the same time (they used to load one after the other).
    final user = _auth.currentUser;
    final statsRead = _db.doc('quizStats/$date').get(_opts);
    final mineRead = user == null
        ? null
        : _db.collection('quizAnswers').where('uid', isEqualTo: user.uid).where('date', isEqualTo: date).get(_opts).then<QuerySnapshot<Map<String, dynamic>>?>(
            (q) => q,
            onError: (Object _) => null);
    final stats = (await statsRead).data();
    final answers = <int, QuizAnswer>{};
    final mine = await mineRead;
    if (mine != null) {
      for (final d in mine.docs) {
        answers[(d.data()['index'] as num?)?.toInt() ?? 0] = _answer(d.data(), stats);
      }
    }
    final played = (stats?['answered'] as Map?)?['0'] as num?;
    return DailyQuiz(date: date, week: _s(data, 'week'), items: items, answers: answers, players: played?.toInt() ?? 0);
  }

  @override
  Future<void> reportQuestion(DailyQuiz quiz, int index, String reason) async {
    final uid = await _uid();
    // One report per member per question (the document id makes a second one a no-op).
    await _db.doc('quizReports/${quiz.date}_${uid}_$index').set({
      'uid': uid,
      'date': quiz.date,
      'index': index,
      'reason': reason.length > 300 ? reason.substring(0, 300) : reason,
    });
  }

  /// One call to the answerQuiz function: it checks the answer, scores it and replies with the
  /// result, the verse and how much of the church got it right. No waiting on a trigger, no
  /// second read (older builds wrote quizAnswers and waited for onQuizAnswer: 3–10 seconds).
  @override
  Future<QuizAnswer> answerQuiz(DailyQuiz quiz, int index, int choice) async {
    final (result, error) = await _call('answerQuiz', {'date': quiz.date, 'index': index, 'choice': choice}, timeout: const Duration(seconds: 20));
    if (error == null) return quizReply(result);
    // Already answered (say the first reply was lost on a bad signal): the server sends the first result.
    final details = error['details'];
    if (error['status'] == 'ALREADY_EXISTS' && details is Map) return quizReply(details.cast<String, dynamic>());
    final msg = '${error['message'] ?? ''}';
    throw msg.isNotEmpty ? msg : 'Couldn’t check your answer. Please try again.';
  }

  @override
  Future<Leaderboard> leaderboard({int limit = 10, bool lastWeek = false, BoardPeriod period = BoardPeriod.week}) async {
    final CollectionReference<Map<String, dynamic>> scores;
    String week;
    if (period == BoardPeriod.week) {
      final quiz = await _todaysQuiz();
      week = quiz == null ? '' : _s(quiz, 'week');
      if (week.isEmpty) return const Leaderboard(week: '', top: []);
      if (lastWeek) {
        final d = DateTime.parse(week).subtract(const Duration(days: 7));
        week = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      }
      scores = _db.collection('leaderboards').doc(week).collection('scores');
    } else {
      final now = appNow();
      week = period == BoardPeriod.allTime ? 'all' : '${now.year}-${now.month.toString().padLeft(2, '0')}';
      scores = _db.collection('monthBoards').doc(week).collection('scores');
    }
    LeaderboardEntry entry(String id, Map<String, dynamic> m) => LeaderboardEntry(
          uid: id,
          name: _s(m, 'name', 'Member'),
          points: (m['points'] as num?)?.toInt() ?? 0,
          correct: (m['correct'] as num?)?.toInt() ?? 0,
          streak: (m['streak'] as num?)?.toInt() ?? 0,
          days: (m['days'] as num?)?.toInt() ?? 0,
        );
    // The top players and my own row at the same time; then my rank (it needs my points).
    final user = _auth.currentUser;
    final topRead = scores.orderBy('points', descending: true).limit(limit).get(_opts);
    final mineRead = user == null
        ? null
        : scores.doc(user.uid).get(_opts).then<DocumentSnapshot<Map<String, dynamic>>?>((d) => d, onError: (Object _) => null);
    final top = await topRead;
    final mine = await mineRead;
    LeaderboardEntry? me;
    int? rank;
    if (mine != null && mine.exists) {
      me = entry(mine.id, mine.data()!);
      if (top.docs.any((d) => d.id == mine.id)) {
        // In the top list already: everyone ahead is in it too, so no count is needed.
        rank = top.docs.where((d) => ((d.data()['points'] as num?) ?? 0) > me!.points).length + 1;
      } else if (!_onPhoneOnly) {
        final ahead = await scores.where('points', isGreaterThan: me.points).count().get();
        rank = (ahead.count ?? 0) + 1;
      }
    }
    // Ties: more right answers first (then the server's order).
    final rows = [for (final d in top.docs) entry(d.id, d.data())];
    final order = {for (final (i, r) in rows.indexed) r.uid: i};
    rows.sort((a, b) {
      final c = b.points.compareTo(a.points);
      if (c != 0) return c;
      final r = b.correct.compareTo(a.correct);
      return r != 0 ? r : order[a.uid]!.compareTo(order[b.uid]!);
    });
    return Leaderboard(week: week, top: rows, me: me, myRank: rank);
  }

  @override
  Future<Champion?> champion() async {
    final now = appNow();
    if (now.day > 2) return null;
    final m = (await _db.doc('church/champion').get(_opts)).data();
    if (m == null) return null;
    final last = DateTime(now.year, now.month - 1);
    if (_s(m, 'month') != '${last.year}-${last.month.toString().padLeft(2, '0')}') return null;
    return Champion(
      month: _s(m, 'month'),
      monthName: _s(m, 'monthName'),
      name: _s(m, 'name', 'Member'),
      points: (m['points'] as num?)?.toInt() ?? 0,
      days: (m['days'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  Future<List<PrayerRequest>> prayerWall() async {
    final uid = _auth.currentUser?.uid;
    final public = await _db
        .collection('prayerRequests')
        .where('public', isEqualTo: true)
        .orderBy('createdAt', descending: true)
        .limit(50)
        .get();
    final mine = uid == null
        ? const <QueryDocumentSnapshot<Map<String, dynamic>>>[]
        : (await _db.collection('prayerRequests').where('uid', isEqualTo: uid).limit(20).get()).docs;
    // Answered ones stay on the Answered list even when they are older than the newest 50.
    var answered = const <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    try {
      answered = (await _db
              .collection('prayerRequests')
              .where('public', isEqualTo: true)
              .where('answered', isEqualTo: true)
              .orderBy('answeredAt', descending: true)
              .limit(30)
              .get())
          .docs;
    } catch (err, st) {
      logQuietly('firebase_repository:answered', err, st);
    }
    final all = {
      for (final d in [...public.docs, ...mine, ...answered]) d.id: _prayer(d, uid)
    }.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return all;
  }

  @override
  Future<PrayerRequest> submitPrayer({
    required String name,
    required String email,
    required String phone,
    required String request,
    required String category,
    required bool shareOnWall,
  }) async {
    final uid = await _uid();
    if (!shareOnWall) return _submitPrivate(uid: uid, name: name, phone: phone, request: request, category: category);
    final first = name.trim().split(RegExp(r'\s+')).first;
    final ref = _db.collection('prayerRequests').doc();
    // Risky requests (links, phone numbers…), or all of them when admins turned approval on,
    // wait for a quick look instead of going straight on the wall.
    final reason = !shareOnWall ? null : (ChurchSettings.current.prayerApproval ? 'Waiting for approval' : prayerHoldReason(request));
    await ref.set({
      'uid': uid,
      'name': shareOnWall && first.isNotEmpty ? first : 'Anonymous',
      'request': request.trim(),
      'category': category,
      'public': shareOnWall && reason == null,
      'createdAt': FieldValue.serverTimestamp(),
      'prayedCount': 0,
      if (reason != null) ...{'held': true, 'heldReason': reason, 'needsReview': true},
    });
    if (email.trim().isNotEmpty || phone.trim().isNotEmpty) {
      await _db.doc('prayerContacts/${ref.id}').set({
        'uid': uid,
        'email': email.trim(),
        'phone': phone.trim(),
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
    return PrayerRequest(
      id: _key(ref.id),
      name: shareOnWall && first.isNotEmpty ? first : 'Anonymous',
      request: request.trim(),
      category: category,
      createdAt: DateTime.now(),
      isMine: true,
      held: reason != null,
    );
  }

  /// "Private: only the elders": `privatePrayers/{id}`, readable only by the sender and the
  /// elders (rules). With no elders yet it goes to the church admins (audience `admins`), as
  /// the form says. The phone number stays in the request, so only its readers see it.
  Future<PrayerRequest> _submitPrivate({
    required String uid,
    required String name,
    required String phone,
    required String request,
    required String category,
  }) async {
    final elders = await prayerElders();
    final ref = _db.collection('privatePrayers').doc();
    final who = name.trim().isEmpty ? 'Anonymous' : name.trim();
    await ref.set({
      'uid': uid,
      'name': who.length > 80 ? who.substring(0, 80) : who,
      'request': request.trim(),
      'category': category,
      if (phone.trim().isNotEmpty) 'phone': phone.trim().length > 30 ? phone.trim().substring(0, 30) : phone.trim(),
      'audience': elders.isEmpty ? 'admins' : 'elders',
      'createdAt': FieldValue.serverTimestamp(),
    });
    return PrayerRequest(id: _key(ref.id), name: who, request: request.trim(), category: category, createdAt: DateTime.now(), isMine: true);
  }

  @override
  Future<List<String>> prayerElders() async {
    final d = await _db.doc('prayerTeam/elders').get();
    return [for (final n in (d.data()?['names'] as List? ?? const [])) if (n is String && n.trim().isNotEmpty) n.trim()];
  }

  @override
  Future<List<PrivatePrayer>> privatePrayers() async {
    final uid = _auth.currentUser?.uid;
    final elder = await isElder();
    // Each query matches what the rules allow, or Firestore refuses the whole list.
    final docs = [
      if (elder) ...(await _db.collection('privatePrayers').where('audience', isEqualTo: 'elders').limit(200).get()).docs,
      ...(await _db.collection('privatePrayers').where('audience', isEqualTo: 'admins').limit(200).get()).docs,
    ];
    return [
      for (final d in docs)
        PrivatePrayer(
          id: d.id,
          name: _s(d.data(), 'name', 'Anonymous'),
          request: _s(d.data(), 'request'),
          category: _s(d.data(), 'category', 'Other'),
          createdAt: _date(d.data()['createdAt']),
          phone: _s(d.data(), 'phone'),
          audience: d.data()['audience'] == 'admins' ? PrivateAudience.admins : PrivateAudience.elders,
          prayedByMe: (d.data()['prayedBy'] as List? ?? const []).contains(uid),
          prayedCount: (d.data()['prayedBy'] as List? ?? const []).length,
        ),
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  @override
  Future<void> setPrivatePrayed(String id, bool prayed) async {
    final uid = await _uid();
    await _db.doc('privatePrayers/$id').update({
      'prayedBy': prayed ? FieldValue.arrayUnion([uid]) : FieldValue.arrayRemove([uid]),
    });
  }

  @override
  Future<bool> isElder() async {
    final u = _auth.currentUser;
    if (u == null || u.isAnonymous) return false;
    // isAdmin() has just refreshed the token, so its claims are current.
    final c = (await u.getIdTokenResult()).claims;
    return c?['admin'] == true && c?['elder'] == true;
  }

  @override
  Future<Poll?> openPoll() async {
    final uid = _auth.currentUser?.uid;
    // The newest polls, then the first that is still open. (No range query on closesAt: a poll
    // saved with a date in another form, or a missing index, would hide every poll.)
    final snap = await _db.collection('polls').orderBy('createdAt', descending: true).limit(10).get(_opts);
    final now = appNow();
    final open = snap.docs.where((d) => d.data()['closesAt'] != null && now.isBefore(_date(d.data()['closesAt']))).toList();
    if (open.isEmpty) return null;
    final d = open.first;
    final m = d.data();
    int? mine;
    if (uid != null) {
      try {
        mine = ((await d.reference.collection('votes').doc(uid).get(_opts)).data()?['choice'] as num?)?.toInt();
      } catch (err, st) {
        logQuietly('firebase_repository:pollVote', err, st);
      }
    }
    final counts = m['counts'] is List ? [for (final v in m['counts'] as List) (v as num?)?.toInt() ?? 0] : const <int>[];
    return Poll(
      id: d.id,
      question: _s(m, 'question'),
      options: [for (final o in (m['options'] is List ? m['options'] as List : const [])) if (o is String) o],
      closesAt: _date(m['closesAt']),
      counts: counts,
      myChoice: mine,
      showResults: m['showResults'] != false,
    );
  }

  @override
  Future<void> votePoll(String pollId, int choice) async {
    final uid = await _uid();
    await _db.doc('polls/$pollId/votes/$uid').set({'choice': choice, 'at': FieldValue.serverTimestamp()});
  }

  @override
  Future<Rsvp?> myRsvp(ChurchEvent event) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null || event.docId.isEmpty) return null;
    final m = (await _db.doc('events/${event.docId}/rsvps/$uid').get(_opts)).data();
    if (m == null || !Rsvp.answers.contains(m['answer'])) return null;
    return Rsvp(answer: m['answer'] as String, people: (m['people'] as num?)?.toInt() ?? 1);
  }

  @override
  Future<void> saveRsvp(ChurchEvent event, Rsvp rsvp) async {
    final uid = await _uid();
    final name = _auth.currentUser?.displayName?.trim() ?? '';
    await _db.doc('events/${event.docId}/rsvps/$uid').set({
      'answer': rsvp.answer,
      'people': rsvp.answer == 'no' ? 0 : rsvp.people.clamp(1, 20),
      'name': name.length > 60 ? name.substring(0, 60) : name,
      'at': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<Setlist?> todaysSongs() async {
    final q = await _db.collection('setlists').where('showUntil', isGreaterThan: Timestamp.now()).orderBy('showUntil').limit(5).get(_opts);
    final now = appNow();
    for (final d in q.docs) {
      final m = d.data();
      final s = Setlist(
        id: d.id,
        title: _s(m, 'title', 'Sunday worship'),
        date: _date(m['date']),
        showFrom: _date(m['showFrom']),
        showUntil: _date(m['showUntil']),
        songs: (m['songs'] as List? ?? const []).map(SetlistSong.fromMap).whereType<SetlistSong>().toList(),
      );
      if (m['published'] == true && s.showing(now)) return s;
    }
    return null;
  }

  @override
  Future<void> prayFor(int prayerId) async {
    final uid = await _uid();
    await _db.doc('prayerRequests/${_doc(prayerId)}/prayedBy/$uid').set({'at': FieldValue.serverTimestamp()});
  }

  @override
  Future<void> logSongSearch(String words, {required bool found}) async {
    try {
      await _db.collection('songSearches').add({'q': words, 'found': found, 'at': FieldValue.serverTimestamp()});
    } catch (err, st) {
      logQuietly('songs:search-log', err, st);
    }
  }

  @override
  Future<BethelStatus> bethelStatus() async {
    final user = _auth.currentUser;
    final switches = (await _db.doc('church/bethelOnly').get(_opts)).data();
    final locked = switches?['photos'] == true;
    if (user == null || user.isAnonymous) return BethelStatus(photosLocked: locked);
    var claims = (await user.getIdTokenResult()).claims ?? const {};
    var listed = false;
    try {
      listed = (await _db.doc('bethelMembers/${user.uid}').get(_opts)).exists;
    } catch (_) {
      // Offline, or no read yet: the claim alone decides.
    }
    // Added since this phone last signed in: refresh the sign-in so the rules see it.
    if (listed && claims['bethel'] != true) claims = (await user.getIdTokenResult(true)).claims ?? const {};
    final member = claims['admin'] == true || claims['bethel'] == true || listed;
    final asked = !member && (await _db.doc('joinRequests/${user.uid}').get(_opts).then((d) => d.exists, onError: (Object _) => false));
    return BethelStatus(member: member, asked: asked, photosLocked: locked);
  }

  @override
  Future<void> askToJoin({required String name, required String phone, required String reason}) async {
    final uid = await _uid();
    await _db.doc('joinRequests/$uid').set({'name': name, 'phone': phone, 'reason': reason, 'at': FieldValue.serverTimestamp()});
  }

  @override
  Future<void> answerPrayer(int prayerId, {String note = ''}) async {
    await _uid();
    await _db.doc('prayerRequests/${_doc(prayerId)}').update({
      'answered': true,
      'answeredAt': FieldValue.serverTimestamp(),
      'answerNote': note.trim(),
    });
  }

  @override
  Future<void> reportPrayer(int prayerId) async {
    final uid = await _uid();
    await _db.doc('prayerRequests/${_doc(prayerId)}/reports/$uid').set({'at': FieldValue.serverTimestamp()});
  }

  @override
  Future<MyTriviaStats> myTriviaStats() async {
    final u = _auth.currentUser;
    if (u == null) return const MyTriviaStats();
    final progress = (await _db.collection('quizProgress').where('uid', isEqualTo: u.uid).get()).docs.map((d) => d.data()).toList();
    final answers = (await _db.collection('quizAnswers').where('uid', isEqualTo: u.uid).limit(1000).get()).docs.map((d) => d.data()).toList();
    final streak = ((await _db.doc('quizStreaks/${u.uid}').get()).data()?['streak'] as num?)?.toInt() ?? 0;
    Leaderboard? board;
    try {
      board = await leaderboard(limit: 3);
    } catch (err, st) {
      logQuietly('firebase_repository:1338', err, st);
    }
    return buildTriviaStats(
      progress: progress,
      answers: answers,
      streak: streak,
      today: centralToday(),
      weekRank: board?.myRank,
      weekPoints: board?.me?.points ?? 0,
    );
  }

  @override
  Future<List<BiblePassage>> readingPlan() async {
    final q = await _db.collection('readingPlan').orderBy('order').get();
    return q.docs
        .map((d) => BiblePassage(
              reference: _s(d.data(), 'reference'),
              title: _s(d.data(), 'title'),
              verses: List<String>.from(d.data()['verses'] as List? ?? const []),
            ))
        .toList();
  }

  /// Reads `notifications` (fields: title, detail, at, kind, route) from the last
  /// [notificationDays] days, newest first. Empty if the collection doesn't exist yet.
  @override
  Future<List<NotificationItem>> notifications() async {
    try {
      final since = Timestamp.fromDate(appNow().subtract(const Duration(days: notificationDays)));
      Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> read(String collection) async =>
          (await _db.collection(collection).where('at', isGreaterThan: since).orderBy('at', descending: true).limit(50).get(_opts)).docs;
      // Notices for Bethel members are in their own list; the rules refuse it to everyone else.
      final signedIn = !(_auth.currentUser?.isAnonymous ?? true);
      final (everyone, bethel) = await (
        read('notifications'),
        signedIn ? read('bethelNotices').catchError((Object _) => <QueryDocumentSnapshot<Map<String, dynamic>>>[]) : Future.value(<QueryDocumentSnapshot<Map<String, dynamic>>>[]),
      ).wait;
      final items = [...everyone, ...bethel].map((d) {
        final m = d.data();
        final at = m['at'];
        return NotificationItem(
          id: stableNoticeId(d.id),
          title: '${m['title'] ?? ''}',
          detail: '${m['detail'] ?? ''}',
          at: at is Timestamp ? at.toDate() : DateTime.now(),
          kind: '${m['kind'] ?? 'event'}',
          route: '${m['route'] ?? ''}',
        );
      }).toList()
        ..sort((a, b) => b.at.compareTo(a.at));
      return items.take(50).toList();
    } catch (err, st) {
      logQuietly('firebase_repository:1378', err, st);
      return const [];
    }
  }

  // ------------------------------------------------------------ notifications and admin

  /// `pushTokens/{uid}`: this member's phones, for prayer updates. Owner-only (rules).
  @override
  String? currentAccountId() {
    final u = _auth.currentUser;
    return u == null || u.isAnonymous ? null : u.uid;
  }

  // ------------------------------------------------------------ this member's own data
  // users/{uid}/private/library and users/{uid}/notes/{id}: owner-only (firestore.rules).

  /// The signed-in member, only when [account] is them (never another person's data).
  DocumentReference<Map<String, dynamic>>? _me(String account) {
    final uid = currentAccountId();
    return uid == null || uid != account ? null : _db.doc('users/$uid');
  }

  @override
  Future<AccountData?> loadAccountData(String account) async {
    final me = _me(account);
    if (me == null) return null;
    final lib = me.collection('private').doc('library').get();
    final notes = me.collection('notes').get();
    final l = await lib;
    final n = await notes;
    return AccountData(
      library: l.data(),
      notes: [for (final d in n.docs) d.data()],
    );
  }

  @override
  Future<void> saveAccountLibrary(String account, Map<String, Object?> library) async {
    final me = _me(account);
    if (me == null) return;
    await me.collection('private').doc('library').set(library);
  }

  @override
  Future<void> saveAccountNote(String account, Map<String, Object?> note) async {
    final me = _me(account);
    final id = '${note['id'] ?? ''}';
    if (me == null || id.isEmpty || id.contains('/')) return;
    await me.collection('notes').doc(id).set(note);
  }

  @override
  Future<UserProfile?> currentUser() async {
    final u = _auth.currentUser ??
        await _auth.authStateChanges().first.timeout(const Duration(seconds: 4), onTimeout: () => null);
    // A guest, or a sign-in that never got as far as a name: start at Welcome.
    if (u == null || u.isAnonymous || (u.displayName ?? '').trim().isEmpty) return null;
    return UserProfile(name: u.displayName!.trim(), email: u.email ?? '', phone: u.phoneNumber ?? '');
  }

  @override
  Future<void> signOut({String? pushToken}) async {
    final u = _auth.currentUser;
    if (u != null && !u.isAnonymous && pushToken != null) {
      try {
        await _db.doc('pushTokens/${u.uid}').set({
          'tokens': FieldValue.arrayRemove([pushToken]),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } catch (err, st) {
        logQuietly('firebase_repository:1448', err, st);
      }
    }
    _webConfirmation = null;
    _verificationId = null;
    _pendingPhone = '';
    if (_nativeGoogle && _googleInit != null) {
      // So the next Google sign-in shows the account list again.
      try {
        await GoogleSignIn.instance.signOut();
      } catch (err, st) {
        logQuietly('firebase_repository:googleSignOut', err, st);
      }
    }
    await _auth.signOut();
  }

  @override
  Future<void> savePushToken(String token, {bool prayer = true}) async {
    final u = _auth.currentUser;
    if (u == null || u.isAnonymous) return;
    await _db.doc('pushTokens/${u.uid}').set({
      'tokens': FieldValue.arrayUnion([token]),
      'prayer': prayer,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  @override
  Future<TestPushResult> sendTestPush() async {
    final r = await _callable('sendTestPush', const {});
    return TestPushResult(sent: (r['sent'] as num?)?.toInt() ?? 0, problem: r['problem'] as String?);
  }

  @override
  Future<bool> isAdmin() async {
    // Right after the app starts, Firebase may still be restoring the sign-in.
    final u = _auth.currentUser ??
        await _auth.authStateChanges().first.timeout(const Duration(seconds: 8), onTimeout: () => null);
    if (u == null || u.isAnonymous) return false;
    final t = await u.getIdTokenResult(true);
    return t.claims?['admin'] == true;
  }

  /// Uploads to Firebase Storage over its REST API (as the signed-in admin; storage.rules
  /// allow admins to write `banners/`), and returns the image's download URL.
  @override
  Future<String> uploadBanner(List<int> bytes, {required String fileName}) => uploadFile('banners', bytes, fileName);

  /// Uploads an image to Firebase Storage over its REST API, as the signed-in admin
  /// (storage.rules allow admins to write `banners/` and `admin/`), and returns its URL.
  Future<String> uploadFile(String folder, List<int> bytes, String fileName) async {
    final u = _auth.currentUser;
    if (u == null) throw 'Sign in first.';
    final bucket = Firebase.app().options.storageBucket;
    if (bucket == null || bucket.isEmpty) throw 'Firebase Storage is not set up yet.';
    final ext = fileName.toLowerCase().endsWith('.png') ? 'png' : 'jpg';
    // Photos of people on the church birthday list stay private (storage.rules: churchList/).
    final base = folder == 'banners' ? 'banners' : folder == 'churchList' ? 'churchList' : 'admin/$folder';
    final name = '$base/${DateTime.now().millisecondsSinceEpoch}.$ext';
    final res = await http.post(
      Uri.https('firebasestorage.googleapis.com', '/v0/b/$bucket/o', {'name': name}),
      headers: {
        'Authorization': 'Firebase ${await u.getIdToken()}',
        'Content-Type': ext == 'png' ? 'image/png' : 'image/jpeg',
      },
      body: bytes,
    ).timeout(const Duration(seconds: 90));
    if (res.statusCode != 200) throw 'The image could not be uploaded (${res.statusCode}).';
    final m = jsonDecode(res.body) as Map<String, dynamic>;
    final token = '${m['downloadTokens'] ?? ''}'.split(',').first;
    return 'https://firebasestorage.googleapis.com/v0/b/$bucket/o/${Uri.encodeComponent(name)}?alt=media&token=$token';
  }

  @override
  Future<String> saveEvent(String docId, Map<String, Object?> data) async {
    if (data.keys.every((k) => k == 'bannerHidden')) {
      final title = (await admin.get('events', docId))?.str('title') ?? 'a banner';
      return admin.save('events', docId, data, summary: data['bannerHidden'] == true ? 'Took $title off Home' : 'Put $title back on Home');
    }
    return admin.save('events', docId, data, summary: '${docId.isEmpty ? 'Added' : 'Changed'} the banner ${data['title'] ?? ''}'.trim());
  }

  @override
  Future<void> deleteEvent(String docId) async {
    final title = (await admin.get('events', docId))?.str('title') ?? 'an event';
    await admin.remove('events', docId, summary: 'Deleted the banner $title');
  }

  // ------------------------------------------------------------ giving

  /// Calls one of our callable Cloud Functions (`createGift`, `manageMonthlyGift`) over HTTPS,
  /// signed in as this member. Same protocol the cloud_functions package uses.
  Future<Map<String, dynamic>> _callable(String name, Map<String, Object?> data) async {
    final (result, error) = await _call(name, data);
    if (error != null) {
      final msg = '${error['message'] ?? ''}';
      throw msg.isNotEmpty ? msg : 'Something went wrong. Please try again.';
    }
    return result;
  }

  /// The call itself: the function's result, or its error (`message`, `status` such as
  /// ALREADY_EXISTS, and any `details`). Throws only when the call doesn't get through.
  Future<(Map<String, dynamic>, Map<String, dynamic>?)> _call(String name, Map<String, Object?> data, {Duration? timeout}) async {
    final user = _auth.currentUser ?? (await _auth.signInAnonymously()).user!;
    final token = await user.getIdToken();
    final project = Firebase.app().options.projectId;
    // App Check: proves the call comes from the real app (see lib/app/app_check.dart).
    final check = await appCheckToken();
    final post = http.post(
      Uri.parse('https://us-central1-$project.cloudfunctions.net/$name'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
        if (check != null) 'X-Firebase-AppCheck': check,
      },
      body: jsonEncode({'data': data}),
    );
    // Never wait forever: 5 minutes is the longest any of our functions runs.
    final res = await post.timeout(timeout ?? const Duration(minutes: 5));
    Map<String, dynamic> body;
    try {
      body = res.body.isEmpty ? <String, dynamic>{} : jsonDecode(res.body) as Map<String, dynamic>;
    } on FormatException {
      body = const {'error': <String, dynamic>{}}; // not the function's reply (a proxy page, say)
    }
    final error = body['error'];
    if (res.statusCode != 200 || error != null) {
      return (const <String, dynamic>{}, error is Map ? error.cast<String, dynamic>() : <String, dynamic>{});
    }
    return ((body['result'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{}, null);
  }

  @override
  Future<GiftCheckout> startGift({required int amountCents, required String fund, required bool monthly}) async {
    final r = await _callable('createGift', {'amountCents': amountCents, 'fund': fund, 'monthly': monthly});
    final pk = '${r['publishableKey'] ?? ''}';
    return GiftCheckout(
      id: '${r['id']}',
      clientSecret: '${r['clientSecret']}',
      needsEmail: r['needsEmail'] != false,
      // Only ever a publishable key.
      publishableKey: pk.startsWith('pk_') ? pk : '',
    );
  }

  /// Real gifts are recorded by the Stripe webhook on the server.
  @override
  Future<void> giftCompleted(GiftCheckout checkout, {required int amountCents, required String fund, required bool monthly}) async {}

  /// Members' own gifts (`gifts` where uid == me), sorted here so no extra index is needed.
  @override
  Future<List<Gift>> myGifts() async {
    final uid = _auth.currentUser?.uid;
    if (uid == null || _auth.currentUser!.isAnonymous) return const [];
    final snap = await _db.collection('gifts').where('uid', isEqualTo: uid).get();
    final list = snap.docs.map((d) {
      final m = d.data();
      final at = m['createdAt'];
      return Gift(
        id: d.id,
        amountCents: (m['amountCents'] as num?)?.toInt() ?? 0,
        fund: '${m['fund'] ?? ''}',
        method: '${m['method'] ?? 'Card'}',
        date: at is Timestamp ? at.toDate() : DateTime.now(),
        monthly: m['monthly'] == true,
      );
    }).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  @override
  Future<List<MonthlyGift>> myMonthlyGifts() async {
    final uid = _auth.currentUser?.uid;
    if (uid == null || _auth.currentUser!.isAnonymous) return const [];
    final snap = await _db.collection('monthlyGifts').where('uid', isEqualTo: uid).get();
    return snap.docs
        .map((d) {
          final m = d.data();
          return MonthlyGift(
            id: d.id,
            amountCents: (m['amountCents'] as num?)?.toInt() ?? 0,
            fund: '${m['fund'] ?? ''}',
            method: '${m['method'] ?? 'Card'}',
            nextDate: DateTime.tryParse('${m['nextDate'] ?? ''}') ?? DateTime.now(),
            status: MonthlyGift.parseStatus(m['status']),
          );
        })
        .where((m) => m.status != MonthlyStatus.canceled)
        .toList();
  }

  @override
  Future<void> manageMonthlyGift(String id, String action, {int? amountCents}) =>
      _callable('manageMonthlyGift', {'id': id, 'action': action, if (amountCents != null) 'amountCents': amountCents});
}

/// Reads a song book catalog file (runs in the background, see _catalogSongs).
List<dynamic> _decodeCatalog(String body) => jsonDecode(body) as List;
