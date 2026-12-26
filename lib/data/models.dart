/// Plain data models used by the UI.
///
/// `image` fields hold either a bundled asset path (`assets/...`) or a
/// network URL (e.g. the API's S3 `presignedUrl`). Use `BethelImage` to show them.
library;

import '../app/church_settings.dart';
import '../app/clock.dart' show daysBetween;

class DailyVerse {
  final int id;
  final DateTime date;
  final String? text; // the API currently only stores an image of the verse
  final String? reference;
  final String? image;
  final int likes;
  final int shares;
  final int views;
  const DailyVerse({
    required this.id,
    required this.date,
    this.text,
    this.reference,
    this.image,
    this.likes = 0,
    this.shares = 0,
    this.views = 0,
  });
}

class Sermon {
  final int id;
  final String title;
  final String preacher;
  final DateTime date;
  final String image;
  final String? videoUrl;
  final String description;
  final String? series;
  final String duration;

  /// YouTube video id, for playing inside the app.
  final String? youtubeId;
  const Sermon({
    required this.id,
    required this.title,
    required this.preacher,
    required this.date,
    required this.image,
    this.videoUrl,
    this.description = '',
    this.series,
    this.duration = '',
    this.youtubeId,
  });
}

/// One session of a multi-day event, e.g. "Session 2" on Dec 6 at 7:00 PM.
class EventSession {
  const EventSession({required this.title, required this.start});
  final String title;
  final DateTime start;
}

class ChurchEvent {
  final int id;
  final String title;
  final DateTime date;
  final String time;
  final String venue;
  final String description;
  final String image;
  final List<String> speakers;
  final String category;

  /// Firestore document id (for admins editing the event). Empty in the demo.
  final String docId;

  /// Last day of a multi-day event (inclusive). Null: a one-day event.
  final DateTime? endDate;

  /// Banner image (Firebase Storage URL or bundled asset). Empty: no banner on Home.
  final String banner;

  /// When the banner starts showing on Home. Null: 14 days before [date].
  final DateTime? showFrom;

  /// How the speaker is introduced, e.g. "Man of God", "Guest speaker".
  final String speakerTitle;

  /// e.g. "One thing I have desired of the Lord".
  final String theme;
  final List<EventSession> sessions;

  /// The song book (Firestore `albums` doc id) made for this event. Empty: none.
  final String albumId;

  /// An admin took the banner off Home early (the event page stays).
  final bool bannerHidden;

  /// Saved as a draft in Church admin: members don't see it anywhere yet.
  final bool draft;

  /// Admins asked who is coming (Coming / Maybe / Can't come, and how many from the family).
  final bool rsvp;

  /// People coming and people who said maybe, so far (kept by the server).
  final int rsvpComing;
  final int rsvpMaybe;

  const ChurchEvent({
    required this.id,
    required this.title,
    required this.date,
    required this.time,
    required this.venue,
    required this.description,
    required this.image,
    this.speakers = const [],
    this.category = 'Event',
    this.docId = '',
    this.endDate,
    this.banner = '',
    this.showFrom,
    this.speakerTitle = '',
    this.theme = '',
    this.sessions = const [],
    this.albumId = '',
    this.bannerHidden = false,
    this.draft = false,
    this.rsvp = false,
    this.rsvpComing = 0,
    this.rsvpMaybe = 0,
    bool? onHome,
    this.insteadOf,
  }) : onHome = onHome ?? banner != '';

  /// Instead of: the regular services (by name) it replaces on its first day. Null for events
  /// saved before build 19 (then an event of the same kind replaces one, as it always did).
  final List<String>? insteadOf;

  /// Shows as a banner on Home (with its picture, or a card in the church colours).
  /// Events saved before build 19: when they have a picture.
  final bool onHome;

  /// The same event with its banner taken off Home (or put back).
  ChurchEvent withBannerHidden(bool hidden) => ChurchEvent(
        id: id,
        title: title,
        date: date,
        time: time,
        venue: venue,
        description: description,
        image: image,
        speakers: speakers,
        category: category,
        docId: docId,
        endDate: endDate,
        banner: banner,
        showFrom: showFrom,
        speakerTitle: speakerTitle,
        theme: theme,
        sessions: sessions,
        albumId: albumId,
        bannerHidden: hidden,
        draft: draft,
        rsvp: rsvp,
        rsvpComing: rsvpComing,
        rsvpMaybe: rsvpMaybe,
        onHome: onHome,
        insteadOf: insteadOf,
      );

