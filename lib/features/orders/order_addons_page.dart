import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/commerce/payment_receipt.dart';
import 'package:hourx_app/features/notifications/push_navigation.dart';
import 'package:hourx_app/features/orders/order_addons.dart';
import 'package:hourx_app/features/orders/order_extras_menu.dart';
import 'package:hourx_app/features/orders/order_repository.dart';

class OrderAddonsPage extends StatefulWidget {
  const OrderAddonsPage({super.key, this.order});
  final RemoteOrder? order;
  @override
  State<OrderAddonsPage> createState() => _OrderAddonsPageState();
}

class _OrderAddonsPageState extends State<OrderAddonsPage> {
  late final AuthController _auth;
  late final int _revision;
  late final Session? _owner;
  RemoteOrder? _order;
  Map<String, dynamic> _raw = const {};
  List<AddonGroup> _groups = const [];
  final _quantities = <String, int>{};
  OrderAddonGate _gate = OrderAddonGate.missing;
  String? _error;
  var _loading = true;
  var _paying = false;
  num? _paidAmount;
  bool get _paid => _paidAmount != null;
  VoidCallback? _unregisterReceipt;
  var _request = 0;
  final _search = TextEditingController();
  String? _selectedGroup;
  var _reviewOpen = false;

  bool get _current =>
      mounted &&
      _auth.isLoggedIn &&
      _revision == _auth.revision &&
      identical(_owner, _auth.session.value);
  List<OrderAddonCharge> get _lines => orderAddonCharges(_groups, _quantities);
  int get _total => _lines.fold(0, (sum, line) => sum + line.totalCents);

  @override
  void initState() {
    super.initState();
    _auth = Get.find<AuthController>();
    _revision = _auth.revision;
    _owner = _auth.session.value;
    final args = widget.order ?? Get.arguments;
    if (args is RemoteOrder) _order = args;
    unawaited(_load());
  }

  @override
  void dispose() {
    _request++;
    _unregisterReceipt?.call();
    _search.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _readOrder() {
    final reference = _order;
    if (reference == null) return Future.value(const {});
    final repository = Get.find<OrderRepository>();
    return reference.orderId.isNotEmpty
        ? repository.detailById(reference.orderId)
        : repository.detail(reference.id);
  }

  RemoteOrder _validateOrder(Map<String, dynamic> raw) {
    final parsed = RemoteOrder.listFrom([raw]).firstOrNull;
    if (parsed == null ||
        (_order!.orderId.isNotEmpty && parsed.orderId != _order!.orderId) ||
        (_order!.id.isNotEmpty &&
            parsed.id != _order!.id &&
            parsed.orderId != _order!.id)) {
      throw ApiException('extras.missing'.tr);
    }
    return parsed;
  }

  Future<List<AddonGroup>> _readGroups(
    Map<String, dynamic> raw,
    String orderId,
  ) async => raw['availableAttaches'] is List
      ? orderAddonGroups(raw['availableAttaches'])
      : Get.find<OrderRepository>().addonCatalog(orderId);

  Future<void> _load() async {
    final ticket = ++_request;
    if (!_current || _order == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _groups = [];
      _quantities.clear();
      _search.clear();
      _selectedGroup = null;
    });
    try {
      final raw = await _readOrder();
      if (!_current || ticket != _request) return;
      final order = _validateOrder(raw);
      final gate = orderAddonGate(order);
      setState(() {
        _order = order;
        _raw = raw;
        _gate = gate;
      });
      if (gate != OrderAddonGate.allowed) return;
      final groups = await _readGroups(raw, order.orderId);
      if (!_current || ticket != _request) return;
      setState(() => _groups = groups);
    } on ApiException catch (error) {
      if (_current && ticket == _request) {
        setState(() => _error = error.message);
      }
    } catch (_) {
      if (_current && ticket == _request) {
        setState(() => _error = 'extras.loadFailed'.tr);
      }
    } finally {
      if (_current && ticket == _request) setState(() => _loading = false);
    }
  }

