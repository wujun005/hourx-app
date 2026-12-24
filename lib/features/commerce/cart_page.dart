import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/app/theme/hourx_icons.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/ui/app_feedback.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/booking/booking_availability.dart';
import 'package:hourx_app/features/booking/booking_policy_panel.dart';
import 'package:hourx_app/features/booking/confirmation_rules.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart' show catalogText;
import 'package:hourx_app/features/commerce/cart_repository.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/commerce/voucher_code.dart';
import 'package:hourx_app/features/commerce/zero_price.dart';
import 'package:hourx_app/features/home/home_page.dart';
import 'package:hourx_app/features/shell/shell_controller.dart';
import 'package:hourx_app/features/orders/orders_page.dart';
import 'package:hourx_app/features/orders/order_repository.dart';

class CartPage extends StatefulWidget {
  const CartPage({super.key});

  @override
  State<CartPage> createState() => _CartPageState();
}

class _CartPageState extends State<CartPage> {
  var _checkoutBusy = false;
  String? _editingId;

  @override
  Widget build(BuildContext context) {
    final cart = Get.find<CartRepository>();
    final auth = Get.find<AuthController>();
    return ColoredBox(
      color: AppColors.canvas,
      child: SafeArea(
        bottom: false,
        child: Obx(() {
          auth.session.value;
          final lines = cart.items.toList(growable: false);
          final chosen = cart.selected.toSet();
          final selectedLines = [
            for (final item in lines)
              if (chosen.contains(item.id)) item,
          ];
          final allSelected =
              lines.isNotEmpty && selectedLines.length == lines.length;
          void toggleAll() {
            if (allSelected) {
              cart.selected.clear();
            } else {
              cart.selected
                ..clear()
                ..addAll(lines.map((item) => item.id));
            }
            cart.selected.refresh();
          }

          return Column(
            children: [
              Container(
                constraints: const BoxConstraints(minHeight: 56),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _CartHeaderButton(
                      icon: HourxIcons.back,
                      label: MaterialLocalizations.of(context)
                          .backButtonTooltip,
                      onTap: () => Get.find<ShellController>().go(0),
                    ),
                    Expanded(
                      child: Text(
                        'cart.title'.tr,
                        textAlign: TextAlign.center,
                        style: AppText.title.copyWith(fontSize: 18),
                      ),
                    ),
                    _CartHeaderButton(
                      icon: HourxIcons.services,
                      label: 'cart.addMore'.tr,
                      onTap: _browseServices,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (auth.isLoggedIn && cart.error.value != null)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            cart.error.value!,
                            style: AppText.body.copyWith(
                              color: AppColors.danger,
                            ),
                          ),
                          TextButton(
                            onPressed: cart.load,
                            child: Text('common.retry'.tr),
                          ),
                        ],
                      ),
                    if (!auth.isLoggedIn)
                      Column(
                        children: [
                          _EmptyCart(onBrowse: _browseServices),
                          const SizedBox(height: 12),
                          TextButton(
                            onPressed: ensureLogin,
                            child: Text('cart.signIn'.tr),
                          ),
                        ],
                      )
                    else if (cart.loading.value && lines.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 48),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (lines.isEmpty && cart.error.value == null)
                      _EmptyCart(onBrowse: _browseServices)
                    else if (lines.isNotEmpty) ...[
                      _CartHero(count: lines.length),
                      const SizedBox(height: 16),
                      _StoreRow(
                        allSelected: allSelected,
                        partial: selectedLines.isNotEmpty && !allSelected,
                        onToggle: toggleAll,
                      ),
                      const SizedBox(height: 12),
                      for (final item in lines)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _CartItem(
                            item: item,
                            selected: chosen.contains(item.id),
                            onToggle: () {
                              if (chosen.contains(item.id)) {
                                cart.selected.remove(item.id);
                              } else {
                                cart.selected.add(item.id);
                              }
                              cart.selected.refresh();
                            },
                            onEdit:
                                _checkoutBusy ||
                                    _editingId != null ||
                                    (item.isPackage
                                        ? item.packageId == null
                                        : item.spuId.isEmpty ||
                                              item.canContinuePayment)
                                ? null
                                : () => _edit(item, cart),
                            onSchedule:
                                item.needsPackageSchedule &&
                                    !_checkoutBusy &&
                                    !cart.checkingOut.value &&
                                    _editingId == null
                                ? () => _scheduleFromItem(item)
                                : null,
                            onContinuePayment:
                                item.canContinuePayment &&
                                    !_checkoutBusy &&
                                    !cart.checkingOut.value &&
                                    _editingId == null
                                ? () => _checkout(cart, pending: item)
                                : null,
                            onRemove:
                                cart.removing.contains(item.id) || _checkoutBusy
                                ? null
                                : () => _confirmRemoval(cart, item),
                          ),
                        ),
                      OutlinedButton.icon(
                        onPressed: _browseServices,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(double.infinity, 48),
                          side: const BorderSide(color: Color(0xFF8AB7E7)),
                          backgroundColor: const Color(0xFFEEF6FF),
                        ),
                        icon: const Icon(Icons.add, size: 18),
                        label: Text(
                          'cart.addMore'.tr,
                          style: AppText.label,
                          textAlign: TextAlign.center,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.info_outline,
                            size: 15,
                            color: AppColors.mist,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'cart.scheduleNote'.tr,
                              style: AppText.body.copyWith(fontSize: 11),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (auth.isLoggedIn && lines.isNotEmpty)
                _Settlement(
                  lines: selectedLines,
                  enabled:
                      selectedLines.isNotEmpty &&
                      !_checkoutBusy &&
                      _editingId == null &&
                      !cart.checkingOut.value,
                  allSelected: allSelected,
                  partial: selectedLines.isNotEmpty && !allSelected,
                  onToggle: toggleAll,
                  onCheckout: () => _checkout(cart),
                ),
            ],
          );
        }),
      ),
    );
  }

