import 'package:bethelprayerhouse/app/phone.dart';
import 'package:bethelprayerhouse/data/countries.dart';
import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final us = Phone.byIso('US'), india = Phone.byIso('IN'), au = Phone.byIso('AU'), ca = Phone.byIso('CA'), uk = Phone.byIso('GB');

  test('every country is there with its code', () {
    expect(india.dial, 91);
    expect(au.dial, 61);
    expect(ca.dial, 1);
    expect(uk.dial, 44);
    expect(Phone.common.map((c) => c.iso), containsAll(['US', 'IN', 'CA', 'AU']));
  });

  test('numbers become +<code><number>, dropping a domestic 0 or 1', () {
    expect(Phone.e164(india, '98765 43210'), '+919876543210');
    expect(Phone.e164(au, '0412 345 678'), '+61412345678');
    expect(Phone.e164(uk, '07400 123456'), '+447400123456');
    expect(Phone.e164(us, '1 (630) 555-0123'), '+16305550123');
    expect(Phone.e164(ca, '416 555 0199'), '+14165550199');
  });

  test('length is checked for the country', () {
    expect(Phone.problem(india, ''), 'Enter your phone number');
    expect(Phone.problem(india, '98765'), 'That number is too short for India');
    expect(Phone.problem(india, '98765 43210'), isNull);
    expect(Phone.problem(au, '0412 345 678'), isNull);
    expect(Phone.problem(us, '630555012'), 'That number is too short for United States');
  });

  test('shown the way the country writes it', () {
    expect(Phone.pretty(india, '9876543210'), '+91 98765 43210');
    expect(Phone.pretty(us, '6305550123'), '+1 (630) 555‑0123');
    expect(Phone.pretty(au, '0412345678'), '+61 412 345 678');
  });

  test('typing or pasting +61… switches the country', () {
    Country current = us;
    final f = CountryPhoneFormatter(() => current, onCountry: (c) => current = c);
    final out = f.formatEditUpdate(TextEditingValue.empty, const TextEditingValue(text: '+61 412 345 678'));
    expect(current.iso, 'AU');
    expect(out.text, '412 345 678');
    final india = f.formatEditUpdate(TextEditingValue.empty, const TextEditingValue(text: '+919876543210'));
    expect(current.iso, 'IN');
    expect(india.text, '98765 43210');
  });

  test('“+61 0412 345 678” typed one key at a time ends up Australian', () {
    Country current = Phone.byIso('US');
    final f = CountryPhoneFormatter(() => current, onCountry: (c) => current = c);
    var v = TextEditingValue.empty;
    for (final ch in '+61 0412 345 678'.split('')) {
      v = f.formatEditUpdate(v, TextEditingValue(text: v.text + ch, selection: TextSelection.collapsed(offset: v.text.length + 1)));
    }
    expect(current.iso, 'AU');
    expect(v.text, '412 345 678');
    expect(Phone.e164(current, v.text), '+61412345678');
  });

  test('a US number typed digit by digit', () {
    final f = CountryPhoneFormatter(() => us);
    expect(f.formatEditUpdate(TextEditingValue.empty, const TextEditingValue(text: '6305550123')).text, '(630) 555-0123');
    expect(f.formatEditUpdate(TextEditingValue.empty, const TextEditingValue(text: '63055501239999')).text, '(630) 555-0123');
  });

  testWidgets('sign in with an Indian number from the country picker', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(BethelApp(state: AppState(repository: MockRepository())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue with phone'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('country-button')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('country-search')), 'india');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('country-IN')));
    await tester.pumpAndSettle();
    expect(find.text('+91'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '98765');
    await tester.tap(find.text('Send code'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('That number is too short for India'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '9876543210');
    await tester.pump();
    expect(find.text('98765 43210'), findsOneWidget);
    await tester.tap(find.text('Send code'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Enter the code'), findsOneWidget);
    expect(find.text('+91 98765 43210'), findsOneWidget);
    await tester.pump(const Duration(seconds: 45));
  });
}
