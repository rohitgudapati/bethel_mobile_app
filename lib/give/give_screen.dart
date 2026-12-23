import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_state.dart';
import '../app/theme.dart';
import '../data/models.dart';
import '../widgets/bethel_ui.dart';
import '../widgets/sign_in_prompt.dart';
import 'payment.dart';
import '../widgets/bethel_app_bar.dart';

/// Give (wireframe 9a): fund, amount, one time or every month, then Stripe's payment sheet.
/// Guests can give once; giving every month and My giving need an account.
class GiveScreen extends StatefulWidget {
  const GiveScreen({super.key, this.fund});

  /// Pre-selected fund (e.g. from a service page). Defaults to Tithe.
  final String? fund;

  @override
  State<GiveScreen> createState() => _GiveScreenState();
}

class _GiveScreenState extends State<GiveScreen> {
  static const _presets = [25, 50, 100, 250];
  late String _fund = giftFunds.contains(widget.fund) ? widget.fund! : giftFunds.first;
  final _amount = TextEditingController(text: '100');
  final _focus = FocusNode();
  bool _monthly = false;
  bool _busy = false;

  @override
  void dispose() {
    _amount.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// The amount in cents, or 0 when it isn't a valid number.
  int get _cents {
    final v = double.tryParse(_amount.text.replaceAll(',', '').trim());
    return v == null || v <= 0 ? 0 : (v * 100).round();
  }

  void _preset(int dollars) {
    _focus.unfocus();
    setState(() => _amount.text = '$dollars');
  }

  void _setMonthly(bool v) {
    if (v && AppScope.read(context).guest) {
      showSignInPrompt(context, title: 'Sign in to give every month', icon: Icons.event_repeat_rounded);
      return;
    }
    setState(() => _monthly = v);
  }

  Future<void> _give() async {
    final cents = _cents;
    if (cents < 100) {
      _snack('The smallest gift is \$1.');
      return;
    }
    if (cents > 1000000) {
      _snack('For gifts over \$10,000, please contact the church office.');
      return;
    }
    _focus.unfocus();
    setState(() => _busy = true);
    final state = AppScope.read(context);
    try {
      final checkout = await state.repo.startGift(amountCents: cents, fund: _fund, monthly: _monthly);
      if (!mounted) return;
      // The spinner is only for starting the gift; the payment sheet takes over from here.
      setState(() => _busy = false);
      final outcome = await presentPayment(context, checkout, amountCents: cents, fund: _fund, monthly: _monthly);
      if (outcome != PayOutcome.paid || !mounted) return;
      await state.repo.giftCompleted(checkout, amountCents: cents, fund: _fund, monthly: _monthly);
      if (!mounted) return;
      await Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => GiveThanksScreen(amountCents: cents, fund: _fund, monthly: _monthly)),
      );
    } catch (e) {
      if (mounted) _snack('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _snack(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final state = AppScope.of(context);
    final cents = _cents;
    Widget heading(String s) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(s, style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
        );
    return Scaffold(
      appBar: BethelAppBar(title: const Text('Give')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 32), children: [
        Text('TITHES & OFFERINGS',
            style: t.textTheme.labelSmall?.copyWith(color: tk.brassText, letterSpacing: 1.6, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        const Text('Give to Bethel', style: TextStyle(fontFamily: BethelFonts.display, fontSize: 32, height: 1.15)),
        const SizedBox(height: 20),
        heading('Give to'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final f in giftFunds) _Chip(label: f, selected: f == _fund, onTap: () => setState(() => _fund = f)),
        ]),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
          decoration: BoxDecoration(color: tk.card, borderRadius: BorderRadius.circular(22), border: Border.all(color: tk.hairline)),
          child: Column(children: [
            Text('Amount', style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text('\$', style: TextStyle(fontFamily: BethelFonts.display, fontSize: 30, color: t.colorScheme.onSurface)),
              ),
              // Grows with the number, so the dollar sign stays next to it.
              SizedBox(
                width: 36.0 * (_amount.text.isEmpty ? 2 : _amount.text.length) + 12,
                child: TextField(
                    key: const Key('give-amount'),
                    controller: _amount,
                    focusNode: _focus,
                    textAlign: TextAlign.center,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d{0,5}(\.\d{0,2})?'))],
                    onChanged: (_) => setState(() {}),
                    style: TextStyle(fontFamily: BethelFonts.display, fontSize: 60, height: 1.1, color: t.colorScheme.onSurface),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                      semanticCounterText: 'Amount in dollars',
                    ),
                  ),
                ),
            ]),
            const SizedBox(height: 14),
            Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
              for (final p in _presets) _Chip(label: '\$$p', selected: cents == p * 100, onTap: () => _preset(p)),
              _Chip(label: 'Other', selected: !_presets.any((p) => cents == p * 100), onTap: () {
                _amount.clear();
                setState(() {});
                _focus.requestFocus();
              }),
            ]),
          ]),
        ),
        const SizedBox(height: 20),
        heading('How often'),
        _Segmented(
          options: const ['One time', 'Every month'],
          selected: _monthly ? 1 : 0,
          onChanged: (i) => _setMonthly(i == 1),
        ),
        if (_monthly)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('Charged on this day each month. Pause or cancel any time in My giving.', style: t.textTheme.bodySmall),
          ),
        const SizedBox(height: 28),
        FilledButton(
          key: const Key('give-button'),
          onPressed: _busy || cents < 100 ? null : _give,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
          child: _busy
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(cents < 100 ? 'Enter an amount' : 'Give ${formatDollars(cents)}${_monthly ? ' monthly' : ''}'),
        ),
        const SizedBox(height: 12),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.lock_outline_rounded, size: 15, color: t.colorScheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Flexible(child: Text('$walletName or card · Secure payment by Stripe · Receipt by email', style: t.textTheme.bodySmall)),
        ]),
        const SizedBox(height: 6),
        Text(
          'Your gift goes to Bethel Prayer House, a 501(c)(3) church, and is used for the fund you choose: '
          'worship, ministries, missions and the care of our church. Gifts are tax-deductible.',
          key: const Key('give-funds-use'),
          textAlign: TextAlign.center,
          style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
        ),
        if (!state.guest) ...[
          const SizedBox(height: 8),
          Center(
            child: TextButton.icon(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MyGivingScreen())),
              icon: const Text('My giving'),
              label: const Icon(Icons.chevron_right_rounded, size: 18),
            ),
          ),
        ],
      ]),
    );
  }
}

