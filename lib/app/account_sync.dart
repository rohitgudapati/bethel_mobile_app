/// Keeps a member's notes, favourites, highlights and saved verses in their account, so they
/// follow them to another phone, a reinstall or the web. The phone keeps its own copy too, so
/// the app starts instantly and works offline; this file decides how the two copies meet.
///
/// The library (favourites, likes, highlights, saved verses, RSVPs, recent songs, note groups)
/// is one small document with a `stamp` (when it last changed). Notes are one document each,
/// with `updated`; a deleted note leaves a small `deleted` marker so other phones drop it too.
library;

import '../year/year_log.dart';

/// What this member keeps in their account: the library document and their notes.
class AccountData {
  const AccountData({this.library, this.notes = const []});

  /// Null when nothing was saved to the account yet.
  final Map<String, Object?>? library;
  final List<Map<String, Object?>> notes;
}

/// The parts of the library that follow the member (not this phone's downloads or read marks).
const syncedLibraryKeys = [
  'saved', 'liked', 'savedVerses', 'highlights', 'rsvps', 'prayedFor', 'recent', 'noteGroups', 'plan', 'planProgress',
  'notesHidden', 'notesCleared', // the bell: swiped away and Clear all
  'year', // Your year at Bethel: counts per year
  'settings', // theme, text size, bold, Bible version, lyrics size
];

/// What to do with the library when the phone meets the account's copy.
enum LibraryStep { keepPhone, takeAccount, merge, pushPhone }

/// [phoneStamp]: when the phone's library last changed. [seenStamp]: the account's stamp the
/// phone last matched (null: this phone never synced this account). [accountStamp]: the
/// account's stamp now (null: nothing in the account yet).
LibraryStep libraryStep({required int phoneStamp, required int? seenStamp, required int? accountStamp}) {
  if (accountStamp == null) return LibraryStep.pushPhone;
  if (seenStamp == null) return LibraryStep.merge; // first time on this phone: keep both
  final accountChanged = accountStamp > seenStamp;
  final phoneChanged = phoneStamp > seenStamp;
  if (accountChanged && phoneChanged) return LibraryStep.merge;
  if (accountChanged) return LibraryStep.takeAccount; // e.g. removed a favourite on the other phone
  if (phoneChanged) return LibraryStep.pushPhone;
  return LibraryStep.keepPhone;
}

/// Both copies together: lists joined without repeats, saved verses keeping the latest time,
/// recent songs newest first.
Map<String, Object?> mergeLibraries(Map<String, Object?> phone, Map<String, Object?> account) {
  List<Object?> list(Map<String, Object?> m, String k) => m[k] is List ? m[k] as List : const [];
  List<Object?> union(String k) => {...list(phone, k), ...list(account, k)}.toList();
  Map<String, int> times(Map<String, Object?> m) {
    final v = m['savedVerses'];
    if (v is! Map) return {};
    return {for (final e in v.entries) if (e.value is num) '${e.key}': (e.value as num).toInt()};
  }

  final verses = times(account);
  times(phone).forEach((k, t) => verses[k] = (verses[k] ?? 0) > t ? verses[k]! : t);
  final recent = <Object?>[];
  final seen = <Object?>{};
  for (final r in [...list(phone, 'recent'), ...list(account, 'recent')]) {
    final id = r is Map ? r['id'] : null;
    if (id != null && seen.add(id)) recent.add(r);
  }
  final groups = <Object?>[];
  final groupIds = <Object?>{};
  for (final g in [...list(phone, 'noteGroups'), ...list(account, 'noteGroups')]) {
    final id = g is Map ? g['id'] : null;
    if (id != null && groupIds.add(id)) groups.add(g);
  }
  return {
    for (final k in ['saved', 'liked', 'highlights', 'rsvps', 'prayedFor', 'notesHidden']) k: union(k),
    'notesCleared': _later(phone['notesCleared'], account['notesCleared']),
    'savedVerses': verses,
    'recent': recent.take(12).toList(),
    'noteGroups': groups,
    // The reading plan: the phone's if it has one, else the account's; ticked days from both.
    'plan': phone['plan'] ?? account['plan'],
    'planProgress': _mergeProgress(phone['planProgress'], account['planProgress']),
    'year': YearLog.fromJson(phone['year']).merge(YearLog.fromJson(account['year'])).toJson(),
    // First time on this phone: the member's own settings from their account, else this phone's.
    'settings': account['settings'] ?? phone['settings'],
  };
}

/// Notes from both copies: for each note the newer version wins; a deleted marker newer than the
/// phone's note removes it. Returns the notes to keep and the ones the account is missing.
({List<Map<String, Object?>> keep, List<Map<String, Object?>> upload}) mergeNotes(
    List<Map<String, Object?>> phone, List<Map<String, Object?>> account) {
  DateTime when(Map<String, Object?> n) => DateTime.tryParse('${n['updated'] ?? ''}') ?? DateTime(2000);
  final byId = <String, Map<String, Object?>>{for (final n in account) '${n['id']}': n};
  final upload = <Map<String, Object?>>[];
  for (final n in phone) {
    final id = '${n['id']}';
    final other = byId[id];
    if (other == null || when(n).isAfter(when(other))) {
      byId[id] = n;
      upload.add(n);
    }
  }
  return (keep: [for (final n in byId.values) if (n['deleted'] != true) n], upload: upload);
}

/// Ticked reading-plan days from both copies (each is a list of day keys under "done").
int _later(Object? a, Object? b) {
  final x = a is num ? a.toInt() : 0, y = b is num ? b.toInt() : 0;
  return x > y ? x : y;
}

Object? _mergeProgress(Object? a, Object? b) {
  if (a is! Map) return b;
  if (b is! Map) return a;
  final out = Map<String, Object?>.from(b.cast<String, Object?>())..addAll(a.cast<String, Object?>());
  for (final e in a.entries) {
    final other = b[e.key];
    if (e.value is List && other is List) out['${e.key}'] = {...other, ...(e.value as List)}.toList();
  }
  return out;
}