  DateTime get firstDay => DateTime(date.year, date.month, date.day);
  DateTime get lastDay {
    final e = endDate ?? date;
    return DateTime(e.year, e.month, e.day);
  }

  bool get hasBanner => onHome;

  /// The banner shows from [showFrom] (default 14 days before) until midnight after the last day.
  bool bannerVisible(DateTime now) {
    if (!hasBanner || draft || bannerHidden) return false;
    final from = showFrom ?? firstDay.subtract(const Duration(days: 14));
    final until = lastDay.add(const Duration(days: 1));
    return !now.isBefore(from) && now.isBefore(until);
  }

  /// Today is one of the event's days.
  bool isOn(DateTime now) {
    final d = DateTime(now.year, now.month, now.day);
    return !d.isBefore(firstDay) && !d.isAfter(lastDay);
  }

  /// Today's session, if there is one.
  EventSession? sessionOn(DateTime now) {
    for (final s in sessions) {
      if (s.start.year == now.year && s.start.month == now.month && s.start.day == now.day) return s;
    }
    return null;
  }

  int get days => daysBetween(firstDay, lastDay) + 1;
}

/// A member's answer for an event: 'yes', 'maybe' or 'no', and how many people (them included).
class Rsvp {
  const Rsvp({required this.answer, this.people = 1});
  final String answer;
  final int people;

  static const answers = ['yes', 'maybe', 'no'];
}

/// One song in a service's song list: enough to show it and to open it from its book.
class SetlistSong {
  const SetlistSong({required this.songId, required this.albumId, required this.number, required this.title, this.altTitle = ''});
  final int songId;
  final int albumId;
  final int number;
  final String title;
  final String altTitle;

  Map<String, Object?> toMap() => {'songId': songId, 'albumId': albumId, 'number': number, 'title': title, 'altTitle': altTitle};
  static SetlistSong? fromMap(Object? m) {
    if (m is! Map) return null;
    final id = (m['songId'] as num?)?.toInt(), album = (m['albumId'] as num?)?.toInt();
    if (id == null || album == null) return null;
    return SetlistSong(
        songId: id, albumId: album, number: (m['number'] as num?)?.toInt() ?? 0, title: '${m['title'] ?? ''}', altTitle: '${m['altTitle'] ?? ''}');
  }
}

/// Today's songs (wireframe AH1–AH3): the worship team's list for a service, shown on Home from
/// [showFrom] (the evening before) until [showUntil] (the end of the service day).
class Setlist {
  const Setlist({required this.id, required this.title, required this.date, required this.showFrom, required this.showUntil, required this.songs});
  final String id;
  final String title;
  final DateTime date;
  final DateTime showFrom;
  final DateTime showUntil;
  final List<SetlistSong> songs;

  bool showing(DateTime now) => songs.isNotEmpty && !now.isBefore(showFrom) && now.isBefore(showUntil);
}

class LiveStream {
  final int id;
  final String title;
  final String description;
  final String image;
  final String youtubeUrl;
  final bool isLive;
  final String? youtubeId;
  final DateTime? scheduledStart;
  const LiveStream({
    required this.id,
    required this.title,
    required this.description,
    required this.image,
    required this.youtubeUrl,
    this.isLive = false,
    this.youtubeId,
    this.scheduledStart,
  });
}

class Ministry {
  final int id;
  final String name;
  final String info;
  final String image;
  final String meets;
  const Ministry({required this.id, required this.name, required this.info, required this.image, this.meets = ''});
}

/// A song book or album (the API's `Album`), e.g. "Songs of Zion".
class Album {
  final int id;

  /// Firestore `albums` doc id, so an event can link to its song book. Empty for song books.
  final String docId;
  final String title;
  final String image;
  final String artist;
  final String language;
  final int songCount;
  final bool isSongBook;

  /// Shown first on Songs with a New label, e.g. songs for this year's special meetings.
  final bool isNew;

  /// When the album is for, e.g. "Dec 4–6, 2026".
  final String dates;
  final DateTime? addedOn;
  const Album({
    required this.id,
    this.docId = '',
    required this.title,
    required this.image,
    this.artist = '',
    this.language = '',
    this.songCount = 0,
    this.isSongBook = false,
    this.isNew = false,
    this.dates = '',
    this.addedOn,
  });

  /// The same album with a corrected song count (songs that still exist).
  Album withSongCount(int n) => Album(
        id: id,
        docId: docId,
        title: title,
        image: image,
        artist: artist,
        language: language,
        songCount: n,
        isSongBook: isSongBook,
        isNew: isNew,
        dates: dates,
        addedOn: addedOn,
      );
}

