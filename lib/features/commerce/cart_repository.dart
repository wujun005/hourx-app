import 'dart:async';

import 'package:get/get.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/booking/confirmation_rules.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/commerce/payment_issue.dart';
import 'package:hourx_app/features/commerce/voucher_quote.dart';
import 'package:hourx_app/features/orders/order_repository.dart';

class CartLine {
  const CartLine({
    required this.id,
    required this.title,
    required this.when,
    required this.address,
    required this.amount,
    required this.spuId,
    required this.skuDetail,
    this.imageUrl,
    this.options = const [],
    this.addOns = const [],
    this.subtotal,
    this.tax,
    this.hasConfirmedTotal = false,
    this.packageId,
    this.isPackage = false,
    this.packageSelections = const [],
    this.packageItems = const [],
    this.packageSnapshot = const {},
    this.record = const {},
    this.addressId,
    this.remark = '',
    this.serviceDay,
    this.timeRange,
  });

  final String id;
  final String title;
  final String when;
  final String address;
  final num amount;
  final String spuId;
  final Map<String, dynamic> skuDetail;
  final String? imageUrl;
  final List<String> options;
  final List<String> addOns;
  final num? subtotal;
  final num? tax;
  final bool hasConfirmedTotal;
  final String? packageId;
  final bool isPackage;
  final List<Map<String, dynamic>> packageSelections;
  final List<Map<String, dynamic>> packageItems;
  final Map<String, dynamic> packageSnapshot;
  final Map<String, dynamic> record;
  final String? addressId;
  final String remark;
  final DateTime? serviceDay;
  final int? timeRange;

  // Only the server's tax-inclusive quote can make a booking free.
  bool get isFree => hasConfirmedTotal && amount == 0;
  num? get originalSubtotal => _positivePrice(record['originalPrice']);
  num? get originalTotal => _positivePrice(record['originalPriceWithTax']);

  String? get pendingOrderId {
    final id = _text(record['orderId']);
    return (int.tryParse(id ?? '') ?? 0) > 0 ? id : null;
  }

  bool get hasVisitSchedule =>
      serviceDay != null && (timeRange ?? 0) > 0 && address.trim().isNotEmpty;

  bool get needsPackageSchedule => isPackage && _needsVisitSchedule();

  bool get needsServiceSchedule =>
      !isPackage &&
      _needsVisitSchedule(allowLegacyRange: pendingOrderId != null);

  bool _needsVisitSchedule({bool allowLegacyRange = false}) {
    final label = _cartSlotLabel(timeRange, allowLegacyRange: allowLegacyRange);
    final day = serviceDay?.toUtc().add(const Duration(hours: 4));
    return !hasVisitSchedule ||
        label == null ||
        day == null ||
        !meetsBookingLeadTime(day, label);
  }

  bool get canContinuePayment =>
      pendingOrderId != null && !needsPackageSchedule && !needsServiceSchedule;

  Map<String, dynamic>? get voucherRequest {
    if (pendingOrderId != null || isFree) return null;
    if (isPackage) {
      final id = packageId;
      if (id == null) return null;
      return {
        'packageId': int.tryParse(id) ?? id,
        'selections': packageSelections,
      };
    }
    if (spuId.isEmpty) return null;
    return {
      'spuId': int.tryParse(spuId) ?? spuId,
      'specValueIds': skuDetail['specValueIds'] ?? const [],
      'attachItems': skuDetail['attachItems'] ?? const [],
    };
  }
}

