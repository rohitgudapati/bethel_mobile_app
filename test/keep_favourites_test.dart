import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/local_store.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _samuel = UserProfile(name: 'Samuel Raju', email: 's@example.com');
const _ruth = UserProfile(name: 'Ruth Kumar', email: 'ruth@example.com');

/// The app opened again with [who] still signed in.
class _StillSignedIn extends MockRepository {
  _StillSignedIn(this.who);
  final UserProfile who;
  @override
  Future<UserProfile?> currentUser() async => who;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('favourites, recent songs, likes, RSVPs and lyrics size survive closing the app', () async {
    final state = AppState(repository: MockRepository());
    await state.restore(await LocalStore.open());
    state
      ..signInAs(_samuel)
      ..toggleSavedSong(101)
      ..toggleSavedSong(202)
      ..toggleVerseLike(7)
      ..toggleRsvp(20)
      ..setLyricsScale(1.4)
      ..openedSong(const Song(id: 101, number: 12, title: 'Amazing Grace', artist: '', image: '', albumTitle: 'Bethel English Songs'));
    await Future<void>.delayed(Duration.zero);

    final again = AppState(repository: _StillSignedIn(_samuel));
    await again.restore(await LocalStore.open());
    expect(again.savedSongs, {101, 202});
    expect(again.isVerseLiked(7), isTrue);
    expect(again.rsvps, {20});
    expect(again.lyricsScale, 1.4);
    expect(again.recentSongs.single.title, 'Amazing Grace');
    expect(again.recentSongs.single.number, 12);
    expect(again.recentSongs.single.albumTitle, 'Bethel English Songs');
  });

  test('un-saving is remembered too, and each person keeps their own', () async {
    final state = AppState(repository: MockRepository());
    await state.restore(await LocalStore.open());
    state
      ..signInAs(_samuel)
      ..toggleSavedSong(101)
      ..toggleSavedSong(202)
      ..toggleSavedSong(101); // un-save
    await Future<void>.delayed(Duration.zero);

    // Someone else signs in on the same phone: none of Samuel's favourites.
    await state.signOut();
    state.signInAs(_ruth);
    expect(state.savedSongs, isEmpty);
    state.toggleSavedSong(303);
    await Future<void>.delayed(Duration.zero);

    // Samuel back on this phone: his favourites, not Ruth's.
    await state.signOut();
    state.signInAs(_samuel);
    expect(state.savedSongs, {202});
  });

  test('cleared recent songs stay cleared', () async {
    final state = AppState(repository: MockRepository());
    await state.restore(await LocalStore.open());
    state
      ..signInAs(_samuel)
      ..openedSong(const Song(id: 1, title: 'A', artist: '', image: ''))
      ..clearRecentSongs();
    await Future<void>.delayed(Duration.zero);
    final again = AppState(repository: _StillSignedIn(_samuel));
    await again.restore(await LocalStore.open());
    expect(again.recentSongs, isEmpty);
  });
}