class Song {
  final int id;

  /// Number in its song book (e.g. 112 in Songs of Zion). 0 when not numbered.
  final int number;
  final String title;

  /// Title in a second script, e.g. the Telugu title of a Songs of Zion song.
  final String altTitle;

  /// Bible reference printed with the song, e.g. "Psalm 2:1-10".
  final String reference;

  /// More Bible verses in the song, tagged by admins (Edit song › Bible verses in this song),
  /// e.g. ["Psalm 100", "Psalm 95:1"]. Searching one of them finds the song first.
  final List<String> refs;

  /// Singer or composer.
  final String artist;
  final String lyricist;
  final String image;
  final int? albumId;
  final String? albumTitle;

  /// Lyrics keyed by language name, e.g. {'Telugu': '...', 'English': '...'}.
  /// Stanzas are separated by a blank line.
  final Map<String, String> lyrics;
  final String? chordKey;
  final String? chords;
  final String? audioUrl;
  const Song({
    required this.id,
    required this.title,
    required this.artist,
    required this.image,
    this.number = 0,
    this.altTitle = '',
    this.reference = '',
    this.refs = const [],
    this.lyricist = '',
    this.albumId,
    this.albumTitle,
    this.lyrics = const {},
    this.chordKey,
    this.chords,
    this.audioUrl,
  });

  String get label => number > 0 ? '$number. $title' : title;

  Song withLyrics(Map<String, String> lyrics, {String? lyricist, String? chords}) => Song(
        id: id,
        number: number,
        title: title,
        altTitle: altTitle,
        reference: reference,
        refs: refs,
        artist: artist,
        lyricist: lyricist ?? this.lyricist,
        image: image,
        albumId: albumId,
        albumTitle: albumTitle,
        lyrics: lyrics,
        chordKey: chordKey,
        chords: chords ?? this.chords,
        audioUrl: audioUrl,
      );
}

/// Short clip, interview or testimony video.
class MediaItem {
  final int id;
  final String title;
  final String info;
  final String image;
  final String? videoUrl;
  final String duration;
  final String? youtubeId;
  const MediaItem({
    required this.id,
    required this.title,
    required this.image,
    this.info = '',
    this.videoUrl,
    this.duration = '',
    this.youtubeId,
  });
}

class SermonComment {
  /// The comment's document id ('' when the backend has none, e.g. the old API).
  final String id;
  final String name;
  final String text;
  final DateTime at;

  /// Written by the signed-in member (they can't report their own comment).
  final bool isMine;

  /// Who wrote it (their account id), so a member can block them. '' when unknown.
  final String authorId;
  const SermonComment({this.id = '', required this.name, required this.text, required this.at, this.isMine = false, this.authorId = ''});
}

/// A regular church service (API `Service`), e.g. Sunday Prayer.
class ChurchService {
  final int id;
  final String name;
  final String description;
  final String schedule;
  final String image;
  final IconDataRef icon;

  /// Link to join online (Zoom, Google Meet, WhatsApp…). Optional: a meeting can be online
  /// before its link is known.
  final String joinUrl;

  /// Where it happens: 'church', 'online', 'phone' or 'both' (church and online). '' for
  /// older entries: online when they have a link.
  final String where;

  /// The app used online: 'zoom', 'meet', 'whatsapp', 'teams', 'youtube' or 'other'.
  final String platform;

  /// Phone meetings: the number to call and its access code (both optional).
  final String phone;
  final String pin;

  /// Online meetings: the meeting ID and passcode, if the church shares them (optional).
  final String meetingId;
  final String passcode;

  /// Church admin › Services › Reminders (AD4): when people who turned service reminders on
  /// hear about it: 'dayBefore' (6 PM the day before), 'twoHours', '30min' (the default),
  /// 'start'.
  final List<String> reminders;

  /// Instead of (set in Church admin › Services): the regular services (by name) this one
  /// replaces on its days. Null for services saved before build 19: then a monthly meeting
  /// replaces a weekly one of the same kind (prayer, worship…), as it always did.
  final List<String>? insteadOf;

  /// Sorted out of the calendar names: lower case.
  bool replaces(ChurchService other) => insteadOf?.any((n) => n.toLowerCase() == other.name.toLowerCase()) ?? false;

  const ChurchService({
    required this.id,
    required this.name,
    required this.description,
    required this.image,
    this.schedule = '',
    this.icon = IconDataRef.prayer,
    this.joinUrl = '',
    this.where = '',
    this.platform = '',
    this.phone = '',
    this.pin = '',
    this.meetingId = '',
    this.passcode = '',
    this.reminders = defaultReminders,
    this.insteadOf,
  });

