import '../admin/admin_store.dart';
import '../app/account_sync.dart';
import '../prayer/private_prayer.dart';
import 'models.dart';

/// What "Send me a test notification" did. [problem]: 'no-token' (this phone never registered
/// for notifications), a Firebase error code, or null when it was sent.
class TestPushResult {
  const TestPushResult({required this.sent, this.problem});
  final int sent;
  final String? problem;
}

/// Everything the UI needs from the backend.
///
/// Two implementations:
///  * [FirebaseRepository] – the live church data (Firestore, Functions, Storage).
///  * [MockRepository] – built-in sample content for the demo, tests and design work.
abstract class BethelRepository {
  /// The same reads, answered only from what's already on the phone (no network): Home shows
  /// it instantly while the fresh data loads. Null where there's no such copy (the demo).
  BethelRepository? get phoneCopy;

  Future<UserProfile> signIn(String email, String password);
  Future<UserProfile> signUp(String name, String email, String password);

  /// Phone sign-in, step 1: text a 6-digit code to [phone] (E.164, e.g. +16305551234).
  Future<void> sendPhoneCode(String phone);

  /// Phone sign-in, step 2: check the code. [name] is saved for new accounts.
  Future<UserProfile> verifyPhoneCode(String code, {String name = ''});

  /// Sign in with Apple or Google. [provider] is `'apple'` or `'google'`.
  Future<UserProfile> signInWithProvider(String provider);

  /// Emails a password-reset link.
  Future<void> sendPasswordReset(String email);

  /// Saves the name a new member types after verifying (phone, Apple or Google).
  Future<UserProfile> updateName(String name);

  /// Edit profile: email, birthday and leaderboard choice (stored in `users/{uid}`).
  Future<ProfileDetails> profileDetails();

  /// Saves the Edit profile form and returns the updated profile.
  Future<UserProfile> updateProfile({required String name, String email = '', DateTime? birthday, bool showOnLeaderboard = true});

  /// "Let the church celebrate my birthday".
  Future<void> setCelebrate(bool on);

  /// Settings › Celebrations: 'celebrate' (my birthday), 'celebrateAnniversary',
  /// 'celebrateChildren'.
  Future<void> setCelebration(String field, bool on);

  /// The profile photo: [jpeg] replaces it (null removes it). Returns the new address or ''.
  Future<String> setProfilePhoto(List<int>? jpeg);

  /// Today's celebrations for the signed-in member: their birthday, their wedding anniversary,
  /// their children's birthdays, each with the elders' promise if there is one, in Home's order.
  /// Empty on other days (and for guests).
  Future<List<BirthdayPromise>> celebrationsToday();

  /// Every promise the elders gave this member, their anniversaries and their children, newest first.
  Future<List<BirthdayPromise>> myPromises();

  /// "Say thanks": tells the elder who signed it.
  Future<void> thankPromise(String key);

  /// Deletes the account and the member's data (Apple requires this for apps with sign-in).
  Future<void> deleteAccount();

  /// Who must confirm a delete first: 'apple' (Apple always asks, to disconnect the Apple ID),
  /// 'google' (Google may ask), or '' (nothing to confirm).
  String get deleteConfirmedBy;

  Future<ChurchInfo> churchInfo();

  /// Church details admins edit (Firestore `church/info`): see ChurchSettings.fromMap.
  Future<Map<String, dynamic>> churchSettings();

  /// Church admin: reads and writes with history and undo. Only admins can write.
  AdminStore get admin;

  // Verse of the day
  Future<DailyVerse> todayVerse();
  Future<List<DailyVerse>> verseArchive();
  Future<void> likeVerse(int id, bool liked);
  Future<void> shareVerse(int id);

  // Watch / resources
  Future<List<LiveStream>> liveStreams();
  Future<List<Sermon>> sermons();

  /// The channel's playlists, in the channel's order.
  Future<List<VideoPlaylist>> playlists();

  /// Videos in a playlist, newest first.
  Future<List<ChannelVideo>> playlistVideos(String playlistId, {int limit = 50});

  /// The most recent recorded service (a finished live stream).
  Future<ChannelVideo?> latestService();

  /// Past live streams (services), newest first — the channel's Live tab.
  Future<List<ChannelVideo>> liveRecordings({int limit = 60});

