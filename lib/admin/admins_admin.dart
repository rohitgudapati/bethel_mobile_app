import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../widgets/common.dart';
import 'admin_store.dart';
import 'admin_ui.dart';
import '../widgets/bethel_app_bar.dart';

/// Church admin › Admins (wireframe 12l): who can change things, add by email or phone,
/// remove. No terminal needed.
/// Null when [v] is an email or a phone number we can look up; otherwise a short message.
String? adminContactProblem(String v) {
  v = v.trim();
  if (v.isEmpty) return 'Enter their email or phone number.';
  final digits = v.replaceAll(RegExp(r'\D'), '');
  if (v.contains('@')) return optionalEmail(v);
  // Any country with its code ("+91 98765 43210"); a 10-digit number is taken as US/Canada.
  if (v.trim().startsWith('+')) return digits.length >= 8 && digits.length <= 15 ? null : 'That phone number doesn’t look complete.';
  if (digits.length == 10 || (digits.length == 11 && digits.startsWith('1'))) return null;
  return 'Add the country code for numbers outside the US, e.g. +91 98765 43210.';
}

class AdminsScreen extends StatefulWidget {
  const AdminsScreen({super.key});

  @override
  State<AdminsScreen> createState() => _AdminsScreenState();
}

class _AdminsScreenState extends State<AdminsScreen> {
  late Future<List<AdminPerson>> _admins = _load();
  final _who = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _busy = false;

  Future<List<AdminPerson>> _load() => AppScope.read(context).repo.admin.admins();

  @override
  void dispose() {
    _who.dispose();
    super.dispose();
  }



  Future<void> _add() async {
    if (!_form.currentState!.validate()) return;
    final who = _who.text.trim();
    setState(() => _busy = true);
    try {
      await AppScope.read(context).repo.admin.setAdmin(who, true);
      if (!mounted) return;
      _who.clear();
      _form.currentState?.reset();
      showToast(context, '$who is now an admin. They see Church admin next time they open More.');
      setState(() { _admins = _load(); });
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(AdminPerson p) async {
    if (!await adminConfirm(context,
        title: 'Remove ${p.name} as admin?', message: 'They keep their account but can’t change church content anymore.', action: 'Remove', destructive: true)) {
      return;
    }
    if (!mounted) return;
    try {
      await AppScope.read(context).repo.admin.setAdmin(p.contact.isNotEmpty ? p.contact : p.uid, false);
      if (mounted) setState(() { _admins = _load(); });
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Admins')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 40), children: [
        FutureBuilder<List<AdminPerson>>(
          future: _admins,
          builder: (context, snap) {
            if (snap.hasError) return Text(adminError(snap.error!));
            if (!snap.hasData) return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
            final list = snap.data!;
            return AdminCard(children: [
              for (final (i, p) in list.indexed)
                AdminRow(
                  title: p.name,
                  subtitle: p.contact,
                  last: i == list.length - 1,
                  trailing: p.isMe
                      ? const AdminBadge('You')
                      : TextButton(
                          onPressed: () => _remove(p),
                          style: TextButton.styleFrom(foregroundColor: t.colorScheme.error),
                          child: const Text('Remove'),
                        ),
                ),
            ]);
          },
        ),
        const AdminEyebrow('Add an admin'),
        Form(
          key: _form,
          child: AdminField(
            label: 'Email or phone number',
            controller: _who,
            capitalization: TextCapitalization.none,
            keyboardType: TextInputType.emailAddress,
            hint: 'name@example.com or +1 630 555 1234',
            help: 'They must have signed in to the app once.',
            validator: adminContactProblem,
          ),
        ),
        AdminSaveButton(label: 'Make admin', busy: _busy, onPressed: _add),
        const SizedBox(height: 12),
        Text('You can’t remove yourself, so there is always at least one admin.', style: t.textTheme.bodySmall),
      ]),
    );
  }
}
