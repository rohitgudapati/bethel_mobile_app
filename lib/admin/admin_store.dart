/// What Church admin screens read and write. One small interface, so every screen gets the
/// same safety for free:
///
/// * every save and delete is written to the history (`adminLog`: who, what, when);
/// * delete moves the document to Recently deleted (`deleted`) for 30 days, so it can be
///   put back exactly as it was;
/// * Firestore rules check the admin claim on every write, whatever the app does.
///
/// [FirebaseAdminStore] is the real one; [MemoryAdminStore] keeps the demo and the tests
/// working with no server.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

/// Goes up after every admin change (save, delete, put back), so screens that show
/// church content, like Home, load again and show the change straight away.
final adminChanges = ValueNotifier<int>(0);
void adminChanged() => adminChanges.value++;

/// One Firestore document, as plain values (timestamps come back as DateTime).
class AdminDoc {
  const AdminDoc(this.id, this.data);
  final String id;
  final Map<String, dynamic> data;

  String str(String k, [String fallback = '']) {
    final v = data[k];
    return v is String ? v : (v == null ? fallback : '$v');
  }

  int integer(String k, [int fallback = 0]) => (data[k] as num?)?.toInt() ?? fallback;
  bool flag(String k) => data[k] == true;
  DateTime? date(String k) => data[k] is DateTime ? data[k] as DateTime : null;
  List<String> strings(String k) => (data[k] is List ? data[k] as List : const []).whereType<String>().toList();
}

/// A church admin (someone whose account has the admin role).
class AdminPerson {
  const AdminPerson({required this.uid, required this.name, required this.contact, this.isMe = false, this.elder = false});
  final String uid;
  final String name;

  /// Email, or phone number for phone sign-ins.
  final String contact;
  final bool isMe;

  /// An elder: sees private prayer requests and gets a notification for each one.
  final bool elder;
}

abstract class AdminStore {
  /// A collection's documents, sorted by [orderBy] when given. [where] keeps only documents
  /// whose fields equal the given values.
  Future<List<AdminDoc>> list(String collection,
      {String? orderBy, bool descending = false, int limit = 500, Map<String, Object?> where = const {}});

  Future<AdminDoc?> get(String collection, String id);

  /// Documents of every collection named [group], wherever it sits (e.g. `comments` under
  /// each video). Each doc's data holds `_collection`, the path of the collection it is in,
  /// to pass to [save] and [remove].
  Future<List<AdminDoc>> listGroup(String group, {int limit = 200, Map<String, Object?> where = const {}});

  /// Creates (empty [id]) or updates a document; returns its id. [summary] is the history
  /// line, e.g. "Changed Sister’s Meeting".
  Future<String> save(String collection, String id, Map<String, Object?> data, {required String summary});

  /// Adds many documents at once (a batch of photos) with one history line.
  Future<void> addAll(String collection, List<Map<String, Object?>> docs, {required String summary});

  /// Writes many documents with the ids given (e.g. songs copied into a book, `<bookId>-<number>`)
  /// in one go, with one history line.
  Future<void> saveMany(String collection, Map<String, Map<String, Object?>> docs, {required String summary});

  /// Moves a document to Recently deleted.
  Future<void> remove(String collection, String id, {required String summary});

  /// Recently deleted, newest first. Each doc holds `collection`, `docId`, `data`,
  /// `summary`, `by` and `deletedAt`.
  Future<List<AdminDoc>> deleted();

  /// Puts a Recently deleted document back where it was.
  Future<void> restore(AdminDoc deleted);

  /// The history, newest first: `summary`, `by`, `at`, `collection`, `docId`, `action`.
  Future<List<AdminDoc>> history({int limit = 100});

  /// Uploads an image an admin picked and returns its URL.
  Future<String> upload(String folder, List<int> bytes, String fileName);

  /// Everyone with the admin role.
  Future<List<AdminPerson>> admins();

  /// Gives or takes away the admin role. [who] is an email or a phone number of someone who
  /// has signed in to the app at least once.
  Future<void> setAdmin(String who, bool admin);

  /// Turns an admin's Elder switch on or off (setElder). [uid] is the admin's account id.
  Future<void> setElder(String uid, bool elder);

  /// Trivia › Insights, worked out on the server from totals (never one person's answers):
  /// thisWeek{players, lastWeekPlayers, finishRate, avgScore, peakHour}, weekly[{week, players}],
  /// hardest[{q, ref, percent, answered}], bank{total, unused, daysLeft, byType{}, byPart{}},
  /// reported.
  Future<Map<String, dynamic>> triviaInsights();
}

