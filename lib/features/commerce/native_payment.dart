import 'package:flutter/foundation.dart';
import 'package:flutter_stripe/flutter_stripe.dart';
import 'package:get/get.dart';
import 'package:hourx_app/core/config/app_config.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/commerce/checkout.dart';

String? stripeIntentId(PaymentLaunch launch) {
  final match = RegExp(r'^(pi_[A-Za-z0-9]+|seti_[A-Za-z0-9]+)_secret_.+$')
      .firstMatch(launch.clientSecret);
  final id = match?.group(1);
  if (id == null || launch.setup != id.startsWith('seti_')) return null;
  return id;
}

enum PaymentPhase { ready, authentication, pending, canceled, succeeded }

class PaymentStatus {
  const PaymentStatus(
    this.id,
    this.phase, {
    this.paymentMethodId,
    this.amountMinor,
    this.currency,
  });
  final String id;
  final PaymentPhase phase;
  final String? paymentMethodId;
  final num? amountMinor;
  final String? currency;

  bool matches(PaymentLaunch launch) {
    if (id != stripeIntentId(launch)) return false;
    if (launch.setup) return true;
    final expected = aedFils(launch.amount);
    return expected != null &&
        expected >= minimumChargeFils &&
        amountMinor == expected &&
        currency?.toUpperCase() == 'AED';
  }
}

abstract interface class NativePayment {
  Future<PaymentStatus> status(PaymentLaunch launch);

  Future<bool> present(PaymentLaunch launch, Session session, int revision);

  Future<bool> authenticate(
    PaymentLaunch launch,
    Session session,
    int revision,
  );

  Future<void> allowCardReuse(
    String paymentMethodId,
    Session session,
    int revision,
  );
}

class StripeNativePayment implements NativePayment {
  static const _urlScheme = 'hourxhome-payment';
  static const _returnUrl = '$_urlScheme://stripe-redirect';
  static const _appleMerchant = String.fromEnvironment(
    'STRIPE_APPLE_MERCHANT_ID',
  );
  static Future<void>? _settings;

  Future<void> _configure() async {
    if (AppConfig.stripePublishableKey.isEmpty) {
      throw StateError('Stripe is unavailable');
    }
    try {
      await (_settings ??= _applySettings());
    } catch (_) {
      _settings = null;
      rethrow;
    }
  }

  Future<void> _applySettings() {
    Stripe.publishableKey = AppConfig.stripePublishableKey;
    Stripe.urlScheme = _urlScheme;
    if (_appleMerchant.isNotEmpty) Stripe.merchantIdentifier = _appleMerchant;
    return Stripe.instance.applySettings();
  }

  @override
  Future<PaymentStatus> status(PaymentLaunch launch) async {
    await _configure();
    if (launch.setup) {
      final intent = await Stripe.instance.retrieveSetupIntent(
        launch.clientSecret,
      );
      return PaymentStatus(
        intent.id,
        _phase(intent.status),
        paymentMethodId: intent.paymentMethodId,
      );
    }
    final intent = await Stripe.instance.retrievePaymentIntent(
      launch.clientSecret,
    );
    return PaymentStatus(
      intent.id,
      _phase(intent.status.name),
      amountMinor: intent.amount,
      currency: intent.currency,
    );
  }

  PaymentPhase _phase(String status) =>
      switch (status.replaceAll('_', '').toLowerCase()) {
        'succeeded' => PaymentPhase.succeeded,
        'requirespaymentmethod' || 'requiresconfirmation' => PaymentPhase.ready,
        'requiresaction' => PaymentPhase.authentication,
        'canceled' => PaymentPhase.canceled,
        _ => PaymentPhase.pending,
      };

  bool _current(Session session, int revision) {
    final auth = Get.find<AuthController>();
    return identical(auth.session.value, session) &&
        auth.revision == revision &&
        auth.isLoggedIn;
  }

  @override
  Future<bool> present(
    PaymentLaunch launch,
    Session session,
    int revision,
  ) async {
    await _configure();
    String? customerId;
    String? customerSession;
    if (!launch.setup && launch.customerSession != null) {
      try {
        final data = await Get.find<ApiClient>().postForSession(
          '/client/payment/mobile-customer-session',
          const {},
          session: session,
          revision: revision,
        );
        if (data is Map) {
          final id = data['customerId'];
          final secret = data['clientSecret'];
          if (id is String &&
              id.startsWith('cus_') &&
              secret is String &&
              secret.isNotEmpty) {
            customerId = id;
            customerSession = secret;
          }
        }
      } on ApiException {
        // A server still running the old API can accept a new card.
      }
    }
    if (!_current(session, revision)) return false;
    try {
      await _initializeSheet(launch, customerId, customerSession);
    } on StripeException {
      if (customerSession == null || !_current(session, revision)) rethrow;
      // Initialization can fail when a saved-card session expires. The
      // PaymentIntent remains usable with a newly entered card.
      await _initializeSheet(launch, null, null);
    }
    if (!_current(session, revision)) return false;
    try {
      await Stripe.instance.presentPaymentSheet();
      return true;
    } on StripeException catch (error) {
      if (error.error.code == FailureCode.Canceled) return false;
      rethrow;
    }
  }

  Future<void> _initializeSheet(
    PaymentLaunch launch,
    String? customerId,
    String? customerSession,
  ) {
    return Stripe.instance.initPaymentSheet(
      paymentSheetParameters: SetupPaymentSheetParameters(
        merchantDisplayName: 'HourX Home',
        paymentIntentClientSecret: launch.setup ? null : launch.clientSecret,
        setupIntentClientSecret: launch.setup ? launch.clientSecret : null,
        customerId: customerId,
        customerSessionClientSecret: customerSession,
        returnURL: _returnUrl,
        primaryButtonLabel: launch.setup ? 'pay.setup'.tr : null,
        applePay:
            !launch.setup &&
                _appleMerchant.isNotEmpty &&
                defaultTargetPlatform == TargetPlatform.iOS
            ? const PaymentSheetApplePay(merchantCountryCode: 'AE')
            : null,
        googlePay:
            !launch.setup && defaultTargetPlatform == TargetPlatform.android
            ? PaymentSheetGooglePay(
                merchantCountryCode: 'AE',
                testEnv: AppConfig.stripePublishableKey.startsWith('pk_test_'),
              )
            : null,
      ),
    );
  }

  @override
  Future<bool> authenticate(
    PaymentLaunch launch,
    Session session,
    int revision,
  ) async {
    await _configure();
    if (!_current(session, revision)) return false;
    try {
      if (launch.setup) {
        await Stripe.instance.handleNextActionForSetupIntent(
          launch.clientSecret,
          returnURL: _returnUrl,
        );
      } else {
        await Stripe.instance.handleNextAction(
          launch.clientSecret,
          returnURL: _returnUrl,
        );
      }
      return true;
    } on StripeException catch (error) {
      if (error.error.code == FailureCode.Canceled) return false;
      rethrow;
    }
  }

  @override
  Future<void> allowCardReuse(
    String paymentMethodId,
    Session session,
    int revision,
  ) async {
    await Get.find<ApiClient>().putForSession(
      '/client/payment/methods/${Uri.encodeComponent(paymentMethodId)}/redisplay-consent',
      const {'consent': true},
      session: session,
      revision: revision,
    );
  }
}
