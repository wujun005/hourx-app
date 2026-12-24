import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/booking/booking_store.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/commerce/payment_receipt.dart';
import 'package:hourx_app/features/notifications/push_navigation.dart';
import 'package:hourx_app/features/orders/order_extras_cta.dart';
import 'package:hourx_app/features/orders/order_repository.dart';
import 'package:hourx_app/features/orders/orders_page.dart';
import 'package:hourx_app/features/shell/shell_controller.dart';

class ConfirmedPage extends StatefulWidget {
  const ConfirmedPage({super.key});

  @override
  State<ConfirmedPage> createState() => _ConfirmedPageState();
}

class _ConfirmedPageState extends State<ConfirmedPage> {
  late final _auth = Get.isRegistered<AuthController>()
      ? Get.find<AuthController>()
      : null;
  late final _args = Get.arguments;
  late final _localId = _args is String ? _args : '';
  late final _draft = Get.isRegistered<BookingStore>() && _localId.isNotEmpty
      ? Get.find<BookingStore>()
            .read()
            .where((item) => item.id == _localId)
            .firstOrNull
      : null;
  late final _payment = _args is PaymentConfirmation
      ? _args
      : PaymentConfirmation(
          orderIds: _draft == null && _localId.isNotEmpty ? [_localId] : [],
          accountIdentity: _auth?.sessionIdentity,
        );

  @override
  Widget build(BuildContext context) {
    final auth = _auth;
    if (_draft != null) return _content();
    if (auth == null || (_args is! PaymentConfirmation && _localId.isEmpty)) {
      return const MissingScaffold();
    }
    final expected = _payment.accountIdentity;
    return Obx(() {
      final current = auth.sessionIdentity;
      if (current == null || current != expected) {
        return const MissingScaffold();
      }
      return _content();
    });
  }

  Widget _content() {
    final draft = _draft;
    final orderIds = _payment.orderIds.toSet();
    final verified = _args is PaymentConfirmation;
    return PaymentReceipt(
      title: draft != null
          ? 'flow.bookedTitle'.tr
          : verified
          ? null
          : 'bookings.detail'.tr,
      amountPaid: verified ? _payment.amountPaid : null,
      message: draft != null
          ? 'flow.bookedBody'.tr
          : orderIds.isEmpty
          ? 'pay.confirmedBody'.tr
          : null,
      children: [
        if (draft != null)
          ReceiptSummaryCard(
            title: draft.title,
            reference: '#${draft.id}',
            when: '${_when(draft)} · ${draft.slot}',
            address: draft.address,
            children: [
              Text('flow.savedHere'.tr, style: AppText.label),
              const SizedBox(height: 10),
              HourxButton(
                label: 'flow.viewBooking'.tr,
                onPressed: () =>
                    Get.offNamed(AppRoutes.bookingDetail, arguments: draft.id),
              ),
            ],
          )
        else ...[
          if (orderIds.length > 1) ...[
            Text('orders.listTitle'.tr, style: AppText.label),
            const SizedBox(height: 10),
          ],
          for (final id in orderIds)
            Padding(
              key: ValueKey(id),
              padding: const EdgeInsets.only(bottom: 10),
              child: _ConfirmedOrderCard(
                id: id,
                payment: _payment,
                single: orderIds.length == 1,
                onViewBookings: _viewBookings,
              ),
            ),
          if (orderIds.isEmpty) ...[
            const SizedBox(height: 20),
            HourxButton(
              label: 'pay.viewMyBookings'.tr,
              onPressed: _viewBookings,
            ),
          ],
        ],
        const SizedBox(height: 10),
        OutlinedButton(
          onPressed: () => _goToTab(0),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(44, 48),
            padding: const EdgeInsets.all(10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(13),
            ),
          ),
          child: Text('pay.backToHome'.tr, textAlign: TextAlign.center),
        ),
      ],
    );
  }

  void _viewBookings() {
    _goToTab(2);
    unawaited(refreshOrders(syncAddress: false));
  }

  void _goToTab(int index) {
    Get.until(
      (route) => route.settings.name == AppRoutes.shell || route.isFirst,
    );
    if (Get.isRegistered<ShellController>()) {
      Get.find<ShellController>().go(index);
    }
  }
}

class _ConfirmedOrderCard extends StatefulWidget {
  const _ConfirmedOrderCard({
    required this.id,
    required this.payment,
    required this.single,
    required this.onViewBookings,
  });

  final String id;
  final PaymentConfirmation payment;
  final bool single;
  final VoidCallback onViewBookings;

  @override
  State<_ConfirmedOrderCard> createState() => _ConfirmedOrderCardState();
}