class CartRepository extends GetxController {
  CartRepository(
    this._client, {
    this.eagerLoad = true,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final ApiClient _client;
  final bool eagerLoad;
  final DateTime Function() _now;
  static const navigationFreshness = Duration(seconds: 20);
  DateTime? _loadedAt;
  bool _active = false;
  final items = <CartLine>[].obs;
  final selected = <String>{}.obs;
  final loading = false.obs;
  final error = RxnString();
  final checkingOut = false.obs;
  final removing = <String>{}.obs;
  final _replacing = <String>{};
  Worker? _authWorker;
  Worker? _localeWorker;
  Future<void>? _loadFuture;
  Future<PaymentLaunch>? _checkoutFuture;
  ({List<String> ids, String voucher})? _checkoutSelection;
  var _generation = 0;

  int get count => items.length;

  @override
  void onInit() {
    super.onInit();
    _authWorker = ever(
      Get.find<AuthController>().session,
      (_) => _sessionChanged(),
    );
    if (Get.isRegistered<LocaleController>()) {
      _localeWorker = ever(Get.find<LocaleController>().locale, (_) {
        _invalidateList();
        items.assignAll([
          for (final item in items)
            item.record.isEmpty ? item : (_line(item.record) ?? item),
        ]);
        if (eagerLoad || _active) unawaited(load());
      });
    }
    _sessionChanged();
  }

  @override
  void onClose() {
    _authWorker?.dispose();
    _localeWorker?.dispose();
    _generation++;
    super.onClose();
  }

  void _sessionChanged() {
    _generation++;
    _loadFuture = null;
    _loadedAt = null;
    _checkoutFuture = null;
    _checkoutSelection = null;
    items.clear();
    selected.clear();
    removing.clear();
    _replacing.clear();
    error.value = null;
    loading.value = false;
    checkingOut.value = false;
    if ((eagerLoad || _active) && Get.find<AuthController>().isLoggedIn) {
      unawaited(load());
    }
  }

  /// Navigation reuses a recent owner-scoped list. Checkout and explicit refresh
  /// continue to call the server and do not depend on this display-only cache.
  Future<void> ensureFresh() {
    if (_loadedAt != null &&
        error.value == null &&
        !_now().isBefore(_loadedAt!) &&
        _now().difference(_loadedAt!) < navigationFreshness) {
      return Future.value();
    }
    return load();
  }

  Future<void> setActive(bool active) {
    _active = active;
    return active ? ensureFresh() : Future.value();
  }

  void _invalidateList() {
    _generation++;
    _loadFuture = null;
    _loadedAt = null;
    loading.value = false;
  }

  Future<void> load() {
    final auth = Get.find<AuthController>();
    final session = auth.session.value;
    if (!auth.isLoggedIn) return Future.value();
    if (_loadFuture != null) return _loadFuture!;
    final generation = _generation;
    final revision = auth.revision;
    bool current() =>
        !isClosed &&
        generation == _generation &&
        revision == auth.revision &&
        identical(session, auth.session.value);
    loading.value = true;
    error.value = null;
    final future = () async {
      try {
        final rows = mapList(await _client.get('/client/cart/list'));
        if (!current()) return;
        final next = [for (final row in rows) _line(row)]
            .whereType<CartLine>()
            .toList();
        final previousIds = items.map((item) => item.id).toSet();
        final selection = selected.toSet();
        items.assignAll(next);
        selected
          ..clear()
          ..addAll(
            next
                .where(
                  (item) =>
                      !previousIds.contains(item.id) ||
                      selection.contains(item.id),
                )
                .map((item) => item.id),
          );
        _loadedAt = _now();
      } catch (_) {
        if (current()) error.value = 'cart.loadFailed'.tr;
      } finally {
        if (!isClosed &&
            generation == _generation &&
            identical(session, auth.session.value)) {
          loading.value = false;
          _loadFuture = null;
        }
      }
    }();
    _loadFuture = future;
    return future;
  }

  Future<void> add(Map<String, dynamic> payload) async {
    final auth = Get.find<AuthController>();
    final session = auth.session.value;
    final revision = auth.revision;
    if (session == null || !auth.isLoggedIn) {
      throw ApiException('cart.signIn'.tr);
    }
    await _client.postForSession(
      '/client/cart/add',
      payload,
      session: session,
      revision: revision,
    );
    if (!isClosed &&
        revision == auth.revision &&
        identical(session, auth.session.value)) {
      _invalidateList();
    }
  }

  Future<void> addPackage(
    String packageId, {
    List<Map<String, dynamic>> selections = const [],
  }) async {
    final auth = Get.find<AuthController>();
    final session = auth.session.value;
    final revision = auth.revision;
    if (session == null || !auth.isLoggedIn) {
      throw ApiException('cart.signIn'.tr);
    }
    if (packageId.trim().isEmpty) throw ApiException('pkg.unavailable'.tr);
    await _client.postForSession(
      '/client/cart/add',
      {
        'packageId': apiId(packageId),
        if (selections.isNotEmpty) 'packageSelections': selections,
      },
      session: session,
      revision: revision,
    );
    if (isClosed ||
        revision != auth.revision ||
        !identical(session, auth.session.value)) {
      return;
    }
    _invalidateList();
    await load();
  }

  /// Hydrate a service only when editing, preserving the package-only cart shape.
  Future<CartLine?> detail(String id) async {
    final existing = items.firstWhereOrNull((item) => item.id == id);
    if (existing == null || existing.isPackage) return existing;
    final auth = Get.find<AuthController>();
    final session = auth.session.value;
    final revision = auth.revision;
    final generation = _generation;
    if (!auth.isLoggedIn) throw ApiException('cart.signIn'.tr);
    final data = await _client.get(
      '/client/cart/detail',
      query: {'cartItemId': id},
    );
    if (isClosed ||
        generation != _generation ||
        revision != auth.revision ||
        !identical(session, auth.session.value) ||
        !items.any((item) => item.id == id)) {
      return null;
    }
    if (data is! Map) return existing;
    final result = _line({
      ...existing.record,
      ...data.cast<String, dynamic>(),
      'cartItemId': id,
    });
    final index = items.indexWhere((item) => item.id == id);
    if (result != null && index >= 0) items[index] = result;
    return result;
  }

  Future<void> remove(String id) async {
    if (removing.contains(id)) return;
    if (_replacing.contains(id) ||
        _checkoutSelection?.ids.contains(id) == true) {
      throw ApiException('cart.changed'.tr);
    }
    final auth = Get.find<AuthController>();
    final session = auth.session.value;
    final revision = auth.revision;
    if (session == null || !auth.isLoggedIn) {
      throw ApiException('cart.signIn'.tr);
    }
    removing.add(id);
    try {
      await _client.postForSession(
        '/client/cart/delete',
        {'cartItemId': id},
        session: session,
        revision: revision,
      );
      if (isClosed ||
          revision != auth.revision ||
          !identical(session, auth.session.value)) {
        return;
      }
      // A list requested before this deletion must not reinsert the removed row.
      _invalidateList();
      items.removeWhere((item) => item.id == id);
      selected.remove(id);
    } finally {
      if (revision == auth.revision && identical(session, auth.session.value)) {
        removing.remove(id);
      }
    }
  }

  Future<VoucherQuote> verifyCartVoucher(CartLine item, String code) async {
    final request = item.voucherRequest;
    if (request == null) throw ApiException('voucher.unavailable'.tr);
    return verifyVoucher(_client, code, request);
  }

  Future<String> savePackageVisit(
    String cartItemId,
    Map<String, dynamic> visit, {
    required String packageId,
    required List<Map<String, dynamic>> selections,
  }) {
    return _replaceVisit(
      cartItemId,
      {
        ...visit,
        'packageId': apiId(packageId),
        'packageSelections': selections,
      },
      matchesItem: (item) =>
          item.isPackage &&
          item.packageId == packageId &&
          packageCartSelectionsMatch(item.packageSelections, selections),
    );
  }

  Future<String> replaceServiceVisit(
    String cartItemId,
    Map<String, dynamic> visit,
  ) {
    final sku = visit['skuDetail'];
    if (sku is! Map) return Future.error(ApiException('cart.changed'.tr));
    final spuId = _text(sku['spuId']);
    if (spuId == null) return Future.error(ApiException('cart.changed'.tr));
    return _replaceVisit(
      cartItemId,
      visit,
      matchesItem: (item) =>
          !item.isPackage &&
          item.spuId == spuId &&
          _serviceCartSelectionsMatch(item.skuDetail, sku),
    );
  }

  Future<String> _replaceVisit(
    String cartItemId,
    Map<String, dynamic> visit, {
    required bool Function(CartLine) matchesItem,
  }) async {
    final auth = Get.find<AuthController>();
    final session = auth.session.value;
    final revision = auth.revision;
    if (session == null || !auth.isLoggedIn) {
      throw ApiException('cart.signIn'.tr);
    }
    bool current() =>
        !isClosed &&
        revision == auth.revision &&
        identical(session, auth.session.value);
    final previous = items.firstWhereOrNull((item) => item.id == cartItemId);
    if (previous == null ||
        previous.pendingOrderId != null ||
        !matchesItem(previous) ||
        removing.contains(cartItemId) ||
        _checkoutSelection?.ids.contains(cartItemId) == true) {
      throw ApiException('cart.changed'.tr);
    }
    final day = visit['serviceTime'];
    final range = visit['timeRange'];
    final instant = parseServiceDate(day);
    final date = instant?.add(const Duration(hours: 4));
    final label = range is int ? _cartSlotLabel(range) : null;
    if (day is! String ||
        date == null ||
        formatDubaiDay(instant) != day ||
        label == null ||
        !meetsBookingLeadTime(date, label, now: _now())) {
      throw ApiException(
        (previous.isPackage ? 'cart.packageSchedule' : 'flow.needSlot').tr,
      );
    }
    final address = _text(visit['serviceAddress']);
    if (address == null) throw ApiException('flow.needAddress'.tr);
    final knownIds = items.map((item) => item.id).toSet();
    final selectedBeforeRequest = selected.contains(cartItemId);
    if (!_replacing.add(cartItemId)) throw ApiException('cart.changed'.tr);
    try {
      final added = await _client.postForSession(
        '/client/cart/add',
        visit,
        session: session,
        revision: revision,
      );
      if (!current()) throw ApiException('auth.sessionChanged'.tr);
      final replacement = added is Map
          ? _line(added.cast<String, dynamic>())
          : null;
      final newRow =
          replacement != null &&
          !knownIds.contains(replacement.id) &&
          replacement.pendingOrderId == null;
      if (!newRow ||
          !matchesItem(replacement) ||
          !replacement.hasVisitSchedule ||
          replacement.needsPackageSchedule ||
          replacement.needsServiceSchedule ||
          formatDubaiDay(replacement.serviceDay) != day ||
          replacement.timeRange != range ||
          !_cartVisitAddressMatches(replacement.record, visit)) {
        if (newRow) {
          try {
            await _client.postForSession(
              '/client/cart/delete',
              {'cartItemId': replacement.id},
              session: session,
              revision: revision,
            );
          } catch (_) {
            // Refresh to show the actual cart if compensation is unavailable.
          }
        }
        if (current()) {
          _invalidateList();
          await load();
        }
        throw ApiException('cart.changed'.tr);
      }
      try {
        await _client.postForSession(
          '/client/cart/delete',
          {'cartItemId': cartItemId},
          session: session,
          revision: revision,
        );
      } catch (_) {
        if (!current()) rethrow;
        final wasSelected = items.any((item) => item.id == cartItemId)
            ? selected.contains(cartItemId)
            : selectedBeforeRequest;
        _invalidateList();
        await load();
        if (current() &&
            error.value == null &&
            items.any((item) => item.id == replacement.id)) {
          if (!items.any((item) => item.id == cartItemId)) {
            if (wasSelected) {
              selected.add(replacement.id);
            } else {
              selected.remove(replacement.id);
            }
            return replacement.id;
          }
          await remove(replacement.id);
        }
        rethrow;
      }
      if (!current()) throw ApiException('auth.sessionChanged'.tr);
      _invalidateList();
      items.removeWhere((item) => item.id == replacement.id);
      final position = items.indexWhere((item) => item.id == cartItemId);
      final wasSelected = position < 0
          ? selectedBeforeRequest
          : selected.contains(cartItemId);
      if (position >= 0) {
        items[position] = replacement;
      } else {
        items.add(replacement);
      }
      selected.remove(cartItemId);
      if (wasSelected) {
        selected.add(replacement.id);
      } else {
        selected.remove(replacement.id);
      }
      return replacement.id;
    } finally {
      if (current()) _replacing.remove(cartItemId);
    }
  }

  Future<PaymentLaunch> checkout(List<String> ids, {String? couponCode}) {
    final auth = Get.find<AuthController>();
    final session = auth.session.value;
    final revision = auth.revision;
    if (session == null || !auth.isLoggedIn) {
      return Future.error(ApiException('cart.signIn'.tr));
    }
    final validIds = List<String>.unmodifiable(ids.toSet());
    if (validIds.isEmpty) return Future.error(ApiException('cart.empty'.tr));
    final voucher = couponCode?.trim() ?? '';
    if (_checkoutSelection case final selection?) {
      if (_checkoutFuture != null &&
          selection.voucher == voucher &&
          _sameSequence(selection.ids, validIds)) {
        return _checkoutFuture!;
      }
      return Future.error(ApiException('cart.changed'.tr));
    }
    // Never silently turn a reviewed mixed checkout into a smaller order.
    if (_replacing.isNotEmpty ||
        validIds.any(
          (id) => removing.contains(id) || !items.any((item) => item.id == id),
        )) {
      return Future.error(ApiException('cart.changed'.tr));
    }
    if (items.any(
      (item) => validIds.contains(item.id) && item.needsPackageSchedule,
    )) {
      return Future.error(ApiException('cart.packageSchedule'.tr));
    }
    if (items.any(
      (item) => validIds.contains(item.id) && item.needsServiceSchedule,
    )) {
      return Future.error(ApiException('flow.needSlot'.tr));
    }
    if (voucher.isNotEmpty &&
        (validIds.length != 1 ||
            items
                    .firstWhere((item) => item.id == validIds.single)
                    .voucherRequest ==
                null)) {
      return Future.error(ApiException('voucher.unavailable'.tr));
    }
    final reviewed = items.where((item) => validIds.contains(item.id));
    final allFree = reviewed.every((item) => item.isFree);
    final boundOrderIds = reviewed
        .map((item) => item.pendingOrderId)
        .whereType<String>()
        .toList();
    _checkoutSelection = (ids: validIds, voucher: voucher);
    checkingOut.value = true;
    final future = () async {
      try {
        const path = '/client/cart/checkout';
        final body = <String, dynamic>{
          'cartItemIds': validIds,
          'paymentMethod': allFree ? 'ZERO_PRICE' : 'STRIPE',
          'orderSource': 'APP',
          if (!allFree) 'validationUrl': 'https://www.hourxhome.com/h5/#/cart',
          if (voucher.isNotEmpty) 'couponCode': voucher,
        };
        final data = await _client.postForSession(
          path,
          body,
          session: session,
          revision: revision,
        );
        if (revision != auth.revision ||
            !identical(session, auth.session.value)) {
          throw ApiException('cart.signIn'.tr);
        }
        _invalidateList();
        final map = data is Map
            ? data.cast<String, dynamic>()
            : <String, dynamic>{};
        final rawIds = map['orderIds'];
        final orderIds = rawIds is List
            ? rawIds.map(_paymentOrderId).toList()
            : [if (rawIds == null) _paymentOrderId(map['orderId'])];
        if (orderIds.length != validIds.length ||
            orderIds.contains(null) ||
            orderIds.toSet().length != orderIds.length ||
            !boundOrderIds.every(orderIds.contains)) {
          throw ApiException('pay.missing'.tr);
        }
        final amount = BookingAmounts.fromMap({'total': map['totalAmount']})
            .total;
        final payment = map['payment'] ?? map;
        if (amount == null ||
            aedFils(map['totalAmount']) == null ||
            payment is! Map) {
          throw ApiException('pay.missing'.tr);
        }
        final providerAmount = BookingAmounts.fromMap({
          'total': payment['amount'],
        }).total;
        final providerOrderId = _paymentOrderId(payment['orderId']);
        if ([map['currency'], payment['currency']].any(
              (currency) =>
                  currency != null && _text(currency)?.toUpperCase() != 'AED',
            ) ||
            (payment['amount'] != null &&
                (providerAmount == null ||
                    aedFils(payment['amount']) != aedFils(amount))) ||
            (payment['orderId'] != null &&
                (providerOrderId == null ||
                    !orderIds.contains(providerOrderId)))) {
          throw ApiException('pay.missing'.tr);
        }
        final confirmedIds = List<String>.unmodifiable(
          orderIds.whereType<String>(),
        );
        if (amount == 0) {
          if (map['payment'] is! Map || !PaymentLaunch.isPaidZero(payment)) {
            throw ApiException('pay.missing'.tr);
          }
          return PaymentLaunch(
            paid: true,
            clientSecret: '',
            orderId: providerOrderId ?? confirmedIds.first,
            orderIds: confirmedIds,
            amount: 0,
          );
        }
        if ((aedFils(amount) ?? 0) < minimumChargeFils) {
          throw ApiException('pay.minimum'.tr);
        }
        if (allFree ||
            payment['paid'] == true ||
            _text(payment['paymentMethod'])?.toUpperCase() == 'ZERO_PRICE') {
          throw ApiException('pay.missing'.tr);
        }
        return _payment(
          payment,
          providerOrderId: providerOrderId,
          orderIds: confirmedIds,
          amount: amount,
        );
      } catch (_) {
        if (revision == auth.revision &&
            identical(session, auth.session.value)) {
          PaymentIssue.create.report();
        }
        rethrow;
      } finally {
        if (revision == auth.revision &&
            identical(session, auth.session.value)) {
          _checkoutFuture = null;
          _checkoutSelection = null;
          checkingOut.value = false;
        }
      }
    }();
    _checkoutFuture = future;
    return future;
  }
}

bool _sameSequence(List<String> a, List<String> b) =>
    a.length == b.length &&
    Iterable<int>.generate(a.length).every((i) => a[i] == b[i]);

bool _serviceCartSelectionsMatch(Map left, Map right) {
  List<String> specs(Map sku) {
    final ids = sku['specValueIds'];
    return [if (ids is List) ...ids.map((id) => '$id')]..sort();
  }

  List<String> attachments(Map sku) => [
    for (final row in mapList(sku['attachItems']))
      '${row['attachValueId']}:${row['quantity']}',
  ]..sort();
  return _sameSequence(specs(left), specs(right)) &&
      _sameSequence(attachments(left), attachments(right));
}

bool _cartVisitAddressMatches(
  Map<String, dynamic> saved,
  Map<String, dynamic> requested,
) {
  const fields = [
    'addressId',
    'serviceAddress',
    'building',
    'roomNo',
    'community',
    'phoneCountryCode',
    'phone',
    'firstName',
    'lastName',
    'remark',
  ];
  return fields.every(
    (field) => _text(saved[field]) == _text(requested[field]),
  );
}

bool packageCartSelectionsMatch(
  List<Map<String, dynamic>> left,
  List<Map<String, dynamic>> right,
) {
  List<String> signature(List<Map<String, dynamic>> rows) => [
    for (final row in rows)
      '${row['packageItemId']}:${row['spuId']}:${row['skuId']}',
  ]..sort();
  final a = signature(left);
  final b = signature(right);
  return _sameSequence(a, b);
}

String? _paymentOrderId(dynamic value) {
  final id = value is int ? value : int.tryParse(_text(value) ?? '');
  return id != null && id > 0 ? id.toString() : null;
}

PaymentLaunch _payment(
  dynamic data, {
  String? providerOrderId,
  required List<String> orderIds,
  num? amount,
}) {
  final source = data is Map
      ? data.cast<String, dynamic>()
      : <String, dynamic>{};
  final secret = source['clientSecret']?.toString().trim() ?? '';
  final approval =
      (source['approvalUrl'] ?? source['redirectUrl'] ?? source['checkoutUrl'])
          ?.toString()
          .trim() ??
      '';
  final customer = source['customerSessionClientSecret']?.toString().trim();
  final intent = _text(source['paymentIntentId']);
  if ((secret.isEmpty && approval.isEmpty) ||
      (intent != null && !secret.startsWith('${intent}_secret_'))) {
    throw ApiException('pay.missing'.tr);
  }
  return PaymentLaunch(
    clientSecret: secret,
    customerSession: customer == null || customer.isEmpty ? null : customer,
    approvalUrl: approval.isEmpty ? null : approval,
    // In a mixed cart the first row may be free. Stripe is linked to
    // the first paid order, while confirmation still covers every booking.
    orderId: providerOrderId ?? orderIds.firstOrNull,
    orderIds: orderIds,
    amount: amount,
  );
}

num? _positivePrice(dynamic value) {
  final price = value is num ? value : num.tryParse('$value');
  return price != null && price.isFinite && price > 0 ? price : null;
}

CartLine? _line(Map<String, dynamic> row) {
  final id = (row['cartItemId'] ?? row['id'] ?? '').toString();
  if (id.isEmpty) return null;
  final amounts = BookingAmounts.fromMap(row);
  final amount =
      amounts.total ??
      amounts.subtotal ??
      _positivePrice(row['salePrice']) ??
      0;
  final packageId = _text(row['packageId']);
  final isPackage =
      packageId != null ||
      '${row['orderType']}' == '2' ||
      row['packageOrder'] == true;
  final rawSku = row['skuDetail'];
  final productNames = _stringMap(row['productNameI18n']);
  final named = catalogText(
    productNames.isEmpty
        ? _stringMap(row['nameI18n'] ?? row['packageNameI18n'])
        : productNames,
  );
  final specIds = row['specValueIds'];
  final attach = row['attachItems'];
  return CartLine(
    id: id,
    title: named.isEmpty
        ? catalogDisplayText(row['productName']) ??
              catalogDisplayText(row['packageName']) ??
              catalogDisplayText(row['spuName']) ??
              catalogDisplayText(row['packageEnglishName']) ??
              catalogDisplayText(row['spuEnglishName']) ??
              (isPackage ? 'pkg.catalogPackage'.tr : 'orders.service'.tr)
        : named,
    when: _serviceTime(row),
    address:
        [
              row['serviceAddress'],
              row['building'],
              row['roomNo'],
              row['community'],
            ]
            .map((part) => part?.toString().trim() ?? '')
            .where((part) => part.isNotEmpty)
            .join(', '),
    amount: amount,
    subtotal: amounts.total == 0 ? 0 : amounts.subtotal,
    tax: amounts.total == 0 ? 0 : amounts.tax,
    hasConfirmedTotal: amounts.total != null,
    options: bookingOptionLabels(row),
    addOns: bookingOptionLabels(row, addOns: true),
    spuId: (row['spuId'] ?? '').toString(),
    imageUrl: _text(row['spuImage']) ?? _first(row['imageUrls']),
    skuDetail: isPackage
        ? const {}
        : rawSku is Map
        ? rawSku.cast<String, dynamic>()
        : {
            'spuId': int.tryParse('${row['spuId']}') ?? row['spuId'],
            'specValueIds': specIds is List ? specIds : const [],
            'attachItems': attach is List ? attach : const [],
          },
    packageId: packageId,
    isPackage: isPackage,
    packageSelections: mapList(row['packageSelections'] ?? row['selections']),
    packageItems: mapList(row['packageItems'] ?? row['items']),
    packageSnapshot: row['packageSnapshot'] is Map
        ? (row['packageSnapshot'] as Map).cast<String, dynamic>()
        : const {},
    record: Map<String, dynamic>.unmodifiable(row),
    addressId: _text(row['addressId']),
    remark: _text(row['remark']) ?? '',
    serviceDay: parseServiceDate(row['serviceDateTime'] ?? row['serviceTime']),
    timeRange: int.tryParse('${row['timeRange']}'),
  );
}

CheckoutDraft? cartEditDraft(CartLine item) {
  if (item.isPackage ||
      item.spuId.isEmpty ||
      item.skuDetail['spuId'] == null ||
      item.canContinuePayment) {
    return null;
  }
  final day = item.serviceDay?.toUtc().add(const Duration(hours: 4));
  return CheckoutDraft(
    mode: item.pendingOrderId == null ? 'cart' : 'pay',
    title: item.title,
    spuId: item.spuId,
    skuDetail: item.skuDetail,
    cartItemId: item.pendingOrderId == null ? item.id : null,
    orderId: item.pendingOrderId,
    imageUrl: item.imageUrl,
    subtotal: item.subtotal,
    tax: item.tax,
    total: item.hasConfirmedTotal ? item.amount : null,
    originalSubtotal: item.originalSubtotal,
    originalTotal: item.originalTotal,
    serviceDay: day == null ? null : DateTime(day.year, day.month, day.day),
    timeRange: item.timeRange,
    addressId: item.addressId,
    remark: item.remark,
    selections: [
      for (final label in item.options)
        CheckoutSelection(label: 'detail.options'.tr, value: label),
      for (final label in item.addOns)
        CheckoutSelection(label: 'receipt.extras'.tr, value: label),
    ],
  );
}

Map<String, String> _stringMap(dynamic value) {
  if (value is! Map) return const {};
  return {
    for (final entry in value.entries)
      if (entry.value is String) entry.key.toString(): entry.value as String,
  };
}

String? _text(dynamic value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

String? _first(dynamic value) {
  if (value is! List || value.isEmpty) return null;
  return _text(value.first);
}

String _serviceTime(Map<String, dynamic> row) {
  final value =
      catalogDisplayText(row['serviceTimeDisplay']) ??
      catalogDisplayText(row['serviceDateTime']) ??
      catalogDisplayText(row['serviceTime']) ??
      '';
  if (value.isEmpty || RegExp(r'\d{1,2}:\d{2}').hasMatch(value)) return value;
  // Cart DTOs often display just the date and return the slot as a code.
  final range = '${row['timeRange'] ?? ''}'.trim();
  final label =
      _cartSlotLabel(int.tryParse(range), allowLegacyRange: true) ??
      (RegExp(r'^\d{1,2}:\d{2}(?:\s*[-~–—]\s*\d{1,2}:\d{2})?$').hasMatch(range)
          ? range
          : null);
  return label == null ? value : '$value $label';
}

String? _cartSlotLabel(int? code, {bool allowLegacyRange = false}) {
  const legacyRanges = {
    1: '09:00-11:00',
    2: '11:00-13:00',
    3: '13:00-15:00',
    4: '15:00-17:00',
    5: '17:00-19:00',
    6: '19:00-21:00',
  };
  if (allowLegacyRange && legacyRanges.containsKey(code)) {
    return legacyRanges[code];
  }
  if (code == null || code < 7 || code > 29) return null;
  // OrderServiceTimeRange codes 7–29 start at 09:00 in half-hour steps.
  final offset = code - 7;
  return '${(9 + offset ~/ 2).toString().padLeft(2, '0')}:${offset.isEven ? '00' : '30'}';
}