/// A pill: forest when selected, card with a hairline otherwise. 44 px tall.
class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? t.colorScheme.primary : tk.card,
        shape: StadiumBorder(side: selected ? BorderSide.none : BorderSide(color: tk.hairline)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            // widthFactor 1: the pill is as wide as its label, not the whole row.
            child: Center(
              widthFactor: 1,
              child: Text(label,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? t.colorScheme.onPrimary : t.colorScheme.onSurface,
                )),
            ),
          ),
        ),
      ),
    );
  }
}

/// Two-option segmented control (One time / Every month).
class _Segmented extends StatelessWidget {
  const _Segmented({required this.options, required this.selected, required this.onChanged});
  final List<String> options;
  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: tk.raised, borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        for (var i = 0; i < options.length; i++)
          Expanded(
            child: Semantics(
              selected: i == selected,
              button: true,
              child: GestureDetector(
                onTap: () => onChanged(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i == selected ? tk.card : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: i == selected ? const [BoxShadow(color: Color(0x1F262824), blurRadius: 2, offset: Offset(0, 1))] : null,
                  ),
                  child: Text(options[i],
                      style: t.textTheme.bodyLarge?.copyWith(fontWeight: i == selected ? FontWeight.w600 : FontWeight.w500)),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// Thank you (wireframe 9c).
class GiveThanksScreen extends StatelessWidget {
  const GiveThanksScreen({super.key, required this.amountCents, required this.fund, required this.monthly});
  final int amountCents;
  final String fund;
  final bool monthly;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final state = AppScope.of(context);
    final name = state.guest ? '' : state.greetingName;
    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(24, 48, 24, 24), children: [
          Center(
            child: Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(color: t.colorScheme.primary, shape: BoxShape.circle),
              child: Icon(Icons.check_rounded, size: 40, color: t.colorScheme.onPrimary, semanticLabel: 'Gift received'),
            ),
          ),
          const SizedBox(height: 20),
          Text(name.isEmpty ? 'Thank you' : 'Thank you, $name',
              textAlign: TextAlign.center, style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 34, height: 1.15)),
          const SizedBox(height: 10),
          Text('${formatDollars(amountCents)} ${monthly ? 'every month ' : ''}to $fund',
              textAlign: TextAlign.center, style: t.textTheme.titleMedium),
          const SizedBox(height: 6),
          Text('Your receipt is on its way by email. Gifts to Bethel are tax-deductible.',
              textAlign: TextAlign.center, style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 28),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: tk.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: tk.hairline)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text(
                '“Every man according as he purposeth in his heart, so let him give; not grudgingly, or of necessity: for God loveth a cheerful giver.”',
                style: TextStyle(fontFamily: BethelFonts.display, fontSize: 18, height: 1.5),
              ),
              const SizedBox(height: 8),
              Text('2 Corinthians 9:7 · KJV', style: t.textTheme.labelMedium?.copyWith(color: tk.brassText, fontWeight: FontWeight.w600)),
            ]),
          ),
          const SizedBox(height: 32),
          FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
          if (!state.guest)
            TextButton(
              onPressed: () => Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const MyGivingScreen())),
              child: const Text('See my giving'),
            ),
        ]),
      ),
    );
  }
}

