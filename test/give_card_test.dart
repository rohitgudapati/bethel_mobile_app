import 'package:bethelprayerhouse/give/give_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the Give card in More: no "Tithes & Offerings", no Apple Pay until it is set up', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: GiveCard())));
    expect(find.text('Give to Bethel'), findsOneWidget);
    expect(find.textContaining('TITHES'), findsNothing);
    expect(find.textContaining('Apple Pay'), findsNothing);
    expect(find.text('Card · one time or monthly · tax-deductible'), findsOneWidget);
  });
}