  static const defaultReminders = ['30min'];
  static const reminderKinds = ['dayBefore', 'twoHours', '30min', 'start'];

  /// From a saved list; unknown words dropped, an empty or missing list is the default.
  static List<String> readReminders(Object? v) {
    if (v is! List) return defaultReminders;
    return [for (final k in reminderKinds) if (v.contains(k)) k];
  }

  /// Held online (on its own, or with the church).
  bool get isOnline => where == 'online' || where == 'both' || (where.isEmpty && joinUrl.isNotEmpty);

  /// A phone call (a conference line, or the leader calls everyone).
  bool get isPhone => where == 'phone';

  /// Joined from the app: online (also when it's at church too) or by phone.
  bool get isRemote => isPhone || isOnline;

  /// "Zoom", "Phone", "Meet"…: the small tag on the This week tiles.
  String get placeTag => isPhone ? 'Phone' : (platform == 'other' ? 'Online' : (platform == 'meet' ? 'Meet' : platformName));

  /// "Zoom", "Google Meet"…
  String get platformName => switch (platform) {
        'meet' => 'Google Meet',
        'whatsapp' => 'WhatsApp',
        'teams' => 'Microsoft Teams',
        'youtube' => 'YouTube Live',
        'other' => 'online',
        _ => 'Zoom',
      };

  /// "At church", "Online · Zoom", "By phone", "At church and on Zoom".
  String get placeLabel => isPhone
      ? 'By phone'
      : where == 'both'
          ? (platform == 'other' ? 'At church and online' : 'At church and on $platformName')
          : isOnline
              ? (platform == 'other' ? 'Online' : 'Online · $platformName')
              : 'At church';

  /// Whether members can join from the app now (a link, or a number to call).
  bool get canJoin => isPhone ? phone.isNotEmpty : (isOnline && joinUrl.isNotEmpty);

  /// The join button: "Join on Zoom", "Call to join"…
  String get joinLabel => isPhone ? 'Call to join' : (platform == 'other' ? 'Join online' : 'Join on $platformName');

  /// What the join button opens: the link, or the phone number (with its access code).
  String get joinTarget {
    if (!isPhone) return joinUrl;
    final digits = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    final code = pin.replaceAll(RegExp(r'[^0-9#*]'), '');
    return code.isEmpty ? 'tel:$digits' : 'tel:$digits,,$code';
  }

  /// Short label on the This week tiles: "ZOOM", "MEET", "PHONE"…
  String get pillLabel => isPhone
      ? 'PHONE'
      : switch (platform) {
          'meet' => 'MEET',
          'whatsapp' => 'WHATSAPP',
          'teams' => 'TEAMS',
          'youtube' => 'YOUTUBE',
          'other' => 'ONLINE',
          _ => 'ZOOM',
        };

  /// Details for the calendar and the service page: how to join.
  String get joinDetails => [
        if (isPhone && phone.isNotEmpty) 'Call $phone${pin.isNotEmpty ? ', code $pin' : ''}',
        if (isPhone && phone.isEmpty) 'By phone: the leader will call you',
        if (isOnline && joinUrl.isNotEmpty) '$joinLabel: $joinUrl',
        if (isOnline && joinUrl.isEmpty) 'Online on $platformName: link shared before it starts',
        if (isOnline && meetingId.isNotEmpty) 'Meeting ID $meetingId',
        if (isOnline && passcode.isNotEmpty) 'Passcode $passcode',
      ].join('\n');
}

enum IconDataRef { prayer, worship, bible, family, fasting }

class Elder {
  final int id;
  final String name;
  final String role;
  final String bio;
  final String image;
  final String phone;
  const Elder(
      {required this.id,
      required this.name,
      required this.role,
      required this.bio,
      required this.image,
      this.phone = ''});
}

class ChurchInfo {
  final String name;
  final String address;
  final String country;
  final String phone;
  final String email;
  const ChurchInfo({
    required this.name,
    required this.address,
    required this.country,
    this.phone = '',
    this.email = '',
  });
}

class PrayerRequest {
  final int id;
  final String name;
  final String request;
  final String category;
  final DateTime createdAt;
  final int prayedCount;
  final bool isMine;

  /// Waiting for an admin's quick look before it goes on the wall (only its owner sees it).
  final bool held;

  /// Who shared it (their account id), so a member can block them. '' when unknown.
  final String authorId;

