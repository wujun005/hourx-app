import 'dart:async';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/app/theme/hourx_icons.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/ui/app_feedback.dart';
import 'package:hourx_app/core/ui/links.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/booking/booking_policy_panel.dart';
import 'package:hourx_app/features/booking/confirmation_rules.dart';
import 'package:hourx_app/features/booking/booking_availability.dart';
import 'package:hourx_app/features/packages/package_purchase.dart';
import 'package:hourx_app/features/address/address_book.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';
import 'package:hourx_app/features/commerce/cart_repository.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/commerce/booking_summary.dart';
import 'package:hourx_app/features/commerce/tabby_checkout.dart';
import 'package:hourx_app/features/commerce/tabby_checkout_page.dart';
import 'package:hourx_app/features/commerce/voucher_code.dart';
import 'package:hourx_app/features/commerce/zero_price.dart';
import 'package:hourx_app/features/orders/order_repository.dart';
import 'package:hourx_app/features/orders/orders_page.dart';
import 'package:hourx_app/features/orders/package_order_visit.dart';
import 'package:hourx_app/features/shell/shell_controller.dart';
import 'package:hourx_app/features/services/rich_html.dart';

class OrderConfirmPage extends StatefulWidget {
  const OrderConfirmPage({super.key, this.now = DateTime.now});

  final DateTime Function() now;

  @override
  State<OrderConfirmPage> createState() => _OrderConfirmPageState();
}