/// Kept in memory: the demo build and tests. Collections start from [seeds] the first time
/// they are read.
class MemoryAdminStore implements AdminStore {
  MemoryAdminStore({
    Map<String, FutureOr<List<AdminDoc>> Function()> seeds = const {},
    this.me = 'You',
    List<AdminPerson> admins = const [],
  })  : _seeds = seeds,
        _admins = [for (final a in admins) a],
        _elders = {for (final a in admins) if (a.elder) a.uid};

  final Map<String, FutureOr<List<AdminDoc>> Function()> _seeds;
  final String me;
  final Map<String, Map<String, Map<String, dynamic>>> _db = {};
  final List<AdminDoc> _deleted = [];
  final List<AdminDoc> _log = [];
  final List<AdminPerson> _admins;

  /// Uids of the elders ('me' is the person using the demo).
  final Set<String> _elders;
  int _next = 1;

  Future<Map<String, Map<String, dynamic>>> _col(String c) async {
    final have = _db[c];
    if (have != null) return have;
    final seed = _seeds[c];
    final docs = seed == null ? const <AdminDoc>[] : await seed();
    return _db.putIfAbsent(c, () => {for (final d in docs) d.id: Map<String, dynamic>.of(d.data)});
  }

  void _logIt(String action, String collection, String id, String summary) {
    _log.insert(0, AdminDoc('log${_next++}', {'action': action, 'collection': collection, 'docId': id, 'summary': summary, 'by': me, 'at': DateTime.now()}));
    adminChanged();
  }

  @override
  Future<List<AdminDoc>> list(String collection,
      {String? orderBy, bool descending = false, int limit = 500, Map<String, Object?> where = const {}}) async {
    final docs = [
      for (final e in (await _col(collection)).entries)
        if (where.entries.every((w) => e.value[w.key] == w.value)) AdminDoc(e.key, Map<String, dynamic>.of(e.value)),
    ];
    if (orderBy != null) {
      docs.sort((a, b) {
        final x = a.data[orderBy], y = b.data[orderBy];
        final r = (x is Comparable && y is Comparable && x.runtimeType == y.runtimeType) ? x.compareTo(y) : 0;
        return descending ? -r : r;
      });
    }
    return docs.take(limit).toList();
  }

  @override
  Future<List<AdminDoc>> listGroup(String group, {int limit = 200, Map<String, Object?> where = const {}}) async => [
        for (final c in _db.entries)
          if (c.key == group || c.key.endsWith('/$group'))
            for (final e in c.value.entries)
              if (where.entries.every((w) => e.value[w.key] == w.value))
                AdminDoc(e.key, {...e.value, '_collection': c.key}),
      ].take(limit).toList();

  @override
  Future<AdminDoc?> get(String collection, String id) async {
    final m = (await _col(collection))[id];
    return m == null ? null : AdminDoc(id, Map<String, dynamic>.of(m));
  }

  @override
  Future<String> save(String collection, String id, Map<String, Object?> data, {required String summary}) async {
    final key = id.isEmpty ? '${collection}_${_next++}' : id;
    final col = await _col(collection);
    col[key] = {...?col[key], ...data, 'updatedAt': DateTime.now()};
    _logIt(id.isEmpty ? 'add' : 'save', collection, key, summary);
    return key;
  }

  @override
  Future<void> addAll(String collection, List<Map<String, Object?>> docs, {required String summary}) async {
    final col = await _col(collection);
    for (final d in docs) {
      col['${collection}_${_next++}'] = {...d, 'updatedAt': DateTime.now()};
    }
    _logIt('add', collection, '', summary);
  }

  @override
  Future<void> saveMany(String collection, Map<String, Map<String, Object?>> docs, {required String summary}) async {
    final col = await _col(collection);
    for (final e in docs.entries) {
      col[e.key] = {...e.value, 'updatedAt': DateTime.now()};
    }
    _logIt('add', collection, '', summary);
  }

  /// Writes without a history line: what members do in the demo (prayer requests…).
  Future<void> put(String collection, String id, Map<String, Object?> data) async {
    final col = await _col(collection);
    col[id] = {...?col[id], ...data};
  }

  @override
  Future<void> remove(String collection, String id, {required String summary}) async {
    final m = (await _col(collection)).remove(id);
    if (m == null) return;
    _deleted.insert(0, AdminDoc('del${_next++}', {'collection': collection, 'docId': id, 'data': m, 'summary': summary, 'by': me, 'deletedAt': DateTime.now()}));
    _logIt('delete', collection, id, summary);
  }

