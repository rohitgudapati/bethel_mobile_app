/**
 * Prayer wall safety: the same rules as the app (lib/prayer/prayer_safety.dart), checked
 * again on the server in case an old or modified app skips them.
 */
const LINK = /(https?:\/\/|www\.|\b[a-z0-9-]+\.(com|net|org|io|ly|me|app|xyz|info|biz)\b)/i;
const EMAIL = /[^\s@]+@[^\s@]+\.[a-z]{2,}/i;
const PHONE = /(\+?\d[\d\s().-]{8,}\d)/g;
const WORDS = [
  'fuck', 'shit', 'bitch', 'bastard', 'asshole', 'cunt', 'dick', 'porn', 'nude', 'nudes', 'sexy',
  'onlyfans', 'casino', 'viagra', 'betting', 'whatsapp me', 'telegram me', 'dm me',
];

export function prayerHoldReason(text: string): string | null {
  const t = text.toLowerCase();
  if (EMAIL.test(t)) return 'Has an email address';
  if (LINK.test(t)) return 'Has a link';
  for (const m of t.match(PHONE) ?? []) if (m.replace(/\D/g, '').length >= 10) return 'Has a phone number';
  for (const w of WORDS) {
    if (new RegExp(`\\b${w.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}\\b`).test(t)) return 'Has words that need a look';
  }
  return null;
}

export const REPORTS_TO_HIDE = 2;
