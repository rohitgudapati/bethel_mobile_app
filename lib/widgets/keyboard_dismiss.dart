import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Closes the keyboard the way Apple Notes and WhatsApp do, everywhere in the app:
/// - scrolling with a finger closes it (not scrolling the app does by itself, such as
///   bringing the field into view when the keyboard opens);
/// - tapping anywhere that isn't a field or a button closes it;
/// - on iPhone, a multi-line field (notes, prayer requests, lyrics) gets a small Done
///   button above the keyboard, because the iPhone keyboard has none for them.
class KeyboardDismiss extends StatefulWidget {
  const KeyboardDismiss({super.key, required this.child});
  final Widget child;

  /// Closes the keyboard (whichever field has it).
  static void close() => FocusManager.instance.primaryFocus?.unfocus();

  @override
  State<KeyboardDismiss> createState() => _KeyboardDismissState();
}

class _KeyboardDismissState extends State<KeyboardDismiss> {
  bool _multiline = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_focusChanged);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_focusChanged);
    super.dispose();
  }

  void _focusChanged() {
    final m = _focusedFieldIsMultiline();
    if (m != _multiline && mounted) setState(() => _multiline = m);
  }

  static bool _focusedFieldIsMultiline() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    final field = ctx.widget is EditableText ? ctx.widget as EditableText : ctx.findAncestorWidgetOfExactType<EditableText>();
    return field != null && field.maxLines != 1;
  }

  bool _onScroll(ScrollStartNotification n) {
    // dragDetails is only set when a finger starts the scroll.
    if (n.dragDetails != null) KeyboardDismiss.close();
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final ios = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    return NotificationListener<ScrollStartNotification>(
      onNotification: _onScroll,
      child: GestureDetector(
        // Translucent: taps still reach buttons and fields, which win the tap; only a tap
        // on empty space ends up here.
        behavior: HitTestBehavior.translucent,
        onTap: KeyboardDismiss.close,
        child: Stack(children: [
          widget.child,
          if (ios && _multiline && keyboard > 0)
            Positioned(
              right: 8,
              bottom: keyboard + 6,
              child: KeyboardDoneButton(onPressed: KeyboardDismiss.close),
            ),
        ]),
      ),
    );
  }
}

/// The small Done pill shown above the iPhone keyboard for multi-line fields.
class KeyboardDoneButton extends StatelessWidget {
  const KeyboardDoneButton({super.key, required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Material(
      color: t.colorScheme.surfaceContainerHighest,
      elevation: 2,
      shape: const StadiumBorder(),
      child: InkWell(
        key: const ValueKey('keyboard-done'),
        customBorder: const StadiumBorder(),
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Center(
              widthFactor: 1,
              child: Text('Done', style: t.textTheme.labelLarge?.copyWith(color: t.colorScheme.primary, fontWeight: FontWeight.w700)),
            ),
          ),
        ),
      ),
    );
  }
}