  /// The person who asked marked it answered; [answerNote] is their line of thanks (may be empty).
  final bool answered;
  final DateTime? answeredAt;
  final String answerNote;
  const PrayerRequest({
    required this.id,
    required this.name,
    required this.request,
    required this.category,
    required this.createdAt,
    this.prayedCount = 0,
    this.isMine = false,
    this.held = false,
    this.authorId = '',
    this.answered = false,
    this.answeredAt,
    this.answerNote = '',
  });

  PrayerRequest copyWith({int? prayedCount}) => PrayerRequest(
        id: id,
        name: name,
        request: request,
        category: category,
        createdAt: createdAt,
        prayedCount: prayedCount ?? this.prayedCount,
        isMine: isMine,
        held: held,
        authorId: authorId,
        answered: answered,
        answeredAt: answeredAt,
        answerNote: answerNote,
      );
}

/// A quick poll an admin asked (Home card). [counts] has one number per option.
class Poll {
  const Poll({
    required this.id,
    required this.question,
    required this.options,
    required this.closesAt,
    this.counts = const [],
    this.myChoice,
    this.showResults = true,
  });
  final String id;
  final String question;
  final List<String> options;
  final DateTime closesAt;
  final List<int> counts;

  /// This member's answer (index into [options]); null before they answer.
  final int? myChoice;

  /// Members see the results after they answer (admins can keep them private).
  final bool showResults;

  int get total => counts.fold(0, (a, b) => a + b);
  int countOf(int i) => i < counts.length ? counts[i] : 0;
  bool isOpen(DateTime now) => now.isBefore(closesAt);

  Poll answered(int choice) {
    final c = List<int>.generate(options.length, countOf);
    if (myChoice != null && myChoice! < c.length && c[myChoice!] > 0) c[myChoice!]--;
    c[choice]++;
    return Poll(id: id, question: question, options: options, closesAt: closesAt, counts: c, myChoice: choice, showResults: showResults);
  }
}

/// Church admin › Trivia › Insights, and a member's own "My trivia" page.
class TriviaPart {
  const TriviaPart(this.name, this.right, this.answered);
  final String name;
  final int right;
  final int answered;
  int get percent => answered == 0 ? 0 : (100 * right / answered).round();
}

/// A member's own trivia numbers (only they see them).
class MyTriviaStats {
  const MyTriviaStats({
    this.points = 0,
    this.answered = 0,
    this.right = 0,
    this.streak = 0,
    this.bestStreak = 0,
    this.weekRank,
    this.weekPoints = 0,
    this.lastDays = const [],
    this.parts = const [],
  });
  final int points;
  final int answered;
  final int right;
  final int streak;
  final int bestStreak;
  final int? weekRank;
  final int weekPoints;

  /// The last 7 days, oldest first: true when all of the day's questions were answered.
  final List<bool> lastDays;

  /// Parts of the Bible, strongest first (only parts with a few answers).
  final List<TriviaPart> parts;
  int get percent => answered == 0 ? 0 : (100 * right / answered).round();
}

class Book {
  final int id;
  final String title;
  final String author;
  final String image;
  final String description;
  const Book({required this.id, required this.title, required this.author, required this.image, this.description = ''});
}

/// A photo album in the gallery. Its year (from [date]) decides which year folder it's in, so
/// Christmas photos added in January still land in the old year.
class GalleryAlbum {
  const GalleryAlbum({
    required this.id,
    required this.title,
    required this.date,
    this.cover = '',
    this.eventId = '',
    this.photoCount = 0,
    this.auto = false,
  });
  final String id;
  final String title;
  final DateTime date;
  final String cover;

  /// The event (banner) these photos are from: its page shows "Photos from these meetings".
  final String eventId;
  final int photoCount;

  /// "Moments <year>": made automatically for photos added without an album.
  final bool auto;
  int get year => date.year;
}

class GalleryPhoto {
  const GalleryPhoto({required this.id, required this.url, this.thumb = '', this.caption = ''});
  final String id;
  final String url;

  /// A small copy for grids (falls back to [url]).
  final String thumb;
  final String caption;
  String get small => thumb.isEmpty ? url : thumb;
}

class GalleryPicture {
  final int id;
  final String image;
  final String caption;
  const GalleryPicture({required this.id, required this.image, this.caption = ''});
}

class BiblePassage {
  final String reference;
  final String title;
  final List<String> verses;
  const BiblePassage({required this.reference, required this.title, required this.verses});
}

