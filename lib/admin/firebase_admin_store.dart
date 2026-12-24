import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'admin_store.dart';

/// Church admin on Firestore. Each save or delete goes in one batch with its history line, so
/// the history can't miss a change. Rules (backend/firestore.rules) allow these writes only to
/// accounts with the admin claim.
class FirebaseAdminStore implements AdminStore {
  FirebaseAdminStore(this._db, this._auth, {required this.uploadFile, required this.call});

  final FirebaseFirestore _db;
  final FirebaseAuth _auth;
  final Future<String> Function(String folder, List<int> bytes, String fileName) uploadFile;
  final Future<Map<String, dynamic>> Function(String name, Map<String, Object?> data) call;

  String get _me {
    final u = _auth.currentUser;
    return [u?.displayName, u?.email, u?.phoneNumber].whereType<String>().firstWhere((s) => s.isNotEmpty, orElse: () => 'An admin');
  }

  static Object? _out(Object? v) => switch (v) {
        DateTime d => Timestamp.fromDate(d),
        List l => [for (final x in l) _out(x)],
        Map m => {for (final e in m.entries) '${e.key}': _out(e.value)},
        _ => v,
      };

  static dynamic _in(Object? v) => switch (v) {
        Timestamp t => t.toDate(),
        List l => [for (final x in l) _in(x)],
        Map m => <String, dynamic>{for (final e in m.entries) '${e.key}': _in(e.value)},
        _ => v,
      };

  AdminDoc _doc(DocumentSnapshot<Map<String, dynamic>> d) => AdminDoc(d.id, _in(d.data() ?? const {}) as Map<String, dynamic>);

  Map<String, Object?> _logEntry(String action, String collection, String id, String summary) => {
        'action': action,
        'collection': collection,
        'docId': id,
        'summary': summary,
        'by': _me,
        'uid': _auth.currentUser?.uid,
        'at': FieldValue.serverTimestamp(),
      };

  @override
  Future<List<AdminDoc>> list(String collection,
      {String? orderBy, bool descending = false, int limit = 500, Map<String, Object?> where = const {}}) async {
    Query<Map<String, dynamic>> q = _db.collection(collection);
    for (final w in where.entries) {
      q = q.where(w.key, isEqualTo: _out(w.value));
    }
    if (orderBy != null) q = q.orderBy(orderBy, descending: descending);
    return (await q.limit(limit).get()).docs.map(_doc).toList();
  }

  @override
  Future<List<AdminDoc>> listGroup(String group, {int limit = 200, Map<String, Object?> where = const {}}) async {
    Query<Map<String, dynamic>> q = _db.collectionGroup(group);
    for (final w in where.entries) {
      q = q.where(w.key, isEqualTo: _out(w.value));
    }
    return [
      for (final d in (await q.limit(limit).get()).docs) AdminDoc(d.id, {..._doc(d).data, '_collection': d.reference.parent.path}),
    ];
  }

  @override
  Future<AdminDoc?> get(String collection, String id) async {
    final d = await _db.doc('$collection/$id').get();
    return d.exists ? _doc(d) : null;
  }

  @override
  Future<String> save(String collection, String id, Map<String, Object?> data, {required String summary}) async {
    final ref = id.isEmpty ? _db.collection(collection).doc() : _db.doc('$collection/$id');
    final batch = _db.batch()
      ..set(ref, {...(_out(data) as Map<String, Object?>), 'updatedAt': FieldValue.serverTimestamp(), 'updatedBy': _me},
          SetOptions(merge: true))
      ..set(_db.collection('adminLog').doc(), _logEntry(id.isEmpty ? 'add' : 'save', collection, ref.id, summary));
    await batch.commit();
    adminChanged();
    return ref.id;
  }

