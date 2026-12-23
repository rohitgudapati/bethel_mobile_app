import 'package:flutter/material.dart';

import '../app/theme.dart';

/// Small building blocks shared by the Church admin screens, so every form looks and
/// behaves the same: labels above fields, errors in plain words, a confirm step for anything
/// that reaches everyone or removes something.

/// The grey label above a field.
class AdminLabel extends StatelessWidget {
  const AdminLabel(this.text, {super.key, this.top = 18});
  final String text;
  final double top;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(top: top, bottom: 6),
      child: Text(text, style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
    );
  }
}

/// Small print under a field.
class AdminHint extends StatelessWidget {
  const AdminHint(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.only(top: 4), child: Text(text, style: Theme.of(context).textTheme.bodySmall));
}

/// "CONTENT", "PEOPLE"…: a section heading.
class AdminEyebrow extends StatelessWidget {
  const AdminEyebrow(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 8),
      child: Text(text.toUpperCase(),
          style: t.textTheme.labelSmall?.copyWith(color: BethelTokens.of(context).brassText, letterSpacing: 1.6, fontWeight: FontWeight.w700)),
    );
  }
}

/// A labelled text field. [validator] returns the problem in plain words, or null.
class AdminField extends StatelessWidget {
  const AdminField({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.help,
    this.validator,
    this.maxLines = 1,
    this.maxLength,
    this.keyboardType,
    this.capitalization = TextCapitalization.sentences,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;
  final String? help;
  final String? Function(String value)? validator;
  final int maxLines;
  final int? maxLength;
  final TextInputType? keyboardType;
  final TextCapitalization capitalization;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AdminLabel(label),
        TextFormField(
          controller: controller,
          maxLines: maxLines,
          minLines: maxLines > 3 ? 3 : maxLines,
          maxLength: maxLength,
          keyboardType: keyboardType ?? (maxLines > 1 ? TextInputType.multiline : null),
          textCapitalization: capitalization,
          decoration: InputDecoration(hintText: hint, counterText: maxLength == null ? null : ''),
          validator: validator == null ? null : (v) => validator!(v?.trim() ?? ''),
          autovalidateMode: AutovalidateMode.onUserInteraction,
        ),
        if (help != null) AdminHint(help!),
      ]);
}

/// Choices shown as chips; one is picked.
class AdminChoice<T> extends StatelessWidget {
  const AdminChoice({super.key, required this.label, required this.options, required this.value, required this.onChanged});
  final String label;
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (label.isNotEmpty) AdminLabel(label),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final e in options.entries)
            ChoiceChip(
              label: Text(e.value),
              selected: e.key == value,
              onSelected: (_) => onChanged(e.key),
              showCheckmark: false,
            ),
        ]),
      ]);
}

/// A field that opens a picker (date, time, list) instead of typing.
class AdminPickerField extends StatelessWidget {
  const AdminPickerField({super.key, required this.label, required this.value, required this.onTap, this.help, this.onClear});
  final String label;
  final String value;
  final VoidCallback onTap;
  final String? help;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AdminLabel(label),
        OutlinedButton(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), alignment: Alignment.centerLeft),
          onPressed: onTap,
          child: Row(children: [
            Expanded(child: Text(value, overflow: TextOverflow.ellipsis)),
            if (onClear != null)
              IconButton(tooltip: 'Clear', visualDensity: VisualDensity.compact, onPressed: onClear, icon: const Icon(Icons.close_rounded, size: 18))
            else
              const Icon(Icons.expand_more_rounded, size: 20),
          ]),
        ),
        if (help != null) AdminHint(help!),
      ]);
}

/// A rounded card that groups rows.
class AdminCard extends StatelessWidget {
  const AdminCard({super.key, required this.children, this.padding = const EdgeInsets.symmetric(horizontal: 16)});
  final List<Widget> children;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final tk = BethelTokens.of(context);
    // A Material, not a coloured box: switches and check rows (ListTiles) inside need one to
    // paint their ink on.
    return Material(
      color: tk.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: tk.hairline)),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: padding, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)),
    );
  }
}

/// One tappable row: icon, title, small subtitle, chevron.
class AdminRow extends StatelessWidget {
  const AdminRow({super.key, this.icon, required this.title, this.subtitle, this.trailing, this.onTap, this.last = false});
  final IconData? icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 60),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: tk.hairline))),
        child: Row(children: [
          if (icon != null) ...[
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: tk.raised, borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, size: 21, color: t.colorScheme.primary),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: t.textTheme.titleSmall?.copyWith(fontSize: 15)),
              if (subtitle != null && subtitle!.isNotEmpty) Text(subtitle!, style: t.textTheme.bodySmall),
            ]),
          ),
          if (trailing != null) ...[trailing!, const SizedBox(width: 6)],
          if (onTap != null) Icon(Icons.chevron_right_rounded, size: 18, color: t.colorScheme.onSurfaceVariant),
        ]),
      ),
    );
  }
}

/// A count badge ("3 reported").
class AdminBadge extends StatelessWidget {
  const AdminBadge(this.text, {super.key, this.warn = false});
  final String text;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final tk = BethelTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: warn ? tk.brassText.withValues(alpha: 0.14) : Theme.of(context).colorScheme.primary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(text,
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: warn ? tk.brassText : Theme.of(context).colorScheme.primary)),
    );
  }
}

/// The big button at the bottom of a form; shows a spinner while saving.
class AdminSaveButton extends StatelessWidget {
  const AdminSaveButton({super.key, required this.label, required this.busy, required this.onPressed});
  final String label;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 24),
        child: FilledButton(
          onPressed: busy ? null : onPressed,
          child: busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Text(label),
        ),
      );
}

/// Asks before something that reaches everyone or removes something.
Future<bool> adminConfirm(BuildContext context,
    {required String title, required String message, required String action, bool destructive = false}) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        TextButton(
          style: destructive ? TextButton.styleFrom(foregroundColor: BethelTokens.of(ctx).error) : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return yes == true;
}

/// "Something went wrong" in words people understand.
String adminError(Object e) {
  final s = '$e';
  if (s.contains('permission-denied') || s.contains('PERMISSION_DENIED')) {
    return 'Only church admins can do this. If you were just made an admin, close and reopen More.';
  }
  if (s.contains('TimeoutException')) return 'The server took too long to answer. Nothing was changed; try again.';
  if (s.contains('unavailable') || s.contains('network') || s.contains('SocketException')) {
    return 'No internet connection. Nothing was changed; try again.';
  }
  return s.replaceFirst('Exception: ', '');
}

/// Common checks.
String? requiredText(String v, String what) => v.isEmpty ? '$what is needed.' : null;

String? optionalUrl(String v) =>
    v.isEmpty || RegExp(r'^https?://[^\s]+\.[^\s]+$').hasMatch(v) ? null : 'Start with https:// (copy it from the browser).';

String? optionalEmail(String v) => v.isEmpty || RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v) ? null : 'That doesn’t look like an email address.';
