import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/config/app_config.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/commerce/tabby_checkout.dart';
import 'package:hourx_app/features/orders/order_repository.dart' show formatAed;
import 'package:url_launcher/url_launcher.dart';

typedef TabbyChoice = ({bool paid, num? amount});
typedef TabbyBrowser = Future<bool> Function(Uri uri);

Future<TabbyChoice?> chooseTabbyPayment(
  BuildContext context, {
  required TabbyCheckout checkout,
  required TabbyAvailability availability,
  required num? reviewedAmount,
  bool recovered = false,
}) => Navigator.of(context).push<TabbyChoice>(
  MaterialPageRoute(
    settings: const RouteSettings(name: '/tabby-checkout'),
    fullscreenDialog: true,
    builder: (_) => TabbyCheckoutPage(
      checkout: checkout,
      offerTabby: availability.available,
      hasActivePayment: availability.active,
      reviewedAmount: reviewedAmount,
      recovered: recovered,
    ),
  ),
);

Future<bool> recoverTabbyPayment(
  BuildContext context,
  TabbyCheckout checkout, {
  required TabbyAvailability availability,
  num? reviewedAmount,
}) async {
  final result = await chooseTabbyPayment(
    context,
    checkout: checkout,
    availability: availability,
    reviewedAmount: reviewedAmount,
    recovered: true,
  );
  if (!context.mounted || !checkout.current || result?.paid != true) {
    return false;
  }
  unawaited(
    Get.toNamed<void>(
      AppRoutes.confirmed,
      arguments: PaymentConfirmation(
        orderIds: [checkout.orderId],
        accountIdentity: checkout.accountIdentity,
        amountPaid: result!.amount,
      ),
    ),
  );
  return true;
}

class TabbyCheckoutPage extends StatefulWidget {
  const TabbyCheckoutPage({
    super.key,
    required this.checkout,
    required this.offerTabby,
    required this.hasActivePayment,
    required this.reviewedAmount,
    this.recovered = false,
    this.openBrowser,
  });

  final TabbyCheckout checkout;
  final bool offerTabby;
  final bool hasActivePayment;
  final bool recovered;
  final num? reviewedAmount;
  final TabbyBrowser? openBrowser;

  @override
  State<TabbyCheckoutPage> createState() => _TabbyCheckoutPageState();
}

