import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/analytics/usage_analytics.dart';
import 'package:hourx_app/core/config/app_config.dart';
import 'package:hourx_app/core/ui/app_feedback.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/commerce/native_payment.dart';
import 'package:hourx_app/features/orders/order_repository.dart';
import 'package:url_launcher/url_launcher.dart';

class PaymentPage extends StatefulWidget {
  const PaymentPage({super.key});

  @override
  State<PaymentPage> createState() => _PaymentPageState();
}

class _PaymentPageState extends State<PaymentPage> with WidgetsBindingObserver {
  late final AuthController _auth;
  late final NativePayment _payment;
  PaymentLaunch? _launch;
  Uri? _approval;
  Session? _session;
  int? _revision;
  PaymentPhase? _phase;
  String? _error;
  var _consented = false;
  var _finished = false;
  var _verifying = false;
  var _presenting = false;
  var _externalOpened = false;
  Timer? _statusTimer;
  Worker? _authWorker;

  bool get _sameSession =>
      identical(_auth.session.value, _session) &&
      _auth.revision == _revision &&
      _auth.isLoggedIn;

  bool get _setup => _launch?.setup == true;
  bool get _canContinue =>
      _launch != null &&
      _sameSession &&
      !_presenting &&
      !_verifying &&
      (!_setup || _consented) &&
      (_approval != null && !_externalOpened ||
          _phase == PaymentPhase.ready ||
          _phase == PaymentPhase.authentication);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _auth = Get.find<AuthController>();
    _session = _auth.session.value;
    _revision = _auth.revision;
    _authWorker = ever(_auth.session, (_) {
      if (mounted && !_sameSession) setState(() {});
    });
    if (AppConfig.tabbySandbox) {
      _error =
          (AppConfig.tabbyEnabled ? 'pay.tabbySandboxOnly' : 'pay.missing').tr;
      return;
    }
    _payment = Get.isRegistered<NativePayment>()
        ? Get.find<NativePayment>()
        : StripeNativePayment();
    final launch = Get.arguments;
    if (launch is! PaymentLaunch) {
      _error = 'pay.missing'.tr;
      return;
    }
    if (launch.clientSecret.isEmpty) {
      final approval = Uri.tryParse(launch.approvalUrl ?? '');
      if (launch.setup ||
          approval == null ||
          approval.scheme != 'https' ||
          approval.host.isEmpty ||
          AppConfig.blockedPaymentHost(approval) ||
          approval.userInfo.isNotEmpty ||
          (launch.orderId == null && launch.orderIds.isEmpty)) {
        _error = 'pay.missing'.tr;
        return;
      }
      _approval = approval;
    } else if (stripeIntentId(launch) == null) {
      _error = 'pay.missing'.tr;
      return;
    }
    _launch = launch;
    if (!launch.setup) UsageAnalytics.paymentView(launch.orderId ?? '');
    if (_approval == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_openPayment());
      });
    }
  }

  Future<void> _openPayment() async {
    await _verify();
    if (mounted &&
        !_setup &&
        _phase == PaymentPhase.ready &&
        ModalRoute.of(context)?.isCurrent == true) {
      await _continue(returnOnDismissal: true);
    }
  }

  Future<void> _continue({bool returnOnDismissal = false}) async {
    if (!_canContinue) return;
    final launch = _launch!;
    setState(() {
      _presenting = true;
      _error = null;
    });
    var failed = false;
    var dismissed = false;
    try {
      final approval = _approval;
      if (approval != null) {
        final opened = await launchUrl(
          approval,
          mode: LaunchMode.externalApplication,
        );
        if (mounted && _sameSession) setState(() => _externalOpened = opened);
        failed = !opened;
      } else if (_phase == PaymentPhase.authentication) {
        await _payment.authenticate(launch, _session!, _revision!);
      } else {
        dismissed = !await _payment.present(launch, _session!, _revision!);
      }
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => _presenting = false);
      if (mounted && _sameSession) {
        if (_approval != null && !_externalOpened) {
          setState(() => _error = 'common.openFailed'.tr);
        } else {
          await _verify(attemptFailed: failed);
          if (returnOnDismissal &&
              dismissed &&
              mounted &&
              _sameSession &&
              _phase == PaymentPhase.ready &&
              ModalRoute.of(context)?.isCurrent == true) {
            Get.back(result: false);
          }
        }
      }
    }
  }

  Future<void> _verify({bool attemptFailed = false}) async {
    final launch = _launch;
    if (!mounted ||
        !_sameSession ||
        launch == null ||
        _finished ||
        _verifying ||
        _presenting) {
      return;
    }
    if (_approval != null && !_externalOpened) return;
    _statusTimer?.cancel();
    setState(() => _verifying = true);
    try {
      final PaymentStatus reading;
      if (_approval != null) {
        final ids = launch.orderIds.isNotEmpty
            ? launch.orderIds
            : [launch.orderId!];
        var allPaid = true;
        for (final id in ids) {
          if (!mounted || !_sameSession) return;
          final raw = await Get.find<OrderRepository>().detailById(id);
          final paid = RemoteOrder.listFrom([raw]).any(
            (order) =>
                order.orderId == id &&
                const {1, 2}.contains(order.statusCode) &&
                // Older order responses omit paymentStatus. An explicit
                // unpaid or unknown status must never confirm a redirect.
                (order.paymentStatus == null || order.paymentStatus == 1),
          );
          if (!paid) allPaid = false;
        }
        reading = PaymentStatus(
          '',
          allPaid ? PaymentPhase.succeeded : PaymentPhase.pending,
        );
      } else {
        reading = await _payment.status(launch);
        if (reading.id != stripeIntentId(launch)) {
          throw StateError('Wrong payment intent');
        }
      }
      if (!mounted || !_sameSession) return;
      if (reading.phase == PaymentPhase.succeeded) {
        if (_setup &&
            _consented &&
            (reading.paymentMethodId ?? '').startsWith('pm_')) {
          try {
            await _payment.allowCardReuse(
              reading.paymentMethodId!,
              _session!,
              _revision!,
            );
          } catch (_) {
            if (mounted && _sameSession) showToast('cards.actionFailed'.tr);
          }
        }
        _finish();
        return;
      }
      setState(() {
        _phase = reading.phase;
        _error = switch (reading.phase) {
          PaymentPhase.canceled =>
            (_setup ? 'cards.incomplete' : 'pay.incomplete').tr,
          PaymentPhase.ready ||
          PaymentPhase.authentication when attemptFailed => 'pay.failed'.tr,
          _ => null,
        };
      });
      if (_phase == PaymentPhase.pending) _scheduleStatusCheck();
    } catch (_) {
      if (!mounted || !_sameSession) return;
      // When verification fails, the attempt's outcome is unknown. Allow a
      // status refresh but never send a second confirmation before verifying.
      setState(() {
        _phase = null;
        _error = 'pay.verifyFailed'.tr;
      });
      _scheduleStatusCheck();
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  void _scheduleStatusCheck() {
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _statusTimer = Timer(
      const Duration(seconds: 5),
      () => unawaited(_verify()),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _statusTimer?.cancel();
    } else if (_externalOpened ||
        _phase == PaymentPhase.pending ||
        _phase == null) {
      unawaited(_verify());
    }
  }

  void _finish() {
    if (_finished || !mounted || !_sameSession) return;
    _finished = true;
    if (!_setup) UsageAnalytics.paymentSuccess(_launch?.orderId ?? '');
    Get.back(result: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authWorker?.dispose();
    _statusTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final busy = _presenting || _verifying;
    final pending = _phase == PaymentPhase.pending;
    final amount = _launch?.amount;
    return PopScope(
      canPop: !_presenting,
      child: Scaffold(
        appBar: AppBar(
          centerTitle: true,
          title: Text(
            (_setup
                    ? 'pay.setup'
                    : _approval != null
                    ? 'pay.title'
                    : 'pay.stripeTitle')
                .tr,
          ),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (busy) const LinearProgressIndicator(),
              const SizedBox(height: 16),
              const Icon(Icons.lock_outline, size: 32, color: AppColors.ink),
              const SizedBox(height: 16),
              if (!_setup && amount != null)
                Text(
                  'AED ${amount.toStringAsFixed(2)}',
                  textAlign: TextAlign.center,
                  style: AppText.title,
                ),
              if (_launch != null && !_setup && _approval == null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'pay.walletHint'.tr,
                    textAlign: TextAlign.center,
                    style: AppText.body,
                  ),
                ),
              if (_launch != null && _setup)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _consented,
                  onChanged: busy
                      ? null
                      : (value) => setState(() => _consented = value == true),
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text('cards.saveConsent'.tr),
                ),
              if (!_sameSession || _error != null || pending)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    !_sameSession
                        ? 'auth.sessionChanged'.tr
                        : _error ??
                              (_setup ? 'cards.pending' : 'pay.pending').tr,
                    textAlign: TextAlign.center,
                    style: AppText.body.copyWith(
                      color: _error == null ? AppColors.ink : AppColors.danger,
                    ),
                  ),
                ),
              if (_launch != null) ...[
                const SizedBox(height: 8),
                if (_approval == null || !_externalOpened)
                  FilledButton(
                    onPressed: _canContinue ? _continue : null,
                    child: Text(
                      (_phase == PaymentPhase.authentication
                              ? 'pay.continueVerification'
                              : _setup
                              ? 'pay.setup'
                              : 'pay.pay')
                          .tr,
                      textAlign: TextAlign.center,
                    ),
                  ),
                if (_error != null || pending || _externalOpened)
                  TextButton(
                    onPressed: busy || !_sameSession ? null : () => _verify(),
                    child: Text(
                      'pay.checkStatus'.tr,
                      textAlign: TextAlign.center,
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