  void _browseServices() {
    final shell = Get.find<ShellController>();
    if (Get.isRegistered<HomeController>()) {
      Get.find<HomeController>().scrollToServices();
    } else {
      shell.openServices();
    }
  }

  Future<void> _confirmRemoval(CartRepository cart, CartLine item) async {
    final auth = Get.find<AuthController>();
    final session = auth.session.value;
    final revision = auth.revision;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Text('cart.removeTitle'.tr),
        content: Text('cart.removeMessage'.tr),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text('account.cancel'.tr),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text('cart.remove'.tr),
          ),
        ],
      ),
    );
    if (!mounted ||
        confirmed != true ||
        revision != auth.revision ||
        !identical(session, auth.session.value)) {
      return;
    }
    try {
      await cart.remove(item.id);
    } on ApiException catch (error) {
      if (mounted) showToast(error.message);
    }
  }

  Future<void> _edit(CartLine item, CartRepository cart) async {
    if (_editingId != null || _checkoutBusy) return;
    if (item.isPackage) {
      await _scheduleFromItem(item);
      return;
    }
    setState(() => _editingId = item.id);
    try {
      await _openServiceEdit(item, cart);
    } on ApiException catch (error) {
      if (mounted) showToast(error.message);
    } finally {
      if (mounted) setState(() => _editingId = null);
    }
  }

  Future<void> _openServiceEdit(CartLine item, CartRepository cart) async {
    final auth = Get.find<AuthController>();
    final session = auth.session.value;
    final revision = auth.revision;
    final detail = await cart.detail(item.id);
    if (!mounted ||
        revision != auth.revision ||
        !identical(session, auth.session.value)) {
      return;
    }
    final draft = detail == null ? null : cartEditDraft(detail);
    if (draft == null) throw ApiException('cart.changed'.tr);
    await Get.toNamed(AppRoutes.confirm, arguments: draft);
  }

  Future<void> _checkout(CartRepository cart, {CartLine? pending}) async {
    if (_checkoutBusy || _editingId != null || cart.checkingOut.value) return;
    final auth = Get.find<AuthController>();
    final session = auth.session.value;
    final revision = auth.revision;
    final orderId = pending?.pendingOrderId;
    final ids = pending == null ? cart.selected.toList() : [pending.id];
    bool current() =>
        mounted &&
        revision == auth.revision &&
        identical(session, auth.session.value);
    setState(() => _checkoutBusy = true);
    try {
      final reviewed = <CartLine>[];
      for (final id in ids) {
        final item = cart.items.firstWhereOrNull((item) => item.id == id);
        if (item == null) throw ApiException('cart.changed'.tr);
        reviewed.add(item);
      }
      if (reviewed.isEmpty) return;
      if (pending != null && reviewed.single.pendingOrderId != orderId) {
        throw ApiException('cart.changed'.tr);
      }
      final incompleteService = reviewed.firstWhereOrNull(
        (item) => item.needsServiceSchedule,
      );
      if (incompleteService != null) {
        if (incompleteService.pendingOrderId != null && reviewed.length > 1) {
          throw ApiException('cart.pendingServiceSchedule'.tr);
        }
        await _openServiceEdit(incompleteService, cart);
        return;
      }
      final pendingPackage = reviewed.firstWhereOrNull(
        (item) => item.needsPackageSchedule && item.pendingOrderId != null,
      );
      if (pendingPackage != null) {
        if (reviewed.length > 1) {
          throw ApiException('cart.pendingPackageSchedule'.tr);
        }
        await _openPackageSchedule(pendingPackage);
        return;
      }
      for (var index = 0; index < reviewed.length; index++) {
        final item = reviewed[index];
        if (!item.needsPackageSchedule) continue;
        final replacementId = await _openPackageSchedule(item);
        if (replacementId == null || !current()) return;
        final replacement = cart.items.firstWhereOrNull(
          (row) => row.id == replacementId,
        );
        if (replacement == null ||
            !replacement.isPackage ||
            replacement.packageId != item.packageId ||
            replacement.needsPackageSchedule ||
            !packageCartSelectionsMatch(
              replacement.packageSelections,
              item.packageSelections,
            )) {
          throw ApiException('cart.changed'.tr);
        }
        ids[index] = replacementId;
        reviewed[index] = replacement;
      }
      if (!mounted || !current()) return;
      final voucherItem = pending == null ? reviewed.singleOrNull : null;
      final canApplyVoucher = voucherItem?.voucherRequest != null;
      final checkout = await showModalBottomSheet<({VoucherQuote? voucher})>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (context) => _CheckoutSheet(
          items: reviewed,
          verifyVoucher: canApplyVoucher
              ? (code) => cart.verifyCartVoucher(voucherItem!, code)
              : null,
        ),
      );
      if (checkout == null || !current()) return;
      await cart.load();
      if (!current()) return;
      if (cart.error.value case final error?) throw ApiException(error);
      if (!_cartStillMatches(reviewed, cart.items)) {
        throw ApiException('cart.changed'.tr);
      }
      final unavailable = await _unavailableCartVisit(reviewed);
      if (!current()) return;
      if (!_cartStillMatches(reviewed, cart.items)) {
        throw ApiException('cart.changed'.tr);
      }
      if (unavailable != null) {
        showToast('cart.visitUnavailable'.tr);
        if (unavailable.isPackage) {
          await _openPackageSchedule(unavailable);
        } else {
          await _openServiceEdit(unavailable, cart);
        }
        return;
      }
      final voucher = checkout.voucher;
      // Use the order ID to resume payment even if the cart binding changes.
      // The payment endpoint cannot replace an expired order with a new one.
      final launch = orderId == null
          ? await cart.checkout(ids, couponCode: voucher?.code)
          : await Get.find<OrderRepository>().startPay(
              orderId,
              zeroPrice: reviewed.single.isFree,
            );
      if (!mounted ||
          revision != auth.revision ||
          !identical(session, auth.session.value)) {
        return;
      }
      final chargedTotal = launch.amount;
      final reviewedTotal =
          voucher?.total ??
          reviewed.fold<num>(0, (total, item) => total + item.amount);
      if (chargedTotal == null && (voucher != null || _allFree(reviewed))) {
        unawaited(cart.load());
        showToast('summary.quoteFailed'.tr);
        return;
      }
      if (!launch.paid &&
          chargedTotal != null &&
          (chargedTotal - reviewedTotal).abs() >= .005) {
        unawaited(cart.load());
        final accepted = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            scrollable: true,
            title: Text('summary.totalInclTax'.tr),
            content: Text(
              '${formatAed(chargedTotal)}\n\n${'summary.priceUpdated'.tr}',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text('account.cancel'.tr),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text('confirm.pay'.tr, textAlign: TextAlign.center),
              ),
            ],
          ),
        );
        if (accepted != true ||
            !mounted ||
            revision != auth.revision ||
            !identical(session, auth.session.value)) {
          return;
        }
      }
      // The server already confirmed a free order. It has no Stripe intent.
      final paid =
          launch.paid ||
          await Get.toNamed(AppRoutes.pay, arguments: launch) == true;
      if (!mounted ||
          revision != auth.revision ||
          !identical(session, auth.session.value)) {
        return;
      }
      if (paid) {
        Get.toNamed(
          AppRoutes.confirmed,
          arguments: PaymentConfirmation(
            orderIds: orderId == null ? launch.orderIds : [orderId],
            accountIdentity: auth.sessionIdentity,
            amountPaid: launch.amount,
            title: pending?.title,
            visitWhen: pending?.when,
            address: pending?.address,
          ),
        );
        unawaited(cart.load());
        unawaited(refreshOrders(syncAddress: false));
      } else {
        await Future.wait([cart.load(), refreshOrders()]);
      }
    } on ApiException catch (error) {
      if (mounted && revision == auth.revision) showToast(error.message);
    } finally {
      if (mounted) setState(() => _checkoutBusy = false);
    }
  }

  Future<void> _scheduleFromItem(CartLine item) async {
    if (_editingId != null || _checkoutBusy) return;
    setState(() => _editingId = item.id);
    try {
      await _openPackageSchedule(item);
    } on ApiException catch (error) {
      if (mounted) showToast(error.message);
    } finally {
      if (mounted) setState(() => _editingId = null);
    }
  }

  Future<CartLine?> _unavailableCartVisit(List<CartLine> rows) async {
    final api = Get.find<ApiClient>();
    final checks =
        <({bool package, String id, String day}), Future<List<BookingSlot>>>{};
    final unbound = rows.where((item) => item.pendingOrderId == null).toList();
    try {
      final open = await Future.wait([
        for (final item in unbound)
          () async {
            final day = formatDubaiDay(item.serviceDay);
            final id = item.isPackage ? item.packageId : item.spuId;
            if (day == null || id == null) return false;
            final slots = await checks.putIfAbsent(
              (package: item.isPackage, id: id, day: day),
              () => loadBookingAvailability(
                api,
                packageId: item.isPackage ? id : null,
                spuIds: item.isPackage ? const [] : [id],
                serviceDate: day,
              ),
            );
            return !item.needsServiceSchedule &&
                !item.needsPackageSchedule &&
                slots.any((slot) => slot.timeRange == item.timeRange);
          }(),
      ]);
      final index = open.indexOf(false);
      return index < 0 ? null : unbound[index];
    } on FormatException {
      throw ApiException('confirm.availabilityFailed'.tr);
    }
  }

  Future<String?> _openPackageSchedule(CartLine item) async {
    final packageId = item.packageId;
    if (packageId == null || (int.tryParse(packageId) ?? 0) <= 0) {
      throw ApiException('pkg.unavailable'.tr);
    }
    final orderId = item.pendingOrderId;
    final dubai = item.serviceDay?.toUtc().add(const Duration(hours: 4));
    final day = dubai == null
        ? null
        : DateTime(dubai.year, dubai.month, dubai.day);
    final hasFutureDate = day != null && !day.isBefore(dubaiToday());
    final draft = CheckoutDraft(
      mode: orderId == null ? 'cartPackageSchedule' : 'pay',
      orderId: orderId,
      cartItemId: item.id,
      title: item.title,
      spuId: item.spuId,
      skuDetail: {
        'packageMode': true,
        'packageId': packageId,
        'packageSelections': item.packageSelections,
      },
      subtotal: item.subtotal,
      tax: item.tax,
      total: item.hasConfirmedTotal ? item.amount : null,
      originalSubtotal: item.originalSubtotal,
      originalTotal: item.originalTotal,
      imageUrl: item.imageUrl,
      addressId: item.addressId,
      remark: item.remark,
      serviceDay: hasFutureDate ? day : null,
      timeRange: hasFutureDate ? item.timeRange : null,
    );
    final result = await Get.toNamed(AppRoutes.confirm, arguments: draft);
    return result is String ? result : null;
  }
}