class _OrderConfirmPageState extends State<OrderConfirmPage>
    with WidgetsBindingObserver {
  static const _bookingHorizonDays = 60;

  late final CheckoutDraft? _draft;
  Session? _ownerSession;
  late int _ownerRevision;
  num? _subtotal;
  num? _tax;
  num? _total;
  num? _originalSubtotal;
  num? _originalTotal;
  VoucherQuote? _voucher;
  String? _createdOrderId;
  Map<String, dynamic>? _savedVisit;
  SavedAddress? _pendingGuestAddress;
  Worker? _authWorker;
  var _awaitingGuestLogin = false;
  var _sessionInvalid = false;
  final _note = TextEditingController();
  late DateTime _day;
  Timer? _slotCutoff;
  DateTime? _lastPackageServiceDay;
  var _slotRequest = 0;
  List<BookingSlot> _slots = const [];
  List<Map<String, dynamic>> _packageServices = const [];
  int? _timeRange;
  String? _slotLabel;
  var _loadingSlots = false;
  var _searchingNextDate = false;
  var _nextDateCheckFailed = false;
  String? _availabilityError;
  DateTime? _searchedThrough;
  var _loadingAddress = true;
  var _addressRequested = false;
  var _addressOpen = false;
  var _busy = false;
  var _promoBusy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _day = dubaiToday(widget.now());
    WidgetsBinding.instance.addObserver(this);
    final auth = Get.find<AuthController>();
    _ownerSession = auth.session.value;
    _ownerRevision = auth.revision;
    final args = Get.arguments;
    _draft = args is CheckoutDraft ? args : null;
    _authWorker = ever(auth.session, (_) {
      if (_awaitingGuestLogin && _ownerSession == null) return;
      if (auth.revision == _ownerRevision &&
          identical(auth.session.value, _ownerSession)) {
        return;
      }
      _pendingGuestAddress = null;
      _savedVisit = null;
      _voucher = null;
      _note.clear();
      if (mounted) setState(() => _sessionInvalid = true);
    });
    if (_draft != null) {
      _note.text = _draft.remark;
      _subtotal = _draft.subtotal;
      _tax = _draft.tax;
      _total = _draft.total;
      _originalSubtotal = _draft.originalSubtotal;
      _originalTotal = _draft.originalTotal;
      _voucher = _total == 0 ? null : _draft.voucher;
      final savedDay = _draft.serviceDay;
      if (savedDay != null && !savedDay.isBefore(_day)) {
        _day =
            _draft.skuDetail['packageMode'] != true &&
                savedDay.isAfter(_bookingHorizon)
            ? _bookingHorizon
            : savedDay;
      }
      if (_draft.skuDetail['packageMode'] == true &&
          _draft.skuDetail['packageVisit'] == true) {
        _loadingAddress = false;
      } else {
        unawaited(_loadAddress());
      }
      unawaited(_loadTimes());
    }
  }

  Future<void> _loadAddress() async {
    _addressRequested = true;
    if (mounted) setState(() => _loadingAddress = true);
    try {
      final book = Get.find<AddressBook>();
      await book.syncRemote();
      if (!mounted || _sessionInvalid || book.error.value != null) return;
      final preferred = _draft?.addressId;
      if (preferred != null) {
        if (book.saved.any((address) => address.id == preferred)) {
          book.select(preferred);
        } else {
          book.selectedId.value = null;
          setState(() => _error = 'flow.needAddress'.tr);
        }
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is ApiException
              ? error.message
              : 'addr.loadFailed'.tr,
        );
      }
    } finally {
      if (mounted) setState(() => _loadingAddress = false);
    }
  }

  @override
  void dispose() {
    _slotRequest++;
    _slotCutoff?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _authWorker?.dispose();
    _note.dispose();
    super.dispose();
  }

  bool get _requiresAddress =>
      _draft?.skuDetail['packageMode'] != true ||
      _draft?.skuDetail['packageVisit'] != true ||
      _packageServices.any(
        (row) => '${row['lockedAddress'] ?? ''}'.trim().isEmpty,
      );

  Future<List<Map<String, dynamic>>> _freshPackageServices({
    int? availabilityRequest,
  }) async {
    final draft = _draft!;
    final serviceDay = _day;
    final orderId = bookingPositiveId(_payableOrderId);
    final packageId = bookingPositiveId(draft.skuDetail['packageId']);
    final auth = Get.find<AuthController>();
    if (packageId == null || !auth.isLoggedIn) {
      throw ApiException('pkg.snapshotFailed'.tr);
    }
    final revision = auth.revision;
    final session = auth.session.value;
    if (draft.schedulesCartPackage ||
        draft.addsPackageToCart ||
        (draft.opensPackageCheckout && orderId == null)) {
      final data = await Get.find<ApiClient>().get(
        '/client/package/detail/$packageId',
      );
      if (!mounted ||
          _sessionInvalid ||
          revision != auth.revision ||
          !identical(session, auth.session.value)) {
        throw ApiException('auth.sessionChanged'.tr);
      }
      final lastDay = _rememberPackageWindow(
        data is Map ? data : const {},
        availabilityRequest: availabilityRequest,
      );
      if (lastDay != null && serviceDay.isAfter(lastDay)) {
        throw ApiException('confirm.packageExpired'.tr);
      }
      final services = cartPackageServices(
        data,
        packageId: packageId,
        selections: mapList(draft.skuDetail['packageSelections']),
      );
      if (services == null) {
        throw ApiException(
          (draft.schedulesCartPackage
                  ? 'cart.packageSelectionsChanged'
                  : 'pkg.selectionChanged')
              .tr,
        );
      }
      return services;
    }
    if (orderId == null) throw ApiException('pkg.snapshotFailed'.tr);
    final data = await Get.find<ApiClient>().get(
      '/client/order/detail',
      query: {'orderId': int.parse(orderId)},
    );
    if (!mounted ||
        _sessionInvalid ||
        revision != auth.revision ||
        !identical(session, auth.session.value)) {
      throw ApiException('auth.sessionChanged'.tr);
    }
    if (data is! Map) throw ApiException('pkg.snapshotFailed'.tr);
    final raw = withPackageOrderView(data.cast<String, dynamic>());
    final order = RemoteOrder.listFrom([raw]).firstOrNull;
    final visit = draft.skuDetail['packageVisit'] == true;
    if (visit &&
        ('${draft.skuDetail['orderNo'] ?? ''}'.trim().isEmpty ||
            '${data['orderNo'] ?? ''}'.trim() !=
                '${draft.skuDetail['orderNo']}'.trim())) {
      throw ApiException('pkg.snapshotFailed'.tr);
    }
    if (order == null || order.statusCode != (visit ? 1 : 0)) {
      throw ApiException('pkg.snapshotFailed'.tr);
    }
    final lastDay = _rememberPackageWindow(
      raw,
      purchased: visit,
      availabilityRequest: availabilityRequest,
    );
    if (lastDay != null &&
        (lastDay.isBefore(dubaiToday(widget.now())) ||
            serviceDay.isAfter(lastDay))) {
      throw ApiException('confirm.packageExpired'.tr);
    }
    if (visit && order.hasOpenPackageVisit) {
      throw ApiException('orders.finishCurrentVisit'.tr);
    }
    if (visit && !order.canBookVisit) {
      throw ApiException('confirm.packageBookingUnavailable'.tr);
    }
    if (visit && draft.packageVisitNumber != null) {
      if (PackageVisitPlan(OrderReceipt.fromMap(raw, order), raw).nextVisit !=
          draft.packageVisitNumber) {
        throw ApiException('confirm.packageChanged'.tr);
      }
    }
    final services = purchasedPackageServices(
      raw,
      orderId: orderId,
      packageId: packageId,
      remainingOnly: visit,
      preserveItems: draft.opensPackageCheckout,
    );
    if (services == null || services.isEmpty) {
      throw ApiException('pkg.snapshotFailed'.tr);
    }
    return services;
  }

  String _packageSignature(List<Map<String, dynamic>> services) {
    final values = [
      for (final row in services)
        '${row['spuId']}:${row['skuId']}:${row['redeemTimes']}:${row['remainingTimes']}:${row['lockedAddress']}',
    ]..sort();
    return values.join('|');
  }

  Map<String, dynamic> _packageQuoteRequest(CheckoutDraft draft) => {
    'packageId': apiId('${draft.skuDetail['packageId']}'),
    'selections': mapList(draft.skuDetail['packageSelections']),
  };

  bool _amountChanged(num? expected, num received) =>
      expected == null || (expected - received).abs() > 0.005;

  Future<bool> _reviewPackagePrice(
    CheckoutDraft draft,
    bool Function() active,
  ) async {
    final client = Get.find<ApiClient>();
    final request = _packageQuoteRequest(draft);
    final price = PackagePriceQuote.parse(
      await client.post('/client/package/price', request),
    );
    if (!active()) return false;
    if (price == null) throw ApiException('summary.quoteFailed'.tr);
    final previous = _voucher;
    VoucherQuote? voucher;
    if (previous != null && price.total != 0) {
      try {
        voucher = await verifyVoucher(client, previous.code, request);
      } on ApiException catch (error) {
        if (!active()) return false;
        setState(() {
          _voucher = null;
          _error = error.message;
        });
        return false;
      }
    }
    if (!active()) return false;
    final changed =
        _amountChanged(_subtotal, price.subtotal) ||
        _amountChanged(_tax, price.tax) ||
        _amountChanged(_total, price.total) ||
        (voucher != null && !previous!.samePrice(voucher));
    setState(() {
      _subtotal = price.subtotal;
      _tax = price.tax;
      _total = price.total;
      _originalSubtotal = price.original;
      _originalTotal = price.originalTotal;
      _voucher = voucher;
      if (changed) _error = 'summary.priceUpdated'.tr;
    });
    return !changed;
  }

  Future<bool> _reviewCreatedPackage(
    CheckoutDraft draft,
    String orderId,
    List<Map<String, dynamic>> reviewedServices,
    bool Function() active,
  ) async {
    final response = await Get.find<ApiClient>().get(
      '/client/order/detail',
      query: {'orderId': apiId(orderId)},
    );
    if (!active()) return false;
    if (response is! Map) throw ApiException('pkg.snapshotFailed'.tr);
    final raw = withPackageOrderView(response.cast<String, dynamic>());
    final order = RemoteOrder.listFrom([raw]).firstOrNull;
    if (order == null || order.statusCode == null) {
      throw ApiException('pkg.snapshotFailed'.tr);
    }
    if (order.statusCode != 0) throw ApiException(order.displayStatus);
    final purchased = purchasedPackageServices(
      raw,
      orderId: orderId,
      packageId: '${draft.skuDetail['packageId']}',
      preserveItems: true,
    );
    if (purchased == null ||
        _packageSignature(purchased) != _packageSignature(reviewedServices)) {
      throw ApiException('confirm.packageChanged'.tr);
    }
    final amounts = BookingAmounts.fromMap(raw);
    final subtotal = amounts.subtotal;
    final tax = amounts.tax;
    final total = amounts.total;
    // Package details publish the tax-inclusive orderAmount. The split is
    // present once the server sends amountWithoutTax and taxAmount.
    if (total == null) throw ApiException('summary.quoteFailed'.tr);
    if (total == 0) {
      _originalTotal =
          num.tryParse('${raw['originalAmountWithTax']}') ??
          (_total == 0 ? _originalTotal : null);
      _originalSubtotal =
          num.tryParse('${raw['originalAmountWithoutTax']}') ??
          (_total == 0 ? _originalSubtotal : null);
    }
    if (subtotal == null || tax == null) {
      final expected = _voucher?.total ?? _total;
      final changed = expected == null || _amountChanged(expected, total);
      if (changed) {
        setState(() {
          _total = total;
          _voucher = null;
          _subtotal = total == 0 ? 0 : null;
          _tax = total == 0 ? 0 : null;
          _error = 'summary.priceUpdated'.tr;
        });
      }
      return !changed;
    }
    if ((subtotal + tax - total).abs() > 0.02) {
      throw ApiException('summary.quoteFailed'.tr);
    }
    final coupon = OrderCouponPrices.fromPayload(raw['coupon']);
    final code = coupon?.code;
    final discount = coupon?.discount;
    final voucher = code == null || discount == null
        ? null
        : VoucherQuote(
            code: code,
            discount: discount,
            subtotal: subtotal,
            tax: tax,
            total: total,
          );
    final previous = _voucher;
    final changed =
        _amountChanged(previous?.subtotal ?? _subtotal, subtotal) ||
        _amountChanged(previous?.tax ?? _tax, tax) ||
        _amountChanged(previous?.total ?? _total, total) ||
        (previous == null
            ? voucher != null
            : voucher == null || !previous.samePrice(voucher));
    setState(() {
      _packageServices = purchased;
      _subtotal = subtotal;
      _tax = tax;
      _total = total;
      _voucher = voucher;
      if (changed) _error = 'summary.priceUpdated'.tr;
    });
    return !changed;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshCutoff();
  }

  // Check only at the next cutoff or on resume. Never change the date while
  // consent or an order submission is in progress.
  void _refreshCutoff() {
    _slotCutoff?.cancel();
    if (!mounted ||
        _sessionInvalid ||
        _busy ||
        _loadingSlots ||
        _searchingNextDate ||
        _slots.isEmpty) {
      return;
    }
    final now = widget.now();
    final remaining = eligibleBookingSlots(
      _slots,
      _day,
      laterVisit: _isLaterPackageVisit,
      now: now,
    );
    if (remaining.isEmpty) {
      unawaited(_loadTimes());
      return;
    }
    if (remaining.length != _slots.length) {
      setState(() {
        _slots = remaining;
        if (_timeRange != null &&
            !remaining.any((s) => s.timeRange == _timeRange)) {
          _timeRange = remaining.first.timeRange;
          _slotLabel = remaining.first.label;
          _error ??= 'confirm.slotChanged'.tr;
        }
      });
    }
    final deadline = packageSlotDeadline(
      _day,
      remaining.first.label,
      laterVisit: _isLaterPackageVisit,
    )!;
    _slotCutoff = Timer(
      deadline.difference(now) + const Duration(milliseconds: 1),
      _refreshCutoff,
    );
  }

  Future<void> _loadTimes({bool suggest = true}) async {
    final draft = _draft;
    final packageMode = draft?.skuDetail['packageMode'] == true;
    if (draft == null || (!packageMode && draft.spuId.isEmpty) || !mounted) {
      return;
    }
    final request = ++_slotRequest;
    final selectedDay = _day;
    _slotCutoff?.cancel();
    setState(() {
      _loadingSlots = true;
      _searchingNextDate = false;
      _nextDateCheckFailed = false;
      _availabilityError = null;
      _searchedThrough = null;
      _slots = const [];
      _timeRange = null;
      _slotLabel = null;
    });
    try {
      final services = packageMode
          ? await _freshPackageServices(availabilityRequest: request)
          : <Map<String, dynamic>>[];
      if (!_isCurrentSlotRequest(request)) return;
      final earliest = _firstSearchDate;
      final day = selectedDay.isBefore(earliest) ? earliest : selectedDay;
      final outsideWindow = day.isAfter(_lastSearchDate);
      final slots = outsideWindow
          ? const <BookingSlot>[]
          : await _availableSlots(day, _availabilityServices(draft, services));
      if (!_isCurrentSlotRequest(request)) return;
      setState(() {
        if (!outsideWindow) _day = day;
        if (outsideWindow) _searchedThrough = _lastSearchDate;
        _packageServices = services;
        _slots = slots;
        BookingSlot? initial;
        final savedDay = draft.serviceDay;
        if (request == 1 &&
            (savedDay == null || _stamp(savedDay) == _stamp(day))) {
          final presetLabel = normalizedBookingTime(draft.timeLabel ?? '');
          final matching = slots.where((slot) {
            if (!slot.open) return false;
            final range = draft.timeRange;
            return range != null
                ? slot.timeRange == range
                : presetLabel.isNotEmpty &&
                      normalizedBookingTime(slot.label) == presetLabel;
          });
          if (matching.length == 1) initial = matching.single;
        }
        // Preserve manual selection on an already bookable service date.
        // Always suggest a time when moving the customer to another date.
        final suggestPackage =
            packageMode &&
            (!draft.schedulesCartPackage || draft.timeRange != null);
        if (suggest &&
            initial == null &&
            slots.isNotEmpty &&
            (suggestPackage || selectedDay.isBefore(day))) {
          initial = slots.first;
        }
        _timeRange = initial?.timeRange;
        _slotLabel = initial?.label;
        _loadingSlots = false;
      });
      if (packageMode && _requiresAddress && !_addressRequested) {
        unawaited(_loadAddress());
      }
      if (!outsideWindow && slots.isEmpty && day.isBefore(_lastSearchDate)) {
        await _findNextDate();
      } else {
        _refreshCutoff();
      }
    } catch (error) {
      if (!_isCurrentSlotRequest(request)) return;
      setState(() {
        _slots = const [];
        _packageServices = const [];
        _loadingSlots = false;
        _availabilityError = error is ApiException
            ? error.message
            : 'confirm.availabilityFailed'.tr;
      });
    }
  }

  bool _isCurrentSlotRequest(int request) =>
      mounted && !_sessionInvalid && request == _slotRequest;

  Iterable<String> _availabilityServices(
    CheckoutDraft draft,
    List<Map<String, dynamic>> packageServices,
  ) => draft.skuDetail['packageMode'] == true
      ? packageServices.map((row) => '${row['spuId']}')
      : [draft.spuId];

  DateTime? _rememberPackageWindow(
    Map<dynamic, dynamic> data, {
    bool purchased = false,
    int? availabilityRequest,
  }) {
    final until = parseServiceDate(data['validUntil']);
    DateTime? lastDay = until == null ? null : dubaiToday(until);
    final snapshot = data['packageSnapshot'];
    final days = int.tryParse(
      '${data['validDays'] ?? (snapshot is Map ? snapshot['validDays'] : '')}',
    );
    if (lastDay == null && !purchased && days != null && days > 0) {
      final today = dubaiToday(widget.now());
      lastDay = DateTime(today.year, today.month, today.day + days - 1);
    }
    if (availabilityRequest == null ||
        _isCurrentSlotRequest(availabilityRequest)) {
      _lastPackageServiceDay = lastDay;
    }
    return lastDay;
  }

  String? get _purchasedPackageOrderNo {
    final draft = _draft;
    if (draft == null || draft.skuDetail['packageVisit'] != true) return null;
    final orderNo = '${draft.skuDetail['orderNo'] ?? ''}'.trim();
    return orderNo.isEmpty ? null : orderNo;
  }

  Future<List<BookingSlot>> _availableSlots(
    DateTime day,
    Iterable<String> services,
  ) async {
    final slots = await loadBookingAvailability(
      Get.find<ApiClient>(),
      spuIds: services,
      orderNo: _purchasedPackageOrderNo,
      packageId: bookingPositiveId(_draft?.skuDetail['packageId']),
      serviceDate: _stamp(day),
    );
    return eligibleBookingSlots(
      slots,
      day,
      laterVisit: _isLaterPackageVisit,
      now: widget.now(),
    );
  }

  bool get _isLaterPackageVisit {
    final draft = _draft;
    final number = draft?.packageVisitNumber;
    return draft?.skuDetail['packageVisit'] == true &&
        number != null &&
        number > 1;
  }

  DateTime get _firstSearchDate => firstPackageBookingDay(
    laterVisit: _isLaterPackageVisit,
    now: widget.now(),
  );

  DateTime get _bookingHorizon {
    final today = dubaiToday(widget.now());
    return DateTime(today.year, today.month, today.day + _bookingHorizonDays);
  }

  DateTime get _lastSearchDate => _lastPackageServiceDay ?? _bookingHorizon;

  String get _emptyAvailabilityMessage {
    if (_searchingNextDate) return 'confirm.findingNextDate'.tr;
    final through = _searchedThrough;
    final lastDay = _lastPackageServiceDay;
    if (lastDay != null && !(through ?? _day).isBefore(lastDay)) {
      return 'confirm.noPackageTimesByDeadline'.trParams({
        'date': _stamp(lastDay),
      });
    }
    if (through == null) return 'confirm.noTimes'.tr;
    return 'confirm.noUpcomingTimes'.trParams({'date': _stamp(through)});
  }

  Future<void> _findNextDate() async {
    if (_loadingSlots || _searchingNextDate || _sessionInvalid) return;
    final draft = _draft;
    if (draft == null) return;
    final start = _searchedThrough ?? _day;
    final limit = _lastSearchDate;
    final services = _availabilityServices(draft, _packageServices);
    final request = ++_slotRequest;
    setState(() {
      _searchingNextDate = true;
      _nextDateCheckFailed = false;
    });
    var lastChecked = start;
    try {
      for (var offset = 1; offset <= nextDateSearchDays; offset++) {
        final day = DateTime(start.year, start.month, start.day + offset);
        if (day.isAfter(limit)) break;
        final slots = await _availableSlots(day, services);
        if (!_isCurrentSlotRequest(request)) return;
        if (slots.isNotEmpty) {
          setState(() {
            _day = day;
            _slots = slots;
            _timeRange = slots.first.timeRange;
            _slotLabel = slots.first.label;
            _searchedThrough = null;
            if (_error == 'flow.needSlot'.tr ||
                _error == 'confirm.slotChanged'.tr) {
              _error = null;
            }
          });
          return;
        }
        lastChecked = day;
      }
      setState(() => _searchedThrough = lastChecked);
    } catch (_) {
      if (_isCurrentSlotRequest(request)) {
        setState(() {
          _searchedThrough = lastChecked;
          _nextDateCheckFailed = true;
        });
      }
    } finally {
      if (_isCurrentSlotRequest(request)) {
        setState(() => _searchingNextDate = false);
        _refreshCutoff();
      }
    }
  }

  Future<void> _pickDate() async {
    if (_busy) return;
    final today = _firstSearchDate;
    final last = _lastSearchDate;
    if (last.isBefore(today)) return;
    final picked = await showDatePicker(
      context: context,
      initialDate: _day.isBefore(today)
          ? today
          : (_day.isAfter(last) ? last : _day),
      firstDate: today,
      lastDate: last,
      currentDate: dubaiToday(widget.now()),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _day = picked;
      if (_error == 'flow.needSlot'.tr || _error == 'confirm.slotChanged'.tr) {
        _error = null;
      }
    });
    await _loadTimes();
  }

  Future<void> _openEditor(SavedAddress? existing) async {
    if (_busy) return;
    setState(() => _addressOpen = false);
    final saved = await Get.toNamed(
      AppRoutes.addressForm,
      arguments: identical(existing, _pendingGuestAddress) ? null : existing,
    );
    if (mounted) {
      setState(() {
        if (saved == true) _pendingGuestAddress = null;
      });
    }
  }

  Future<void> _delete(SavedAddress item) async {
    if (_busy) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text('addr.deleteTitle'.tr),
        content: Text('addr.deleteBody'.tr),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('addr.cancel'.tr),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('addr.delete'.tr),
          ),
        ],
      ),
    );
    if (yes != true) return;
    if (identical(item, _pendingGuestAddress)) {
      setState(() => _pendingGuestAddress = null);
      return;
    }
    try {
      await Get.find<AddressBook>().remove(item.id);
    } on ApiException catch (error) {
      showToast(error.message);
    }
  }

  String? get _payableOrderId {
    final id = _draft?.orderId ?? _createdOrderId;
    if (id == null || id.isEmpty) return null;
    return id;
  }

  bool get _canEditPromo {
    final draft = _draft;
    return draft != null &&
        draft.pays &&
        _total != 0 &&
        draft.skuDetail['packageVisit'] != true;
  }

  Future<VoucherQuote> _verifyPromo(String code) async {
    if (_busy || _promoBusy || _sessionInvalid) {
      throw ApiException('voucher.unavailable'.tr);
    }
    setState(() => _promoBusy = true);
    try {
      final orderId = _payableOrderId;
      if (orderId != null) {
        final applied = await applyOrderCoupon(
          Get.find<ApiClient>(),
          orderId,
          code,
        );
        final quote = applied.voucher;
        if (quote == null) throw ApiException('voucher.unavailable'.tr);
        return quote;
      }
      final draft = _draft;
      if (draft == null) throw ApiException('voucher.unavailable'.tr);
      final detail = draft.opensPackageCheckout
          ? _packageQuoteRequest(draft)
          : draft.skuDetail;
      return await verifyVoucher(Get.find<ApiClient>(), code, detail);
    } finally {
      if (mounted) setState(() => _promoBusy = false);
    }
  }

  Future<void> _clearPromo(String orderId, VoucherQuote? previous) async {
    setState(() => _promoBusy = true);
    try {
      final restored = await applyOrderCoupon(
        Get.find<ApiClient>(),
        orderId,
        '',
      );
      if (!mounted) return;
      setState(() {
        _voucher = null;
        _subtotal = restored.subtotal;
        _tax = restored.tax;
        _total = restored.total;
        _error = null;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _voucher = previous;
        _error = error.message;
      });
    } finally {
      if (mounted) setState(() => _promoBusy = false);
    }
  }

  Future<void> _submit() async {
    if (_busy || _promoBusy || _sessionInvalid) return;
    final draft = _draft;
    final auth = Get.find<AuthController>();
    var session = auth.session.value;
    var revision = auth.revision;
    final book = Get.find<AddressBook>();
    var address = _pendingGuestAddress ?? book.selected;
    if (draft == null) return;
    if (revision != _ownerRevision || !identical(session, _ownerSession)) {
      setState(() => _error = 'auth.sessionChanged'.tr);
      return;
    }
    final packageMode = draft.skuDetail['packageMode'] == true;
    bool active() =>
        mounted &&
        revision == auth.revision &&
        identical(session, auth.session.value) &&
        auth.isLoggedIn;
    Future<void> replaceExpiredTime([List<BookingSlot>? rechecked]) async {
      if (_day.isBefore(_firstSearchDate)) {
        await _loadTimes();
      } else {
        // A sellout discovered during confirmation already supplied the
        // current day's availability. Resume the search without refetching it.
        final slots =
            rechecked ??
            await _availableSlots(
              _day,
              _availabilityServices(draft, _packageServices),
            );
        if (!active()) return;
        setState(() {
          _slots = slots;
          _timeRange = slots.firstOrNull?.timeRange;
          _slotLabel = slots.firstOrNull?.label;
        });
        if (slots.isEmpty && _day.isBefore(_lastSearchDate)) {
          await _findNextDate();
        }
      }
      if (!active()) return;
      setState(() {
        _error = _timeRange != null
            ? 'confirm.slotChanged'.tr
            : 'flow.needSlot'.tr;
      });
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // Only an explicit guest login may transfer the guest's selected address.
      // An existing customer's session can never rebind this checkout.
      if (!auth.isLoggedIn) {
        _awaitingGuestLogin = true;
        bool signedIn;
        try {
          signedIn = await ensureLogin();
        } finally {
          _awaitingGuestLogin = false;
        }
        if (!signedIn || !mounted) return;
        _pendingGuestAddress = address;
        session = auth.session.value;
        revision = auth.revision;
        _ownerSession = session;
        _ownerRevision = revision;
        if (!active()) return;
        if (_requiresAddress && address == null) {
          await _loadAddress();
          if (!active()) return;
          address = book.selected;
        }
      }
      if (_loadingAddress || _loadingSlots || _searchingNextDate) return;
      if (_requiresAddress && address == null) {
        setState(() => _error = 'flow.needAddress'.tr);
        return;
      }
      final range = _timeRange;
      final selected = _slots.where(
        (slot) =>
            slot.open && slot.timeRange == range && slot.label == _slotLabel,
      );
      if ((!packageMode && draft.spuId.isEmpty) ||
          (packageMode && _packageServices.isEmpty) ||
          range == null ||
          selected.isEmpty) {
        setState(() => _error = 'flow.needSlot'.tr);
        return;
      }
      if (!packageMode &&
          !meetsBookingLeadTime(
            _day,
            selected.first.label,
            now: widget.now(),
          )) {
        await replaceExpiredTime();
        return;
      }
      final date = _stamp(_day);
      if (_pendingGuestAddress != null) {
        await book.syncRemote();
        if (!active()) return;
        await book.create(_pendingGuestAddress!);
        if (!active()) return;
        address = book.selected;
        if (address == null) throw ApiException('flow.needAddress'.tr);
        _pendingGuestAddress = null;
      }
      if (!active()) return;
      // Refresh configurable service prices before creating an order or cart
      // entry. Existing paid/package orders retain their own server price.
      if ((draft.mode == 'book' || draft.mode == 'cart') &&
          _createdOrderId == null) {
        final response = await Get.find<ApiClient>().post(
          '/client/product/sku',
          draft.skuDetail,
        );
        final quote = parseBookingQuote(response);
        if (!active()) return;
        if (quote == null) throw ApiException('summary.quoteFailed'.tr);
        final changed =
            (quote.subtotal - (_subtotal ?? -1)).abs() > 0.005 ||
            (quote.tax - (_tax ?? -1)).abs() > 0.005 ||
            (quote.total - (_total ?? -1)).abs() > 0.005;
        setState(() {
          _subtotal = quote.subtotal;
          _tax = quote.tax;
          _total = quote.total;
          if (response is Map) {
            _originalSubtotal = num.tryParse(
              '${response['totalOriginalPrice']}',
            );
            _originalTotal = num.tryParse(
              '${response['totalOriginalPriceWithTax']}',
            );
          }
          if (_total == 0) _voucher = null;
        });
        final previousVoucher = _voucher;
        var voucherChanged = false;
        if (draft.mode == 'book' && previousVoucher != null) {
          try {
            final currentVoucher = await verifyVoucher(
              Get.find<ApiClient>(),
              previousVoucher.code,
              draft.skuDetail,
            );
            if (!active()) return;
            voucherChanged = !previousVoucher.samePrice(currentVoucher);
            setState(() => _voucher = currentVoucher);
          } on ApiException catch (error) {
            if (!active()) return;
            setState(() {
              _voucher = null;
              _error = error.message;
            });
            return;
          }
        }
        if (changed || voucherChanged) {
          setState(() => _error = 'summary.priceUpdated'.tr);
          return;
        }
      }
      if (draft.opensPackageCheckout &&
          _createdOrderId == null &&
          !await _reviewPackagePrice(draft, active)) {
        return;
      }
      if (draft.pays &&
          draft.skuDetail['packageVisit'] != true &&
          _total == null) {
        throw ApiException('summary.quoteFailed'.tr);
      }
      if (draft.pays && !_isLaterPackageVisit && mounted) {
        final agreed = await showModalBottomSheet<bool>(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.white,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          builder: (context) => _PolicySheet(
            packageVisit: draft.skuDetail['packageVisit'] == true,
            packageMode: packageMode,
            title: draft.title,
            selections: _bookingSelections(draft),
            visitWhen: '$date · ${selected.first.label}',
            subtotal: _voucher?.subtotal ?? _subtotal,
            tax: _voucher?.tax ?? _tax,
            total: _voucher?.total ?? _total,
            originalTotal: _originalTotal,
            voucher: _voucher,
          ),
        );
        if (agreed != true || !active()) return;
      }
      if (!packageMode &&
          !meetsBookingLeadTime(
            _day,
            selected.first.label,
            now: widget.now(),
          )) {
        await replaceExpiredTime();
        return;
      }
      final freshServices = packageMode
          ? await _freshPackageServices()
          : <Map<String, dynamic>>[];
      if (!active()) return;
      if (packageMode &&
          _packageSignature(freshServices) !=
              _packageSignature(_packageServices)) {
        await _loadTimes(suggest: false);
        if (!active()) return;
        throw ApiException('confirm.packageChanged'.tr);
      }
      final freshSlots = await _availableSlots(
        _day,
        _availabilityServices(draft, freshServices),
      );
      if (!active()) return;
      if (!freshSlots.any(
        (slot) =>
            slot.open &&
            slot.timeRange == range &&
            normalizedBookingTime(slot.label) ==
                normalizedBookingTime(selected.first.label),
      )) {
        await replaceExpiredTime(freshSlots);
        return;
      }
      final names = address == null ? null : _names(address);
      final note = _note.text.trim();
      final payload = <String, dynamic>{
        if (_requiresAddress && address != null) ...{
          'addressId': int.tryParse(address.id) ?? address.id,
          'phoneCountryCode': address.dialCode,
          'phone': address.phone,
          'serviceAddress': address.line.isEmpty
              ? address.formattedLine
              : address.line,
          'building': address.building,
          'roomNo': address.unit,
          'community': address.community.isEmpty
              ? address.title
              : address.community,
          'remark': [
            address.access,
            note,
          ].where((s) => s.isNotEmpty).join('\n'),
          if (address.latitude != null) 'latitude': address.latitude,
          if (address.longitude != null) 'longitude': address.longitude,
          'category': address.label == 'other' ? 'others' : address.label,
          'fullName': names!.full,
          'firstName': names.first,
          'lastName': names.last,
        },
        'serviceTime': date,
        'timeRange': range,
        'paymentMethod': 'stripe',
        if (!packageMode && draft.skuDetail['packageSkuId'] != null)
          'packageSkuId': apiId('${draft.skuDetail['packageSkuId']}'),
      };
      if (!active()) return;
      if (draft.skuDetail['packageVisit'] == true) {
        await Get.find<OrderRepository>().fulfillPackage({
          if (!packageMode) ...payload,
          'orderNo': draft.skuDetail['orderNo'],
          'serviceDate': date,
          'timeRange': range,
          if (!packageMode && draft.skuDetail['skuId'] != null)
            'skuId': draft.skuDetail['skuId'],
          if (packageMode && _requiresAddress && address != null) ...{
            'firstName': names!.first,
            'lastName': names.last,
            'phone': normalizeDialedPhone(address.phone, address.dialCode),
            for (final key in [
              'serviceAddress',
              'building',
              'roomNo',
              'community',
              'remark',
            ])
              key: payload[key],
          },
        });
        if (!active()) return;
        final syncAddress = _requiresAddress;
        showToast('fulfillment.bookingSucceeded'.tr);
        if (draft.packageVisitNumber != null) {
          Get.back(result: true);
          await refreshOrders(syncAddress: syncAddress);
          return;
        }
        Get.until(
          (route) => route.settings.name == AppRoutes.shell || route.isFirst,
        );
        if (Get.isRegistered<ShellController>()) {
          await Get.find<ShellController>().openOrders(2);
        }
        await refreshOrders(syncAddress: syncAddress);
      } else if (draft.pays) {
        final orders = Get.find<OrderRepository>();
        var orderId = draft.orderId ?? _createdOrderId;
        if (draft.mode == 'book' && orderId == null) {
          orderId = await orders.place({
            ...draft.skuDetail,
            if (_voucher case final voucher?) 'couponCode': voucher.code,
          });
          if (!active()) return;
          _createdOrderId = orderId;
        }
        if (draft.opensPackageCheckout && orderId == null) {
          orderId = await orders.placePackage(
            '${draft.skuDetail['packageId']}',
            selections: mapList(draft.skuDetail['packageSelections']),
            couponCode: _voucher?.code,
          );
          draft.onOrderCreated?.call(orderId);
          if (!active()) return;
          _createdOrderId = orderId;
        }
        if (orderId == null || orderId.isEmpty) {
          throw ApiException('flow.placeFailed'.tr);
        }
        if (draft.opensPackageCheckout &&
            !await _reviewCreatedPackage(
              draft,
              orderId,
              freshServices,
              active,
            )) {
          return;
        }
        final expected = _voucher?.total ?? _total;
        final tabby = expected == 0 ? null : TabbyCheckout.forOrder(orderId);
        var availability = draft.orderId != null || _savedVisit != null
            ? await tabby?.availability()
            : null;
        if (!active()) return;
        final hasActiveTabby = availability?.active == true;
        final visit = {...payload, 'orderId': apiId(orderId)};
        if (!hasActiveTabby && !mapEquals(visit, _savedVisit)) {
          await orders.saveVisit(visit);
          if (!active()) return;
          _savedVisit = visit;
          if (availability?.available != true) availability = null;
        }
        availability ??= await tabby?.availability();
        if (!active()) return;
        TabbyChoice? decision;
        if (tabby != null &&
            availability != null &&
            (availability.available || availability.active)) {
          if (!mounted) return;
          decision = await chooseTabbyPayment(
            context,
            checkout: tabby,
            availability: hasActiveTabby
                ? const TabbyAvailability(available: false, active: true)
                : availability,
            reviewedAmount: expected,
          );
          if (!active() || decision == null) return;
        }
        final bool paid;
        final num? payable;
        if (decision?.paid == true) {
          paid = true;
          payable = decision!.amount;
        } else {
          if (hasActiveTabby && !mapEquals(visit, _savedVisit)) {
            await orders.saveVisit(visit);
            if (!active()) return;
            _savedVisit = visit;
          }
          final launch = await orders.startPay(
            orderId,
            zeroPrice: expected == 0,
          );
          if (!active()) return;
          payable = launch.amount;
          if (payable == null || aedFils(payable) == null) {
            throw ApiException('summary.quoteFailed'.tr);
          }
          if (!launch.paid && aedFils(expected) != aedFils(payable)) {
            setState(() {
              _voucher = null;
              _subtotal = null;
              _tax = null;
              _total = payable;
              _error = 'summary.priceUpdated'.tr;
            });
            return;
          }
          paid =
              launch.paid ||
              await Get.toNamed(AppRoutes.pay, arguments: launch) == true;
        }
        if (!active()) return;
        final cart = Get.find<CartRepository>();
        if (paid) {
          final usedExistingVisit = hasActiveTabby && decision?.paid == true;
          Get.offNamed(
            AppRoutes.confirmed,
            arguments: PaymentConfirmation(
              orderIds: [orderId],
              accountIdentity: auth.sessionIdentity,
              amountPaid: payable,
              title: draft.title,
              visitWhen: usedExistingVisit
                  ? null
                  : '$date · ${selected.first.label}',
              address: _requiresAddress && !usedExistingVisit
                  ? address?.formattedLine
                  : null,
            ),
          );
          unawaited(cart.load());
          unawaited(refreshOrders());
        } else {
          await Future.wait([refreshOrders(), cart.load()]);
        }
      } else {
        final cart = Get.find<CartRepository>();
        if (draft.addsPackageToCart) {
          final packageId = bookingPositiveId(draft.skuDetail['packageId']);
          if (packageId == null) throw ApiException('pkg.unavailable'.tr);
          await cart.add({
            ...payload,
            'packageId': apiId(packageId),
            'packageSelections': mapList(draft.skuDetail['packageSelections']),
          });
          if (!active()) return;
          await cart.load();
          if (!active()) return;
          showToast('pkg.added'.tr);
          Get.until(
            (route) => route.settings.name == AppRoutes.shell || route.isFirst,
          );
          if (Get.isRegistered<ShellController>()) {
            Get.find<ShellController>().go(1);
          }
          return;
        }
        if (draft.schedulesCartPackage) {
          final itemId = draft.cartItemId;
          final packageId = bookingPositiveId(draft.skuDetail['packageId']);
          if (itemId == null || packageId == null) {
            throw ApiException('cart.changed'.tr);
          }
          final replacement = await cart.savePackageVisit(
            itemId,
            payload,
            packageId: packageId,
            selections: mapList(draft.skuDetail['packageSelections']),
          );
          if (active()) Get.back<String>(result: replacement);
          return;
        }
        final service = {...payload, 'skuDetail': draft.skuDetail};
        final previous = draft.cartItemId;
        if (previous != null && previous.isNotEmpty) {
          final replacement = await cart.replaceServiceVisit(previous, service);
          if (active()) {
            showToast('cart.visitUpdated'.tr);
            Get.back<String>(result: replacement);
          }
          return;
        }
        await cart.add(service);
        if (!active()) return;
        await cart.load();
        if (!active()) return;
        showToast('cart.added'.tr);
        Get.until(
          (route) => route.settings.name == AppRoutes.shell || route.isFirst,
        );
        if (Get.isRegistered<ShellController>()) {
          Get.find<ShellController>().go(1);
        }
      }
    } on ApiException catch (error) {
      if (mounted &&
          revision == auth.revision &&
          identical(session, auth.session.value)) {
        setState(() => _error = error.message);
      }
    } catch (_) {
      if (mounted &&
          revision == auth.revision &&
          identical(session, auth.session.value)) {
        setState(() => _error = 'flow.placeFailed'.tr);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _refreshCutoff();
      }
    }
  }

  void _goHome() {
    Get.until(
      (route) => route.settings.name == AppRoutes.shell || route.isFirst,
    );
    if (Get.currentRoute != AppRoutes.shell) {
      Get.offAllNamed(AppRoutes.shell);
    } else if (Get.isRegistered<ShellController>()) {
      Get.find<ShellController>().go(0);
    }
  }

  Future<void> _pickTime(List<BookingSlot> openSlots) async {
    final request = _slotRequest;
    final choice = await showModalBottomSheet<int>(
      context: context,
      builder: (context) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text('confirm.slot'.tr, style: AppText.title),
                  ),
                  IconButton(
                    tooltip: MaterialLocalizations.of(context)
                        .closeButtonTooltip,
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final slot in openSlots)
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                      ),
                      title: Text(slot.label),
                      selected: _timeRange == slot.timeRange,
                      trailing: _timeRange == slot.timeRange
                          ? const Icon(Icons.check_rounded)
                          : null,
                      onTap: () => Navigator.pop(context, slot.timeRange),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !_isCurrentSlotRequest(request) || _busy) return;
    _refreshCutoff();
    if (!_isCurrentSlotRequest(request)) return;
    final match = _slots.where((slot) => slot.timeRange == choice);
    if (match.isEmpty) return;
    setState(() {
      _timeRange = choice;
      _slotLabel = match.first.label;
      if (_error == 'flow.needSlot'.tr || _error == 'confirm.slotChanged'.tr) {
        _error = null;
      }
    });
  }

  Widget _header(BuildContext context, {String? title}) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: IconButton(
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: _busy || _promoBusy ? null : Get.back,
                icon: const Icon(HourxIcons.back, size: 22),
                color: const Color(0xFF172033),
              ),
            ),
          ),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title ?? 'confirm.pageTitle'.tr,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFF172033),
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  height: 1.2,
                ),
              ),
            ),
          ),
          SizedBox(
            width: 72,
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: OutlinedButton(
                onPressed: _busy || _promoBusy ? null : _goHome,
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF20334B),
                  backgroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  minimumSize: const Size(0, 44),
                  side: const BorderSide(color: Color(0xFFDBE3EC)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (MediaQuery.textScalerOf(context).scale(12) <= 13 &&
                        Directionality.of(context) == TextDirection.ltr) ...[
                      const Icon(HourxIcons.home, size: 16),
                      const SizedBox(width: 4),
                    ],
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'nav.home'.tr,
                          maxLines: 1,
                          style: AppText.label.copyWith(
                            color: const Color(0xFF20334B),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) =>
      PopScope(canPop: !_busy && !_promoBusy, child: _buildPage(context));

  Widget _buildPage(BuildContext context) {
    final draft = _draft;
    if (draft == null) {
      return const MissingScaffold();
    }
    if (_sessionInvalid) {
      return Scaffold(
        backgroundColor: const Color(0xFFF3F5F7),
        body: SafeArea(
          child: Column(
            children: [
              _header(context),
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'auth.sessionChanged'.tr,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final book = Get.find<AddressBook>();
    final signedIn = Get.find<AuthController>().isLoggedIn;
    final total = _voucher?.total ?? _total;
    final packageMode = draft.skuDetail['packageMode'] == true;
    final packageVisit = draft.skuDetail['packageVisit'] == true;
    final free = !packageVisit && total == 0;
    final lastServiceDay = _lastPackageServiceDay;
    final packageDeadlineText = lastServiceDay == null
        ? 'confirm.packageValidity'.tr
        : (packageVisit
                  ? 'confirm.packageExpiry'
                  : 'confirm.packageExpiryEstimate')
              .trParams({'date': _stamp(lastServiceDay)});
    final openSlots = _slots
        .where((slot) => slot.open && slot.timeRange != null)
        .toList();
    final slotError =
        _availabilityError ??
        (_nextDateCheckFailed ? 'confirm.nextDateFailed'.tr : null);
    final submitBlocked =
        _busy ||
        _promoBusy ||
        ((signedIn || packageMode) && openSlots.isEmpty) ||
        (draft.schedulesCartPackage && _timeRange == null) ||
        (signedIn && (_loadingSlots || _searchingNextDate || _loadingAddress));
    final narrowScreen = MediaQuery.sizeOf(context).width <= 360;
    return Scaffold(
      backgroundColor: const Color(0xFFF3F5F7),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _header(
              context,
              title: switch (draft.packageVisitNumber) {
                final number? => 'fulfillment.scheduleVisit'.trParams({
                  'count': '$number',
                }),
                null => free ? 'confirm.title'.tr : null,
              },
            ),
            if (_error != null)
              Semantics(
                liveRegion: true,
                child: Container(
                  width: double.infinity,
                  color: const Color(0xFFFFF1F2),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      color: Color(0xFFB91C1C),
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                children: [
                  if (_requiresAddress) ...[
                    _Card(
                      icon: Icons.location_on_outlined,
                      title: 'confirm.contactHeading'.tr,
                      child: Obx(() {
                        book.saved.length;
                        final addressLoadError = book.error.value;
                        final selectedId = book.selectedId.value;
                        final selected = _pendingGuestAddress ?? book.selected;
                        final items = [?_pendingGuestAddress, ...book.saved];
                        if (_loadingAddress && items.isEmpty) {
                          return Text(
                            'confirm.loadingAddress'.tr,
                            style: const TextStyle(color: Color(0xFF64748B)),
                          );
                        }
                        if (addressLoadError != null && selected == null) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(addressLoadError),
                              TextButton.icon(
                                onPressed: _busy || _loadingAddress
                                    ? null
                                    : _loadAddress,
                                icon: const Icon(Icons.refresh),
                                label: Text('common.retry'.tr),
                              ),
                            ],
                          );
                        }
                        if (items.isEmpty || selected == null) {
                          return _EmptyAddress(
                            onAdd: () async {
                              if (_busy) return;
                              if (items.isEmpty) {
                                await _openEditor(null);
                              } else {
                                await Get.toNamed(AppRoutes.addresses);
                                if (mounted) setState(() {});
                              }
                            },
                          );
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'confirm.serviceAddress'.tr,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 8),
                            _AddressRow(
                              item: selected,
                              selected: true,
                              trailing: Icon(
                                _addressOpen
                                    ? Icons.expand_less
                                    : Icons.chevron_right,
                                color: const Color(0xFF94A3B8),
                              ),
                              onTap: () {
                                if (!_busy) {
                                  setState(() => _addressOpen = !_addressOpen);
                                }
                              },
                            ),
                            if (_addressOpen) ...[
                              const SizedBox(height: 8),
                              for (final item in items)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: _AddressRow(
                                    item: item,
                                    selected: item.id == selectedId,
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (item.id == selectedId)
                                          const Icon(
                                            Icons.check,
                                            size: 16,
                                            color: Color(0xFF05152B),
                                          ),
                                        IconButton(
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () => _delete(item),
                                          icon: const Icon(
                                            Icons.delete_outline,
                                            size: 18,
                                          ),
                                        ),
                                      ],
                                    ),
                                    onTap: () {
                                      if (_busy) return;
                                      _pendingGuestAddress = null;
                                      book.select(item.id);
                                      setState(() => _addressOpen = false);
                                    },
                                  ),
                                ),
                              TextButton(
                                onPressed: () => _openEditor(selected),
                                child: Text('confirm.editSelected'.tr),
                              ),
                              TextButton(
                                onPressed: () => _openEditor(null),
                                child: Text('confirm.addAnother'.tr),
                              ),
                            ],
                          ],
                        );
                      }),
                    ),
                    const SizedBox(height: 12),
                  ],
                  _Card(
                    icon: Icons.shopping_bag_outlined,
                    title: 'confirm.summary'.tr,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _OrderSummary(
                          title: draft.title,
                          imageUrl: draft.imageUrl,
                          subtotal: _voucher?.subtotal ?? _subtotal,
                          tax: _voucher?.tax ?? _tax,
                          total: total,
                          originalSubtotal: _originalSubtotal,
                          originalTotal: _originalTotal,
                          voucher: _voucher,
                          promo: _canEditPromo
                              ? VoucherCode(
                                  checkout: true,
                                  enabled: !_busy && !_promoBusy,
                                  selectionKey:
                                      '${draft.mode}:${draft.orderId}:${draft.spuId}',
                                  quote: _voucher,
                                  beforeOpen: () async {
                                    if (Get.find<AuthController>().isLoggedIn) {
                                      return true;
                                    }
                                    return ensureLogin();
                                  },
                                  verify: _verifyPromo,
                                  onChanged: (value) {
                                    final previous = _voucher;
                                    final orderId = _payableOrderId;
                                    setState(() => _voucher = value);
                                    if (value == null && orderId != null) {
                                      unawaited(_clearPromo(orderId, previous));
                                    }
                                  },
                                )
                              : null,
                          selections: _bookingSelections(draft),
                          showAmounts: !packageVisit,
                        ),
                        if (draft.opensPackageCheckout &&
                            _createdOrderId == null)
                          TextButton.icon(
                            key: const ValueKey(
                              'checkout-edit-package-options',
                            ),
                            onPressed: _busy || _promoBusy ? null : Get.back,
                            icon: const Icon(Icons.edit_outlined, size: 17),
                            label: Text('pkg.changeOptions'.tr),
                          ),
                        if (packageVisit)
                          for (final service in _packageServices)
                            if ('${service['lockedAddress'] ?? ''}'.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text(
                                  '${service['name']}: ${service['lockedAddress']}',
                                ),
                              )
                            else if (draft.skuDetail['packageMode'] ==
                                true) ...[
                              const SizedBox(height: 8),
                              Text(
                                'pkg.firstAllServices'.tr,
                                style: AppText.body,
                              ),
                            ],
                        if (draft.scopeHtml.isNotEmpty)
                          ExpansionTile(
                            tilePadding: EdgeInsets.zero,
                            title: Text('summary.scope'.tr),
                            children: [RichHtmlView(draft.scopeHtml)],
                          ),
                        if (draft.noticeHtml.isNotEmpty)
                          ExpansionTile(
                            tilePadding: EdgeInsets.zero,
                            title: Text('summary.notice'.tr),
                            children: [RichHtmlView(draft.noticeHtml)],
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  _Card(
                    icon: Icons.schedule,
                    title: packageMode && !packageVisit
                        ? 'confirm.packageFirstWhen'.tr
                        : 'confirm.when'.tr,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (packageMode) ...[
                          Text(
                            packageDeadlineText,
                            key: const ValueKey('package-last-service-day'),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 8),
                        ],
                        _SchedulePickers(
                          stacked: narrowScreen,
                          date: _PickerBox(
                            icon: Icons.calendar_today_outlined,
                            value: _stamp(_day),
                            onTap: _lastSearchDate.isBefore(_firstSearchDate)
                                ? null
                                : _pickDate,
                          ),
                          time: _PickerBox(
                            icon: Icons.access_time,
                            showDropdown: true,
                            value:
                                _slotLabel ??
                                (_loadingSlots || _searchingNextDate
                                    ? 'checkout.loadingTimes'.tr
                                    : openSlots.isEmpty && slotError == null
                                    ? 'checkout.noTimes'.tr
                                    : 'checkout.selectTime'.tr),
                            onTap: _busy || _loadingSlots || openSlots.isEmpty
                                ? null
                                : () => _pickTime(openSlots),
                          ),
                        ),
                        if (_loadingSlots)
                          const Padding(
                            padding: EdgeInsets.only(top: 12),
                            child: LinearProgressIndicator(),
                          )
                        else if (slotError != null) ...[
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(slotError, textAlign: TextAlign.center),
                          ),
                          TextButton.icon(
                            onPressed: _busy
                                ? null
                                : _nextDateCheckFailed
                                ? _findNextDate
                                : _loadTimes,
                            icon: const Icon(Icons.refresh),
                            label: Text('confirm.refreshTimes'.tr),
                          ),
                        ] else if (openSlots.isEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Semantics(
                              liveRegion: true,
                              child: Text(
                                _emptyAvailabilityMessage,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Color(0xFF64748B),
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                          if (_searchingNextDate)
                            const Padding(
                              padding: EdgeInsets.only(top: 12),
                              child: LinearProgressIndicator(),
                            )
                          else if ((_searchedThrough ?? _day).isBefore(
                            _lastSearchDate,
                          ))
                            TextButton.icon(
                              onPressed: _busy ? null : _findNextDate,
                              icon: const Icon(Icons.event_available),
                              label: Text('confirm.findNextDate'.tr),
                            ),
                        ],
                        if (!packageVisit) ...[
                          const SizedBox(height: 10),
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              'flow.policy'.tr,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          Text(
                            free
                                ? 'receipt.freePolicy'.tr
                                : 'receipt.policySummary'.tr,
                            style: const TextStyle(
                              color: Color(0xFF64748B),
                              fontSize: 12,
                            ),
                          ),
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: TextButton(
                              onPressed: openBookingPolicy,
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.zero,
                                visualDensity: VisualDensity.compact,
                              ),
                              child: Text('summary.readPolicy'.tr),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (_requiresAddress) ...[
                    const SizedBox(height: 12),
                    _Card(
                      icon: Icons.notes_outlined,
                      title: 'confirm.note'.tr,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'checkout.noteLabel'.tr,
                            style: const TextStyle(fontSize: 12),
                          ),
                          const SizedBox(height: 6),
                          TextField(
                            controller: _note,
                            minLines: 3,
                            maxLines: 4,
                            decoration: InputDecoration(
                              hintText: 'confirm.noteHint'.tr,
                              filled: true,
                              fillColor: const Color(0xFFF4F6F8),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(
                                  color: Color(0xFFE2E8F0),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Material(
              color: Colors.white,
              elevation: 8,
              shape: const RoundedRectangleBorder(
                side: BorderSide(color: Color(0xFFE0E5EC)),
                borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
              ),
              child: SafeArea(
                top: false,
                minimum: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                child: free && draft.pays
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ZeroPriceTotal(
                            label: 'confirm.total'.tr,
                            original: _originalTotal,
                            showHint: false,
                          ),
                          const SizedBox(height: 10),
                          FilledButton(
                            onPressed: submitBlocked ? null : _submit,
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.ink,
                              minimumSize: const Size(0, 50),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: Text(
                              _busy
                                  ? 'confirm.working'.tr
                                  : signedIn
                                  ? 'confirm.title'.tr
                                  : 'confirm.signInContinue'.tr,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                              ),
                            ),
                          ),
                        ],
                      )
                    : Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                flex: 4,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      packageVisit
                                          ? 'orders.bookVisit'.tr
                                          : 'confirm.total'.tr,
                                      style: const TextStyle(
                                        color: Color(0xFF64748B),
                                        fontSize: 11,
                                      ),
                                    ),
                                    if (free)
                                      ZeroPriceLabel(
                                        original: _originalTotal,
                                        style: AppText.price.copyWith(
                                          fontSize: 18,
                                        ),
                                      )
                                    else if (!packageVisit && total != null)
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          _aed(total),
                                          textDirection: TextDirection.ltr,
                                          maxLines: 1,
                                          style: const TextStyle(
                                            fontSize: 20,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      )
                                    else
                                      Text(
                                        packageVisit
                                            ? 'confirm.inPackage'.tr
                                            : 'summary.amountPending'.tr,
                                        style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                flex: 7,
                                child: FilledButton(
                                  onPressed: submitBlocked ? null : _submit,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFF05152B),
                                    minimumSize: const Size(0, 48),
                                    padding: EdgeInsets.symmetric(
                                      horizontal: narrowScreen ? 10 : 12,
                                      vertical: 8,
                                    ),
                                    shape: const StadiumBorder(),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          _busy
                                              ? 'confirm.working'.tr
                                              : !signedIn
                                              ? 'confirm.signInContinue'.tr
                                              : packageVisit
                                              ? 'confirm.bookVisit'.tr
                                              : draft.schedulesCartPackage
                                              ? 'cart.saveFirstVisit'.tr
                                              : draft.pays
                                              ? 'confirm.paySecure'.tr
                                              : draft.cartItemId != null
                                              ? 'cart.saveServiceVisit'.tr
                                              : 'confirm.toCart'.tr,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: narrowScreen ? 11.5 : 13,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Icon(
                                        packageVisit
                                            ? Icons.calendar_today_outlined
                                            : draft.pays
                                            ? Icons.shield_outlined
                                            : Icons.shopping_cart_outlined,
                                        size: 15,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              const Spacer(flex: 4),
                              const SizedBox(width: 10),
                              Expanded(
                                flex: 7,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      packageVisit
                                          ? Icons.schedule
                                          : free
                                          ? Icons.check_circle_outline
                                          : Icons.shield_outlined,
                                      size: 11,
                                      color: const Color(0xFF62748E),
                                    ),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        packageVisit
                                            ? 'confirm.dubaiTime'.tr
                                            : free
                                            ? 'pay.noPaymentRequired'.tr
                                            : 'confirm.ssl'.tr,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          color: Color(0xFF62748E),
                                          fontSize: 9,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<CheckoutSelection> _bookingSelections(CheckoutDraft draft) =>
      _packageServices.isEmpty
      ? draft.selections
      : describePurchasedPackageServices(_packageServices);
}

class _PolicySheet extends StatefulWidget {
  const _PolicySheet({
    required this.packageVisit,
    required this.packageMode,
    required this.title,
    required this.selections,
    required this.visitWhen,
    required this.subtotal,
    required this.tax,
    required this.total,
    required this.originalTotal,
    required this.voucher,
  });
  final bool packageVisit;
  final bool packageMode;
  final String title;
  final List<CheckoutSelection> selections;
  final String visitWhen;
  final num? subtotal;
  final num? tax;
  final num? total;
  final num? originalTotal;
  final VoucherQuote? voucher;

  @override
  State<_PolicySheet> createState() => _PolicySheetState();
}

class _PolicySheetState extends State<_PolicySheet> {
  var _agreed = false;

  @override
  Widget build(BuildContext context) {
    final selectionMeta = widget.selections
        .map((item) => item.value.trim())
        .where((item) => item.isNotEmpty)
        .join(' / ');
    final visit = widget.visitWhen.trim();
    final meta = [
      if (selectionMeta.isNotEmpty) selectionMeta,
      if (visit.isNotEmpty) '$visit · ${'flow.dubaiTime'.tr}',
    ].join('\n');
    final subtotal = widget.voucher?.subtotal ?? widget.subtotal;
    final tax = widget.voucher?.tax ?? widget.tax;
    final total = widget.voucher?.total ?? widget.total;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.92,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: BookingPolicyPanel(
            agreed: _agreed,
            onAgreed: (value) => setState(() => _agreed = value),
            packageVisit: widget.packageVisit,
            includesPackage: widget.packageMode && total == 0,
            free: !widget.packageVisit && total == 0,
            originalTotal: widget.originalTotal,
            showSummary: !widget.packageVisit,
            lines: [
              if (widget.title.trim().isNotEmpty)
                BookingPolicyLine(
                  title: widget.title,
                  meta: meta,
                  amount: subtotal == null
                      ? ''
                      : 'AED ${subtotal.toStringAsFixed(2)}',
                ),
            ],
            subtotal: subtotal == null
                ? null
                : 'AED ${subtotal.toStringAsFixed(2)}',
            tax: tax == null ? null : 'AED ${tax.toStringAsFixed(2)}',
            total: total == null ? null : 'AED ${total.toStringAsFixed(2)}',
            continueLabel: widget.packageVisit
                ? 'confirm.bookVisit'.tr
                : total == 0
                ? 'confirm.title'.tr
                : 'policy.continuePay'.tr,
            onContinue: () => Navigator.pop(context, true),
          ),
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.icon, required this.title, required this.child});

  final IconData icon;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE8EEF5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0xFFEDF4FB),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 16, color: const Color(0xFF05152B)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _OrderSummary extends StatelessWidget {
  const _OrderSummary({
    required this.title,
    required this.imageUrl,
    required this.subtotal,
    required this.tax,
    required this.total,
    required this.originalSubtotal,
    required this.originalTotal,
    required this.voucher,
    required this.promo,
    required this.selections,
    required this.showAmounts,
  });

  final String title;
  final String? imageUrl;
  final num? subtotal;
  final num? tax;
  final num? total;
  final num? originalSubtotal;
  final num? originalTotal;
  final VoucherQuote? voucher;
  final Widget? promo;
  final List<CheckoutSelection> selections;
  final bool showAmounts;

  @override
  Widget build(BuildContext context) {
    final image = imageUrl;
    final thumbnailSize =
        MediaQuery.sizeOf(context).width <= 360 ||
            MediaQuery.textScalerOf(context).scale(14) > 17
        ? 64.0
        : 88.0;
    const placeholder = Center(
      child: Icon(Icons.home_outlined, size: 25, color: Color(0xFF20334B)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFF6F8FA),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: thumbnailSize,
                height: thumbnailSize,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: const Color(0xFFEDF4FB),
                ),
                child: ExcludeSemantics(
                  child: image == null || image.isEmpty
                      ? placeholder
                      : Image.network(
                          image,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => placeholder,
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Color(0xFF172033),
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (selections.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      for (final option in selections)
                        Text(
                          option.label.isEmpty
                              ? option.value
                              : '${option.label}: ${option.value}',
                          style: const TextStyle(
                            color: Color(0xFF687588),
                            fontSize: 12,
                          ),
                        ),
                    ],
                    if (showAmounts && subtotal != null && total != 0) ...[
                      const SizedBox(height: 12),
                      Text(
                        _aed(subtotal!),
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(
                          color: Color(0xFF172033),
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        if (promo != null) ...[const SizedBox(height: 12), promo!],
        if (showAmounts) ...[
          const Divider(height: 24, color: Color(0xFFEDF0F3)),
          if (total == 0 && originalTotal == null && originalSubtotal != null)
            Row(
              children: [
                Expanded(
                  child: Text('confirm.subtotal'.tr, style: AppText.label),
                ),
                Flexible(
                  flex: 2,
                  child: ZeroPriceLabel(
                    original: originalSubtotal,
                    style: AppText.label,
                  ),
                ),
              ],
            )
          else if (subtotal != null)
            _priceLine('confirm.subtotal'.tr, _aed(subtotal!)),
          if (voucher case final applied? when promo == null)
            _priceLine(
              '${'voucher.discount'.tr} (${applied.code})',
              '−${_aed(applied.discount)}',
              discount: true,
            ),
          if (tax != null) _priceLine('checkout.vat'.tr, _aed(tax!)),
          if (total != null) ...[
            const Divider(height: 18, color: Color(0xFFDFE4EA)),
            if (total == 0)
              ZeroPriceTotal(label: 'confirm.total'.tr, original: originalTotal)
            else
              _priceLine('confirm.total'.tr, _aed(total!), total: true),
          ],
          if (total != 0 && (subtotal == null || tax == null))
            Text(
              'cart.taxPending'.tr,
              style: const TextStyle(color: Color(0xFF687588), fontSize: 11),
            ),
        ],
      ],
    );
  }

  Widget _priceLine(
    String label,
    String value, {
    bool total = false,
    bool discount = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: HourxAmountRow(
        label: label,
        amount: value,
        labelStyle: AppText.label.copyWith(
          color: total ? AppColors.ink : AppColors.mist,
          fontSize: total ? 14 : 12,
          fontWeight: total ? FontWeight.w800 : FontWeight.w500,
        ),
        amountStyle: AppText.label.copyWith(
          color: total
              ? AppColors.ink
              : discount
              ? const Color(0xFF0F7A4A)
              : AppColors.mist,
          fontSize: total ? 16 : 12,
          fontWeight: total ? FontWeight.w900 : FontWeight.w500,
        ),
      ),
    );
  }
}

class _AddressRow extends StatelessWidget {
  const _AddressRow({
    required this.item,
    required this.selected,
    required this.onTap,
    this.trailing,
  });

  final SavedAddress item;
  final bool selected;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final icon = item.category == 'office'
        ? Icons.apartment_outlined
        : item.category == 'other'
        ? Icons.place_outlined
        : Icons.home_outlined;
    final phone = item.phoneLabel.isEmpty ? null : item.phoneLabel;
    return Material(
      color: selected ? const Color(0xFFF5F8FB) : Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          constraints: const BoxConstraints(minHeight: 88),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE2E7ED)),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0xFFEDF5FF),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, size: 20, color: const Color(0xFF1769C2)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'addr.${item.category}'.tr,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      [item.contactName, ?phone].join(' · '),
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF334155),
                      ),
                    ),
                    Text(
                      item.formattedLine,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyAddress extends StatelessWidget {
  const _EmptyAddress({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Icon(Icons.location_on_outlined, color: Color(0xFF94A3B8)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'confirm.emptyTitle'.tr,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              Text(
                'confirm.emptyBody'.tr,
                style: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
              ),
            ],
          ),
        ),
        TextButton(onPressed: onAdd, child: Text('confirm.add'.tr)),
      ],
    );
  }
}

class _SchedulePickers extends StatelessWidget {
  const _SchedulePickers({
    required this.stacked,
    required this.date,
    required this.time,
  });

  final bool stacked;
  final Widget date;
  final Widget time;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      fontSize: 12,
      color: Color(0xFF45546A),
      fontWeight: FontWeight.w600,
    );
    final dayLabel = Text('confirm.date'.tr, style: style);
    final timeLabel = Text('confirm.slot'.tr, style: style);
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          dayLabel,
          const SizedBox(height: 6),
          date,
          const SizedBox(height: 12),
          timeLabel,
          const SizedBox(height: 6),
          time,
        ],
      );
    }
    // Match both rows even when only one localized label or value wraps.
    return Table(
      columnWidths: const {1: FixedColumnWidth(8)},
      defaultVerticalAlignment: TableCellVerticalAlignment.intrinsicHeight,
      children: [
        TableRow(children: [dayLabel, const SizedBox.shrink(), timeLabel]),
        const TableRow(
          children: [SizedBox(height: 6), SizedBox.shrink(), SizedBox.shrink()],
        ),
        TableRow(children: [date, const SizedBox.shrink(), time]),
      ],
    );
  }
}

class _PickerBox extends StatelessWidget {
  const _PickerBox({
    required this.icon,
    required this.value,
    required this.onTap,
    this.showDropdown = false,
  });

  final IconData icon;
  final String value;
  final VoidCallback? onTap;
  final bool showDropdown;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFF4F6F8),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
          child: Row(
            children: [
              Icon(icon, size: 16, color: const Color(0xFF62748E)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  value,
                  style: const TextStyle(
                    color: Color(0xFF172033),
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
              if (showDropdown) const Icon(Icons.expand_more, size: 15),
            ],
          ),
        ),
      ),
    );
  }
}

String _aed(num value) => 'AED ${value.toStringAsFixed(2)}';

String _stamp(DateTime day) {
  final month = day.month.toString().padLeft(2, '0');
  final date = day.day.toString().padLeft(2, '0');
  return '${day.year}-$month-$date';
}

({String full, String first, String last}) _names(SavedAddress address) {
  final first = address.firstName.trim().isEmpty
      ? address.contactName
      : address.firstName.trim();
  final last = address.lastName.trim().isEmpty ? '-' : address.lastName.trim();
  final full = [first, if (last != '-') last].join(' ');
  return (full: full, first: first, last: last);
}
