import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/screens/shell.dart';
import 'package:bethelprayerhouse/widgets/notch_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const tabs = [
    NotchTab(icon: Icons.library_music_outlined, selectedIcon: Icons.library_music_rounded, label: 'Songs'),
    NotchTab(icon: Icons.play_circle_outline, selectedIcon: Icons.play_circle_rounded, label: 'Watch'),
    NotchTab(icon: Icons.home_outlined, selectedIcon: Icons.home_rounded, label: 'Home'),
    NotchTab(icon: Icons.menu_book_outlined, selectedIcon: Icons.menu_book_rounded, label: 'Bible'),
    NotchTab(icon: Icons.grid_view_outlined, selectedIcon: Icons.grid_view_rounded, label: 'More'),
  ];

  Widget bar(int index, ValueChanged<int> onSelect, {double text = 1}) => MaterialApp(
        theme: BethelTheme.light(),
        home: MediaQuery(
          data: MediaQueryData(size: const Size(390, 844), textScaler: TextScaler.linear(text)),
          child: Scaffold(body: const SizedBox.expand(), bottomNavigationBar: NotchBar(tabs: tabs, index: index, onSelect: onSelect)),
        ),
      );

  testWidgets('every tab shows its name; the open one sits in the gold circle', (tester) async {
    await tester.pumpWidget(bar(2, (_) {}));
    for (final t in tabs) {
      expect(find.text(t.label), findsOneWidget);
    }
    expect(find.byIcon(Icons.home_rounded), findsOneWidget, reason: 'Home’s filled icon is in the circle');
    expect(tester.getSemantics(find.bySemanticsLabel('Home tab')), matchesSemantics(isButton: true, hasSelectedState: true, isSelected: true, hasTapAction: true, label: 'Home tab'));
  });

  testWidgets('tapping a name selects it and the circle glides there', (tester) async {
    var index = 2;
    await tester.pumpWidget(StatefulBuilder(builder: (context, set) => bar(index, (i) => set(() => index = i))));
    final before = tester.getCenter(find.byIcon(Icons.home_rounded)).dx;
    await tester.tap(find.text('More'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(index, 4);
    await tester.pumpAndSettle();
    final after = tester.getCenter(find.byIcon(Icons.grid_view_rounded)).dx;
    expect(after, greaterThan(before + 100), reason: 'the circle moved right to More');
    expect(tester.getCenter(find.text('More')).dx, closeTo(after, 1), reason: 'centred over its tab');
  });

  testWidgets('large text still fits', (tester) async {
    await tester.pumpWidget(bar(0, (_) {}, text: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the page runs down to the dark bar: no strip of background above it', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: BethelTheme.light(),
      home: MediaQuery(
        data: const MediaQueryData(size: Size(390, 844)),
        child: Scaffold(
          body: const SizedBox.expand(key: Key('page')),
          bottomNavigationBar: NotchBar(tabs: tabs, index: 2, onSelect: (_) {}),
        ),
      ),
    ));
    final pageBottom = tester.getBottomLeft(find.byKey(const Key('page'))).dy;
    final barTop = tester.getTopLeft(find.byType(NotchBar)).dy;
    expect(pageBottom, barTop, reason: 'the page ends where the bar begins');
    expect(tester.getSize(find.byType(NotchBar)).height, NotchBar.barHeight, reason: 'the bar box is only the dark bar');
    // The gold circle still rises above the bar, over the page.
    final circleTop = tester.getTopLeft(find.byIcon(Icons.home_rounded)).dy;
    expect(circleTop, lessThan(barTop), reason: 'the circle overlaps the page');
  });

  testWidgets('the fade above the bar is the page colour at the bottom and ignores taps', (tester) async {
    var tapped = false;
    await tester.pumpWidget(MaterialApp(
      theme: BethelTheme.light(),
      home: Scaffold(
        body: Stack(children: [
          Positioned.fill(child: GestureDetector(onTap: () => tapped = true, child: const ColoredBox(color: Colors.white))),
          const Positioned(left: 0, right: 0, bottom: 0, height: AppShell.fadeHeight, child: BarFade()),
        ]),
      ),
    ));
    final box = tester.widget<DecoratedBox>(find.descendant(of: find.byType(BarFade), matching: find.byType(DecoratedBox)));
    final g = (box.decoration as BoxDecoration).gradient! as LinearGradient;
    expect(g.colors.first.a, 0, reason: 'clear at the top');
    expect(g.colors.last.a, greaterThan(0.9), reason: 'nearly the page colour at the bar');
    await tester.tapAt(tester.getCenter(find.byType(BarFade)));
    expect(tapped, isTrue, reason: 'taps go through the fade');
  });
}