bool _allFree(List<CartLine> lines) =>
    lines.isNotEmpty && lines.every((line) => line.isFree);

bool _cartStillMatches(List<CartLine> reviewed, List<CartLine> items) {
  final latest = {for (final item in items) item.id: item};
  return reviewed.every((item) {
    final current = latest[item.id];
    return current != null &&
        _sameCheckoutLine(item, current) &&
        (current.pendingOrderId == null || current.canContinuePayment);
  });
}

bool _sameCheckoutLine(CartLine reviewed, CartLine current) =>
    current.pendingOrderId == reviewed.pendingOrderId &&
    current.isPackage == reviewed.isPackage &&
    current.packageId == reviewed.packageId &&
    current.spuId == reviewed.spuId &&
    current.amount == reviewed.amount &&
    current.hasConfirmedTotal == reviewed.hasConfirmedTotal &&
    current.subtotal == reviewed.subtotal &&
    current.tax == reviewed.tax &&
    current.serviceDay == reviewed.serviceDay &&
    current.timeRange == reviewed.timeRange &&
    current.addressId == reviewed.addressId &&
    current.address == reviewed.address &&
    current.remark == reviewed.remark &&
    packageCartSelectionsMatch(
      current.packageSelections,
      reviewed.packageSelections,
    ) &&
    jsonEncode(current.skuDetail) == jsonEncode(reviewed.skuDetail);