class _ConfirmedOrderCardState extends State<_ConfirmedOrderCard> {
  RemoteOrder? _order;
  num? _orderAmount;
  var _loading = false;
  var _failed = false;
  String? _scheduledVisit;
  VoidCallback? _unregisterReceipt;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _unregisterReceipt?.call();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading || !Get.isRegistered<AuthController>()) return;
    final auth = Get.find<AuthController>();
    if (!auth.isLoggedIn ||
        auth.sessionIdentity != widget.payment.accountIdentity) {
      return;
    }
    final revision = auth.revision;
    bool sameSession() =>
        revision == auth.revision &&
        auth.sessionIdentity == widget.payment.accountIdentity;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final raw = await Get.find<OrderRepository>().detailById(widget.id);
      if (!mounted || !sameSession()) return;
      final reference = raw['orderNo']?.toString().trim() ?? '';
      final order = RemoteOrder.listFrom([raw]).firstOrNull;
      if (order == null || order.orderId != widget.id || reference.isEmpty) {
        throw StateError('Order unavailable');
      }
      // RemoteOrder.amount can fall back to the catalogue salePrice, which
      // is not proof of the amount paid for an individual cart item.
      final amount = num.tryParse('${raw['orderAmount']}');
      final schedule = raw['serviceDateTime']?.toString().trim() ?? '';
      final displayDate = raw['serviceTimeDisplay']?.toString().trim() ?? '';
      _unregisterReceipt?.call();
      _unregisterReceipt = registerBookingReceipt(
        context,
        order,
        onUpdate: _load,
      );
      setState(() {
        _order = order;
        _orderAmount = amount != null && amount.isFinite && amount >= 0
            ? amount
            : null;
        _scheduledVisit = schedule.isNotEmpty
            ? schedule
            : widget.payment.visitWhen ??
                  (displayDate.isEmpty ? null : displayDate);
      });
    } catch (_) {
      if (mounted && sameSession()) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final order = _order;
    final payment = widget.payment;
    final synced =
        order != null &&
        const {1, 2, 3, 4, 5, 6}.contains(order.statusCode) &&
        order.paymentStatus != 0 &&
        (order.statusCode! > 2 ||
            order.paymentStatus == null ||
            order.paymentStatus == 1);
    final total = payment.amountPaid;
    final useTotal = total == 0 || (widget.single && total != null);
    final hasPayment = total != null || order?.paymentStatus == 1;
    final amount = useTotal
        ? total
        : hasPayment
        ? _orderAmount
        : null;
    final status = order?.statusMessageKey;
    final message = status == 'receipt.statusPaid' && (amount ?? 0) <= 0
        ? 'orders.arrangingService'
        : status;
    return ReceiptSummaryCard(
      title: order?.title ?? payment.title ?? 'bookings.detail'.tr,
      reference: order == null ? widget.id : order.id,
      when: _scheduledVisit ?? payment.visitWhen,
      address: order?.address.isNotEmpty == true
          ? order!.address
          : payment.address,
      amount: !useTotal && synced && amount != null && amount > 0
          ? 'AED ${amount.toStringAsFixed(2)}'
          : null,
      children: [
        if (_loading)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: LinearProgressIndicator(),
          ),
        if (!_loading && _failed) ...[
          const SizedBox(height: 8),
          Text('receipt.loadFailed'.tr, style: AppText.body),
          TextButton(onPressed: _load, child: Text('common.retry'.tr)),
        ] else if (!_loading && !synced) ...[
          const SizedBox(height: 8),
          Text('pay.bookingSyncing'.tr, style: AppText.body),
          TextButton(onPressed: _load, child: Text('common.retry'.tr)),
        ],
        if (!synced && widget.single && !_loading)
          HourxButton(
            label: 'pay.viewMyBookings'.tr,
            onPressed: widget.onViewBookings,
          ),
        if (synced) ...[
          if (amount == 0 && !useTotal) ...[
            const SizedBox(height: 8),
            Text('pay.noPaymentRequired'.tr, style: AppText.label),
          ],
          if (message != null) ...[
            const SizedBox(height: 8),
            Text(message.tr, style: AppText.body),
          ],
          const SizedBox(height: 10),
          HourxButton(
            label: 'flow.viewBooking'.tr,
            onPressed: () => widget.single
                ? Get.offNamed(AppRoutes.bookingDetail, arguments: order)
                : Get.toNamed(AppRoutes.bookingDetail, arguments: order),
          ),
          if (widget.single && order.canAddExtras) ...[
            const SizedBox(height: 10),
            OrderExtrasCta(
              order: order,
              onChanged: () async {
                await _load();
                await refreshOrders(syncAddress: false);
              },
            ),
          ],
        ],
      ],
    );
  }
}

String _when(BookingDraft draft) {
  final day = draft.day;
  return '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
}
