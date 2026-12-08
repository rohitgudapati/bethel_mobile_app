/// Church details that admins change in the app (Church admin › Church details), stored in
/// Firestore `church/info`. Read synchronously everywhere through [ChurchSettings.current]:
/// the app starts with the copy saved on the phone last time (no waiting for the network),
/// then quietly refreshes it.
class ChurchSettings {
  const ChurchSettings({
    this.name = 'Bethel Prayer House',
    this.address = '7S201 South River Rd, Naperville, IL 60540',
    this.city = 'Naperville, IL',
    this.phone = '',
    this.email = '',
    this.youtubeUrl = const String.fromEnvironment('YOUTUBE_URL', defaultValue: 'https://www.youtube.com/@bethelprayerhousenaperville'),
    this.facebookUrl = const String.fromEnvironment('FACEBOOK_URL', defaultValue: 'https://www.facebook.com/BethelPrayerHouse'),
    this.instagramUrl = const String.fromEnvironment('INSTAGRAM_URL', defaultValue: 'https://www.instagram.com/BethelPrayerHouse'),
    this.websiteUrl = const String.fromEnvironment('WEBSITE_URL', defaultValue: 'https://bethelprayerhouse.org'),
    this.privacyUrl = const String.fromEnvironment('PRIVACY_URL', defaultValue: defaultPrivacyUrl),
    this.termsUrl = const String.fromEnvironment('TERMS_URL', defaultValue: defaultTermsUrl),
    this.sundayHour = 15,
    this.sundayMinute = 0,
    this.giveFunds = const ['Tithe', 'Offering', 'Missions', 'Building fund'],
    this.eldersIntro = defaultEldersIntro,
    this.prayerApproval = false,
    this.giveOnIphone = false,
  });

  final String name;
  final String address;
  final String city;
  final String phone;
  final String email;
  final String youtubeUrl;
  final String facebookUrl;
  final String instagramUrl;
  final String websiteUrl;
  final String privacyUrl;
  final String termsUrl;

  /// Sunday worship start (the live card, "starting soon" and reminders use it).
  final int sundayHour;
  final int sundayMinute;
  final List<String> giveFunds;
  final String eldersIntro;

  /// Prayer wall: every new public request waits for an admin (off: they post right away).
  final bool prayerApproval;

  /// Give inside the iPhone app. Apple allows in-app donations only for nonprofits it has
  /// approved (with Apple Pay), so this stays off until then; Android and the web always show Give.
  final bool giveOnIphone;

  /// The church's privacy policy and terms, served by the web admin site (web/privacy.html,
  /// web/terms.html) until the church website has its own pages.
  static const defaultPrivacyUrl = 'https://bethel-prayer-house-admin.web.app/privacy.html';
  static const defaultTermsUrl = 'https://bethel-prayer-house-admin.web.app/terms.html';

  static const defaultEldersIntro =
      'Bethel Prayer House is lovingly guided by elders who serve with wisdom and humility. These '
      'dedicated leaders are called to shepherd the congregation, embodying servant leadership as they teach God\'s Word '
      'and provide spiritual care for our church family.';

  /// What the app uses right now.
  static ChurchSettings current = const ChurchSettings();

  static String _s(Map m, String k, String fallback) {
    final v = m[k];
    return v is String && v.trim().isNotEmpty ? v.trim() : fallback;
  }

  static int _i(Map m, String k, int fallback, int max) {
    final v = m[k];
    return v is num && v >= 0 && v <= max ? v.toInt() : fallback;
  }

  /// From `church/info` (or the phone's saved copy). Missing or bad values keep the defaults,
  /// so a half-filled document can never break the app.
  factory ChurchSettings.fromMap(Map? m) {
    const d = ChurchSettings();
    if (m == null) return d;
    final funds = (m['giveFunds'] is List ? m['giveFunds'] as List : const [])
        .whereType<String>()
        .map((f) => f.trim())
        .where((f) => f.isNotEmpty)
        .toList();
    return ChurchSettings(
      name: _s(m, 'name', d.name),
      address: _s(m, 'address', d.address),
      city: _s(m, 'city', d.city),
      phone: _s(m, 'phone', ''),
      email: _s(m, 'email', ''),
      youtubeUrl: _s(m, 'youtubeUrl', d.youtubeUrl),
      facebookUrl: _s(m, 'facebookUrl', d.facebookUrl),
      instagramUrl: _s(m, 'instagramUrl', d.instagramUrl),
      websiteUrl: _s(m, 'websiteUrl', d.websiteUrl),
      privacyUrl: _s(m, 'privacyUrl', d.privacyUrl),
      termsUrl: _s(m, 'termsUrl', d.termsUrl),
      sundayHour: _i(m, 'sundayHour', d.sundayHour, 23),
      sundayMinute: _i(m, 'sundayMinute', d.sundayMinute, 59),
      giveFunds: funds.isEmpty ? d.giveFunds : funds,
      eldersIntro: _s(m, 'eldersIntro', d.eldersIntro),
      prayerApproval: m['prayerApproval'] == true,
      giveOnIphone: m['giveOnIphone'] == true,
    );
  }

  Map<String, Object> toMap() => {
        'name': name,
        'address': address,
        'city': city,
        'phone': phone,
        'email': email,
        'youtubeUrl': youtubeUrl,
        'facebookUrl': facebookUrl,
        'instagramUrl': instagramUrl,
        'websiteUrl': websiteUrl,
        'privacyUrl': privacyUrl,
        'termsUrl': termsUrl,
        'sundayHour': sundayHour,
        'sundayMinute': sundayMinute,
        'giveFunds': giveFunds,
        'eldersIntro': eldersIntro,
        'prayerApproval': prayerApproval,
        'giveOnIphone': giveOnIphone,
      };
}