/// Something the church or the app wants the member to see (service reminders, new messages, prayer updates).
class NotificationItem {
  final int id;
  final String title;
  final String detail;
  final DateTime at;

  /// `announcement`, `event`, `sermon`, `prayer`, `reading` or `service`; picks the icon and where a tap goes.
  final String kind;

  /// For announcements: the screen the admin chose (`home`, `watch`, `prayer`). Empty: none.
  final String route;
  const NotificationItem({required this.id, required this.title, required this.detail, required this.at, required this.kind, this.route = ''});
}

/// How long notifications stay in the bell.
const notificationDays = 30;

/// A number for a notification that stays the same on every phone and every launch
/// (Dart's hashCode doesn't), so read and cleared marks keep pointing at the right one.
int stableNoticeId(String docId) {
  var h = 0x811c9dc5;
  for (final c in docId.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h & 0x7fffffff;
}

class UserProfile {
  final String name;
  final String email;
  final String? token;

  /// Set when the person signed in with their phone number.
  final String phone;
  const UserProfile({required this.name, required this.email, this.token, this.phone = ''});

  /// Email, or phone number for phone sign-ins.
  String get contact => email.isNotEmpty ? email : phone;

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    return parts.take(2).map((p) => p[0].toUpperCase()).join();
  }
}

/// The parts of a member's profile that live in `users/{uid}` beside the name.
class ProfileDetails {
  const ProfileDetails({
    this.email = '',
    this.birthday,
    this.showOnLeaderboard = true,
    this.celebrate = true,
    this.photoUrl = '',
    this.celebrateAnniversary = true,
    this.celebrateChildren = true,
    this.married = false,
    this.parent = false,
  });

  /// From the church family list (kept by the server): married there, and a parent of someone
  /// there. Edit profile shows the anniversary and children switches only then.
  final bool married;
  final bool parent;

  /// "Let the church celebrate my birthday" (off: nobody is told, elders included).
  final bool celebrate;

  /// Settings › Celebrations: our wedding anniversary (off for either spouse: neither is told),
  /// and my children's birthdays (off: only this parent stops getting them).
  final bool celebrateAnniversary;
  final bool celebrateChildren;

  ProfileDetails copyWith({String? email, DateTime? birthday, bool? showOnLeaderboard, bool? celebrate, String? photoUrl, bool? celebrateAnniversary, bool? celebrateChildren, bool? married, bool? parent}) =>
      ProfileDetails(
        email: email ?? this.email,
        birthday: birthday ?? this.birthday,
        showOnLeaderboard: showOnLeaderboard ?? this.showOnLeaderboard,
        celebrate: celebrate ?? this.celebrate,
        photoUrl: photoUrl ?? this.photoUrl,
        celebrateAnniversary: celebrateAnniversary ?? this.celebrateAnniversary,
        celebrateChildren: celebrateChildren ?? this.celebrateChildren,
        married: married ?? this.married,
        parent: parent ?? this.parent,
      );

  /// The profile photo (You › tap your photo), or empty.
  final String photoUrl;

  /// Optional contact email (phone members sign in without one).
  final String email;
  final DateTime? birthday;

  /// Off: answers still count for the member, but their name stays off the weekly board.
  final bool showOnLeaderboard;
}

/// A playlist on the church's YouTube channel (Watch shows one shelf per playlist).
class VideoPlaylist {
  const VideoPlaylist({required this.id, required this.title, required this.thumbnail, required this.count, this.kind = 'series'});
  final String id;
  final String title;
  final String thumbnail;
  final int count;

  /// series, testimony or interview.
  final String kind;
}

/// A video from the church's YouTube channel.
class ChannelVideo {
  const ChannelVideo({
    required this.id,
    required this.title,
    required this.thumbnail,
    required this.published,
    this.duration = '',
    this.description = '',
    this.preacher = '',
    this.embeddable = true,
    this.type = 'sermon',
    this.liveRecording = false,
    this.needsLabel = false,
  });

  /// The YouTube video id.
  final String id;
  final String title;
  final String thumbnail;
  final DateTime published;
  final String duration;
  final String description;
  final String preacher;
  final bool embeddable;

  /// sermon, song, testimony, interview or short (as sorted by the YouTube sync).
  final String type;

  /// A recording of a live stream (a service, or a YouTube Premiere), not an upload.
  final bool liveRecording;

  /// The sync wasn't sure what it is and no admin has labelled it yet (Church admin › Videos).
  /// Home leaves it out until it has a label.
  final bool needsLabel;
}

/// The three kinds of trivia question.
enum QuizType {
  /// Four choices, one right.
  one,

