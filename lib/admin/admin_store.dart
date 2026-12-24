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
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../app/clock.dart';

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

  /// Songs › Update from a file: reads the files ((name, bytes)) and, for [bookId], works out what
  /// would change in [mode] ('update' or 'replace'). Writes nothing. Returns {entries, notes,
  /// layout, plan{create, update[{n, fields}], same, missing[{n, title}], check[{n, was}], existing},
  /// current{"n": song as it is now}} (plan is null with no book).
  Future<Map<String, dynamic>> readSongBook(List<(String, List<int>)> files, {String? bookId, String mode = 'update'});

  /// Writes the songs into [bookId], or a new book ([newTitle], [newLanguage]). A backup is kept
  /// first. [keep] lists numbers a replace must not remove. Returns {bookId, backupId, added,
  /// changed, removed, total}.
  Future<Map<String, dynamic>> applySongBook(
      {String? bookId, String? newTitle, String? newLanguage, required String mode, required List<Map<String, Object?>> entries, List<int> keep = const []});

  /// Puts a book back as it was before an [applySongBook] (its backupId), or brings back a
  /// book that [deleteSongBook] removed.
  Future<Map<String, dynamic>> undoSongBook(String backupId);

  /// Deletes a song book and its songs, after a backup. It shows in Recently deleted for 30 days
  /// (with its backupId); [restore] brings it back. Returns {bookId, backupId, removed}.
  Future<Map<String, dynamic>> deleteSongBook(String bookId);

  /// Verse of the day › Upload a list: the lines of Word, PDF or text files ((name, bytes)).
  Future<List<String>> readVerseFile(List<(String, List<int>)> files);

  /// Saves the verse list ({ref, text} each). [replace] starts a new list; otherwise adds.
  /// Returns {count, added}.
  Future<Map<String, dynamic>> saveVerseList(List<Map<String, String>> entries, {bool replace = true});

  /// Picks another verse from the list for today. Returns {ref, text}.
  Future<Map<String, dynamic>> repickVerse();

  /// The birthday upload (wireframe Z9): [rows] (BirthdayRow.toJson each) checked against the
  /// list and the people in the app. Returns {created, updated, same, linked, possible: [{line,
  /// name, contact}], problems: [{line, name, why}], saved}. With [save], writes them.
  Future<Map<String, dynamic>> importBirthdays(List<Map<String, Object?>> rows, {bool save = false});

  /// Everyone signed in to the app ({uid, name, contact}), for linking people on the church
  /// family list to their accounts.
  Future<List<Map<String, dynamic>>> appAccounts();

  /// The signed-in admin's account id (who signed a birthday promise, for "Say thanks").
  String get myUid;

  /// Uploads › Trivia questions: checks [questions] (UploadQuestion.toJson each) against the
  /// bank; with [save], adds the good ones. Returns {ready, duplicates, saved,
  /// problems: [{index, line, q, why}], repeats: [{index, line, q, why}]}.
  Future<Map<String, dynamic>> triviaUpload(List<Map<String, Object?>> questions, {bool save = false});

  /// What's left: {verses: {count, left, daysLeft, starter}, trivia: {easy, medium, hard, total, daysLeft}}.
  Future<Map<String, dynamic>> uploadStock();

  /// The references already in the church's verse list (lower case), for "already in the list".
  Future<Set<String>> verseListRefs();

  /// Church admin › Bethel members: adds [uid] to the list (or takes them off). [visitorUntil]
  /// ends a visitor's access after that day.
  Future<void> setBethelMember(String uid, {required bool on, DateTime? visitorUntil});

  /// People who signed in with an account and aren't on the list: [{uid, name, contact, lastSignIn}].
  Future<List<Map<String, dynamic>>> bethelPeople();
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
    if (d.str('backupId').isNotEmpty) {
      await undoSongBook(d.str('backupId'));
      return;
    }
    (await _col(collection))[id] = Map<String, dynamic>.from(d.data['data'] as Map);
    _deleted.removeWhere((x) => x.id == d.id);
    _logIt('restore', collection, id, 'Put back: ${d.str('summary')}');
  }

  @override
  Future<List<AdminDoc>> history({int limit = 100}) async => _log.take(limit).toList();

  @override
  Future<String> upload(String folder, List<int> bytes, String fileName) async => 'assets/church/congregation.jpg';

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

  /// Demo and tests: reads plain text only ("12. Title" then the words).
  @override
  Future<Map<String, dynamic>> readSongBook(List<(String, List<int>)> files, {String? bookId, String mode = 'update'}) async {
    final entries = <Map<String, Object?>>[];
    for (final (_, bytes) in files) {
      Map<String, Object?>? cur;
      final words = <String>[];
      void close() {
        cur?['en'] = words.join('\n').trim();
        words.clear();
      }
      for (final line in utf8.decode(bytes, allowMalformed: true).split('\n')) {
        final m = RegExp(r'^\s*(\d{1,4})\s*[.)]\s*(\S.*)$').firstMatch(line);
        if (m != null) {
          close();
          cur = {'n': int.parse(m[1]!), 't': m[2]!.trim()};
          entries.add(cur);
        } else if (cur != null) {
          words.add(line.trimRight());
        }
      }
      close();
    }
    if (entries.isEmpty) throw 'No songs were found. Each song should start with its number, like “12. Title”.';
    final notes = ['${entries.length} songs'];
    if (bookId == null) return {'entries': entries, 'notes': notes, 'layout': 'numbered', 'plan': null, 'current': <String, dynamic>{}};
    final songs = {for (final d in await list('songs', where: {'bookId': bookId})) d.integer('number'): d};
    final create = <int>[], same = <int>[], update = <Map<String, Object?>>[], check = <Map<String, Object?>>[];
    final current = <String, dynamic>{};
    for (final e in entries) {
      final n = e['n'] as int;
      final had = songs[n];
      if (had == null) {
        create.add(n);
      } else if (had.str('title') == e['t'] && ((had.data['lyrics'] as Map?)?['English'] ?? '') == e['en']) {
        same.add(n);
      } else {
        update.add({'n': n, 'fields': ['title', 'lyrics']});
        current['$n'] = {'title': had.str('title'), 'altTitle': had.str('altTitle'), 'lyrics': had.data['lyrics'] ?? {}};
      }
    }
    final missing = [
      for (final e in songs.entries)
        if (!entries.any((x) => x['n'] == e.key)) {'n': e.key, 'title': e.value.str('title')}
    ];
    for (final m in missing) {
      current['${m['n']}'] = {'title': m['title'], 'lyrics': songs[m['n']]!.data['lyrics'] ?? {}};
    }
    return {
      'entries': entries,
      'notes': notes,
      'layout': 'numbered',
      'current': current,
      'plan': {'create': create, 'update': update, 'same': same, 'missing': missing, 'check': check, 'existing': songs.length},
    };
  }

  final Map<String, List<AdminDoc>> _bookBackups = {};

  @override
  Future<List<String>> readVerseFile(List<(String, List<int>)> files) async => [
        for (final (_, bytes) in files)
          for (final l in utf8.decode(bytes, allowMalformed: true).split('\n'))
            if (l.trim().isNotEmpty) l.trim(),
      ];

  @override
  Future<Map<String, dynamic>> saveVerseList(List<Map<String, String>> entries, {bool replace = true}) async {
    final meta = await _col('verseList');
    final before = replace ? 0 : ((meta['meta']?['count'] as num?)?.toInt() ?? 0);
    meta['meta'] = {...?meta['meta'], 'count': before + entries.length, if (replace) 'used': <int>[], 'by': 'You'};
    _logIt('import', 'verses', 'verseList', 'New verse list: ${entries.length} verses');
    return {'count': before + entries.length, 'added': entries.length};
  }

  @override
  Future<Map<String, dynamic>> repickVerse() async => {'ref': 'Psalm 31:24', 'text': ''};

  @override
  String get myUid => 'me';

  /// The demo's upload: the same checks as the server's (functions/src/birthdayFunctions.ts),
  /// matching by name only, with families and couples.
  @override
  Future<Map<String, dynamic>> importBirthdays(List<Map<String, Object?>> rows, {bool save = false}) async {
    final list = await _col('birthdays');
    final couples = await _col('anniversaries');
    var created = 0, updated = 0, same = 0, families = 0, couplesMade = 0;
    final problems = <Map<String, Object?>>[];
    final seen = <String, Object?>{};
    final writes = <String, Map<String, dynamic>>{};
    final ids = <String, String>{}; // name (lower case) → person id
    bool real(int m, int d) => m >= 1 && m <= 12 && d >= 1 && d <= const [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][m - 1];
    final accepted = <(Map<String, Object?>, String)>[];
    for (final r in rows) {
      final name = '${r['name'] ?? ''}'.trim();
      final m = r['month'] as int?, d = r['day'] as int?;
      if (name.isEmpty) {
        problems.add({'line': r['line'], 'name': '', 'why': 'No name'});
        continue;
      }
      final wrote = '${r['raw'] ?? ''}'.trim().isNotEmpty;
      if ((m == null || d == null) && wrote) {
        problems.add({'line': r['line'], 'name': name, 'why': 'Birthday isn’t understood'});
        continue;
      }
      if (m != null && d != null && !real(m, d)) {
        problems.add({'line': r['line'], 'name': name, 'why': 'Birthday is not a real date'});
        continue;
      }
      final key = '${r['phone'] ?? ''}'.isNotEmpty ? 'p${r['phone']}' : '${r['email'] ?? ''}'.isNotEmpty ? 'e${r['email']}' : 'n${name.toLowerCase()}|$m|$d';
      if (seen.containsKey(key)) {
        problems.add({'line': r['line'], 'name': name, 'why': 'In the file twice (L${seen[key]}, L${r['line']}) · first one kept'});
        continue;
      }
      seen[key] = r['line'];
      final existing = list.entries.where((e) => '${e.value['name']}'.toLowerCase() == name.toLowerCase()).firstOrNull;
      final data = {
        'name': name,
        if (m != null && d != null) ...{'month': m, 'day': d},
        if (r['year'] != null) 'year': r['year'],
        'phone': '${r['phone'] ?? ''}',
        'email': '${r['email'] ?? ''}',
        if (r['child'] == true) 'child': true,
        'source': 'upload',
      };
      final id = existing?.key ?? 'b${_next++}';
      if (existing == null) {
        created++;
        writes[id] = {...data, 'celebrate': true};
      } else if (existing.value['month'] != m || existing.value['day'] != d || (r['child'] == true && existing.value['child'] != true)) {
        updated++;
        writes[id] = {...existing.value, ...data};
      } else {
        same++;
      }
      ids[name.toLowerCase()] = id;
      accepted.add((r, id));
    }
    for (final e in list.entries) {
      ids.putIfAbsent('${e.value['name']}'.toLowerCase(), () => e.key);
    }
    final parentWrites = <String, List<String>>{};
    for (final (r, id) in accepted) {
      final ps = <String>[];
      for (final cell in [r['parent'], r['parent2']]) {
        final c = '${cell ?? ''}'.trim();
        if (c.isEmpty) continue;
        final pid = ids[c.toLowerCase()];
        if (pid == null) {
          problems.add({'line': r['line'], 'name': r['name'], 'why': 'Parent: “$c” isn’t in the file or the list'});
        } else if (pid != id && !ps.contains(pid)) {
          ps.add(pid);
        }
      }
      if (ps.isEmpty) continue;
      families++;
      parentWrites[id] = ps;
    }
    final coupleWrites = <String, Map<String, dynamic>>{};
    final pairs = <String>{};
    for (final (r, id) in accepted) {
      final c = '${r['spouse'] ?? ''}'.trim();
      if (c.isEmpty) continue;
      final sid = ids[c.toLowerCase()];
      if (sid == null) {
        problems.add({'line': r['line'], 'name': r['name'], 'why': 'Spouse: “$c” isn’t in the file or the list'});
        continue;
      }
      final pair = ([id, sid]..sort()).join('|');
      if (!pairs.add(pair)) continue;
      final m = r['anniversaryMonth'] as int?, d = r['anniversaryDay'] as int?;
      if (m == null || d == null || !real(m, d)) {
        problems.add({'line': r['line'], 'name': r['name'], 'why': '${r['anniversaryRaw'] ?? ''}'.isEmpty ? 'Spouse without an anniversary date' : 'Anniversary is not a real date'});
        continue;
      }
      final had = couples.entries.where((e) => (e.value['personIds'] as List?)?.contains(id) == true || (e.value['personIds'] as List?)?.contains(sid) == true).firstOrNull;
      coupleWrites[had?.key ?? 'a${_next++}'] = {
        'personIds': [id, sid],
        'month': m,
        'day': d,
        if (r['anniversaryYear'] != null) 'year': r['anniversaryYear'],
        'celebrate': true,
      };
      couplesMade++;
    }
    if (save) {
      list.addAll(writes);
      for (final e in parentWrites.entries) {
        list[e.key] = {...?list[e.key], 'parentIds': e.value};
      }
      couples.addAll(coupleWrites);
      _logIt('import', 'birthdays', 'upload', 'Birthday list: $created new, $updated updated, $families families, $couplesMade couples');
    }
    return {
      'created': created,
      'updated': updated,
      'same': same,
      'linked': 0,
      'families': families,
      'couples': couplesMade,
      'possible': <Object>[],
      'problems': problems,
      'saved': save ? writes.length : 0,
    };
  }

  @override
  Future<Map<String, dynamic>> triviaUpload(List<Map<String, Object?>> questions, {bool save = false}) async {
    final bank = await _col('questionBank');
    final seen = {for (final d in bank.values) '${d['q']}'.toLowerCase().replaceAll(RegExp(r'[^a-z0-9 ]'), '').trim()};
    final problems = <Map<String, Object?>>[], repeats = <Map<String, Object?>>[], good = <Map<String, Object?>>[];
    for (final (i, q) in questions.indexed) {
      final text = '${q['q']}'.trim();
      final key = text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9 ]'), '').trim();
      final right = (q['right'] as List).length, n = (q['choices'] as List).length, type = '${q['type']}';
      final why = <String>[
        if (!['easy', 'medium', 'hard'].contains(q['level'])) 'Level must be Easy, Medium or Hard',
        if (text.isEmpty) 'No question',
        if (type == 'pickall' && (n < 4 || n > 5 || right < 2 || right > 3)) 'Pick all needs 2–3 right of 4–5',
        if (type != 'pickall' && right != 1) right == 0 ? 'Mark the right answer' : '$right answers marked right',
        if ('${q['ref']}'.trim().isEmpty) 'Add a Bible reference',
      ];
      final entry = {'index': i, 'line': q['line'], 'q': text, 'why': why};
      if (seen.contains(key)) {
        repeats.add({...entry, 'why': ['Already in the questions']});
      } else if (why.isNotEmpty) {
        problems.add(entry);
      } else {
        seen.add(key);
        good.add(q);
      }
    }
    if (save) {
      for (final q in good) {
        final rightList = (q['right'] as List).cast<int>();
        bank['up${_next++}'] = {
          'q': q['q'],
          'type': q['type'],
          'level': q['level'],
          'choices': q['choices'],
          'answer': q['type'] == 'pickall' ? rightList.fold<int>(0, (m, i) => m | (1 << i)) : rightList.first,
          'ref': q['ref'],
          'status': 'ready',
          'usedOn': null,
          'source': 'upload',
        };
      }
      _logIt('import', 'questionBank', 'upload', 'Uploaded ${good.length} trivia questions');
    }
    return {'ready': good.length, 'duplicates': repeats.length, 'saved': save ? good.length : 0, 'problems': problems, 'repeats': repeats};
  }

  @override
  Future<Map<String, dynamic>> uploadStock() async {
    final bank = (await _col('questionBank')).values.where((d) => d['status'] == 'ready' && d['usedOn'] == null);
    int n(String l) => bank.where((d) => (d['level'] ?? 'medium') == l || (l == 'medium' && !['easy', 'hard'].contains(d['level']))).length;
    final meta = (await _col('verseList'))['meta'];
    final count = (meta?['count'] as num?)?.toInt() ?? 0;
    final used = (meta?['used'] as List?)?.length ?? 0;
    final total = bank.length;
    return {
      'verses': {'count': count > 0 ? count : 403, 'left': count > 0 ? count - used : 403, 'daysLeft': count > 0 ? count - used : 403, 'starter': count == 0},
      'trivia': {'easy': n('easy'), 'medium': n('medium'), 'hard': n('hard'), 'total': total, 'daysLeft': total ~/ 5},
    };
  }

  @override
  Future<Set<String>> verseListRefs() async => {for (final d in (await _col('verseListItems')).values) '${d['ref']}'.toLowerCase()};

  @override
  Future<void> setBethelMember(String uid, {required bool on, DateTime? visitorUntil}) async {
    final col = await _col('bethelMembers');
    final asked = (await _col('joinRequests'))[uid];
    if (on) {
      final person = asked ?? (await _col('users'))[uid] ?? {};
      col[uid] = {
        'name': person['name'] ?? 'Member',
        'phone': person['phone'] ?? '',
        'email': person['email'] ?? '',
        'source': asked != null ? 'request' : 'admin',
        'visitorUntil': visitorUntil == null ? null : '${visitorUntil.year}-${visitorUntil.month.toString().padLeft(2, '0')}-${visitorUntil.day.toString().padLeft(2, '0')}',
        'since': col[uid]?['since'] ?? appNow(),
      };
    } else {
      col.remove(uid);
    }
    (await _col('joinRequests')).remove(uid);
    _logIt(on ? 'edit' : 'delete', 'bethelMembers', uid, on ? 'Added someone to the Bethel list' : 'Took someone off the Bethel list');
  }

  @override
  Future<List<Map<String, dynamic>>> appAccounts() async => const [
        {'uid': 'me', 'name': 'Samuel Raju', 'contact': 'demo@bethel.example'},
        {'uid': 'g', 'name': 'Grace Kumari', 'contact': 'grace.k@example.com'},
        {'uid': 'd', 'name': 'David Paul', 'contact': '+1 630 555 0190'},
        {'uid': 'v', 'name': 'Vinod Kumar', 'contact': '+1 630 555 0110'},
        {'uid': 'm', 'name': 'Madhavi Kumar', 'contact': 'madhavi@example.com'},
        {'uid': 's', 'name': 'Sharon Kumar', 'contact': '+1 630 555 0112'},
        {'uid': 'n', 'name': 'Nathan Kumar', 'contact': '+1 630 555 0113'},
        // Signed in, not linked yet: one has the same name as someone on the list.
        {'uid': 'p-ruth', 'name': 'Ruth Kumari', 'contact': 'ruthk@example.com'},
        {'uid': 'p-mark', 'name': 'Mark Samuel', 'contact': 'mark@example.com'},
      ];

  @override
  Future<List<Map<String, dynamic>>> bethelPeople() async {
    final on = (await _col('bethelMembers')).keys.toSet();
    return [
      for (final p in const [
        {'uid': 'p-joel', 'name': 'Joel Raju', 'contact': 'joel@example.com'},
        {'uid': 'p-hannah', 'name': 'Hannah David', 'contact': '+1 630 555 0187'},
        {'uid': 'p-mark', 'name': 'Mark Samuel', 'contact': 'mark@example.com'},
      ])
        if (!on.contains(p['uid'])) {...p, 'lastSignIn': ''},
    ];
  }

  @override
  Future<Map<String, dynamic>> applySongBook(
      {String? bookId, String? newTitle, String? newLanguage, required String mode, required List<Map<String, Object?>> entries, List<int> keep = const []}) async {
    var id = bookId ?? '';
    if (id.isEmpty) {
      id = (newTitle ?? 'book').toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
      await save('songBooks', id, {'title': newTitle, 'language': newLanguage ?? 'English', 'songCount': 0}, summary: 'Added the song book $newTitle');
    }
    final before = await list('songs', where: {'bookId': id});
    final backupId = 'backup-${_next++}';
    _bookBackups[backupId] = before;
    final nums = {for (final e in entries) e['n'] as int};
    var removed = 0;
    if (mode == 'replace') {
      for (final d in before) {
        final n = d.integer('number');
        if (!nums.contains(n) && !keep.contains(n)) {
          (await _col('songs')).remove(d.id);
          removed++;
        }
      }
    }
    final col = await _col('songs');
    final added = entries.where((e) => !col.containsKey('$id-${e['n']}')).length;
    for (final e in entries) {
      final key = '$id-${e['n']}';
      col[key] = {
        ...?col[key],
        'bookId': id,
        'number': e['n'],
        'title': e['t'],
        'altTitle': e['tt'] ?? '',
        'lyrics': {if ((e['en'] ?? '') != '') 'English': e['en'], if ((e['te'] ?? '') != '') 'Telugu': e['te']},
      };
    }
    final total = col.values.where((m) => m['bookId'] == id).length;
    (await _col('songBooks'))[id]?['songCount'] = total;
    _logIt('import', 'songs', id, 'Updated a song book from a file');
    return {'bookId': id, 'backupId': backupId, 'added': added, 'changed': entries.length - added, 'removed': removed, 'total': total};
  }

  @override
  Future<Map<String, dynamic>> deleteSongBook(String bookId) async {
    final books = await _col('songBooks');
    final book = books.remove(bookId);
    if (book == null) throw 'That song book is gone already.';
    final col = await _col('songs');
    final songs = [for (final e in col.entries) if (e.value['bookId'] == bookId) AdminDoc(e.key, Map<String, dynamic>.of(e.value))];
    col.removeWhere((_, m) => m['bookId'] == bookId);
    final backupId = 'del-book-${_next++}';
    _bookBackups[backupId] = songs;
    _deletedBooks[backupId] = (bookId, Map<String, dynamic>.of(book));
    final summary = 'Deleted the song book ${book['title'] ?? bookId} (${songs.length} songs)';
    _deleted.insert(0, AdminDoc('del${_next++}', {
      'collection': 'songBooks', 'docId': bookId, 'data': {'title': book['title'], 'songCount': songs.length},
      'backupId': backupId, 'summary': summary, 'by': me, 'deletedAt': DateTime.now(),
    }));
    _logIt('delete', 'songBooks', bookId, summary);
    return {'bookId': bookId, 'backupId': backupId, 'removed': songs.length};
  }

  final Map<String, (String, Map<String, dynamic>)> _deletedBooks = {};

  @override
  Future<Map<String, dynamic>> undoSongBook(String backupId) async {
    final book = _deletedBooks.remove(backupId);
    if (book != null) (await _col('songBooks'))[book.$1] = book.$2;
    _deleted.removeWhere((x) => x.str('backupId') == backupId);
    final saved = _bookBackups.remove(backupId);
    if (saved == null) throw 'That update can’t be undone any more.';
    final col = await _col('songs');
    final bookId = saved.isEmpty ? null : saved.first.str('bookId');
    if (bookId != null) col.removeWhere((_, m) => m['bookId'] == bookId);
    for (final d in saved) {
      col[d.id] = Map<String, dynamic>.of(d.data);
    }
    _logIt('undo', 'songs', bookId ?? '', 'Undid a file update');
    return {'bookId': bookId, 'total': saved.length};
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