  @override
  Future<void> addAll(String collection, List<Map<String, Object?>> docs, {required String summary}) async {
    for (var i = 0; i < docs.length; i += 400) {
      final batch = _db.batch();
      for (final d in docs.skip(i).take(400)) {
        batch.set(_db.collection(collection).doc(), {...(_out(d) as Map<String, Object?>), 'updatedAt': FieldValue.serverTimestamp(), 'updatedBy': _me});
      }
      if (i == 0) batch.set(_db.collection('adminLog').doc(), _logEntry('add', collection, '', summary));
      await batch.commit();
    }
    adminChanged();
  }

  @override
  Future<void> saveMany(String collection, Map<String, Map<String, Object?>> docs, {required String summary}) async {
    final entries = docs.entries.toList();
    for (var i = 0; i < entries.length; i += 400) {
      final batch = _db.batch();
      for (final e in entries.skip(i).take(400)) {
        // updatedBy tells the server an admin wrote it (songs: the book's catalog is rebuilt).
        batch.set(_db.doc('$collection/${e.key}'), {...(_out(e.value) as Map<String, Object?>), 'updatedAt': FieldValue.serverTimestamp(), 'updatedBy': _me});
      }
      if (i == 0) batch.set(_db.collection('adminLog').doc(), _logEntry('add', collection, '', summary));
      await batch.commit();
    }
    adminChanged();
  }

  @override
  Future<void> remove(String collection, String id, {required String summary}) async {
    final ref = _db.doc('$collection/$id');
    final snap = await ref.get();
    if (!snap.exists) return;
    final batch = _db.batch()
      ..set(_db.collection('deleted').doc(), {
        'collection': collection,
        'docId': id,
        'data': snap.data(),
        'summary': summary,
        'by': _me,
        'deletedAt': FieldValue.serverTimestamp(),
      })
      ..delete(ref)
      ..set(_db.collection('adminLog').doc(), _logEntry('delete', collection, id, summary));
    await batch.commit();
    adminChanged();
  }

  @override
  Future<List<AdminDoc>> deleted() async =>
      (await _db.collection('deleted').orderBy('deletedAt', descending: true).limit(200).get()).docs.map(_doc).toList();

  @override
  Future<void> restore(AdminDoc d) async {
    final collection = d.str('collection'), id = d.str('docId');
    // A deleted song book: the server puts the book and all its songs back from the backup.
    if (d.str('backupId').isNotEmpty) {
      await undoSongBook(d.str('backupId'));
      adminChanged();
      return;
    }
    // Put back the stored document as it was (raw, so timestamps stay timestamps).
    final raw = (await _db.doc('deleted/${d.id}').get()).data();
    if (raw == null) throw 'It was already put back.';
    final batch = _db.batch()
      ..set(_db.doc('$collection/$id'), Map<String, Object?>.from(raw['data'] as Map))
      ..delete(_db.doc('deleted/${d.id}'))
      ..set(_db.collection('adminLog').doc(), _logEntry('restore', collection, id, 'Put back: ${d.str('summary')}'));
    await batch.commit();
    adminChanged();
  }

  @override
  Future<List<AdminDoc>> history({int limit = 100}) async =>
      (await _db.collection('adminLog').orderBy('at', descending: true).limit(limit).get()).docs.map(_doc).toList();

  @override
  Future<String> upload(String folder, List<int> bytes, String fileName) => uploadFile(folder, bytes, fileName);

  @override
  Future<List<AdminPerson>> admins() async {
    final r = await call('listAdmins', const {});
    final me = _auth.currentUser?.uid;
    return [
      for (final a in (r['admins'] as List? ?? const []).whereType<Map>())
        AdminPerson(uid: '${a['uid']}', name: '${a['name'] ?? ''}', contact: '${a['contact'] ?? ''}', isMe: a['uid'] == me, elder: a['elder'] == true),
    ]..sort((a, b) => a.isMe ? -1 : (b.isMe ? 1 : a.name.compareTo(b.name)));
  }

  @override
  Future<void> setAdmin(String who, bool admin) => call('setAdmin', {'who': who.trim(), 'admin': admin});