class _CartHeaderButton extends StatelessWidget {
  const _CartHeaderButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onTap,
    tooltip: label,
    style: IconButton.styleFrom(
      backgroundColor: const Color(0xFFF2F6FB),
      foregroundColor: AppColors.ink,
      minimumSize: const Size(44, 44),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    icon: Icon(icon, size: 20),
  );
}

class _CartHero extends StatelessWidget {
  const _CartHero({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 104),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.centerRight,
          colors: [Color(0xFF143754), Color(0xFF05152B)],
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [
          BoxShadow(
            color: Color(0x2405152B),
            blurRadius: 24,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'cart.all'.tr,
                  style: AppText.label.copyWith(
                    fontSize: 18,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  'cart.subtitle'.tr,
                  style: AppText.body.copyWith(
                    fontSize: 12,
                    color: Colors.white70,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Container(
            constraints: const BoxConstraints(minWidth: 46, minHeight: 46),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0x1FFFFFFF),
              border: Border.all(color: const Color(0x29FFFFFF)),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Text(
              '$count',
              style: AppText.label.copyWith(fontSize: 21, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

class _StoreRow extends StatelessWidget {
  const _StoreRow({
    required this.allSelected,
    required this.partial,
    required this.onToggle,
  });

  final bool allSelected;
  final bool partial;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _Check(active: allSelected, partial: partial, onTap: onToggle),
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.ink,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Text(
            'H',
            style: AppText.label.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('cart.store'.tr, style: AppText.label),
              Text(
                'cart.storeDesc'.tr,
                style: AppText.body.copyWith(fontSize: 11),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CartItem extends StatelessWidget {
  const _CartItem({
    required this.item,
    required this.selected,
    required this.onToggle,
    required this.onRemove,
    this.onEdit,
    this.onSchedule,
    this.onContinuePayment,
  });

  final CartLine item;
  final bool selected;
  final VoidCallback onToggle;
  final VoidCallback? onRemove;
  final VoidCallback? onEdit;
  final VoidCallback? onSchedule;
  final VoidCallback? onContinuePayment;

  @override
  Widget build(BuildContext context) {
    final categoryNames =
        item.record['categoryNameI18n'] ?? item.record['categoryI18n'];
    final category = item.isPackage
        ? 'cart.packageLabel'.tr
        : catalogText(
            categoryNames is Map
                ? categoryNames.map(
                    (key, value) => MapEntry('$key', '${value ?? ''}'),
                  )
                : const {},
            'cart.store',
          );
    final schedule = item.needsPackageSchedule
        ? 'cart.packageSchedule'.tr
        : item.when.isEmpty
        ? 'cart.scheduleNote'.tr
        : item.when;
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: selected ? const Color(0xFFBBD3EB) : Colors.transparent,
        ),
      ),
      elevation: 1,
      shadowColor: const Color(0x14243449),
      child: InkWell(
        onTap: onEdit,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(0, 12, 12, 8),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final imageWidth = constraints.maxWidth < 320 ? 64.0 : 82.0;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Tooltip(
                        message: 'cart.selectItem'.tr.replaceAll(
                          '{name}',
                          item.title,
                        ),
                        child: _Check(
                          active: selected,
                          partial: false,
                          onTap: onToggle,
                        ),
                      ),
                      _CartThumb(
                        item: item,
                        width: imageWidth,
                        height: imageWidth + 10,
                        radius: 14,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    category.toUpperCase(),
                                    style: AppText.label.copyWith(
                                      fontSize: 10,
                                      letterSpacing: 0.6,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'cart.remove'.tr,
                                  onPressed: onRemove,
                                  style: IconButton.styleFrom(
                                    backgroundColor: const Color(0xFFF4F7FA),
                                    foregroundColor: const Color(0xFF738197),
                                    minimumSize: const Size(42, 42),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(9),
                                    ),
                                  ),
                                  icon: const Icon(HourxIcons.remove, size: 17),
                                ),
                              ],
                            ),
                            Text(
                              item.title,
                              style: AppText.label.copyWith(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (item.options.isNotEmpty)
                              Container(
                                margin: const EdgeInsets.only(top: 7),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF2F6FB),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  item.options.join(' / '),
                                  style: AppText.body.copyWith(fontSize: 11),
                                ),
                              ),
                            const SizedBox(height: 6),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Padding(
                                  padding: EdgeInsets.only(top: 2),
                                  child: Icon(
                                    Icons.schedule_rounded,
                                    size: 13,
                                    color: AppColors.ink,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    schedule,
                                    style: AppText.body.copyWith(fontSize: 11),
                                  ),
                                ),
                              ],
                            ),
                            if (item.address.isNotEmpty)
                              Padding(
                                padding: const EdgeInsetsDirectional.only(
                                  start: 18,
                                  top: 3,
                                ),
                                child: Text(
                                  item.address,
                                  style: AppText.body.copyWith(fontSize: 11),
                                ),
                              ),
                            if (item.addOns.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Wrap(
                                  spacing: 4,
                                  runSpacing: 4,
                                  children: [
                                    for (final extra in item.addOns)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFEDF7FF),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                        child: Text(
                                          extra,
                                          style: AppText.label.copyWith(
                                            fontSize: 10,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            if (item.pendingOrderId != null && !item.isFree)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  'cart.paymentPending'.tr,
                                  style: AppText.label.copyWith(
                                    color: AppColors.sandInk,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 12),
                    child: Column(
                      children: [
                        const Divider(),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Flexible(
                              flex: 2,
                              child: Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: _CartPrice(item),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 3,
                              child: Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: TextButton.icon(
                                  onPressed: item.needsPackageSchedule
                                      ? onSchedule
                                      : item.canContinuePayment
                                      ? onContinuePayment
                                      : onEdit,
                                  icon: const Icon(HourxIcons.next, size: 12),
                                  iconAlignment: IconAlignment.end,
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 3,
                                    ),
                                    minimumSize: const Size(44, 44),
                                    foregroundColor: const Color(0xFF526176),
                                    textStyle: AppText.label.copyWith(
                                      fontSize: 11,
                                    ),
                                  ),
                                  label: Text(
                                    item.needsPackageSchedule
                                        ? 'cart.chooseFirstVisit'.tr
                                        : item.canContinuePayment
                                        ? item.isFree
                                              ? 'confirm.title'.tr
                                              : 'cart.continuePayment'.tr
                                        : item.isPackage
                                        ? 'cart.changeFirstVisit'.tr
                                        : item.needsServiceSchedule
                                        ? 'cart.chooseServiceVisit'.tr
                                        : 'cart.edit'.tr,
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _CartThumb extends StatelessWidget {
  const _CartThumb({
    required this.item,
    required this.width,
    required this.height,
    this.radius = 10,
  });

  final CartLine item;
  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final image = item.imageUrl;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: width,
        height: height,
        child: image == null || image.isEmpty
            ? const _ServiceImagePlaceholder()
            : Image.network(
                image,
                fit: BoxFit.cover,
                cacheWidth: (width * MediaQuery.devicePixelRatioOf(context))
                    .round(),
                errorBuilder: (_, _, _) => const _ServiceImagePlaceholder(),
              ),
      ),
    );
  }
}

class _ServiceImagePlaceholder extends StatelessWidget {
  const _ServiceImagePlaceholder();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: AppColors.canvas,
      child: Center(
        child: Icon(
          Icons.cleaning_services_outlined,
          color: AppColors.mist,
          size: 26,
        ),
      ),
    );
  }
}

class _PriceSummary extends StatelessWidget {
  const _PriceSummary({
    required this.lines,
    this.voucher,
    this.promo,
    this.compact = false,
  });

  final List<CartLine> lines;
  final VoucherQuote? voucher;
  final Widget? promo;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final hasSubtotal = lines.every((line) => line.subtotal != null);
    final hasTax = lines.every((line) => line.tax != null);
    final confirmed = lines.every((line) => line.hasConfirmedTotal);
    num sum(num Function(CartLine line) value) =>
        lines.fold<num>(0, (result, line) => result + value(line));

    final selectedCount = Text(
      'cart.selectedCount'.tr.replaceAll('{count}', '${lines.length}'),
      textAlign: TextAlign.end,
      style: AppText.body.copyWith(fontSize: 10),
    );
    if (_allFree(lines) && voucher == null) {
      // A partial or pre-tax sum would understate the crossed-out total.
      final original = lines.every((line) => line.originalTotal != null)
          ? sum((line) => line.originalTotal!)
          : null;
      if (!compact) {
        return ZeroPriceTotal(
          label: 'summary.totalInclTax'.tr,
          original: original,
        );
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          selectedCount,
          const SizedBox(height: 2),
          ZeroPriceLabel(
            original: original,
            style: AppText.price.copyWith(fontSize: 16),
          ),
        ],
      );
    }
    final unknown = lines.any(
      (line) => !line.hasConfirmedTotal && line.amount == 0,
    );

    Widget row(String label, num? value, {bool total = false}) {
      final size = total ? (compact ? 13.0 : 16.0) : (compact ? 10.0 : 12.0);
      final style = AppText.label.copyWith(
        color: total ? AppColors.ink : const Color(0xFF607086),
        fontSize: size,
        fontWeight: total ? FontWeight.w800 : FontWeight.w500,
      );
      return Padding(
        padding: EdgeInsets.symmetric(vertical: compact ? 1 : 4),
        child: HourxAmountRow(
          label: label,
          amount: value == null ? '—' : _cartAed(value),
          labelStyle: style,
          amountStyle: style.copyWith(fontWeight: FontWeight.w700),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (compact) selectedCount,
        if (voucher != null || hasSubtotal)
          row(
            'confirm.subtotal'.tr,
            voucher?.subtotal ?? sum((line) => line.subtotal!),
          ),
        ?promo,
        if (voucher != null || hasTax)
          row('checkout.vat'.tr, voucher?.tax ?? sum((line) => line.tax!)),
        if (!compact) const Divider(height: 14, color: Color(0xFFE9EEF3)),
        row(
          confirmed || voucher != null
              ? 'flow.total'.tr
              : 'cart.estimatedTotal'.tr,
          voucher?.total ?? (unknown ? null : sum((line) => line.amount)),
          total: true,
        ),
        if (!compact &&
            voucher == null &&
            lines.isNotEmpty &&
            (!confirmed || !hasTax))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'cart.taxPending'.tr,
              style: AppText.body.copyWith(fontSize: 11),
            ),
          ),
      ],
    );
  }
}

String _cartAed(num amount) => 'AED ${amount.toStringAsFixed(2)}';

class _CartPrice extends StatelessWidget {
  const _CartPrice(this.item, {this.compact = false});

  final CartLine item;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (item.isFree) {
      return ZeroPriceLabel(
        original: item.originalSubtotal,
        style: AppText.price.copyWith(fontSize: compact ? 14 : 16),
      );
    }
    final current = item.subtotal ?? item.amount;
    final original = item.subtotal != null
        ? item.originalSubtotal
        : item.originalTotal;
    final style = compact
        ? AppText.label.copyWith(fontSize: 11)
        : AppText.price.copyWith(fontSize: 15);
    if (current == 0 && !item.hasConfirmedTotal) return Text('—', style: style);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        crossAxisAlignment: compact
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          Text(
            _cartAed(current),
            textDirection: TextDirection.ltr,
            style: style,
          ),
          if (original != null && original > current + 0.009)
            Text(
              _cartAed(original),
              textDirection: TextDirection.ltr,
              style: AppText.body.copyWith(
                fontSize: compact ? 10 : 12,
                decoration: TextDecoration.lineThrough,
                color: AppColors.sandInk,
              ),
            ),
        ],
      ),
    );
  }
}

class _EmptyCart extends StatelessWidget {
  const _EmptyCart({required this.onBrowse});

  final VoidCallback onBrowse;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 48),
      decoration: BoxDecoration(
        color: AppColors.paper,
        border: Border.all(color: AppColors.line),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Container(
            width: 88,
            height: 88,
            decoration: const BoxDecoration(
              color: AppColors.sandSoft,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.shopping_cart_outlined,
              size: 36,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'cart.empty'.tr,
            style: AppText.title.copyWith(fontSize: 24),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 14),
          Text(
            'cart.emptyBody'.tr,
            textAlign: TextAlign.center,
            style: AppText.body,
          ),
          const SizedBox(height: 22),
          FilledButton(
            onPressed: onBrowse,
            style: FilledButton.styleFrom(minimumSize: const Size(180, 46)),
            child: Text('cart.addMore'.tr, textAlign: TextAlign.center),
          ),
        ],
      ),
    );
  }
}