  /// The channel's newest videos of every kind, newest first (Home picks "Missed it?" and "New song").
  Future<List<ChannelVideo>> recentVideos({int limit = 12});

  /// Uploaded videos (songs, testimonies, messages, shorts), newest first — the channel's Videos tab.
  Future<List<ChannelVideo>> uploads({int limit = 120});
  Future<List<SermonComment>> sermonComments(int sermonId);
  Future<void> addSermonComment(int sermonId, String text);

  /// "Report" a comment: one report per member. It waits in Church admin › Video comments,
  /// and at two reports from different members it hides until an admin looks.
  Future<void> reportSermonComment(int sermonId, String commentId);

  /// Church admin: hides a comment from everyone (it can be put back in Video comments).
  Future<void> hideSermonComment(int sermonId, SermonComment comment);

  /// Church admin: deletes a comment (it can be put back from Recently deleted for 30 days).
  Future<void> deleteSermonComment(int sermonId, SermonComment comment);
  Future<List<MediaItem>> shorts();
  Future<List<MediaItem>> interviews();
  Future<List<MediaItem>> testimonies();

  // Church life
  /// Events members see. [drafts]: also banners saved as drafts (Church admin only).
  Future<List<ChurchEvent>> events({bool drafts = false});
  Future<List<ChurchService>> services();
  Future<void> bookService(int serviceId, {required String name, required String phone, required String note});
  Future<List<Ministry>> ministries();
  Future<List<Elder>> elders();
  Future<List<Book>> books();
  Future<List<GalleryPicture>> pictures();

  /// Gallery albums, newest first.
  Future<List<GalleryAlbum>> galleryAlbums();

  /// An album's photos, in order.
  Future<List<GalleryPhoto>> galleryPhotos(String albumId);

  // Songs & song books
  /// Song books and albums. Song books (`isSongBook`) come first.
  Future<List<Album>> albums();
  Future<List<Song>> songsForAlbum(int albumId);

  /// Topic ranges per song book, keyed by book title: {'Songs of Zion': [{en, te, from, to, icon}]}.
  /// Empty means use the ranges built into the app.
  Future<Map<String, List<Map<String, dynamic>>>> songTopics();
  Future<List<Song>> trendingSongs();

  /// Full song with lyrics in every available language, lyricist and chords.
  Future<Song> songDetail(Song song);

  // Quick polls
  /// The newest poll still open, with this member's answer; null when there is none.
  Future<Poll?> openPoll();

  /// Answers (or changes the answer to) a poll while it is open.
  Future<void> votePoll(String pollId, int choice);

  // Event RSVP
  /// This member's answer for [event] (events with RSVP on); null before they answer.
  Future<Rsvp?> myRsvp(ChurchEvent event);

  /// Saves (or changes) this member's answer.
  Future<void> saveRsvp(ChurchEvent event, Rsvp rsvp);

  // Today's songs
  /// The song list showing now (the evening before a service until the end of its day), or null.
  Future<Setlist?> todaysSongs();

  // Prayer
  /// Public prayer wall. The API has no list endpoint yet, so the API
  /// implementation returns only what this device submitted.
  Future<List<PrayerRequest>> prayerWall();

  /// Today's five trivia questions (null until the church's server has published them),
  /// with this member's answers so far.
  Future<DailyQuiz?> dailyQuiz();

  /// Answers question [index] of [quiz] ([choice] is an index, or a bitmask for pick all) and
  /// completes with the checked result in one reply: right or wrong, the right answer, the verse,
  /// points and how much of the church got it right. Throws a message to show when it fails.
  Future<QuizAnswer> answerQuiz(DailyQuiz quiz, int index, int choice);

  /// "Report this question" after answering it. Three members reporting the same question
  /// take it out of use on the server.
  Future<void> reportQuestion(DailyQuiz quiz, int index, String reason);

  /// This week's leaderboard, or last week's final standings; with [period], this month's
  /// board or the all-time board.
  Future<Leaderboard> leaderboard({int limit = 10, bool lastWeek = false, BoardPeriod period = BoardPeriod.week});

  /// Last month's champion, on the 1st and 2nd of the month (Central time); otherwise null.
  Future<Champion?> champion();
  Future<PrayerRequest> submitPrayer({
    required String name,
    required String email,
    required String phone,
    required String request,
    required String category,
    required bool shareOnWall,
  });
  Future<void> prayFor(int prayerId);

