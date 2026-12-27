import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/analytics/usage_analytics.dart';
import 'package:hourx_app/core/config/app_config.dart';
import 'package:hourx_app/core/ui/app_feedback.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/commerce/native_payment.dart';
import 'package:hourx_app/features/commerce/payment_issue.dart';
import 'package:hourx_app/features/orders/order_repository.dart';
import 'package:hourx_app/features/shell/shell_controller.dart';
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
  var _awaitingOrder = false;
  var _attempted = false;
  var _statusChecks = 0;
  Timer? _statusTimer;
  Worker? _authWorker;
  final _reported = <PaymentIssue>{};

  void _report(PaymentIssue stage) {
    if (!_setup && _sameSession && _reported.add(stage)) {
      stage.report(hosted: _approval != null);
    }
  }

  bool get _unresolved =>
      !_setup &&
      _sameSession &&
      (_awaitingOrder ||
          _externalOpened ||
          _phase == PaymentPhase.pending ||
          (_attempted && _phase == null));

  void _openBookings() {
    Get.until(
      (route) => route.settings.name == AppRoutes.shell || route.isFirst,
    );
    if (Get.isRegistered<ShellController>()) {
      unawaited(Get.find<ShellController>().openOrders(0));
    }
  }

  bool get _sameSession =>
      identical(_auth.session.value, _session) &&
      _auth.revision == _revision &&
      _auth.isLoggedIn;

  bool get _setup => _launch?.setup == true;
  bool get _canContinue =>
      _launch != null &&
      _sameSession &&
      !_presenting &&
      !_awaitingOrder &&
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
    if (!launch.setup &&
        launch.approvalUrl == null &&
        (aedFils(launch.amount) ?? 0) < minimumChargeFils) {
      _error = (launch.amount == null ? 'pay.missing' : 'pay.minimum').tr;
      _report(PaymentIssue.mismatch);
      return;
    }
    if (launch.paid && launch.addonPaymentId != null && !launch.setup) {
      // The server recovered a previously charged add-on by request ID.
      _awaitingOrder = true;
    } else if (launch.clientSecret.isEmpty) {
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
      _attempted = true;
      _statusChecks = 0;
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
        dismissed = !await _payment.authenticate(launch, _session!, _revision!);
      } else {
        dismissed = !await _payment.present(launch, _session!, _revision!);
      }
    } catch (_) {
      failed = true;
    } finally {
      if (failed) {
        _report(
          _phase == PaymentPhase.authentication
              ? PaymentIssue.authenticate
              : PaymentIssue.present,
        );
      } else if (dismissed) {
        _report(PaymentIssue.canceled);
      }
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

  Future<bool> _ordersConfirmed(PaymentLaunch launch) async {
    final ids = launch.orderIds.isNotEmpty
        ? launch.orderIds
        : [if (launch.orderId != null) launch.orderId!];
    if (ids.isEmpty || ids.toSet().length != ids.length) return false;
    var total = 0;
    var allPaid = true;
    for (final id in ids) {
      if (!mounted || !_sameSession) return false;
      final raw = await Get.find<OrderRepository>().detailById(id);
      final order = RemoteOrder.listFrom([raw]).firstOrNull;
      // Older order detail responses don't provide paymentStatus.
      if (order == null ||
          order.orderId != id ||
          !const {1, 2}.contains(order.statusCode) ||
          (order.paymentStatus != null && order.paymentStatus != 1) ||
          (raw['currency'] != null &&
              '${raw['currency']}'.toUpperCase() != 'AED')) {
        allPaid = false;
        continue;
      }
      if (launch.addonPaymentId case final addonId?) {
        // The base booking was already paid before the extra was ordered.
        final rows = raw['attachSelections'];
        if (rows is! List) return false;
        final lines = rows.whereType<Map>().where(
          (line) =>
              line['source'] == 'ADDON' &&
              '${line['addonPaymentId']}' == addonId,
        );
        if (lines.isEmpty) return false;
        for (final line in lines) {
          final amount = aedFils(line['amountWithTax']);
          if (amount == null) return false;
          total += amount;
        }
      } else if (launch.amount != null) {
        final amount = aedFils(raw['orderAmount'] ?? raw['amountWithTax']);
        if (amount == null) return false;
        total += amount;
      }
    }
    return allPaid &&
        (launch.amount == null || total == aedFils(launch.amount));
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
    var failure = PaymentIssue.verify;
    try {
      PaymentStatus reading;
      if (_approval != null || _awaitingOrder) {
        reading = const PaymentStatus('', PaymentPhase.succeeded);
      } else {
        reading = await _payment.status(launch);
        if (!reading.matches(launch)) {
          failure = PaymentIssue.mismatch;
          throw StateError('Payment details did not match the reviewed order');
        }
      }
      if (!mounted || !_sameSession) return;
      if (reading.phase == PaymentPhase.succeeded && !_setup) {
        // A successful Stripe charge remains final even when a webhook or
        // order read is delayed. Only poll the booking from this point on.
        _awaitingOrder = true;
        if (!await _ordersConfirmed(launch)) {
          reading = const PaymentStatus('', PaymentPhase.pending);
          // Allow normal webhook latency before reporting a delayed ledger.
          if (_statusChecks >= 2) _report(PaymentIssue.reconcile);
        }
        if (!mounted || !_sameSession) return;
      }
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
        await launch.request?.complete();
        _finish();
        return;
      }
      if (reading.phase == PaymentPhase.canceled) {
        _report(PaymentIssue.canceled);
        await launch.request?.complete();
        if (!mounted || !_sameSession) return;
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
      if (_phase == PaymentPhase.pending) {
        if (!_awaitingOrder) _report(PaymentIssue.pending);
        _scheduleStatusCheck();
      }
    } catch (_) {
      _report(_awaitingOrder ? PaymentIssue.reconcile : failure);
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
    final delay = switch (_statusChecks++) {
      < 2 => 5,
      < 5 => 10,
      _ => 30,
    };
    _statusTimer = Timer(Duration(seconds: delay), () => unawaited(_verify()));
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
    if (!_setup) {
      UsageAnalytics.paymentSuccess(
        _launch?.orderId ?? '',
        channel: _approval == null ? 'stripe' : 'other',
      );
    }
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
    final checkLater = _unresolved && Get.isRegistered<ShellController>();
    return PopScope(
      canPop: !busy && !checkLater,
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
              if (_launch != null &&
                  !_setup &&
                  _approval == null &&
                  !_awaitingOrder)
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
                              (_setup
                                      ? 'cards.pending'
                                      : _awaitingOrder && _approval == null
                                      ? 'pay.bookingSyncing'
                                      : 'pay.pending')
                                  .tr,
                    textAlign: TextAlign.center,
                    style: AppText.body.copyWith(
                      color: _error == null ? AppColors.ink : AppColors.danger,
                    ),
                  ),
                ),
              if (_launch != null) ...[
                const SizedBox(height: 8),
                if (!_awaitingOrder && (_approval == null || !_externalOpened))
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
                if (checkLater)
                  TextButton(
                    onPressed: busy ? null : _openBookings,
                    child: Text('pay.checkLater'.tr),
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
