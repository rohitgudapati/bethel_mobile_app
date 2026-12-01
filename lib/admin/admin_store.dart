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
  const AdminPerson({required this.uid, required this.name, required this.contact, this.isMe = false});
  final String uid;
  final String name;

  /// Email, or phone number for phone sign-ins.
  final String contact;
  final bool isMe;
}

abstract class AdminStore {
  /// A collection's documents, sorted by [orderBy] when given. [where] keeps only documents
  /// whose fields equal the given values.
  Future<List<AdminDoc>> list(String collection,
      {String? orderBy, bool descending = false, int limit = 500, Map<String, Object?> where = const {}});

  Future<AdminDoc?> get(String collection, String id);

  /// Creates (empty [id]) or updates a document; returns its id. [summary] is the history
  /// line, e.g. "Changed Sister’s Meeting".
  Future<String> save(String collection, String id, Map<String, Object?> data, {required String summary});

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
}

/// Kept in memory: the demo build and tests. Collections start from [seeds] the first time
/// they are read.
class MemoryAdminStore implements AdminStore {
  MemoryAdminStore({Map<String, FutureOr<List<AdminDoc>> Function()> seeds = const {}, this.me = 'You'}) : _seeds = seeds;

  final Map<String, FutureOr<List<AdminDoc>> Function()> _seeds;
  final String me;
  final Map<String, Map<String, Map<String, dynamic>>> _db = {};
  final List<AdminDoc> _deleted = [];
  final List<AdminDoc> _log = [];
  final List<AdminPerson> _admins = [];
  int _next = 1;

  Future<Map<String, Map<String, dynamic>>> _col(String c) async {
    final have = _db[c];
    if (have != null) return have;
    final seed = _seeds[c];
    final docs = seed == null ? const <AdminDoc>[] : await seed();
    return _db.putIfAbsent(c, () => {for (final d in docs) d.id: Map<String, dynamic>.of(d.data)});
  }

  void _logIt(String action, String collection, String id, String summary) =>
      _log.insert(0, AdminDoc('log${_next++}', {'action': action, 'collection': collection, 'docId': id, 'summary': summary, 'by': me, 'at': DateTime.now()}));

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
  Future<List<AdminPerson>> admins() async =>
      [AdminPerson(uid: 'me', name: me, contact: 'Signed in on this phone', isMe: true), ..._admins];

  @override
  Future<void> setAdmin(String who, bool admin) async {
    final w = who.trim();
    if (w.isEmpty) throw 'Enter an email or phone number.';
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
}