  /// A statement; the choices are True and False.
  trueFalse,

  /// Four or five choices, two or three right. The answer (and the member's choice) is a
  /// bitmask: bit i set = choice i ticked.
  pickAll;

  static QuizType parse(Object? v) => switch (v) {
        'truefalse' => QuizType.trueFalse,
        'pickall' => QuizType.pickAll,
        _ => QuizType.one,
      };
}

/// Choice indexes in a pick-all bitmask.
Set<int> quizPicks(int mask) => {for (var i = 0; i < 31; i++) if ((mask >> i) & 1 == 1) i};

/// The bitmask for a set of ticked choices.
int quizMask(Iterable<int> picks) => picks.fold(0, (m, i) => m | (1 << i));

/// One of today's trivia questions (no answer: that stays on the server).
class QuizItem {
  const QuizItem({required this.id, required this.question, required this.choices, this.type = QuizType.one});
  final String id;
  final String question;
  final List<String> choices;
  final QuizType type;
}

/// A member's answer to one question, once the server has checked it.
class QuizAnswer {
  const QuizAnswer({required this.choice, this.correct, this.answer, this.ref = '', this.points = 0, this.rightPercent});

  /// The choice's index, or for a pick-all question a bitmask of the ticked choices.
  final int choice;
  final bool? correct;

  /// The right choice's index, or a bitmask of the right choices (pick all).
  final int? answer;
  final String ref;
  final int points;

  /// How much of the church got this one right (0–100), when known.
  final int? rightPercent;
}

/// answerQuiz's reply (see backend/functions/src/quizFunctions.ts) as a [QuizAnswer]:
/// `{index, choice, correct, answer, ref, points, stats: {answered, right, rightPercent}}`.
QuizAnswer quizReply(Map<String, dynamic> m) {
  final stats = m['stats'];
  return QuizAnswer(
    choice: (m['choice'] as num?)?.toInt() ?? 0,
    correct: m['correct'] as bool?,
    answer: (m['answer'] as num?)?.toInt(),
    ref: '${m['ref'] ?? ''}',
    points: (m['points'] as num?)?.toInt() ?? 0,
    rightPercent: stats is Map ? (stats['rightPercent'] as num?)?.toInt() : null,
  );
}

/// Today's five trivia questions and this member's answers so far.
class DailyQuiz {
  const DailyQuiz({required this.date, required this.week, required this.items, this.answers = const {}, this.players = 0});
  final String date;
  final String week;
  final List<QuizItem> items;
  final Map<int, QuizAnswer> answers;

  /// People who have played today.
  final int players;

  int get total => items.length;
  int get done => answers.length;
  int get right => answers.values.where((a) => a.correct == true).length;
  int get points => answers.values.fold(0, (s, a) => s + a.points);
  bool get finished => total > 0 && done >= total;
  int? get nextIndex {
    for (var i = 0; i < items.length; i++) {
      if (!answers.containsKey(i)) return i;
    }
    return null;
  }

  DailyQuiz withAnswer(int index, QuizAnswer a) =>
      DailyQuiz(date: date, week: week, items: items, answers: {...answers, index: a}, players: players);
}

class LeaderboardEntry {
  const LeaderboardEntry({required this.uid, required this.name, required this.points, this.correct = 0, this.streak = 0, this.days = 0});
  final String uid;
  final String name;
  final int points;
  final int correct;
  final int streak;

  /// Days played (the month's and all-time boards).
  final int days;
}

/// Which board: this week's (starts over every Monday), this month's, or all time.
enum BoardPeriod { week, month, allTime }

/// Last month's trivia champion, on Home on the 1st and 2nd (wireframe AF2).
class Champion {
  const Champion({required this.month, required this.monthName, required this.name, required this.points, this.days = 0});
  final String month;
  final String monthName;
  final String name;
  final int points;
  final int days;

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '';
    return (parts.length == 1 ? parts.first.substring(0, 1) : '${parts.first[0]}${parts.last[0]}').toUpperCase();
  }
}

/// This week's leaderboard: the top players and where the signed-in member stands.
class Leaderboard {
  const Leaderboard({required this.week, required this.top, this.me, this.myRank});
  final String week;
  final List<LeaderboardEntry> top;
  final LeaderboardEntry? me;
  final int? myRank;
}

// ------------------------------------------------------------------ giving

/// The funds a member can give to (same list as the server's `FUNDS`).
/// Funds on the Give screen: admins change them in Church admin › Church details.
List<String> get giftFunds => ChurchSettings.current.giveFunds;

