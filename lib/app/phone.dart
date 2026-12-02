import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/services.dart';

import '../data/countries.dart';

/// Phone numbers for sign-in, from any country: the person picks a country (it starts on the
/// phone's own region) and types the rest; we check the length for that country and send
/// "+<code><number>" to Firebase.
class Phone {
  Phone._();

  /// Countries most of our church family uses, shown first in the picker.
  static const commonIsos = ['US', 'IN', 'CA', 'AU', 'GB', 'AE', 'SG', 'NZ'];

  static final Map<String, Country> _byIso = {for (final c in countries) c.iso: c};

  static Country byIso(String iso) => _byIso[iso.toUpperCase()] ?? _byIso['US']!;

  static List<Country> get common => [for (final i in commonIsos) if (_byIso[i] != null) _byIso[i]!];

  /// The phone's own region, else the United States.
  static Country get deviceCountry {
    final code = PlatformDispatcher.instance.locale.countryCode;
    return code != null && _byIso.containsKey(code.toUpperCase()) ? _byIso[code.toUpperCase()]! : byIso('US');
  }

  static String digits(String s) => s.replaceAll(RegExp(r'\D'), '');

  /// The number without a domestic "0" (or "1" in North America) that people often type first.
  static String national(Country c, String raw) {
    var d = digits(raw);
    // Real numbers never start with the domestic prefix, so it's always safe to drop.
    if (c.trunk.isNotEmpty && d.startsWith(c.trunk)) d = d.substring(c.trunk.length);
    return d;
  }

  /// Null when the number fits the country; otherwise a short message.
  static String? problem(Country c, String raw) {
    final d = national(c, raw);
    if (d.isEmpty) return 'Enter your phone number';
    final min = c.lengths.reduce((a, b) => a < b ? a : b), max = c.lengths.reduce((a, b) => a > b ? a : b);
    if (d.length < min) return 'That number is too short for ${c.name}';
    if (d.length > max) return 'That number is too long for ${c.name}';
    return null;
  }

  static String e164(Country c, String raw) => '+${c.dial}${national(c, raw)}';

  /// "+91 98765 43210", "+1 (630) 555‑0123" (non-breaking hyphen so it never splits).
  static String pretty(Country c, String raw) => '+${c.dial} ${group(c, national(c, raw), hyphen: '‑')}';

  /// Digits split the way the country writes them.
  static String group(Country c, String d, {String hyphen = '-'}) {
    if (d.isEmpty) return '';
    if (c.dial == 1) {
      final b = StringBuffer('(${d.substring(0, d.length < 3 ? d.length : 3)}');
      if (d.length >= 3) b.write(') ');
      if (d.length > 3) b.write(d.substring(3, d.length < 6 ? d.length : 6));
      if (d.length > 6) b.write('$hyphen${d.substring(6)}');
      return b.toString();
    }
    final parts = <String>[];
    var i = 0;
    for (final g in c.groups) {
      if (i >= d.length) break;
      final end = i + g > d.length ? d.length : i + g;
      parts.add(d.substring(i, end));
      i = end;
    }
    if (i < d.length) parts.add(d.substring(i));
    return parts.join(' ');
  }

  /// "+61 412 345 678" → (Australia, "412345678"). Null when it doesn't start with a known code.
  static (Country, String)? fromInternational(String raw, {Country? current}) {
    final d = digits(raw);
    for (var n = 3; n >= 1; n--) {
      if (d.length < n) continue;
      final code = int.parse(d.substring(0, n));
      final main = mainCountryForDial[code];
      if (main == null) continue;
      final c = current != null && current.dial == code ? current : byIso(main);
      return (c, d.substring(n));
    }
    return null;
  }
}

/// Formats the number as it's typed for the chosen country. Typing or pasting "+<code>…"
/// switches the country (through [onCountry]) and keeps the rest.
class CountryPhoneFormatter extends TextInputFormatter {
  CountryPhoneFormatter(this.country, {this.onCountry});

  final Country Function() country;
  final void Function(Country)? onCountry;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var c = country();
    var raw = newValue.text.trim();
    if (raw.startsWith('+')) {
      final found = Phone.fromInternational(raw, current: c);
      if (found == null) return newValue; // still typing the code
      if (found.$1.iso != c.iso) onCountry?.call(found.$1);
      c = found.$1;
      raw = found.$2;
      if (raw.isEmpty) return const TextEditingValue();
    }
    var d = Phone.national(c, raw);
    // Backspace over a space or bracket removes the digit before it.
    final deleting = newValue.text.length < oldValue.text.length;
    if (deleting && d == Phone.national(c, oldValue.text) && d.isNotEmpty) d = d.substring(0, d.length - 1);
    final max = c.lengths.reduce((a, b) => a > b ? a : b);
    if (d.length > max) d = d.substring(0, max);
    final text = Phone.group(c, d);
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}
