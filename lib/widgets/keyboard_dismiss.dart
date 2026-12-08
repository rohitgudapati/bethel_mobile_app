import 'package:flutter/material.dart';

/// Closes the keyboard the way Apple Notes and WhatsApp do, everywhere in the app:
/// - scrolling with a finger closes it (not scrolling the app does by itself, such as
///   bringing the field into view when the keyboard opens);
/// - tapping anywhere that isn't a field or a button closes it.
/// (There's no Done pill above the keyboard: members found it got in the way.)
class KeyboardDismiss extends StatefulWidget {
  const KeyboardDismiss({super.key, required this.child});
  final Widget child;

  /// Closes the keyboard (whichever field has it).
  static void close() => FocusManager.instance.primaryFocus?.unfocus();

  @override
  State<KeyboardDismiss> createState() => _KeyboardDismissState();
}

class _KeyboardDismissState extends State<KeyboardDismiss> {
  bool _onScroll(ScrollStartNotification n) {
    // dragDetails is only set when a finger starts the scroll.
    if (n.dragDetails != null) KeyboardDismiss.close();
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollStartNotification>(
      onNotification: _onScroll,
      child: GestureDetector(
        // Translucent: taps still reach buttons and fields, which win the tap; only a tap
        // on empty space ends up here.
        behavior: HitTestBehavior.translucent,
        onTap: KeyboardDismiss.close,
        child: widget.child,
      ),
    );
  }
}