  /// Where the signed-in person stands with the Bethel list.
  Future<BethelStatus> bethelStatus();

  /// "I attend Bethel · Ask to join" (wireframe AC2): the admins are told.
  Future<void> askToJoin({required String name, required String phone, required String reason});

  /// The person who asked marks their request answered, with an optional line of thanks
  /// (shown on the wall's Answered list; everyone who prayed is told).
  Future<void> answerPrayer(int prayerId, {String note = ''});

  /// Song searches, for Church admin › Song searches (AB5): only the words and whether a song was
  /// found, never who searched. Failing quietly is fine.
  Future<void> logSongSearch(String words, {required bool found});

  // Private prayer requests (submitPrayer with shareOnWall: false). See lib/prayer/private_prayer.dart.

  /// The elders who read private requests ("Pastor John", "Samuel Raju"). Empty when the church
  /// has none yet: then a private request goes to the church admins.
  Future<List<String>> prayerElders();

  /// Private requests this person may read: an elder's list (plus any sent to the admins when
  /// there were no elders), or for other admins only those sent to the admins. Newest first.
  Future<List<PrivatePrayer>> privatePrayers();

  /// "I prayed" on a private request (an elder's own mark; tap again to take it back).
  Future<void> setPrivatePrayed(String id, bool prayed);

  /// Whether the signed-in admin is an elder (custom claim `elder`).
  Future<bool> isElder();

  /// "Report": at two reports from different members the request hides until an admin looks.
  Future<void> reportPrayer(int prayerId);

  /// This member's trivia numbers for My trivia.
  Future<MyTriviaStats> myTriviaStats();

  Future<List<BiblePassage>> readingPlan();

  /// Newest first. Read state is kept on the device.
  Future<List<NotificationItem>> notifications();

  // Notifications and admin

  /// Saves this phone's push token so the church can send it prayer updates.
  Future<void> savePushToken(String token, {bool prayer = true});

  /// Admins: sends one test notification to the caller's own phones (sendTestPush).
  Future<TestPushResult> sendTestPush();

  /// The signed-in member's id (the Firebase uid), or null. Keeps each person's settings apart
  /// on a shared phone.
  String? currentAccountId();

  /// What [account] keeps in their account: notes, favourites, highlights, saved verses
  /// (account_sync.dart). Null for a guest, or when [account] isn't the one signed in.
  Future<AccountData?> loadAccountData(String account);

  /// Saves the library document (favourites, likes, highlights, saved verses…) to [account].
  Future<void> saveAccountLibrary(String account, Map<String, Object?> library);

  /// Saves one note (or its deleted marker) to [account].
  Future<void> saveAccountNote(String account, Map<String, Object?> note);

  /// The member still signed in on this phone from last time (not a guest), or null.
  Future<UserProfile?> currentUser();

  /// Ends the session on this phone: this phone stops getting the member's prayer updates,
  /// then the sign-in itself ends, so nothing more can be read or written as that member.
  Future<void> signOut({String? pushToken});

  /// Whether the signed-in member is a church admin (custom claim `admin`).
  Future<bool> isAdmin();

  /// Uploads a banner image and returns its URL (Firebase Storage `banners/`).
  Future<String> uploadBanner(List<int> bytes, {required String fileName});

  /// Creates (empty [docId]) or replaces an event. [data] uses the `events` fields.
  Future<String> saveEvent(String docId, Map<String, Object?> data);

  /// Removes an event and its banner from the app.
  Future<void> deleteEvent(String docId);

  // Giving (Stripe). Card details never pass through here: Stripe's sheet sends them to Stripe.

  /// Starts a gift on the server. Guests can give once; monthly needs an account.
  Future<GiftCheckout> startGift({required int amountCents, required String fund, required bool monthly});

  /// Called after the payment sheet succeeds. The server records real gifts from Stripe's
  /// webhook, so this only matters for the demo.
  Future<void> giftCompleted(GiftCheckout checkout, {required int amountCents, required String fund, required bool monthly});

  /// This member's gifts, newest first.
  Future<List<Gift>> myGifts();

  /// This member's monthly gifts (active, paused or failed; canceled ones are left out).
  Future<List<MonthlyGift>> myMonthlyGifts();

  /// [action] is `pause`, `resume`, `cancel` or `amount` (with [amountCents]).
  Future<void> manageMonthlyGift(String id, String action, {int? amountCents});
}