  @override
  Future<List<AdminDoc>> deleted() async => List.of(_deleted);

  @override
  Future<void> restore(AdminDoc d) async {
    final collection = d.str('collection'), id = d.str('docId');
    (await _col(collection))[id] = Map<String, dynamic>.from(d.data['data'] as Map);
    _deleted.removeWhere((x) => x.id == d.id);
    _logIt('restore', collection, id, 'Put back: ${d.str('summary')}');
  }

  @override
  Future<List<AdminDoc>> history({int limit = 100}) async => _log.take(limit).toList();

  @override
  Future<String> upload(String folder, List<int> bytes, String fileName) async => 'assets/church.jpg';

  @override
  Future<List<AdminPerson>> admins() async => [
        AdminPerson(uid: 'me', name: me, contact: 'Signed in on this phone', isMe: true, elder: _elders.contains('me')),
        for (final a in _admins) AdminPerson(uid: a.uid, name: a.name, contact: a.contact, elder: _elders.contains(a.uid)),
      ];

  bool isElder(String uid) => _elders.contains(uid);

  /// The elders' names, as prayerTeam/elders holds them on the server.
  List<String> elderNames() => [
        if (_elders.contains('me')) me,
        for (final a in _admins) if (_elders.contains(a.uid)) a.name,
      ]..sort();

  @override
  Future<void> setElder(String uid, bool elder) async {
    final name = uid == 'me' ? me : _admins.where((a) => a.uid == uid).firstOrNull?.name;
    if (name == null) throw 'Only admins can be elders. Make them an admin first.';
    elder ? _elders.add(uid) : _elders.remove(uid);
    _logIt(elder ? 'elder' : 'unelder', 'admins', uid, elder ? 'Made $name an elder' : '$name is no longer an elder');
  }

  @override
  Future<Map<String, dynamic>> triviaInsights() async {
    final reported = (await list('questionBank', where: {'status': 'reported'})).length;
    return {
      'example': true,
      'thisWeek': {'players': 46, 'lastWeekPlayers': 40, 'finishRate': 0.78, 'avgScore': 3.6, 'peakHour': 19},
      'weekly': [
        for (final (w, n) in [('Oct 12', 22), ('Oct 19', 28), ('Oct 26', 31), ('Nov 2', 30), ('Nov 9', 35), ('Nov 16', 38), ('Nov 23', 40), ('Nov 30', 46)])
          {'week': w, 'players': n},
      ],
      'hardest': [
        {'q': 'How many years did Solomon spend building the temple?', 'ref': '1 Kings 6:38', 'percent': 30, 'answered': 40},
        {'q': 'Which prophet was sent to Nineveh?', 'ref': 'Jonah 1:2', 'percent': 41, 'answered': 39},
        {'q': 'Who built the ark?', 'ref': 'Genesis 6:14', 'percent': 97, 'answered': 44},
      ],
      'bank': {
        'total': 1793,
        'unused': 1610,
        'daysLeft': 322,
        'byType': {'one': 1290, 'truefalse': 305, 'pickall': 198},
        'byPart': {'Gospels': 430, 'Law (Gen–Deut)': 376, 'History': 322, 'Letters': 251, 'Psalms & wisdom': 215, 'Prophets': 143, 'Revelation': 56},
      },
      'reported': reported,
    };
  }

  @override
  Future<void> setAdmin(String who, bool admin) async {
    final w = who.trim();
    if (w.isEmpty) throw 'Enter an email or phone number.';
    for (final a in _admins.where((a) => a.contact.toLowerCase() == w.toLowerCase())) {
      _elders.remove(a.uid); // only admins can be elders
    }
    _admins.removeWhere((a) => a.contact.toLowerCase() == w.toLowerCase());
    if (admin) _admins.add(AdminPerson(uid: w, name: w.contains('@') ? w.split('@').first : w, contact: w));
    _logIt(admin ? 'admin' : 'unadmin', 'admins', w, admin ? 'Made $w an admin' : 'Removed $w as admin');
  }
}

/// Stands in where there's no admin backend (the old .NET API).
class UnsupportedAdminStore extends MemoryAdminStore {
  @override
  Future<String> save(String collection, String id, Map<String, Object?> data, {required String summary}) async =>
      throw 'Church admin needs the Firebase backend.';

  @override
  Future<void> saveMany(String collection, Map<String, Map<String, Object?>> docs, {required String summary}) async =>
      throw 'Church admin needs the Firebase backend.';
}
