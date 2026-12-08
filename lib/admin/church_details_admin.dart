import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/church_settings.dart';
import '../widgets/common.dart';
import 'admin_ui.dart';
import 'schedule_text.dart';
import '../widgets/bethel_app_bar.dart';

/// Church admin › Church details (wireframe 12j): what used to be written in the code.
/// Saved to Firestore `church/info`; every phone picks it up the next time the app opens.
class ChurchDetailsScreen extends StatefulWidget {
  const ChurchDetailsScreen({super.key});

  @override
  State<ChurchDetailsScreen> createState() => _ChurchDetailsScreenState();
}

class _ChurchDetailsScreenState extends State<ChurchDetailsScreen> {
  final _form = GlobalKey<FormState>();
  late final ChurchSettings _c = ChurchSettings.current;
  late final _name = TextEditingController(text: _c.name);
  late final _address = TextEditingController(text: _c.address);
  late final _city = TextEditingController(text: _c.city);
  late final _phone = TextEditingController(text: _c.phone);
  late final _email = TextEditingController(text: _c.email);
  late final _youtube = TextEditingController(text: _c.youtubeUrl);
  late final _facebook = TextEditingController(text: _c.facebookUrl);
  late final _instagram = TextEditingController(text: _c.instagramUrl);
  late final _website = TextEditingController(text: _c.websiteUrl);
  late final _privacy = TextEditingController(text: _c.privacyUrl);
  late final _terms = TextEditingController(text: _c.termsUrl);
  late final _intro = TextEditingController(text: _c.eldersIntro);
  late int _hour = _c.sundayHour, _minute = _c.sundayMinute;
  late final List<String> _funds = List.of(_c.giveFunds);
  late bool _giveOnIphone = _c.giveOnIphone;
  bool _busy = false;

  List<TextEditingController> get _all => [_name, _address, _city, _phone, _email, _youtube, _facebook, _instagram, _website, _privacy, _terms, _intro];

  @override
  void dispose() {
    for (final c in _all) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _fund([int? index]) async {
    final c = TextEditingController(text: index == null ? '' : _funds[index]);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(index == null ? 'Add a fund' : 'Rename fund'),
        content: TextField(controller: c, autofocus: true, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(hintText: 'e.g. Youth camp')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Save')),
        ],
      ),
    );
    c.dispose();
    if (name == null || name.isEmpty) return;
    if (_funds.any((f) => f.toLowerCase() == name.toLowerCase() && (index == null || _funds[index] != f))) {
      if (mounted) showToast(context, 'There’s already a fund called $name.');
      return;
    }
    setState(() => index == null ? _funds.add(name) : _funds[index] = name);
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) {
      showToast(context, 'Fix the fields marked in red first.');
      return;
    }
    if (_funds.isEmpty) {
      showToast(context, 'Keep at least one Give fund.');
      return;
    }
    setState(() => _busy = true);
    final next = ChurchSettings(
      name: _name.text.trim(),
      address: _address.text.trim(),
      city: _city.text.trim(),
      phone: _phone.text.trim(),
      email: _email.text.trim(),
      youtubeUrl: _youtube.text.trim(),
      facebookUrl: _facebook.text.trim(),
      instagramUrl: _instagram.text.trim(),
      websiteUrl: _website.text.trim(),
      privacyUrl: _privacy.text.trim(),
      termsUrl: _terms.text.trim(),
      sundayHour: _hour,
      sundayMinute: _minute,
      giveFunds: _funds,
      eldersIntro: _intro.text.trim(),
      prayerApproval: _c.prayerApproval,
      giveOnIphone: _giveOnIphone,
    );
    final state = AppScope.read(context);
    try {
      await state.repo.admin.save('church', 'info', next.toMap(), summary: 'Changed church details');
      await state.refreshChurch();
      if (!mounted) return;
      showToast(context, 'Saved. Everyone sees it the next time they open the app.');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showToast(context, adminError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Church details')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
          AdminField(label: 'Church name', controller: _name, capitalization: TextCapitalization.words, validator: (v) => requiredText(v, 'The name')),
          AdminField(label: 'Address', controller: _address, maxLines: 2, validator: (v) => requiredText(v, 'The address'), help: 'Directions and the map use this.'),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => openLink(context, 'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(_address.text.trim())}'),
              icon: const Icon(Icons.place_outlined),
              label: const Text('Check it on the map'),
            ),
          ),
          AdminField(label: 'City (short)', controller: _city, hint: 'Naperville, IL', validator: (v) => requiredText(v, 'The city')),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: AdminField(label: 'Phone', controller: _phone, keyboardType: TextInputType.phone)),
            const SizedBox(width: 12),
            Expanded(child: AdminField(label: 'Email', controller: _email, keyboardType: TextInputType.emailAddress, capitalization: TextCapitalization.none, validator: optionalEmail)),
          ]),
          AdminPickerField(
            label: 'Sunday service starts',
            value: ScheduleSpec.clock(_hour, _minute),
            help: 'The live card, “starting soon” and reminders use this time.',
            onTap: () async {
              final tm = await showTimePicker(context: context, initialTime: TimeOfDay(hour: _hour, minute: _minute));
              if (tm != null) {
                setState(() {
                  _hour = tm.hour;
                  _minute = tm.minute;
                });
              }
            },
          ),
          const AdminEyebrow('Links'),
          for (final (label, c) in [('YouTube channel', _youtube), ('Facebook', _facebook), ('Instagram', _instagram), ('Website', _website), ('Privacy policy', _privacy), ('Terms', _terms)])
            AdminField(key: ValueKey('link-$label'), label: label, controller: c, keyboardType: TextInputType.url, capitalization: TextCapitalization.none, hint: 'https://…', validator: optionalUrl),
          const AdminEyebrow('Give funds'),
          AdminCard(children: [
            for (final (i, f) in _funds.indexed)
              Row(children: [
                Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: Text(f, style: const TextStyle(fontSize: 15)))),
                IconButton(tooltip: 'Move up', onPressed: i == 0 ? null : () => setState(() => _funds.insert(i - 1, _funds.removeAt(i))), icon: const Icon(Icons.arrow_upward_rounded, size: 18)),
                IconButton(tooltip: 'Rename $f', onPressed: () => _fund(i), icon: const Icon(Icons.edit_outlined, size: 18)),
                IconButton(
                  key: ValueKey('remove-fund-$f'),
                  tooltip: 'Remove $f',
                  onPressed: _funds.length == 1 ? null : () => setState(() => _funds.removeAt(i)),
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ]),
          ]),
          Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: () => _fund(), icon: const Icon(Icons.add_rounded), label: const Text('Add a fund'))),
          Text('The first fund is picked when Give opens.', style: t.textTheme.bodySmall),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _giveOnIphone,
            onChanged: (v) => setState(() => _giveOnIphone = v),
            title: const Text('Give in the iPhone app'),
            subtitle: const Text('Turn on only after Apple approves the church as a nonprofit. Android and the web always show Give.'),
          ),
          AdminField(label: 'Elders page intro', controller: _intro, maxLines: 5),
          AdminSaveButton(label: 'Save', busy: _busy, onPressed: _save),
        ]),
      ),
    );
  }
}
