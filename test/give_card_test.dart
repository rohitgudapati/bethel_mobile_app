import 'package:bethelprayerhouse/give/give_card.dart';
import 'package:bethelprayerhouse/give/payment.dart';
import 'package:flutter/material.dart';
import 'package:flutter_stripe/flutter_stripe.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the Give card in More: no "Tithes & Offerings", Apple Pay or card', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: GiveCard())));
    expect(find.text('Give to Bethel'), findsOneWidget);
    expect(find.textContaining('TITHES'), findsNothing);
    expect(find.text('$walletName or card · one time or monthly · tax-deductible'), findsOneWidget);
  });

  test('Apple Pay sheet: Donate button, the fund and the church, the exact amount', () {
    final pay = applePayFor(amountCents: 2550, fund: 'Tithe', monthly: false);
    expect(pay.merchantCountryCode, 'US');
    expect(pay.buttonType, PlatformButtonType.donate);
    final item = pay.cartItems!.single;
    expect(item.amount, '25.50');
    expect(item.label, contains('Tithe'));
    expect(item.label, contains('Bethel'));
    expect(applePayFor(amountCents: 10000, fund: 'Missions', monthly: true).cartItems!.single.label,
        startsWith('Monthly Missions'));
  });
}
