import 'package:flutter/material.dart';

import '../app/app_state.dart';
import 'admin_ui.dart';

/// Notify phones (wireframe NP1): who gets a notification about a banner or event, a one-time
/// service or a poll, and when. The server sends it (notify.ts › readPushChoice); the elders
/// decide each time how important it is.
class PushChoice {
  const PushChoice({
    this.to = 'church',
    this.now = false,
    this.appears = false,
    this.eveningBefore = false,
    this.onDay = false,
    this.important = false,
  });

  /// 'none', 'bethel', 'everyone', or 'church' (the church's setting in Bethel only).
  final String to;
  final bool now;
  final bool appears;
  final bool eveningBefore;
  final bool onDay;
  final bool important;

  /// The saved choice; an older banner had only notify: true (when it appears, evening before).
  static PushChoice from(Map<String, dynamic>? data, {PushChoice fallback = const PushChoice(to: 'none')}) {
    final p = data?['push'];
    if (p is Map) {
      final to = '${p['to']}';
      return PushChoice(
        to: const {'none', 'bethel', 'everyone'}.contains(to) ? to : 'church',
        now: p['now'] == true,
        appears: p['appears'] == true,
        eveningBefore: p['eveningBefore'] == true,
        onDay: p['onDay'] == true,
        important: p['important'] == true,
      );
    }
    if (data?['notify'] == true) return const PushChoice(appears: true, eveningBefore: true);
    if (data != null && data['notify'] == false) return const PushChoice(to: 'none');
    return fallback;
  }

  PushChoice copyWith({String? to, bool? now, bool? appears, bool? eveningBefore, bool? onDay, bool? important}) => PushChoice(
        to: to ?? this.to,
        now: now ?? this.now,
        appears: appears ?? this.appears,
        eveningBefore: eveningBefore ?? this.eveningBefore,
        onDay: onDay ?? this.onDay,
        important: important ?? this.important,
      );

  bool get sends => to != 'none' && (now || appears || eveningBefore || onDay);

  /// Something the hourly check sends later (the server looks for notify: true).
  bool get scheduled => to != 'none' && (appears || eveningBefore || onDay);

  Map<String, Object?> toMap() =>
      {'to': to, 'now': now, 'appears': appears, 'eveningBefore': eveningBefore, 'onDay': onDay, 'important': important};

  /// The fields to save with the item: the choice, notify for the hourly check, and (Send again)
  /// the "sent now" mark taken off.
  Map<String, Object?> fields({bool sendAgain = false}) => {
        'push': toMap(),
        'notify': scheduled,
        if (sendAgain) 'notices': {'now': false},
      };
}

/// The times a kind of item can notify at.
enum PushTime { now, appears, eveningBefore, onDay }

class NotifyPhonesSection extends StatefulWidget {
  const NotifyPhonesSection({
    super.key,
    required this.value,
    required this.onChanged,
    required this.times,
    required this.previewTitle,
    this.previewBody = '',
    this.sentNow = false,
    this.onSendAgain,
  });

  final PushChoice value;
  final ValueChanged<PushChoice> onChanged;
  final List<PushTime> times;

  /// What the notification will say.
  final String previewTitle;
  final String previewBody;

  /// Already sent with "Now": the button sends it once more.
  final bool sentNow;
  final VoidCallback? onSendAgain;

  @override
  State<NotifyPhonesSection> createState() => _NotifyPhonesSectionState();
}

class _NotifyPhonesSectionState extends State<NotifyPhonesSection> {
  /// The church's setting (Bethel only › Notifications): what 'church' means.
  bool _bethelOnly = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await AppScope.read(context).repo.admin.get('church', 'bethelOnly');
      if (mounted) setState(() => _bethelOnly = d?.flag('notifications') ?? false);
    } catch (_) {
      // The default (everyone) stands.
    }
  }

  String get _to => widget.value.to == 'church' ? (_bethelOnly ? 'bethel' : 'everyone') : widget.value.to;

  static const _labels = {
    PushTime.now: ('Now, when I save', 'Between 9 PM and 7 AM it waits until 7 AM'),
    PushTime.appears: ('When it shows on Home', 'In the daytime, on the first day it shows'),
    PushTime.eveningBefore: ('The evening before', '6–9 PM'),
    PushTime.onDay: ('On the day', 'In the morning'),
  };

  bool _on(PushTime k) => switch (k) {
        PushTime.now => widget.value.now,
        PushTime.appears => widget.value.appears,
        PushTime.eveningBefore => widget.value.eveningBefore,
        PushTime.onDay => widget.value.onDay,
      };

  PushChoice _set(PushTime k, bool v) => switch (k) {
        PushTime.now => widget.value.copyWith(now: v),
        PushTime.appears => widget.value.copyWith(appears: v),
        PushTime.eveningBefore => widget.value.copyWith(eveningBefore: v),
        PushTime.onDay => widget.value.copyWith(onDay: v),
      };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final v = widget.value;
    final off = _to == 'none';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AdminChoice<String>(
        key: const ValueKey('notify-to'),
        label: 'Notify phones',
        options: const {'none': 'Nobody', 'bethel': 'Bethel members', 'everyone': 'Everyone'},
        value: _to,
        onChanged: (x) => widget.onChanged(v.copyWith(to: x)),
      ),
      if (!off) ...[
        const SizedBox(height: 6),
        for (final k in widget.times)
          if (k == PushTime.now && widget.sentNow && v.now)
            ListTile(
              key: const ValueKey('notify-sent'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.check_circle_outline_rounded),
              title: const Text('Sent'),
              subtitle: const Text('It went out when this was saved'),
              trailing: widget.onSendAgain == null ? null : TextButton(onPressed: widget.onSendAgain, child: const Text('Send again')),
            )
          else
            CheckboxListTile(
              key: ValueKey('notify-${k.name}'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(_labels[k]!.$1),
              subtitle: Text(_labels[k]!.$2),
              value: _on(k),
              onChanged: (x) => widget.onChanged(_set(k, x == true)),
            ),
        if (_to == 'everyone')
          SwitchListTile(
            key: const ValueKey('notify-important'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Important'),
            subtitle: const Text('Also reaches people who turned these notifications off. Keep it for what everyone must know.'),
            value: v.important,
            onChanged: (x) => widget.onChanged(v.copyWith(important: x)),
          ),
        if (v.sends) ...[
          const SizedBox(height: 6),
          Container(
            key: const ValueKey('notify-preview'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: t.colorScheme.primary.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_to == 'bethel' ? 'BETHEL MEMBERS’ PHONES WILL SHOW' : 'PHONES WILL SHOW',
                  style: t.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: 1.2)),
              const SizedBox(height: 4),
              Text(widget.previewTitle.isEmpty ? 'Its title' : widget.previewTitle, style: t.textTheme.titleSmall),
              if (widget.previewBody.isNotEmpty) Text(widget.previewBody, style: t.textTheme.bodySmall),
            ]),
          ),
        ] else
          const AdminHint('Tick when to send it, or choose Nobody.'),
      ],
    ]);
  }
}
