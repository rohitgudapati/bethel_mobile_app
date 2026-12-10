import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter_stripe/flutter_stripe.dart';

import '../app/config.dart';
import '../app/theme.dart';
import '../data/models.dart';
import '../widgets/bethel_ui.dart';

/// The phone's wallet shown in Stripe's sheet: Apple Pay on iPhone, Google Pay on Android.
String get walletName => defaultTargetPlatform == TargetPlatform.android ? 'Google Pay' : 'Apple Pay';

/// How the payment step ended.
enum PayOutcome { paid, canceled }

/// Shows the payment sheet for a started gift. Card details go straight from the sheet to Stripe.
///
/// On a phone with a Stripe key: Stripe's own Payment Sheet (card, Apple Pay, Google Pay),
/// in Bethel's colors. In the demo, the web preview, or without a key: a stand-in sheet that
/// looks the same and takes no money.
Future<PayOutcome> presentPayment(BuildContext context, GiftCheckout checkout, {required int amountCents, required String fund, required bool monthly}) {
  final key = checkout.publishableKey.isNotEmpty ? checkout.publishableKey : AppConfig.stripePublishableKey;
  if (checkout.demo || kIsWeb || key.isEmpty) {
    return _demoSheet(context, amountCents: amountCents, fund: fund, monthly: monthly);
  }
  return _stripeSheet(context, checkout, key, amountCents: amountCents, fund: fund, monthly: monthly);
}

/// What the Apple Pay sheet shows: who the gift is for and the amount, e.g. "Tithe · Bethel Prayer House".
/// Apple asks approved nonprofits to use the "Donate" button wording.
@visibleForTesting
PaymentSheetApplePay applePayFor({required int amountCents, required String fund, required bool monthly}) {
  final amount = (amountCents / 100).toStringAsFixed(2);
  final what = fund.trim().isEmpty ? 'Gift' : fund.trim();
  return PaymentSheetApplePay(
    merchantCountryCode: 'US',
    buttonType: PlatformButtonType.donate,
    cartItems: [
      ApplePayCartSummaryItem.immediate(
        label: '${monthly ? 'Monthly $what' : what} · ${AppConfig.churchName}',
        amount: amount,
      ),
    ],
  );
}

/// The publishable key Stripe was last set up with (the server can move from test to live).
String? _stripeKey;

Future<PayOutcome> _stripeSheet(BuildContext context, GiftCheckout checkout, String key,
    {required int amountCents, required String fund, required bool monthly}) async {
  if (_stripeKey != key) {
    Stripe.publishableKey = key;
    Stripe.merchantIdentifier = AppConfig.appleMerchantId;
    await Stripe.instance.applySettings();
    _stripeKey = key;
  }
  final test = key.startsWith('pk_test_');
  await Stripe.instance.initPaymentSheet(
    paymentSheetParameters: SetupPaymentSheetParameters(
      paymentIntentClientSecret: checkout.clientSecret,
      merchantDisplayName: AppConfig.churchName,
      applePay: applePayFor(amountCents: amountCents, fund: fund, monthly: monthly),
      googlePay: PaymentSheetGooglePay(merchantCountryCode: 'US', currencyCode: 'USD', testEnv: test),
      // Card only: no Stripe Link button and no bank (ACH) payments, which take days to clear and
      // can fail later. The server asks Stripe for cards only too (givingFunctions.ts).
      linkDisplayParams: const LinkDisplayParams(linkDisplay: LinkDisplay.never),
      allowsDelayedPaymentMethods: false,
      paymentMethodOrder: const ['card'],
      billingDetailsCollectionConfiguration: BillingDetailsCollectionConfiguration(
        email: checkout.needsEmail ? CollectionMode.always : CollectionMode.automatic,
      ),
      appearance: PaymentSheetAppearance(
        colors: PaymentSheetAppearanceColors(primary: BethelColors.forest),
        shapes: PaymentSheetShape(borderRadius: 14),
      ),
    ),
  );
  try {
    await Stripe.instance.presentPaymentSheet();
    return PayOutcome.paid;
  } on StripeException catch (e) {
    if (e.error.code == FailureCode.Canceled) return PayOutcome.canceled;
    throw e.error.localizedMessage ?? 'The payment did not go through.';
  }
}

/// The stand-in sheet: same layout as wireframe 9b, clearly marked as a demo.
Future<PayOutcome> _demoSheet(BuildContext context, {required int amountCents, required String fund, required bool monthly}) async {
  final paid = await showBethelSheet<bool>(
    context,
    builder: (ctx) {
      final t = Theme.of(ctx);
      final tk = BethelTokens.of(ctx);
      Widget field(String label, String hint) => Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
              const SizedBox(height: 6),
              Container(
                height: 48,
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: tk.hairline), color: tk.card),
                child: Text(hint, style: t.textTheme.bodyLarge?.copyWith(color: t.colorScheme.onSurfaceVariant)),
              ),
            ]),
          );
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('$fund · ${monthly ? 'every month' : 'one time'}', style: t.textTheme.bodySmall),
        Text(formatDollars(amountCents), style: const TextStyle(fontFamily: BethelFonts.display, fontSize: 28)),
        const SizedBox(height: 14),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.black, foregroundColor: Colors.white, minimumSize: const Size.fromHeight(52)),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Donate with Apple Pay'),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: Divider(color: tk.hairline)),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text('or pay with card', style: t.textTheme.bodySmall)),
          Expanded(child: Divider(color: tk.hairline)),
        ]),
        const SizedBox(height: 10),
        Row(children: [field('Card number', '4242 4242 4242 4242')]),
        const SizedBox(height: 10),
        Row(children: [field('Expiry', '12 / 30'), const SizedBox(width: 10), field('CVC', '123'), const SizedBox(width: 10), field('ZIP', '60540')]),
        const SizedBox(height: 16),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Give ${formatDollars(amountCents)}')),
        const SizedBox(height: 8),
        Text('Demo: no real payment is made.', textAlign: TextAlign.center, style: t.textTheme.bodySmall),
      ]);
    },
  );
  return paid == true ? PayOutcome.paid : PayOutcome.canceled;
}
