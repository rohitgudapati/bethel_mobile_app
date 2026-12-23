import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/theme.dart';
import '../widgets/bethel_app_bar.dart';
import '../widgets/common.dart';
import '../widgets/sign_in_prompt.dart';

/// Shown in place of something kept for Bethel members (wireframe AC1): what it is, and a way
/// to ask. A guest is asked to sign in first. Never an error.
class BethelOnlyNotice extends StatelessWidget {
  const BethelOnlyNotice({super.key, required this.what, required this.asked, this.onAsked});

  /// "Church photos", for "Church photos are shared with people who worship at Bethel."
  final String what;
  final bool asked;
  final VoidCallback? onAsked;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final guest = AppScope.of(context).guest;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(color: tk.raised, shape: BoxShape.circle),
            child: Icon(Icons.lock_outline_rounded, size: 32, color: t.colorScheme.primary),
          ),
          const SizedBox(height: 16),
          Text('For Bethel members', style: t.textTheme.headlineSmall, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text('$what are shared with people who worship at Bethel. Ask, and an elder will add you.',
              style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant), textAlign: TextAlign.center),
          const SizedBox(height: 20),
          if (asked)
            Text('Request sent · usually within a day', style: t.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600), textAlign: TextAlign.center)
          else
            FilledButton(
              onPressed: () async {
                if (guest) {
                  await showSignInPrompt(context, title: 'Sign in first', message: 'Sign in, then ask to join the Bethel list.');
                  return;
                }
                final sent = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const AskToJoinScreen()));
                if (sent == true) onAsked?.call();
              },
              child: const Text('I attend Bethel · Ask to join'),
            ),
        ]),
      ),
    );
  }
}

/// "I attend Bethel · Ask to join" (wireframe AC2): name, phone, how they know Bethel. The
/// admins get a notification; the member is told here when it's done.
class AskToJoinScreen extends StatefulWidget {
  const AskToJoinScreen({super.key});

  @override
  State<AskToJoinScreen> createState() => _AskToJoinScreenState();
}

class _AskToJoinScreenState extends State<AskToJoinScreen> {
  static const reasons = ['I come on Sundays', 'My family attends', 'I’m visiting for a while'];
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: AppScope.read(context).user?.name ?? '');
  late final _phone = TextEditingController(text: AppScope.read(context).user?.phone ?? '');
  String? _reason;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!_form.currentState!.validate()) return;
    if (_reason == null) return showToast(context, 'Choose how you know Bethel.');
    setState(() => _busy = true);
    try {
      await AppScope.read(context).repo.askToJoin(name: _name.text.trim(), phone: _phone.text.trim(), reason: _reason!);
      if (!mounted) return;
      showToast(context, 'Request sent · usually within a day');
      Navigator.pop(context, true);
    } catch (_) {
      if (mounted) showToast(context, 'Couldn’t send it. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Ask to join')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 40), children: [
          Text('Elders will see this and add you. We’ll tell you here when it’s done.', style: t.textTheme.bodyMedium),
          const SizedBox(height: 16),
          TextFormField(
            controller: _name,
            maxLength: 80,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Name', counterText: ''),
            validator: (v) => (v ?? '').trim().isEmpty ? 'Your name, please.' : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _phone,
            maxLength: 30,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Phone', counterText: ''),
          ),
          const SizedBox(height: 20),
          Text('HOW DO YOU KNOW BETHEL?', style: t.textTheme.labelMedium?.copyWith(letterSpacing: 1.4, color: BethelTokens.of(context).brassText)),
          const SizedBox(height: 8),
          RadioGroup<String>(
            groupValue: _reason,
            onChanged: (v) => setState(() => _reason = v),
            child: Column(children: [
              for (final r in reasons) RadioListTile<String>(value: r, title: Text(r), contentPadding: EdgeInsets.zero),
            ]),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _send,
            child: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Send request'),
          ),
        ]),
      ),
    );
  }
}
