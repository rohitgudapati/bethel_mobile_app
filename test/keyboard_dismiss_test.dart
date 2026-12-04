import 'package:bethelprayerhouse/widgets/keyboard_dismiss.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A screen like the app's: a field near the top of a long scrolling page, and a button.
Widget _page({int? maxLines = 1, VoidCallback? onButton}) => MaterialApp(
      builder: (context, child) => KeyboardDismiss(child: child!),
      home: Scaffold(
        body: ListView(children: [
          const SizedBox(height: 40),
          TextField(key: const Key('field'), maxLines: maxLines),
          TextButton(onPressed: onButton ?? () {}, child: const Text('Button')),
          for (var i = 0; i < 40; i++) SizedBox(height: 60, child: Text('Row $i')),
        ]),
      ),
    );

bool _hasFocus(WidgetTester tester) => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() != null;

void main() {
  testWidgets('scrolling with a finger closes the keyboard', (tester) async {
    await tester.pumpWidget(_page());
    await tester.tap(find.byKey(const Key('field')));
    await tester.pump();
    expect(_hasFocus(tester), isTrue);
    await tester.drag(find.text('Row 3'), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(_hasFocus(tester), isFalse);
  });

  testWidgets('tapping empty space closes it; tapping the field or a button keeps things working', (tester) async {
    var pressed = 0;
    await tester.pumpWidget(_page(onButton: () => pressed++));
    await tester.tap(find.byKey(const Key('field')));
    await tester.pump();
    expect(_hasFocus(tester), isTrue);

    // Tapping the field again keeps the keyboard.
    await tester.tap(find.byKey(const Key('field')));
    await tester.pump();
    expect(_hasFocus(tester), isTrue);

    // A button still works.
    await tester.tap(find.text('Button'));
    await tester.pump();
    expect(pressed, 1);

    // Empty space (a plain text row) closes the keyboard.
    await tester.tap(find.byKey(const Key('field')));
    await tester.pump();
    await tester.tap(find.text('Row 2'));
    await tester.pump();
    expect(_hasFocus(tester), isFalse);
  });

  group('iPhone Done button', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.iOS);
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    Future<void> openKeyboard(WidgetTester tester) async {
      tester.view.viewInsets = const FakeViewPadding(bottom: 900);
      addTearDown(tester.view.resetViewInsets);
      await tester.tap(find.byKey(const Key('field')));
      await tester.pumpAndSettle();
    }

    testWidgets('a multi-line field gets Done above the keyboard, and Done closes it', (tester) async {
      await tester.pumpWidget(_page(maxLines: 6));
      await openKeyboard(tester);
      expect(find.byKey(const ValueKey('keyboard-done')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('keyboard-done')));
      await tester.pump();
      expect(_hasFocus(tester), isFalse);
      expect(find.byKey(const ValueKey('keyboard-done')), findsNothing);
    });

    testWidgets('a one-line field has no extra Done (its keyboard has one)', (tester) async {
      await tester.pumpWidget(_page());
      await openKeyboard(tester);
      expect(find.byKey(const ValueKey('keyboard-done')), findsNothing);
    });
  });
}
