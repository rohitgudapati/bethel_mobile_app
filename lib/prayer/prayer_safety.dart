/// Which prayer requests wait for an admin before going on the wall. Most post right away;
/// these are held because they're the usual signs of spam or of sharing something private.
/// The server checks the same rules again (backend/functions/src/prayerSafety.ts).
library;

final _link = RegExp(r'(https?://|www\.|\b[a-z0-9-]+\.(com|net|org|io|ly|me|app|xyz|info|biz)\b)', caseSensitive: false);
final _email = RegExp(r'[^\s@]+@[^\s@]+\.[a-z]{2,}', caseSensitive: false);
final _phone = RegExp(r'(\+?\d[\d\s().-]{8,}\d)');
const _words = [
  'fuck', 'shit', 'bitch', 'bastard', 'asshole', 'cunt', 'dick', 'porn', 'nude', 'nudes', 'sexy',
  'onlyfans', 'casino', 'viagra', 'betting', 'whatsapp me', 'telegram me', 'dm me',
];

/// Why [text] should wait for an admin, or null to post it now.
String? prayerHoldReason(String text) {
  final t = text.toLowerCase();
  if (_email.hasMatch(t)) return 'Has an email address';
  if (_link.hasMatch(t)) return 'Has a link';
  if (_phone.allMatches(t).any((m) => m.group(0)!.replaceAll(RegExp(r'\D'), '').length >= 10)) return 'Has a phone number';
  for (final w in _words) {
    if (RegExp('\\b${RegExp.escape(w)}\\b').hasMatch(t)) return 'Has words that need a look';
  }
  return null;
}

/// Reports from different members that hide a request until an admin looks.
const reportsToHide = 2;