class _TabbyCheckoutPageState extends State<TabbyCheckoutPage>
    with WidgetsBindingObserver {
  static const _verifyDelays = [2, 4, 8, 16, 20, 20, 20];

  TabbyCheckout get _checkout => widget.checkout;
  bool get _active => mounted && _checkout.current && !_finished;

  late bool _unresolved;
  late num? _reviewedAmount;
  TabbyPayment? _payment;
  String? _message;
  bool _busy = false;
  bool _finished = false;
  int _scheduledChecks = 0;
  Timer? _poll;
  Worker? _authWorker;

  @override
  void initState() {
    super.initState();
    _unresolved = AppConfig.tabbyEnabled && widget.hasActivePayment;
    _reviewedAmount = widget.reviewedAmount;
    WidgetsBinding.instance.addObserver(this);
    _authWorker = ever(Get.find<AuthController>().session, (_) {
      if (!_checkout.current && mounted) {
        _poll?.cancel();
        setState(() {
          _busy = false;
          _payment = null;
          _reviewedAmount = null;
        });
      }
    });
    if (_unresolved) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_active) unawaited(_verify());
      });
    }
  }

  Future<void> _start() async {
    if (!_active || _busy || _unresolved) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await _checkout.remember();
      if (!_active) return;
      // A failed response can still leave a payment on the server.
      _unresolved = true;
      final payment = await _checkout.start();
      if (!_active) return;
      await _apply(payment);
      if (_active && payment.checkoutUrl != null && !_amountChanged) {
        await _openBrowser(payment.checkoutUrl!);
      }
    } catch (_) {
      if (_active) _message = 'pay.tabbyVerifyFailed';
    } finally {
      if (_active) {
        setState(() => _busy = false);
        _scheduleCheck();
      }
    }
  }

  bool get _amountChanged {
    final actual = _payment?.amount;
    return actual != null &&
        (_reviewedAmount == null || (_reviewedAmount! - actual).abs() > 0.005);
  }

  Future<void> _continue() async {
    if (!_active || _busy || _payment?.checkoutUrl == null) return;
    _poll?.cancel();
    setState(() {
      _reviewedAmount = _payment?.amount ?? _reviewedAmount;
      _busy = true;
      _message = null;
    });
    try {
      final payment = await _checkout.verify();
      if (!_active) return;
      await _apply(payment);
      if (_active && payment.checkoutUrl != null && !_amountChanged) {
        await _checkout.remember();
        if (_active) await _openBrowser(payment.checkoutUrl!);
      }
    } catch (_) {
      if (_active) {
        _payment = null;
        _message = 'pay.tabbyVerifyFailed';
      }
    } finally {
      if (_active) {
        setState(() => _busy = false);
        _scheduleCheck();
      }
    }
  }

  Future<void> _openBrowser(Uri uri) async {
    _scheduledChecks = 0;
    try {
      final open = widget.openBrowser;
      final bool opened;
      if (open != null) {
        opened = await open(uri);
      } else {
        final systemTab = await supportsLaunchMode(LaunchMode.inAppBrowserView);
        if (!_active) return;
        opened = await launchUrl(
          uri,
          mode: systemTab
              ? LaunchMode.inAppBrowserView
              : LaunchMode.externalApplication,
        );
      }
      if (!opened && _active) {
        _message = 'common.openFailed';
      }
    } catch (_) {
      if (_active) _message = 'common.openFailed';
    }
  }

  Future<void> _verify({bool userInitiated = false}) async {
    if (!_active || _busy || !_unresolved) return;
    _poll?.cancel();
    if (userInitiated) _scheduledChecks = 0;
    setState(() => _busy = true);
    try {
      final payment = await _checkout.verify();
      if (!_active) return;
      await _apply(payment);
    } catch (_) {
      if (_active) {
        _payment = null;
        _message = 'pay.tabbyVerifyFailed';
      }
    } finally {
      if (_active) {
        setState(() => _busy = false);
        _scheduleCheck();
      }
    }
  }

  Future<void> _apply(TabbyPayment payment) async {
    _payment = payment;
    _unresolved = payment.status == TabbyStatus.pending;
    _message = switch (payment.status) {
      TabbyStatus.pending || TabbyStatus.paid => null,
      TabbyStatus.rejected => switch (payment.reason) {
        'order_amount_too_high' => 'pay.tabbyAmountHigh',
        'order_amount_too_low' => 'pay.tabbyAmountLow',
        _ => 'pay.tabbyRejected',
      },
      TabbyStatus.expired => 'pay.tabbyExpired',
      TabbyStatus.notStarted when payment.reason == 'unavailable' =>
        'pay.tabbyUnavailable',
      TabbyStatus.notStarted => widget.recovered ? 'pay.tabbyNotStarted' : null,
    };
    if (_unresolved) return;
    try {
      await _checkout.forget();
    } catch (_) {
      // Losing local storage does not change a verified provider outcome.
    }
    if (mounted &&
        payment.status == TabbyStatus.paid &&
        ModalRoute.of(context)?.isCurrent == true) {
      _finish();
    }
  }

  void _finish() {
    if (!_active || _payment?.status != TabbyStatus.paid) return;
    _finished = true;
    Navigator.of(context).pop((paid: true, amount: _payment?.amount));
  }

  void _scheduleCheck() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (!_active ||
        !_unresolved ||
        _scheduledChecks >= _verifyDelays.length ||
        (lifecycle != null && lifecycle != AppLifecycleState.resumed)) {
      return;
    }
    _poll?.cancel();
    _poll = Timer(
      Duration(seconds: _verifyDelays[_scheduledChecks++]),
      () => unawaited(_verify()),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_verify(userInitiated: true));
    } else {
      _poll?.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authWorker?.dispose();
    _poll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final amount = _checkout.current
        ? _payment?.amount ?? _reviewedAmount
        : null;
    final error = !_checkout.current ? 'auth.sessionChanged' : _message;
    final paid = _payment?.status == TabbyStatus.paid;
    final canStart =
        AppConfig.tabbyEnabled &&
        widget.offerTabby &&
        !_unresolved &&
        !paid &&
        _payment?.reason != 'unavailable' &&
        _payment?.status != TabbyStatus.rejected;
    final canOpen = AppConfig.tabbyEnabled && _payment?.checkoutUrl != null;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          centerTitle: true,
          title: Text('pay.tabbyMethodTitle'.tr),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (_busy) const LinearProgressIndicator(),
              if (amount != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    formatAed(amount),
                    style: AppText.title,
                    textAlign: TextAlign.center,
                  ),
                ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    error.tr,
                    style: AppText.body,
                    textAlign: TextAlign.center,
                  ),
                ),
              if (_unresolved && _checkout.current)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    (_amountChanged
                            ? 'summary.priceUpdated'
                            : canOpen
                            ? 'pay.tabbyReturnHint'
                            : 'pay.tabbyPending')
                        .tr,
                    style: AppText.body,
                    textAlign: TextAlign.center,
                  ),
                ),
              if (canOpen || canStart)
                FilledButton.icon(
                  onPressed: !_active || _busy
                      ? null
                      : canOpen
                      ? _continue
                      : _start,
                  icon: Image.asset(
                    'assets/images/tabby-badge.png',
                    width: 46,
                    height: 18,
                    excludeFromSemantics: true,
                  ),
                  label: Text(
                    (canOpen ? 'pay.tabbyContinue' : 'pay.tabbyOption').tr,
                    textAlign: TextAlign.center,
                  ),
                ),
              if (canOpen || canStart) const SizedBox(height: 12),
              if (_unresolved && _checkout.current)
                TextButton(
                  onPressed: _busy ? null : () => _verify(userInitiated: true),
                  child: Text(
                    'pay.checkStatus'.tr,
                    textAlign: TextAlign.center,
                  ),
                ),
              if (paid)
                FilledButton(
                  onPressed: _active ? _finish : null,
                  child: Text(
                    'pay.tabbyViewReceipt'.tr,
                    textAlign: TextAlign.center,
                  ),
                ),
              if (!_unresolved &&
                  !paid &&
                  (widget.recovered || !AppConfig.tabbySandbox))
                OutlinedButton(
                  onPressed: !_active || _busy
                      ? null
                      : () => Navigator.of(context).pop(
                          widget.recovered ? null : (paid: false, amount: null),
                        ),
                  child: Text(
                    (widget.recovered ? 'pay.viewMyBookings' : 'pay.tabbyCard')
                        .tr,
                    textAlign: TextAlign.center,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