class _Settlement extends StatelessWidget {
  const _Settlement({
    required this.lines,
    required this.enabled,
    required this.allSelected,
    required this.partial,
    required this.onToggle,
    required this.onCheckout,
  });

  final List<CartLine> lines;
  final bool enabled;
  final bool allSelected;
  final bool partial;
  final VoidCallback onToggle;
  final VoidCallback onCheckout;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      elevation: 8,
      shadowColor: const Color(0x1805152B),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stacked =
                constraints.maxWidth < 290 ||
                MediaQuery.textScalerOf(context).scale(1) > 1.3;
            final price = _PriceSummary(lines: lines, compact: true);
            final checkout = FilledButton(
              onPressed: enabled ? onCheckout : null,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0C284A),
                minimumSize: const Size(94, 48),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                textStyle: AppText.label.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: Text('cart.checkout'.tr, textAlign: TextAlign.center),
            );
            final selectAll = SizedBox(
              width: 44,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    label: 'cart.selectAll'.tr,
                    child: _Check(
                      active: allSelected,
                      partial: partial,
                      onTap: onToggle,
                    ),
                  ),
                  Text(
                    'cart.selectAll'.tr,
                    textAlign: TextAlign.center,
                    style: AppText.body.copyWith(fontSize: 9),
                  ),
                ],
              ),
            );
            final amounts = Row(
              children: [
                selectAll,
                const SizedBox(width: 8),
                Expanded(child: price),
                if (!stacked) ...[
                  const SizedBox(width: 10),
                  SizedBox(width: 108, child: checkout),
                ],
              ],
            );
            return stacked
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [amounts, const SizedBox(height: 8), checkout],
                  )
                : amounts;
          },
        ),
      ),
    );
  }
}