/// "$100" or "$12.50".
String formatDollars(int cents) {
  final whole = cents ~/ 100;
  final rest = cents % 100;
  final w = whole.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  return rest == 0 ? '\$$w' : '\$$w.${rest.toString().padLeft(2, '0')}';
}

/// A gift the server has started: Stripe's payment sheet completes it.
class GiftCheckout {
  const GiftCheckout({required this.id, required this.clientSecret, this.needsEmail = true, this.demo = false, this.publishableKey = ''});
  final String id;
  final String clientSecret;

  /// The sheet asks for an email (for the receipt) when the member has none on file.
  final bool needsEmail;

  /// Demo and web preview: no real payment; the app shows a stand-in sheet.
  final bool demo;

  /// Stripe's publishable key from the server (it matches the server's secret key, test or live).
  final String publishableKey;
}

/// One gift in My giving.
class Gift {
  const Gift({required this.id, required this.amountCents, required this.fund, required this.method, required this.date, this.monthly = false});
  final String id;
  final int amountCents;
  final String fund;

  /// "Apple Pay", "Visa ending 4242"…
  final String method;
  final DateTime date;
  final bool monthly;
}

enum MonthlyStatus { active, paused, failed, canceled }

/// A monthly gift: charged on the same day each month until paused or canceled.
class MonthlyGift {
  const MonthlyGift({
    required this.id,
    required this.amountCents,
    required this.fund,
    required this.method,
    required this.nextDate,
    this.status = MonthlyStatus.active,
  });
  final String id;
  final int amountCents;
  final String fund;
  final String method;
  final DateTime nextDate;
  final MonthlyStatus status;

  static MonthlyStatus parseStatus(Object? v) => switch (v) {
        'paused' => MonthlyStatus.paused,
        'failed' => MonthlyStatus.failed,
        'canceled' => MonthlyStatus.canceled,
        _ => MonthlyStatus.active,
      };
}

/// Where the signed-in person stands with the Bethel list (wireframes AC1, AC2).
class BethelStatus {
  const BethelStatus({this.member = false, this.asked = false, this.photosLocked = false});

  /// On the list (or an admin).
  final bool member;

  /// Asked to join and waiting.
  final bool asked;

  /// Church admin › Bethel only › Photos is on.
  final bool photosLocked;

  /// The gallery is closed to this person.
  bool get galleryLocked => photosLocked && !member;
}

/// A birthday promise from the elders (wireframes Z2–Z4): a Bible promise, a personal word and
/// who signed it. The member sees it from their birthday on, in More › My birthday promises.
class BirthdayPromise {
  const BirthdayPromise({
    required this.year,
    required this.month,
    required this.day,
    this.ref = '',
    this.text = '',
    this.word = '',
    this.signed = '',
    this.thanked = false,
    this.key = '',
    this.kind = 'birthday',
    this.forName = '',
    this.age,
    this.years,
    this.photoUrls = const [],
    this.hasApp = true,
  });
  final int year;
  final int month;
  final int day;

  /// "Numbers 6:24–25" and its KJV words; empty when the elders wrote no promise.
  final String ref;
  final String text;
  final String word;

  /// "Bro. Moses, for the elders".
  final String signed;
  final bool thanked;

  /// Its id under users/{uid}/promises: "2026" for the member's own birthday, "2026-c-…" for a
  /// child's, "2026-a-…" for the member's wedding anniversary.
  final String key;

  /// 'birthday' (the member's own), 'child' (one of their children's) or 'anniversary'.
  final String kind;

  /// "Jessie", or "Vinod & Madhavi" for an anniversary (empty for the member's own birthday).
  final String forName;

  /// A child's age (only when under 18 and the year is known); years married when known.
  final int? age;
  final int? years;

  /// Who it is for: their profile photo or the one the admins added (two for a couple).
  final List<String> photoUrls;

  /// A child's birthday: whether the child has the app (then the full-screen moment is theirs,
  /// and the parent gets the card only).
  final bool hasApp;

  bool get hasPromise => ref.isNotEmpty;
  bool get isChild => kind == 'child';
  bool get isAnniversary => kind == 'anniversary';

  /// The order on Home: your birthday, your anniversary, then your children's.
  int get order => isChild ? 2 : (isAnniversary ? 1 : 0);

  bool isOn(DateTime d) => d.month == month && d.day == day || (month == 2 && day == 29 && d.month == 2 && d.day == 28 && !_leap(d.year));

  static bool _leap(int y) => (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;
}