  @override
  Future<void> setElder(String uid, bool elder) => call('setElder', {'uid': uid, 'elder': elder});

  @override
  Future<Map<String, dynamic>> triviaInsights() => call('triviaInsights', const {});

  @override
  Future<Map<String, dynamic>> readSongBook(List<(String, List<int>)> files, {String? bookId, String mode = 'update'}) => call('readSongBook', {
        'files': [for (final (name, bytes) in files) {'name': name, 'data': base64Encode(bytes)}],
        if (bookId != null) 'bookId': bookId,
        'mode': mode,
      });

  @override
  Future<Map<String, dynamic>> applySongBook(
          {String? bookId, String? newTitle, String? newLanguage, required String mode, required List<Map<String, Object?>> entries, List<int> keep = const []}) =>
      call('applySongBook', {
        if (bookId != null) 'bookId': bookId,
        if (bookId == null) 'newBook': {'title': newTitle, 'language': newLanguage},
        'mode': mode,
        'entries': entries,
        'keep': keep,
      });

  @override
  Future<Map<String, dynamic>> undoSongBook(String backupId) => call('undoSongBook', {'backupId': backupId});

  @override
  Future<Map<String, dynamic>> deleteSongBook(String bookId) async {
    final r = await call('deleteSongBook', {'bookId': bookId});
    adminChanged();
    return r;
  }

  @override
  Future<List<String>> readVerseFile(List<(String, List<int>)> files) async {
    final r = await call('readVerseFile', {
      'files': [for (final (name, bytes) in files) {'name': name, 'data': base64Encode(bytes)}],
    });
    return [for (final l in (r['lines'] as List? ?? const [])) '$l'];
  }

  @override
  Future<Map<String, dynamic>> saveVerseList(List<Map<String, String>> entries, {bool replace = true}) =>
      call('saveVerseList', {'entries': entries, 'replace': replace});

  @override
  Future<Map<String, dynamic>> repickVerse() => call('repickDailyVerse', const {});

  @override
  String get myUid => _auth.currentUser?.uid ?? '';

  @override
  Future<Map<String, dynamic>> importBirthdays(List<Map<String, Object?>> rows, {bool save = false}) =>
      call('importBirthdays', {'rows': rows, 'save': save});

  @override
  Future<Map<String, dynamic>> triviaUpload(List<Map<String, Object?>> questions, {bool save = false}) =>
      call('triviaUpload', {'questions': questions, 'save': save});

  @override
  Future<Map<String, dynamic>> uploadStock() async {
    final v = await get('stock', 'verses'), t = await get('stock', 'trivia');
    return {'verses': v?.data ?? const {}, 'trivia': t?.data ?? const {}};
  }

  @override
  Future<Set<String>> verseListRefs() async {
    final snap = await _db.collection('verseListItems').get();
    return {for (final d in snap.docs) '${d.data()['ref'] ?? ''}'.toLowerCase()};
  }

  @override
  Future<void> setBethelMember(String uid, {required bool on, DateTime? visitorUntil}) async {
    await call('setBethelMember', {
      'uid': uid,
      'on': on,
      if (visitorUntil != null)
        'visitorUntil': '${visitorUntil.year}-${visitorUntil.month.toString().padLeft(2, '0')}-${visitorUntil.day.toString().padLeft(2, '0')}',
    });
    adminChanged();
  }

  @override
  Future<List<Map<String, dynamic>>> appAccounts() async {
    final r = await call('appAccounts', const {});
    return [for (final p in (r['accounts'] as List? ?? const [])) Map<String, dynamic>.from(p as Map)];
  }

  @override
  Future<List<Map<String, dynamic>>> bethelPeople() async {
    final r = await call('bethelPeople', const {});
    return [for (final p in (r['people'] as List? ?? const [])) Map<String, dynamic>.from(p as Map)];
  }
}