class _Check extends StatelessWidget {
  const _Check({
    required this.active,
    required this.partial,
    required this.onTap,
  });

  final bool active;
  final bool partial;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      checked: active,
      mixed: partial,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active || partial ? AppColors.ink : Colors.white,
                border: Border.all(
                  color: active || partial
                      ? AppColors.ink
                      : const Color(0xFFBDC8D6),
                ),
              ),
              child: Icon(
                active ? Icons.check : (partial ? Icons.remove : null),
                size: 14,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CheckoutSheet extends StatefulWidget {
  const _CheckoutSheet({required this.items, this.verifyVoucher});
  final List<CartLine> items;
  final Future<VoucherQuote> Function(String code)? verifyVoucher;

  @override
  State<_CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends State<_CheckoutSheet> {
  var _agreed = false;
  var _checkingVoucher = false;
  VoucherQuote? _voucher;

  Future<VoucherQuote> _verifyVoucher(String code) async {
    setState(() => _checkingVoucher = true);
    try {
      return await widget.verifyVoucher!(code);
    } finally {
      if (mounted) setState(() => _checkingVoucher = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final free = _allFree(widget.items);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 24 + keyboard),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Center(
                child: SizedBox(width: 36, child: Divider(thickness: 4)),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'HOURX HOME',
                          style: AppText.label.copyWith(
                            fontSize: 10,
                            letterSpacing: 1.4,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'cart.checkoutPreview'.tr,
                          style: AppText.screen.copyWith(fontSize: 22),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: MaterialLocalizations.of(context)
                        .closeButtonTooltip,
                    onPressed: () => Navigator.pop(context),
                    style: IconButton.styleFrom(
                      backgroundColor: const Color(0xFFF2F5F8),
                    ),
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              for (final item in widget.items)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF4F7FA),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      _CartThumb(item: item, width: 42, height: 42),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item.title, style: AppText.label),
                            if (item.isPackage && item.hasVisitSchedule) ...[
                              const SizedBox(height: 4),
                              Text(
                                '${item.when} · ${'flow.dubaiTime'.tr}',
                                style: AppText.body.copyWith(fontSize: 11),
                              ),
                              Text(
                                item.address,
                                style: AppText.body.copyWith(fontSize: 11),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: _CartPrice(item, compact: true),
                        ),
                      ),
                    ],
                  ),
                ),
              const Divider(height: 22, color: Color(0xFFE9EEF3)),
              _PriceSummary(
                lines: widget.items,
                voucher: _voucher,
                promo: widget.verifyVoucher != null
                    ? VoucherCode(
                        checkout: true,
                        compactCheckout: true,
                        verify: _verifyVoucher,
                        quote: _voucher,
                        onChanged: (quote) => setState(() => _voucher = quote),
                      )
                    : widget.items.length > 1 && !free
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          'voucher.singleOnly'.tr,
                          style: AppText.body.copyWith(fontSize: 12),
                        ),
                      )
                    : null,
              ),
              BookingPolicyPanel(
                agreed: _agreed,
                onAgreed: (value) => setState(() => _agreed = value),
                showSummary: false,
                showHeader: false,
                free: free,
                packageVisit:
                    widget.items.isNotEmpty &&
                    widget.items.every((item) => item.isPackage),
                includesPackage:
                    widget.items.any((item) => item.isPackage) &&
                    widget.items.any((item) => !item.isPackage),
              ),
              const SizedBox(height: 12),
              HourxButton(
                label: free ? 'confirm.title'.tr : 'cart.confirm'.tr,
                onPressed: _agreed && !_checkingVoucher
                    ? () => Navigator.pop(context, (voucher: _voucher))
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