  Future<void> _pay() async {
    if (_paying || _paid || !_current) return;
    final reviewed = _lines;
    final total = reviewed.fold<int>(0, (sum, line) => sum + line.totalCents);
    if (total < minimumChargeFils) {
      setState(() => _error = 'pay.minimum'.tr);
      return;
    }
    final selected = {
      for (final line in reviewed) line.option.id: line.quantity,
    };
    setState(() {
      _paying = true;
      _error = null;
    });
    try {
      final raw = await _readOrder();
      if (!_current) return;
      final order = _validateOrder(raw);
      if (orderAddonGate(order) != OrderAddonGate.allowed ||
          order.spuId != _order!.spuId) {
        setState(() {
          _raw = raw;
          _order = order;
          _gate = orderAddonGate(order);
          _groups = [];
        });
        throw ApiException('extras.ineligible'.tr);
      }
      if (order.orderId.isEmpty) throw ApiException('extras.missing'.tr);
      final groups = await _readGroups(raw, order.orderId);
      if (!_current) return;
      final refreshed = orderAddonCharges(groups, selected);
      if (!mapEquals(
        {for (final line in reviewed) line.option.id: line.totalCents},
        {for (final line in refreshed) line.option.id: line.totalCents},
      )) {
        setState(() {
          _raw = raw;
          _order = order;
          _groups = groups;
          _quantities
            ..clear()
            ..addEntries(
              refreshed.map((line) => MapEntry(line.option.id, line.quantity)),
            );
          _error = 'summary.priceUpdated'.tr;
        });
        return;
      }
      final launch = await Get.find<OrderRepository>().startAddonPay(
        order.orderId,
        selected,
      );
      if (!_current) return;
      final payable = launch.amount;
      if (payable == null || aedFils(payable) != total) {
        throw ApiException('summary.quoteFailed'.tr);
      }
      final paid = await Get.toNamed(AppRoutes.pay, arguments: launch);
      if (!mounted || !_current) return;
      if (paid == true) {
        // Only the matching paid add-on may confirm this receipt.
        _unregisterReceipt = registerBookingReceipt(
          context,
          order,
          onUpdate: () {},
        );
        setState(() {
          _paidAmount = payable;
          _order = order;
        });
      }
    } on ApiException catch (error) {
      if (_current) setState(() => _error = error.message);
    } catch (_) {
      if (_current) setState(() => _error = 'extras.payFailed'.tr);
    } finally {
      if (_current) setState(() => _paying = false);
    }
  }

  bool get _paymentSyncing =>
      _order != null &&
      !_order!.isPackage &&
      (_order!.statusCode == 0 || _order!.paymentStatus == 0);

  String _gateText() => _paymentSyncing
      ? 'extras.syncing'.tr
      : switch (_gate) {
          OrderAddonGate.package => 'extras.packageBlocked'.tr,
          OrderAddonGate.syncing => 'extras.syncing'.tr,
          OrderAddonGate.missing => 'extras.missing'.tr,
          _ => 'extras.ineligible'.tr,
        };

  void _changeQuantity(String id, int quantity) {
    if (_paying || _paid || !_current) return;
    setState(() {
      if (quantity <= 0) {
        _quantities.remove(id);
      } else {
        _quantities[id] = quantity.clamp(0, 99).toInt();
      }
    });
  }

  Future<void> _review() async {
    if (_reviewOpen ||
        _paying ||
        _paid ||
        !_current ||
        _lines.isEmpty ||
        _total < 1) {
      return;
    }
    setState(() => _reviewOpen = true);
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => Obx(() {
        _auth.session.value;
        if (!_current) {
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text('extras.signIn'.tr, style: AppText.body),
            ),
          );
        }
        return OrderExtrasReview(
          groups: _groups,
          quantities: _quantities,
          onQuantity: _changeQuantity,
          onConfirm: () => Navigator.of(sheetContext).pop(true),
        );
      }),
    );
    if (!_current) return;
    setState(() => _reviewOpen = false);
    if (confirmed == true) await _pay();
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    _auth.session.value;
    if (!_current) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: Text('extras.signIn'.tr)),
      );
    }
    if (_paidAmount case final amount?) {
      void closeReceipt() => Navigator.of(context).pop(true);
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) closeReceipt();
        },
        child: PaymentReceipt(
          amountPaid: amount,
          message: 'extras.paymentReceived'.tr,
          children: [
            ReceiptSummaryCard(
              reference: _order!.id,
              serviceLabel: 'receipt.extras'.tr,
              title: _lines
                  .map((line) => '${line.option.label} × ${line.quantity}')
                  .join('\n'),
              children: const [],
            ),
            const SizedBox(height: 16),
            HourxButton(label: 'extras.return'.tr, onPressed: closeReceipt),
          ],
        ),
      );
    }
    final showMenu =
        !_loading && _gate == OrderAddonGate.allowed && _order != null;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        backgroundColor: AppColors.canvas,
        leadingWidth: 104,
        leading: TextButton.icon(
          onPressed: _paying ? null : Get.back,
          icon: const BackButtonIcon(),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4),
          ),
          label: Text('extras.back'.tr),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : showMenu
          ? OrderExtrasMenu(
              order: _order!,
              raw: _raw,
              groups: _groups,
              quantities: _quantities,
              search: _search,
              selectedGroup: _selectedGroup,
              onGroupChanged: (id) => setState(() => _selectedGroup = id),
              onSearch: (_) => setState(() {}),
              onQuantity: _changeQuantity,
              onReset: () => setState(() {
                _search.clear();
                _selectedGroup = null;
              }),
              locked: _paying,
              error: _error,
              onRetry: _load,
            )
          : Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.info_outline,
                      size: 32,
                      color: AppColors.mintInk,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      _error ?? _gateText(),
                      textAlign: TextAlign.center,
                      style: AppText.body,
                    ),
                    if (_error != null ||
                        _paymentSyncing ||
                        _gate == OrderAddonGate.syncing ||
                        _gate == OrderAddonGate.missing)
                      TextButton(
                        onPressed: _load,
                        child: Text('common.retry'.tr),
                      ),
                  ],
                ),
              ),
            ),
      bottomNavigationBar: showMenu && _groups.isNotEmpty
          ? OrderExtrasBasket(
              lines: _lines,
              busy: _paying,
              enabled: !_reviewOpen,
              onReview: _review,
            )
          : null,
    );
  });
}
