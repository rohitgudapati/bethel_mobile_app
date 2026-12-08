import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/church_settings.dart';
import 'package:bethelprayerhouse/app/local_store.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/give/give_rules.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _samuel = UserProfile(name: 'Samuel Raju', email: 's@example.com');

class _StillSignedIn extends MockRepository {
  @override
  Future<UserProfile?> currentUser() async => _samuel;
}

/// What Apple's reviewers check: blocking abusive people, and no in-app giving on iPhone until
/// Apple approves the church as a nonprofit.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    ChurchSettings.current = const ChurchSettings();
  });

  test('blocking a person hides them and is remembered; unblocking brings them back', () async {
    final state = AppState(repository: MockRepository());
    await state.restore(await LocalStore.open());
    state
      ..signInAs(_samuel)
      ..blockPerson('uid-1', 'Rude Person');
    expect(state.isBlocked('uid-1'), isTrue);
    expect(state.isBlocked(''), isFalse, reason: 'unknown authors are never hidden by accident');
    await Future<void>.delayed(Duration.zero);

    final again = AppState(repository: _StillSignedIn());
    await again.restore(await LocalStore.open());
    expect(again.blockedPeople, {'uid-1': 'Rude Person'});
    again.unblockPerson('uid-1');
    expect(again.isBlocked('uid-1'), isFalse);
  });

  test('Give waits for the church switch on iPhone; Android always shows it', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(giveShown(), isFalse);
    ChurchSettings.current = ChurchSettings.fromMap(const {'giveOnIphone': true});
    expect(giveShown(), isTrue);

    ChurchSettings.current = const ChurchSettings();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(giveShown(), isTrue);
  });

  test('the privacy policy and terms links are never empty', () {
    expect(const ChurchSettings().privacyUrl, startsWith('https://'));
    expect(ChurchSettings.fromMap(const {'privacyUrl': ''}).termsUrl, startsWith('https://'));
  });
}