/// My giving (wireframe 9d): this year's total, monthly gifts with Manage, recent gifts.
class MyGivingScreen extends StatefulWidget {
  const MyGivingScreen({super.key});

  @override
  State<MyGivingScreen> createState() => _MyGivingScreenState();
}

class _MyGivingScreenState extends State<MyGivingScreen> {
  late Future<(List<Gift>, List<MonthlyGift>)> _data = _load();

  Future<(List<Gift>, List<MonthlyGift>)> _load() async {
    final repo = AppScope.read(context).repo;
    final r = await Future.wait([repo.myGifts(), repo.myMonthlyGifts()]);
    return (r[0] as List<Gift>, r[1] as List<MonthlyGift>);
  }

  void _reload() => setState(() {
        _data = _load();
      });

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static String _date(DateTime d) => '${_months[d.month - 1]} ${d.day}';

  Future<void> _manage(MonthlyGift m) async {
    final repo = AppScope.read(context).repo;
    final t = Theme.of(context);
    final action = await showBethelSheet<String>(
      context,
      builder: (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${formatDollars(m.amountCents)} to ${m.fund} every month', style: t.textTheme.titleLarge),
        const SizedBox(height: 8),
        if (m.status == MonthlyStatus.active)
          HairlineRow(leading: const RowIcon(Icons.pause_circle_outline_rounded), title: 'Pause', showChevron: false, onTap: () => Navigator.pop(ctx, 'pause'))
        else
          HairlineRow(leading: const RowIcon(Icons.play_circle_outline_rounded), title: 'Resume', showChevron: false, onTap: () => Navigator.pop(ctx, 'resume')),
        HairlineRow(leading: const RowIcon(Icons.edit_outlined), title: 'Change the amount', showChevron: false, onTap: () => Navigator.pop(ctx, 'amount')),
        HairlineRow(
          leading: RowIcon(Icons.cancel_outlined, color: BethelTokens.of(ctx).error),
          title: 'Cancel monthly gift',
          titleStyle: t.textTheme.titleSmall?.copyWith(color: BethelTokens.of(ctx).error),
          showChevron: false,
          onTap: () => Navigator.pop(ctx, 'cancel'),
        ),
        const SizedBox(height: 8),
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
      ]),
    );
    if (action == null || !mounted) return;
    int? amount;
    if (action == 'amount') {
      final c = TextEditingController(text: (m.amountCents / 100).toStringAsFixed(m.amountCents % 100 == 0 ? 0 : 2));
      final v = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('New monthly amount'),
          content: TextField(
            controller: c,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(prefixText: '\$ '),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Save')),
          ],
        ),
      );
      final d = double.tryParse(v ?? '');
      if (d == null || d < 1) return;
      amount = (d * 100).round();
    }
    if (action == 'cancel') {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Cancel this monthly gift?'),
          content: const Text('No more monthly charges. Past gifts stay in My giving.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep it')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Cancel gift')),
          ],
        ),
      );
      if (yes != true) return;
    }
    try {
      await repo.manageMonthlyGift(m.id, action, amountCents: amount);
      _reload();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tk = BethelTokens.of(context);
    final year = DateTime.now().year;
    return Scaffold(
      appBar: BethelAppBar(title: const Text('My giving')),
      body: FutureBuilder<(List<Gift>, List<MonthlyGift>)>(
        future: _data,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (snap.hasError) return Center(child: Text('Couldn’t load your giving.', style: t.textTheme.bodyMedium));
          final (gifts, monthly) = snap.data!;
          final thisYear = gifts.where((g) => g.date.year == year).toList();
          final total = thisYear.fold<int>(0, (s, g) => s + g.amountCents);
          final byFund = <String, int>{};
          for (final g in thisYear) {
            byFund[g.fund] = (byFund[g.fund] ?? 0) + g.amountCents;
          }
          return ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 32), children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: BethelColors.forest, borderRadius: BorderRadius.circular(22)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Given in $year', style: const TextStyle(fontSize: 13, color: Color(0xFFC9D3CF))),
                Text(formatDollars(total), style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 44, height: 1.1, color: BethelColors.ivory)),
                if (thisYear.isNotEmpty)
                  Text(
                    '${thisYear.length} ${thisYear.length == 1 ? 'gift' : 'gifts'} · ${byFund.entries.map((e) => '${e.key} ${formatDollars(e.value)}').join(' · ')}',
                    style: const TextStyle(fontSize: 13, color: Color(0xFFC9D3CF)),
                  ),
              ]),
            ),
            for (final m in monthly) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: tk.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: tk.hairline)),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(
                          switch (m.status) {
                            MonthlyStatus.paused => 'EVERY MONTH · PAUSED',
                            MonthlyStatus.failed => 'EVERY MONTH · CARD DECLINED',
                            _ => 'EVERY MONTH',
                          },
                          style: t.textTheme.labelSmall?.copyWith(color: tk.brassText, letterSpacing: 1.6, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text('${formatDollars(m.amountCents)} to ${m.fund}', style: t.textTheme.titleMedium),
                      Text(m.status == MonthlyStatus.active ? 'Next on ${_date(m.nextDate)} · ${m.method}' : m.method, style: t.textTheme.bodySmall),
                    ]),
                  ),
                  OutlinedButton(onPressed: () => _manage(m), child: const Text('Manage')),
                ]),
              ),
            ],
            const SizedBox(height: 24),
            Text('Recent gifts', style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            if (gifts.isEmpty)
              Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Text('No gifts yet.', style: t.textTheme.bodyMedium)),
            for (final g in gifts.take(30))
              Container(
                constraints: const BoxConstraints(minHeight: 56),
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tk.hairline))),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(g.fund, style: t.textTheme.titleSmall),
                      Text('${_date(g.date)} · ${g.monthly ? 'monthly' : g.method}', style: t.textTheme.bodySmall),
                    ]),
                  ),
                  Text(formatDollars(g.amountCents), style: t.textTheme.titleSmall),
                ]),
              ),
            const SizedBox(height: 20),
            Text('Stripe emails a receipt for every gift. For a yearly statement, contact the church office.',
                textAlign: TextAlign.center, style: t.textTheme.bodySmall),
          ]);
        },
      ),
    );
  }
}
