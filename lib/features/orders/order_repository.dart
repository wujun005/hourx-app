import 'package:get/get.dart';
import 'package:hourx_app/core/config/app_config.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/booking/confirmation_rules.dart'
    show bookingStartMinutes;
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/commerce/checkout_request.dart';
import 'package:hourx_app/features/commerce/payment_issue.dart';
import 'package:hourx_app/features/packages/package_visit_quota.dart';

final _hanCharacters = RegExp(r'[\u3400-\u9FFF]');

class PackageServiceLine {
  const PackageServiceLine({
    required this.name,
    this.spec = '',
    this.total,
    this.completed,
    this.cancelled,
    this.inProgress,
    this.remaining,
  });

  final String name;
  final String spec;
  final int? total;
  final int? completed;
  final int? cancelled;
  final int? inProgress;
  final int? remaining;

  /// 第 visit 次上门是否包含这项服务。可约次数少于这次的，后面不再出现。
  bool includedOnVisit(int visit) => total != null && total! >= visit;
}

List<String> packageServicesOnVisit(List<PackageServiceLine> lines, int visit) {
  final names = <String>[];
  for (final line in lines) {
    if (!line.includedOnVisit(visit)) continue;
    final name = line.name.trim();
    if (name.isEmpty) continue;
    final spec = line.spec.trim();
    names.add(spec.isEmpty ? name : '$name · $spec');
  }
  return names;
}

enum PackageOrderState { active, completed, expired }

enum BookingFulfilmentStatus {
  arranging('orders.arrangingService', 'receipt.statusPaid'),
  awaitingAcceptance(
    'orders.arrangingService',
    'receipt.statusAwaitingAcceptance',
  ),
  confirmed('orders.status1', 'receipt.statusConfirmed'),
  unableToFulfil('orders.unableToFulfil', 'receipt.statusUnableToFulfil');

  const BookingFulfilmentStatus(this.labelKey, this.messageKey);
  final String labelKey;
  final String messageKey;

  static BookingFulfilmentStatus fromPayload(Map<String, dynamic> row) {
    switch (row['bookingFulfilmentStatus']) {
      case 'arranging':
        return arranging;
      case 'awaiting_acceptance':
        return awaitingAcceptance;
      case 'confirmed':
        return confirmed;
      case 'unable_to_fulfil':
        return unableToFulfil;
    }
    final stage = ServiceStage.fromPayload(
      row['supplierServiceStatus'],
      const {},
    );
    // 0 is assigned but not accepted yet. Later stages mean the provider
    // has taken the booking.
    if (stage != null && stage != ServiceStage.notStarted) return confirmed;
    if (row['supplierAssigned'] == true || stage == ServiceStage.notStarted) {
      return awaitingAcceptance;
    }
    return arranging;
  }
}

class RemoteOrder {
  const RemoteOrder({
    required this.id,
    required this.title,
    required this.status,
    required this.amount,
    this.originalTotal,
    this.isFree = false,
    required this.when,
    this.statusCode,
    this.paymentStatus,
    this.fulfilmentStatus,
    this.refundStatus,
    this.canAddAttach,
    this.orderId = '',
    this.spuId = '',
    this.isPackage = false,
    this.reviewed = false,
    this.visitNumber,
    this.cancelledTimes,
    this.remainingTimes,
    this.totalTimes,
    this.validUntil,
    this.address = '',
    this.imageUrl,
    this.scheduledAt,
    this.scheduledDay,
    this.scheduledRange,
    this.packageServices = const [],
    this.packageFulfillments,
    this.packageNeverBooked,
    this.addOns = const [],
    this.supplierServiceStatus,
    this.anySupplierStarted = false,
    this.canFulfill,
    this.packageId,
  });

  final String id;
  final String title;
  final String status;
  final String amount;
  final num? originalTotal;
  final bool isFree;
  final String when;
  final int? statusCode;
  final int? paymentStatus;
  final BookingFulfilmentStatus? fulfilmentStatus;
  final OrderRefundStatus? refundStatus;
  final bool? canAddAttach;
  final String orderId;
  final String spuId;
  final bool isPackage;
  final bool reviewed;
  final int? visitNumber;
  final int? cancelledTimes;
  final int? remainingTimes;
  final int? totalTimes;
  final DateTime? validUntil;
  final String address;
  final String? imageUrl;
  final DateTime? scheduledAt;
  final String? scheduledDay;
  final int? scheduledRange;
  final List<PackageServiceLine> packageServices;
  final List<OrderFulfillment>? packageFulfillments;

  /// 服务端标记这张套餐现在没有已预约或已完成的上门。马上取消的预约也算没有预约。
  final bool? packageNeverBooked;
  final List<String> addOns;

  /// 0 未开始，4 已接单，3 已出发，1 已到达，2 服务完成。未分配时为空。
  final int? supplierServiceStatus;
  final bool anySupplierStarted;

  /// 套餐是否还能再约一次。上一次已预约的上门未完成时服务端返回 false。
  final bool? canFulfill;
  final String? packageId;

  int? get progressStatusCode => switch (refundStatus) {
    OrderRefundStatus.pending || OrderRefundStatus.issued => 4,
    OrderRefundStatus.succeeded => 5,
    OrderRefundStatus.failed => 6,
    OrderRefundStatus.notIssued => 3,
    null when statusCode == 1 && paymentStatus == 0 => 0,
    null when showsPackageProgress =>
      packageState == PackageOrderState.completed ? 2 : 1,
    null => statusCode,
  };

  bool get showsPackageProgress =>
      isPackage &&
      refundStatus == null &&
      (statusCode == 2 || (statusCode == 1 && paymentStatus != 0));

  String get displayStatus {
    if (refundStatus case final refund?) return refund.labelKey.tr;
    if (statusCode == 5) return 'push.refundStatus'.tr;
    if (showsPackageProgress) {
      return switch (packageState) {
        PackageOrderState.active => 'orders.packageActive'.tr,
        PackageOrderState.completed =>
          _hasForfeitedVisits
              ? 'orders.packageClosed'.tr
              : 'orders.packageCompleted'.tr,
        PackageOrderState.expired => 'orders.packageEnded'.tr,
      };
    }
    if (statusCode != 1) return status;
    if (paymentStatus == 0) return 'orders.status0'.tr;
    final headlineStage = headlineServiceStage(
      ServiceStage.fromPayload(supplierServiceStatus, const {}),
    );
    if (headlineStage != null) return headlineStage.labelKey.tr;
    return (fulfilmentStatus ?? BookingFulfilmentStatus.arranging).labelKey.tr;
  }

  ServiceStage? headlineServiceStage(ServiceStage? stage) =>
      !isPackage &&
          progressStatusCode == 1 &&
          (paymentStatus == null || paymentStatus == 1) &&
          fulfilmentStatus != BookingFulfilmentStatus.unableToFulfil &&
          (stage == ServiceStage.departed || stage == ServiceStage.arrived)
      ? stage
      : null;

  String? get statusMessageKey => switch (progressStatusCode) {
    0 => 'receipt.statusUnpaid',
    1 when showsPackageProgress =>
      packageState == PackageOrderState.expired
          ? 'receipt.statusPackageExpired'
          : 'receipt.statusPackageActive',
    1 => (fulfilmentStatus ?? BookingFulfilmentStatus.arranging).messageKey,
    2 when showsPackageProgress =>
      _hasForfeitedVisits
          ? 'receipt.statusPackageClosed'
          : 'receipt.statusPackageCompleted',
    2 => 'receipt.statusCompleted',
    3 when refundStatus == OrderRefundStatus.notIssued =>
      'push.refundNotIssued',
    3 => 'receipt.statusCancelled',
    4 => 'receipt.statusRefunding',
    5 when refundStatus == OrderRefundStatus.succeeded =>
      'receipt.statusRefunded',
    5 => 'receipt.statusRefundUnknown',
    6 => 'receipt.statusRefundFailed',
    _ => null,
  };

  bool get canAddExtras {
    if (isPackage || (orderId.isEmpty && id.isEmpty)) return false;
    final code = statusCode;
    if (code != null && !const {1, 6}.contains(code)) return false;
    if (paymentStatus != null && paymentStatus != 1) return false;
    final when = scheduledAt;
    if (when == null) return false;
    // List responses without eligibility may still offer the entry point
    // after arrival. The add-on page checks fresh order details before paying.
    return canAddAttach ??
        (when.isAfter(DateTime.now()) || supplierServiceStatus == 1);
  }

  bool get isUpcoming {
    if (showsPackageProgress) return packageState == PackageOrderState.active;
    final code = statusCode ?? _statusCode(status);
    if (code != null) return code <= 1;
    final value = status.toLowerCase();
    return !value.contains('complete') &&
        !value.contains('cancel') &&
        !value.contains('完成') &&
        !value.contains('取消');
  }

  bool get isCancelled => (statusCode ?? _statusCode(status)) == 3;

  bool get canContinue => statusCode == 0;

  bool get _hasInProgressQuota =>
      packageServices.any((line) => (line.inProgress ?? 0) > 0);

  bool get hasOpenPackageVisit => packageFulfillments?.isNotEmpty == true
      ? packageFulfillments!.any(
          (visit) => visit.state == VisitStatus.scheduled,
        )
      : _hasInProgressQuota;

  bool get packageWaitingForPreviousVisit =>
      isPackage &&
      statusCode == 1 &&
      paymentStatus != 0 &&
      !packageExpired &&
      (packageVisitRemaining ?? 0) > 0 &&
      hasOpenPackageVisit;

  bool get canBookVisit =>
      isPackage &&
      statusCode == 1 &&
      paymentStatus != 0 &&
      !packageExpired &&
      packageState == PackageOrderState.active &&
      (packageVisitRemaining ?? 1) > 0 &&
      canFulfill != false &&
      !hasOpenPackageVisit;

  bool get packageExpired {
    final expiry = validUntil;
    if (expiry == null) return false;
    final dubaiNow = DateTime.now().toUtc().add(const Duration(hours: 4));
    final dubaiExpiry = expiry.toUtc().add(const Duration(hours: 4));
    return DateTime.utc(
      dubaiExpiry.year,
      dubaiExpiry.month,
      dubaiExpiry.day,
    ).isBefore(DateTime.utc(dubaiNow.year, dubaiNow.month, dubaiNow.day));
  }

  int? get packageVisitTotal {
    if (visitNumber != null) return visitNumber;
    final totals = [
      for (final line in packageServices)
        if (line.total != null) line.total!,
    ];
    if (totals.isEmpty) return totalTimes;
    return totals.reduce((a, b) => a > b ? a : b);
  }

  int? get packageVisitCompleted {
    final lines = packageServices.where((line) => line.total != null).toList();
    if (lines.isEmpty || lines.any((line) => line.completed == null)) {
      final visits = packageFulfillments;
      if (visits == null ||
          visits.isEmpty ||
          packageVisitTotal == null ||
          packageServices.length > 1) {
        return null;
      }
      // Older details give one service's visits without a quota summary.
      final live = visits.where(
        (visit) => visit.state != VisitStatus.cancelled,
      );
      if (live.map((visit) => visit.serviceKey).toSet().length > 1) return null;
      return live.where((visit) => visit.state == VisitStatus.completed).length;
    }
    final total = packageVisitTotal ?? 0;
    var completed = 0;
    for (var visit = 1; visit <= total; visit++) {
      final included = lines.where((line) => line.total! >= visit);
      if (included.isNotEmpty &&
          included.every((line) => line.completed! >= visit)) {
        completed++;
      }
    }
    return completed;
  }

  /// For legacy bundles the server counts cancelled service lines. Unified
  /// bundles count visits instead. Restored cancellations are included too,
  /// so this value must never be subtracted from the remaining quota.
  int? get packageVisitCancelled {
    if (cancelledTimes != null) return cancelledTimes;
    final counts = packageServices
        .map((line) => line.cancelled)
        .whereType<int>();
    if (counts.isEmpty) return null;
    return visitNumber == null
        ? counts.reduce((a, b) => a + b)
        : counts.reduce((a, b) => a > b ? a : b);
  }

  int? get packageVisitRemaining {
    if (visitNumber != null && remainingTimes != null) return remainingTimes;
    final remaining = [
      for (final line in packageServices)
        if (line.remaining != null) line.remaining!,
    ];
    if (remaining.isEmpty) return remainingTimes;
    // Unified bundles use the highest occupied count across the services.
    if (visitNumber != null) return remaining.reduce((a, b) => a < b ? a : b);
    return remaining.reduce((a, b) => a > b ? a : b);
  }

  PackageOrderState get packageState {
    if (refundStatus != null || const {3, 4, 5, 6}.contains(statusCode)) {
      return PackageOrderState.expired;
    }
    final total = packageVisitTotal;
    final completed = packageVisitCompleted;
    final visits = packageFulfillments ?? const [];
    final hasInProgressQuota = _hasInProgressQuota;
    // List responses can omit visit history even while an appointment is open.
    final openVisit = visits.isEmpty
        ? statusCode == 1 && hasInProgressQuota
        : visits.any((visit) => visit.state == VisitStatus.scheduled);
    final outstanding =
        openVisit ||
        (remainingTimes ?? 0) > 0 ||
        (packageVisitRemaining ?? 0) > 0 ||
        hasInProgressQuota ||
        visits.any((visit) => visit.state == VisitStatus.pending);
    // A restored cancellation can also appear in cancelledTimes. A stale
    // active header is settled only when *each* service has used its quota.
    if (!outstanding && packageVisitRemaining == 0) {
      if (statusCode == 2 ||
          (statusCode == 1 &&
              packageServices.isNotEmpty &&
              packageServices.every(
                (line) =>
                    (line.total ?? 0) > 0 &&
                    line.remaining == 0 &&
                    line.inProgress == 0 &&
                    line.completed != null &&
                    line.cancelled != null &&
                    line.completed! + line.cancelled! >= line.total!,
              ))) {
        return PackageOrderState.completed;
      }
    }
    final unfinished =
        outstanding ||
        (total != null && total > 0 && completed != null && completed < total);
    final fulfilled = total != null && total > 0 && completed == total;
    if (!unfinished && (fulfilled || (statusCode == 2 && !packageExpired))) {
      return PackageOrderState.completed;
    }
    if (packageExpired && !openVisit) {
      return PackageOrderState.expired;
    }
    return PackageOrderState.active;
  }

  bool get _hasForfeitedVisits {
    final completed = packageVisitCompleted;
    if ((packageVisitCancelled ?? 0) > 0 &&
        (completed == null || completed != packageVisitTotal)) {
      return true;
    }
    if (completed != null && packageVisitRemaining == 0) {
      return completed < (packageVisitTotal ?? 0);
    }
    return packageFulfillments?.any(
          (visit) => visit.state == VisitStatus.cancelled,
        ) ??
        false;
  }

  bool get packageHasNoBooking {
    if (packageNeverBooked != null) return packageNeverBooked!;
    final visits = packageFulfillments;
    if (visits == null || visits.isEmpty) return false;
    return visits.every(
      (visit) =>
          visit.state == VisitStatus.pending ||
          visit.state == VisitStatus.cancelled,
    );
  }

  /// 预约开始时间已过。没有可解析的上门时间时，仍按订单状态决定按钮。
  bool get serviceTimePassed {
    final start = scheduledAt;
    if (start == null) return false;
    return !start.isAfter(DateTime.now());
  }

  bool get canManage =>
      statusCode == 1 &&
      (isPackage || !serviceTimePassed) &&
      (!isPackage ||
          (packageState == PackageOrderState.active && packageHasNoBooking));

  /// 还没出发可以改期。已出发、已到达、已完成由服务端拒绝，这里也不再给出入口。
  /// 没预约过的套餐只提供整单取消，不把订单头改期放进管理预订。
  bool get canReschedule =>
      !isPackage &&
      canManage &&
      !anySupplierStarted &&
      !const {1, 2, 3}.contains(supplierServiceStatus);

  bool get canReview => !reviewed && (statusCode == 2 || statusCode == 3);

  bool get canRebook =>
      statusCode != null &&
      (const {2, 3, 4, 5}.contains(statusCode) ||
          (!isPackage && statusCode == 1 && serviceTimePassed)) &&
      (isPackage ? (packageId?.isNotEmpty ?? false) : spuId.isNotEmpty);

  static List<RemoteOrder> listFrom(dynamic payload) {
    final orders = <RemoteOrder>[];
    for (final row in _rows(payload)) {
      final parsed = _one(row);
      if (parsed != null) orders.add(parsed);
    }
    return orders;
  }
}

/// A receipt keeps missing backend fields missing rather than guessing prices.
class BookingAmounts {
  const BookingAmounts({this.subtotal, this.tax, this.total});
  final num? subtotal;
  final num? tax;
  final num? total;

  factory BookingAmounts.fromMap(Map<String, dynamic> row) {
    num? amount(List<String> keys) {
      for (final key in keys) {
        final value = _nonNegativeAmount(row[key]);
        if (value != null) return value;
      }
      return null;
    }

    final subtotal = amount(['amountWithoutTax', 'subtotalAmount', 'subtotal']);
    final total = amount([
      'amountWithTax',
      'orderAmount',
      'totalAmount',
      'total',
    ]);
    final coupon = row['coupon'];
    if (coupon is Map && total != null) {
      final payable = _nonNegativeAmount(coupon['payableWithTax']);
      final discountedSubtotal = _nonNegativeAmount(
        coupon['payableWithoutTax'],
      );
      final discountedTax = _nonNegativeAmount(coupon['payableTax']);
      // The voucher snapshot covers the initial payment. A later add-on can
      // increase the total without changing that snapshot.
      if (payable != null &&
          discountedSubtotal != null &&
          discountedTax != null &&
          (total - payable).abs() < 0.01 &&
          (discountedSubtotal + discountedTax - payable).abs() < 0.02) {
        return BookingAmounts(
          subtotal: discountedSubtotal,
          tax: discountedTax,
          total: total,
        );
      }
    }
    final tax =
        amount(['taxAmount', 'vatAmount']) ??
        (row['amountWithoutTax'] != null &&
                row['amountWithTax'] != null &&
                subtotal != null &&
                total != null &&
                total >= subtotal
            ? (total - subtotal)
            : null);
    return BookingAmounts(subtotal: subtotal, tax: tax, total: total);
  }
}

/// One priced row in the payment summary: the booked service or one add-on.
class OrderChargeLine {
  const OrderChargeLine({
    required this.label,
    required this.amount,
    this.includesTax = true,
  });

  final String label;
  final num amount;
  final bool includesTax;
}

/// Item amounts come from the order snapshot. The service row is the total
/// minus every add-on that has a tax-inclusive amount, so the lines add up
/// to the order total. Missing amounts stay off the list.
List<OrderChargeLine> orderChargeLines(
  Map<String, dynamic> row, {
  required String serviceTitle,
  required num? total,
}) {
  final source = row['attachSelections'];
  final addOns = <OrderChargeLine>[];
  var addonTotal = 0.0;
  var complete = source is List;
  if (source is List) {
    for (final item in source) {
      if (item is! Map) continue;
      final name =
          _i18n(item['attachValueNameI18n']) ??
          _systemText(item['attachValueName']);
      if (name == null) continue;
      final quantity = num.tryParse('${item['quantity']}');
      if (quantity != null && quantity <= 0) continue;
      final withTax = _nonNegativeAmount(item['amountWithTax']);
      final withoutTax = _nonNegativeAmount(item['amountWithoutTax']);
      final amount = withTax ?? withoutTax;
      if (amount == null) {
        complete = false;
        continue;
      }
      if (withTax == null) {
        complete = false;
      } else {
        addonTotal += withTax.toDouble();
      }
      final count = quantity == null
          ? ''
          : ' × ${quantity.toString().replaceFirst(RegExp(r'\.0$'), '')}';
      final added = item['addedAfterPay'] == true
          ? ' · ${'extras.addedAfterPay'.tr}'
          : '';
      addOns.add(
        OrderChargeLine(
          label: '$name$count$added',
          amount: amount,
          includesTax: withTax != null,
        ),
      );
    }
  }
  if (!complete || total == null || addOns.isEmpty || serviceTitle.isEmpty) {
    return addOns;
  }
  final service = ((total.toDouble() - addonTotal) * 100).round() / 100;
  if (service < 0) return addOns;
  return [OrderChargeLine(label: serviceTitle, amount: service), ...addOns];
}

List<String> bookingOptionLabels(
  Map<String, dynamic> row, {
  bool addOns = false,
}) {
  final source = row[addOns ? 'attachSelections' : 'specSelections'];
  if (source is! List) {
    final fallback = !addOns ? _systemText(row['specDesc']) : null;
    return fallback == null ? const [] : [fallback];
  }
  final result = <String>[];
  for (final item in source) {
    if (item is! Map) continue;
    final name =
        _i18n(item[addOns ? 'attachValueNameI18n' : 'specValueNameI18n']) ??
        _systemText(item[addOns ? 'attachValueName' : 'specValueName']);
    if (name == null) continue;
    if (addOns) {
      final quantity = num.tryParse('${item['quantity']}');
      if (quantity != null && quantity <= 0) continue;
      result.add(
        quantity == null
            ? name
            : '$name × ${quantity.toString().replaceFirst(RegExp(r'\.0$'), '')}${item['addedAfterPay'] == true ? ' · ${'extras.addedAfterPay'.tr}' : ''}',
      );
    } else {
      final type =
          _i18n(item['specTypeNameI18n']) ?? _systemText(item['specTypeName']);
      result.add(type == null ? name : '$type: $name');
    }
  }
  return result.toSet().toList(growable: false);
}

/// Parse the server's order-scoped extras, never a general product price list.
List<AddonGroup> orderAddonGroups(dynamic payload) {
  Map<String, String> names(dynamic value, String fallback) {
    final result = <String, String>{};
    if (value is Map) {
      for (final entry in value.entries) {
        final text = entry.value is String ? _systemText(entry.value) : null;
        if (text != null) {
          result['${entry.key}'] = text;
        }
      }
    }
    final usableFallback = _systemText(fallback);
    if (result.isEmpty && usableFallback != null) {
      result['en'] = usableFallback;
    }
    return result;
  }

  final groups = <String, AddonGroup>{};
  final seen = <String>{};
  for (final row in _rows(payload)) {
    final id = '${row['attachValueId'] ?? ''}'.trim();
    final label = names(
      row['attachValueNameI18n'],
      '${row['attachValueName'] ?? ''}'.trim(),
    );
    final rawPrice = row['unitPriceWithoutTax'];
    final price = rawPrice is num ? rawPrice : num.tryParse('$rawPrice');
    if (id.isEmpty ||
        seen.contains(id) ||
        label.isEmpty ||
        price == null ||
        !price.isFinite ||
        price < 0) {
      continue;
    }
    seen.add(id);
    final type = '${row['attachTypeId'] ?? '0'}'.trim();
    final group = groups.putIfAbsent(
      type,
      () => AddonGroup(
        id: type,
        nameI18n: names(
          row['attachTypeNameI18n'],
          '${row['attachTypeName'] ?? type}'.trim(),
        ),
        options: <AddonOption>[],
      ),
    );
    group.options.add(
      AddonOption(
        id: id,
        nameI18n: label,
        price: price,
        unit: _i18n(row['unitI18n']) ?? _systemText(row['unit']) ?? '',
        unitI18n: names(row['unitI18n'], _text(row['unit']) ?? ''),
      ),
    );
  }
  return groups.values.toList();
}

class OrderPaymentRow {
  const OrderPaymentRow({
    required this.name,
    required this.amount,
    this.detail,
  });

  final String name;
  final String? detail;
  final num amount;

  String get label {
    final extra = detail?.trim() ?? '';
    if (name.isEmpty) return extra;
    if (extra.isEmpty) return name;
    return '$name · $extra';
  }
}

/// One tax-inclusive amount per item. The voucher saving is already taken out
/// of the row amounts, so it is only a note.
class OrderPaymentSummary {
  const OrderPaymentSummary({
    required this.rows,
    this.vat,
    this.total,
    this.savedAmount,
    this.voucherCode,
    this.voucherOffer,
  });

  final List<OrderPaymentRow> rows;
  final num? vat;
  final num? total;
  final num? savedAmount;
  final String? voucherCode;
  final String? voucherOffer;

  // A saved offer may use the purchase language. A translated description
  // must belong to the very same voucher as the payment summary.
  static String? _voucherOffer(String? code, Object? saved, Object? coupon) {
    final fallback = _systemText(saved);
    if (code == null || coupon is! Map || code != _text(coupon['couponCode'])) {
      return fallback;
    }
    final offers = coupon['offerI18n'];
    if (offers is! Map) return fallback;
    final language = Get.locale?.languageCode ?? 'en';
    for (final key in catalogLocaleKeys(offers.keys.whereType<String>())) {
      if (key == 'en' && language != 'en') break;
      final localized = _systemText(offers[key]);
      if (localized != null) return localized;
    }
    return fallback ?? _systemText(offers['en']);
  }

  static OrderPaymentSummary? fromPayload(Object? value, {Object? coupon}) {
    if (value is! Map) return null;
    final rawRows = value['rows'];
    final rows = <OrderPaymentRow>[];
    if (rawRows is List) {
      for (final row in rawRows) {
        if (row is! Map) continue;
        final amount = _nonNegativeAmount(row['amount']);
        if (amount == null) continue;
        final name = _systemText(row['name']) ?? '';
        final detail = _systemText(row['detail']);
        if (name.isEmpty && detail == null) continue;
        rows.add(OrderPaymentRow(name: name, detail: detail, amount: amount));
      }
    }
    if (rows.isEmpty) return null;
    final code = _text(value['voucherCode']);
    return OrderPaymentSummary(
      rows: rows,
      vat: _nonNegativeAmount(value['vat']),
      total: _nonNegativeAmount(value['total']),
      savedAmount: _nonNegativeAmount(value['savedAmount']),
      voucherCode: code,
      voucherOffer: _voucherOffer(code, value['voucherOffer'], coupon),
    );
  }
}

class OrderCouponPrices {
  const OrderCouponPrices({
    this.code,
    this.offer,
    this.original,
    this.beforeDiscount,
    this.discount,
    this.lines = const [],
  });

  final String? code;
  final String? offer;
  final num? original;
  final num? beforeDiscount;
  final num? discount;
  final List<OrderCouponPriceLine> lines;

  static OrderCouponPrices? fromPayload(Object? value) {
    if (value is! Map) return null;
    final rows = value['lines'];
    return OrderCouponPrices(
      code: _text(value['couponCode']),
      offer: _i18n(value['offerI18n']) ?? _systemText(value['offerText']),
      original: _nonNegativeAmount(value['productOriginalAmount']),
      beforeDiscount: _nonNegativeAmount(value['amountBeforeDiscount']),
      discount: _nonNegativeAmount(value['discountAmount']),
      lines: [
        if (rows is List)
          for (final row in rows) ?OrderCouponPriceLine.fromPayload(row),
      ],
    );
  }
}

class OrderCouponPriceLine {
  const OrderCouponPriceLine({
    this.name,
    this.original,
    this.discounted,
    this.discount,
  });

  final String? name;
  final num? original;
  final num? discounted;
  final num? discount;

  static OrderCouponPriceLine? fromPayload(Object? value) {
    if (value is! Map) return null;
    final original = _nonNegativeAmount(value['originalWithTax']);
    final discounted = _nonNegativeAmount(value['discountedWithTax']);
    if (original == null && discounted == null) return null;
    final name = _systemText(value['name']);
    final nameEn = _systemText(value['nameEn']);
    return OrderCouponPriceLine(
      name: Get.locale?.languageCode == 'zh' ? name ?? nameEn : nameEn ?? name,
      original: original,
      discounted: discounted,
      discount: _nonNegativeAmount(value['discountAmount']),
    );
  }
}

class OrderCampaignPrices {
  const OrderCampaignPrices({
    this.name,
    this.offer,
    this.original,
    this.discount,
  });

  final String? name;
  final String? offer;
  final num? original;
  final num? discount;

  static OrderCampaignPrices? fromPayload(Object? value) {
    if (value is! Map) return null;
    return OrderCampaignPrices(
      name: _i18n(value['nameI18n']) ?? _systemText(value['name']),
      offer: _i18n(value['offerI18n']) ?? _systemText(value['offerText']),
      original: _nonNegativeAmount(value['catalogAmountWithoutTax']),
      discount: _nonNegativeAmount(value['discountAmountWithoutTax']),
    );
  }
}

enum OrderRefundStatus {
  pending('push.refundPending'),
  succeeded('push.refundSent'),
  failed('push.refundFailed'),
  issued('push.refundInitiated'),
  notIssued('push.refundNotIssued');

  const OrderRefundStatus(this.labelKey);
  final String labelKey;
}

class OrderRefundInfo {
  const OrderRefundInfo({
    required this.status,
    this.amount,
    this.currency,
    this.originalPaymentMethod = false,
    this.estimatedBusinessDays,
  });

  final OrderRefundStatus status;
  final num? amount;
  final String? currency;
  final bool originalPaymentMethod;
  final ({int min, int max})? estimatedBusinessDays;

  static OrderRefundInfo? fromPayload(Object? value) {
    if (value is! Map) return null;
    final status = switch (value['status']) {
      'pending' => OrderRefundStatus.pending,
      'succeeded' => OrderRefundStatus.succeeded,
      'failed' => OrderRefundStatus.failed,
      'issued' => OrderRefundStatus.issued,
      'not_issued' => OrderRefundStatus.notIssued,
      _ => null,
    };
    if (status == null) return null;
    final currency = _text(value['currency'])?.toUpperCase();
    final min = _asInt(value['estimatedBusinessDaysMin']);
    final max = _asInt(value['estimatedBusinessDaysMax']);
    final moneyInFlight =
        status != OrderRefundStatus.failed &&
        status != OrderRefundStatus.notIssued;
    return OrderRefundInfo(
      status: status,
      amount: _nonNegativeAmount(value['amount']),
      currency: currency != null && RegExp(r'^[A-Z]{3}$').hasMatch(currency)
          ? currency
          : null,
      originalPaymentMethod:
          moneyInFlight &&
          value['paymentDestination'] == 'original_payment_method',
      estimatedBusinessDays:
          moneyInFlight && min != null && max != null && min > 0 && max >= min
          ? (min: min, max: max)
          : null,
    );
  }
}

class OrderReceipt {
  const OrderReceipt({
    required this.order,
    required this.options,
    required this.addOns,
    required this.chargeLines,
    required this.amounts,
    this.paymentMethod,
    this.receiptUrl,
    this.notes,
    this.fulfillments = const [],
    this.serviceStage,
    this.serviceTimeline = const {},
    this.refund,
    this.refundedAmount,
    this.refundHandlingFee,
    this.coupon,
    this.campaign,
    this.paymentSummary,
  });
  final RemoteOrder order;
  final List<String> options;
  final List<String> addOns;
  final List<OrderChargeLine> chargeLines;
  final BookingAmounts amounts;
  final String? paymentMethod;
  final String? receiptUrl;
  final String? notes;
  final List<OrderFulfillment> fulfillments;
  final ServiceStage? serviceStage;
  final Map<String, String> serviceTimeline;
  final OrderRefundInfo? refund;
  final num? refundedAmount;
  final num? refundHandlingFee;
  final OrderCouponPrices? coupon;
  final OrderCampaignPrices? campaign;
  final OrderPaymentSummary? paymentSummary;

  factory OrderReceipt.fromMap(Map<String, dynamic> raw, RemoteOrder fallback) {
    final row = withPackageOrderView(raw);
    final hasSchedule =
        row.containsKey('serviceDateTime') ||
        row.containsKey('serviceTime') ||
        row.containsKey('serviceTimeDisplay');
    final hasStatus =
        _readOrderStatusCode(row) != null || _readOrderStatusName(row) != null;
    final merged = <String, dynamic>{
      'orderNo': fallback.id,
      'orderId': fallback.orderId,
      'spuId': fallback.spuId,
      'spuName': fallback.title,
      'paymentStatus': fallback.paymentStatus,
      // A successful details request must supply its own eligibility.
      if (row.isEmpty || fallback.canAddAttach == false)
        'canAddAttach': fallback.canAddAttach,
      'packageOrder': fallback.isPackage,
      if (!row.containsKey('occupiedTimes') && !row.containsKey('packageItems'))
        'remainingTimes': fallback.remainingTimes,
      if (!row.containsKey('packageItems') &&
          !row.containsKey('fulfillmentList'))
        'cancelledTimes': fallback.cancelledTimes,
      'redeemTimes': fallback.totalTimes,
      'reviewed': fallback.reviewed,
      ...row,
      if (!hasStatus) ...{
        'statusName': fallback.status,
        'orderStatus': fallback.statusCode,
      },
    };
    if (row['spuNameI18n'] is Map && row['spuName'] == null) {
      merged.remove('spuName');
    }
    if (fallback.visitNumber != null && packageVisitLimit(row) == null) {
      merged['visitNumber'] = fallback.visitNumber;
    }
    final parsed = _one(merged) ?? fallback;
    final rawMethod = _systemText(row['paymentMethod']);
    final paymentMethod =
        _systemText(row['paymentMethodDetail']) ??
        (row['cardLast4'] != null
            ? '${row['cardBrand'] ?? ''} •••• ${row['cardLast4']}'.trim()
            : null) ??
        rawMethod;
    final hidePaymentMethod =
        !AppConfig.tabbyEnabled &&
        (AppConfig.tabbyName.hasMatch(paymentMethod ?? '') ||
            AppConfig.tabbyName.hasMatch(rawMethod ?? ''));
    final url = _text(row['receiptUrl']);
    final uri = url == null ? null : Uri.tryParse(url);
    final assignments = row['assignedSuppliers'] ?? row['suppliers'];
    final serviceTimeline = _fulfillmentTimeline(row, const {
      'supplierDepartTime': 'fulfillment.departed',
      'supplierArriveTime': 'fulfillment.arrived',
      'supplierCompleteTime': 'fulfillment.completed',
    });
    final serviceStage = const {1, 2}.contains(parsed.statusCode)
        ? ServiceStage.fromPayload(
            row['supplierServiceStatus'],
            serviceTimeline,
          )
        : null;
    return OrderReceipt(
      order: RemoteOrder(
        id: parsed.id,
        title: parsed.title,
        status: parsed.status,
        amount: parsed.amount.isEmpty ? fallback.amount : parsed.amount,
        originalTotal:
            parsed.originalTotal ??
            (parsed.amount.isEmpty ? fallback.originalTotal : null),
        isFree: parsed.isFree || (parsed.amount.isEmpty && fallback.isFree),
        when:
            _text(row['serviceDateTime']) != null ||
                _text(row['serviceTime']) != null ||
                _text(row['serviceTimeDisplay']) != null
            ? parsed.when
            : fallback.when,
        address: parsed.address.isEmpty ? fallback.address : parsed.address,
        orderId: parsed.orderId,
        spuId: parsed.spuId,
        statusCode: parsed.statusCode,
        paymentStatus: parsed.paymentStatus,
        fulfilmentStatus: row.isEmpty
            ? fallback.fulfilmentStatus
            : parsed.fulfilmentStatus,
        refundStatus: row.isEmpty ? fallback.refundStatus : parsed.refundStatus,
        canAddAttach: parsed.canAddAttach,
        isPackage: parsed.isPackage,
        reviewed: parsed.reviewed,
        visitNumber: parsed.visitNumber,
        cancelledTimes: parsed.cancelledTimes,
        remainingTimes: parsed.remainingTimes,
        totalTimes: parsed.totalTimes ?? fallback.totalTimes,
        validUntil: parsed.validUntil ?? fallback.validUntil,
        imageUrl: parsed.imageUrl ?? fallback.imageUrl,
        scheduledAt: hasSchedule ? parsed.scheduledAt : fallback.scheduledAt,
        scheduledDay: hasSchedule ? parsed.scheduledDay : fallback.scheduledDay,
        scheduledRange: hasSchedule
            ? parsed.scheduledRange
            : fallback.scheduledRange,
        packageServices: row.containsKey('packageItems')
            ? parsed.packageServices
            : fallback.packageServices,
        packageFulfillments:
            parsed.packageFulfillments ?? fallback.packageFulfillments,
        addOns: row.containsKey('attachSelections')
            ? parsed.addOns
            : fallback.addOns,
        supplierServiceStatus: row.containsKey('supplierServiceStatus')
            ? parsed.supplierServiceStatus
            : fallback.supplierServiceStatus,
        anySupplierStarted: row['serviceStarted'] is bool || assignments is List
            ? parsed.anySupplierStarted
            : fallback.anySupplierStarted,
        canFulfill: row.containsKey('canFulfill') || row['packageView'] is Map
            ? parsed.canFulfill
            : fallback.canFulfill,
      ),
      options: bookingOptionLabels(row),
      addOns: bookingOptionLabels(row, addOns: true),
      chargeLines: orderChargeLines(
        row,
        serviceTitle: parsed.title.isEmpty ? fallback.title : parsed.title,
        total: BookingAmounts.fromMap(row).total,
      ),
      amounts: BookingAmounts.fromMap(row),
      paymentMethod:
          hidePaymentMethod || rawMethod?.toLowerCase() == 'zero_price'
          ? null
          : paymentMethod,
      receiptUrl:
          uri != null &&
              ['https', 'http'].contains(uri.scheme) &&
              uri.hasAuthority
          ? url
          : null,
      notes: _text(row['additionalNotes'] ?? row['remark']),
      fulfillments:
          parsed.packageFulfillments ??
          OrderFulfillment.listFrom(row['fulfillmentList']),
      serviceStage: serviceStage,
      serviceTimeline: _withAggregateServiceTimes(
        serviceTimeline,
        serviceStage,
        assignments,
      ),
      refund: OrderRefundInfo.fromPayload(row['refundInfo']),
      refundedAmount: _nonNegativeAmount(row['refundedAmount']),
      refundHandlingFee: _nonNegativeAmount(row['refundHandlingFee']),
      coupon: OrderCouponPrices.fromPayload(row['coupon']),
      campaign: OrderCampaignPrices.fromPayload(row['campaign']),
      paymentSummary: OrderPaymentSummary.fromPayload(
        row['paymentSummary'],
        coupon: row['coupon'],
      ),
    );
  }
}

class RefundReason {
  const RefundReason({
    required this.code,
    required this.label,
    required this.remarkRequired,
  });

  final String code;
  final String label;
  final bool remarkRequired;
}

class CancellationQuote {
  const CancellationQuote({
    required this.refund,
    this.amount,
    this.handlingFee,
  });

  final bool refund;
  final num? amount;
  final num? handlingFee;
}

/// 上门开始时间是否不足 2 小时。正好 2 小时不算以内。解析不了按以内处理。
bool packageVisitWithinTwoHours({
  String? serviceDate,
  int? timeRange,
  DateTime? now,
}) {
  final start = _dubaiVisitStartUtc(serviceDate, timeRange);
  if (start == null) return true;
  final clock = (now ?? DateTime.now()).toUtc();
  return start.isBefore(clock.add(const Duration(hours: 2)));
}

/// 新的上门时间是否在至少指定小时之后。正好到达这个时点算满足。
bool packageVisitMeetsLead({
  required String serviceDate,
  required int timeRange,
  required int hours,
  DateTime? now,
}) {
  final start = _dubaiVisitStartUtc(serviceDate, timeRange);
  if (start == null) return false;
  final clock = (now ?? DateTime.now()).toUtc();
  return !start.isBefore(clock.add(Duration(hours: hours)));
}

DateTime? _dubaiVisitStartUtc(
  String? serviceDate,
  int? timeRange, {
  String? appointment,
}) {
  final date = RegExp(r'^(\d{4})-(\d{2})-(\d{2})')
      .firstMatch(serviceDate?.trim() ?? '');
  final clock = _visitRangeStart(timeRange);
  if (date == null) return null;
  // Older visits may have just a Dubai date and display label.
  final minutes = clock == null
      ? bookingStartMinutes(appointment ?? '', allowPrefix: true)
      : clock.$1 * 60 + clock.$2;
  if (minutes == null) return null;
  return DateTime.utc(
    int.parse(date.group(1)!),
    int.parse(date.group(2)!),
    int.parse(date.group(3)!),
    minutes ~/ 60,
    minutes % 60,
  ).subtract(const Duration(hours: 4));
}

(int, int)? _visitRangeStart(int? code) {
  const legacy = {
    1: (9, 0),
    2: (11, 0),
    3: (13, 0),
    4: (15, 0),
    5: (17, 0),
    6: (19, 0),
  };
  if (code != null && legacy.containsKey(code)) return legacy[code];
  if (code == null || code < 7 || code > 29) return null;
  final offset = code - 7;
  return (9 + offset ~/ 2, offset.isEven ? 0 : 30);
}

class OrderPage {
  const OrderPage({
    required this.orders,
    required this.total,
    required this.pageNum,
    this.excludeCancelledApplied = false,
  });

  final List<RemoteOrder> orders;
  final int total;
  final int pageNum;
  final bool excludeCancelledApplied;
}

class OrderRepository {
  OrderRepository(this._client);

  late final KeyValueStore _requests = Get.isRegistered<KeyValueStore>()
      ? Get.find<KeyValueStore>()
      : MemoryStore();

  final ApiClient _client;
  static const pageSize = 10;
  int activeTotal = 0;
  int historyTotal = 0;
  bool historyExcludesCancelled = false;

  Future<List<RemoteOrder>> fetch() async {
    final results = await Future.wait([
      fetchTab(tab: 'ACTIVE', pageNum: 1),
      fetchTab(tab: 'HISTORY', pageNum: 1),
    ]);
    activeTotal = results[0].total;
    historyTotal = results[1].total;
    historyExcludesCancelled = results[1].excludeCancelledApplied;
    return mergeTabs(results[0].orders, results[1].orders);
  }

  static List<RemoteOrder> mergeTabs(
    Iterable<RemoteOrder> active,
    Iterable<RemoteOrder> history,
  ) {
    final orders = <String, RemoteOrder>{};
    for (final order in active) {
      orders.putIfAbsent(order.id, () => order);
    }
    for (final order in history) {
      // The order may have closed between the two independent list reads.
      if (!order.isUpcoming && orders[order.id]?.isUpcoming == true) {
        orders[order.id] = order;
      } else {
        orders.putIfAbsent(order.id, () => order);
      }
    }
    return orders.values.toList();
  }

  Future<OrderPage> fetchTab({
    required String tab,
    required int pageNum,
    String? keyWord,
  }) => fetchFiltered(tab: tab, pageNum: pageNum, keyWord: keyWord);

  Future<OrderPage> fetchFiltered({
    required String tab,
    required int pageNum,
    String? keyWord,
    int? orderType,
    int pageSize = OrderRepository.pageSize,
  }) async {
    final data = await _client.get(
      '/client/order/list',
      query: {
        'tab': tab,
        'pageNum': pageNum,
        'pageSize': pageSize,
        if (tab.trim().toUpperCase() == 'HISTORY') 'excludeCancelled': true,
        'orderType': ?orderType,
        if (keyWord != null && keyWord.trim().isNotEmpty)
          'keyWord': keyWord.trim(),
      },
    );
    final orders = RemoteOrder.listFrom(data);
    var total = orders.length;
    var resolvedPage = pageNum;
    if (data is Map) {
      final parsedTotal = _asInt(data['total']);
      final parsedPage = _asInt(data['pageNum']);
      if (parsedTotal != null) total = parsedTotal;
      if (parsedPage != null && parsedPage > 0) resolvedPage = parsedPage;
    }
    return OrderPage(
      orders: orders,
      total: total,
      pageNum: resolvedPage,
      excludeCancelledApplied:
          data is Map && data['excludeCancelledApplied'] == true,
    );
  }

  Future<List<RemoteOrder>> fetchPackages({String? keyWord}) async {
    const batchSize = 50;
    Future<List<RemoteOrder>> fetchSide(String tab) async {
      final first = await fetchFiltered(
        tab: tab,
        pageNum: 1,
        pageSize: batchSize,
        keyWord: keyWord,
        orderType: 2,
      );
      final orders = [...first.orders];
      final pages = (first.total + batchSize - 1) ~/ batchSize;
      for (var start = 2; start <= pages; start += 4) {
        final end = start + 3 < pages ? start + 3 : pages;
        final batch = await Future.wait([
          for (var page = start; page <= end; page++)
            fetchFiltered(
              tab: tab,
              pageNum: page,
              pageSize: batchSize,
              keyWord: keyWord,
              orderType: 2,
            ),
        ]);
        for (final result in batch) {
          orders.addAll(result.orders);
        }
      }
      return orders;
    }

    final sides = await Future.wait([
      fetchSide('ACTIVE'),
      fetchSide('HISTORY'),
    ]);
    return mergeTabs(sides[0], sides[1]);
  }

  Future<String> place(Map<String, dynamic> payload) async {
    return _postPlacement('/client/order/place', {
      ...payload,
      'orderSource': 'APP',
    });
  }

  Future<String> placePackage(
    String packageId, {
    List<Map<String, dynamic>> selections = const [],
    String? couponCode,
  }) async {
    return _postPlacement('/client/order/placePackage', {
      'packageId': int.tryParse(packageId) ?? packageId,
      'bookFirstVisit': true,
      'orderSource': 'APP',
      if (selections.isNotEmpty) 'selections': selections,
      'couponCode': ?couponCode,
    });
  }

  Future<String> _postPlacement(
    String path,
    Map<String, dynamic> payload,
  ) async {
    final request = await CheckoutRequest.begin(_requests, path, payload);
    final session = Get.find<AuthController>().session.value;
    try {
      final data = await _postCheckout(path, {
        ...payload,
        'checkoutRequestId': request.id,
      });
      final id = _orderId(data);
      if (id == null) throw ApiException('flow.placeFailed'.tr);
      await request.complete();
      return id;
    } catch (_) {
      if (identical(session, Get.find<AuthController>().session.value)) {
        PaymentIssue.place.report();
      }
      rethrow;
    }
  }

  Future<dynamic> _postCheckout(
    String path,
    Map<String, dynamic> payload,
  ) async {
    final auth = Get.find<AuthController>();
    final session = auth.session.value;
    if (session == null || !auth.isLoggedIn) {
      throw ApiException('auth.sessionChanged'.tr);
    }
    try {
      return await _client.postForSession(
        path,
        payload,
        session: session,
        revision: auth.revision,
      );
    } catch (_) {
      if (!path.startsWith('/client/order/place') &&
          identical(session, auth.session.value)) {
        PaymentIssue.create.report();
      }
      rethrow;
    }
  }

  Future<void> saveVisit(Map<String, dynamic> payload) {
    return _client.post('/client/order/saveContactAddress', payload);
  }

  Future<void> abandonPackageCheckout(String orderId) async {
    final id = int.tryParse(orderId);
    if (id == null || id <= 0) throw ApiException('flow.placeFailed'.tr);
    final auth = Get.find<AuthController>();
    final session = auth.session.value;
    if (session == null || !auth.isLoggedIn) {
      throw ApiException('auth.sessionChanged'.tr);
    }
    await _client.postForSession(
      '/client/order/package/checkout/abandon',
      {'orderId': id},
      session: session,
      revision: auth.revision,
    );
  }

  Future<String?> lookupOrderId(String orderNo) async {
    final data = await _client.post('/client/order/page', {
      'orderNo': orderNo,
      'pageNum': 1,
      'pageSize': 10,
    });
    final needle = orderNo.trim();
    for (final row in _rows(data)) {
      if (row['orderNo']?.toString().trim() == needle) {
        return _text(row['orderId'] ?? row['id']);
      }
    }
    return null;
  }

  Future<Map<String, dynamic>> detail(String orderNo) async {
    final data = await _client.get(
      '/client/order/detail',
      query: {'orderNo': orderNo},
    );
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return data.cast<String, dynamic>();
    return const {};
  }

  Future<({RemoteOrder order, Map<String, dynamic> details})?> findOwnedOrder({
    required String orderNo,
    required Session session,
    required int revision,
  }) async {
    final data = await _client.getForSession(
      '/client/order/detail',
      query: {'orderNo': orderNo},
      session: session,
      revision: revision,
    );
    if (data is! Map || _text(data['orderNo']) != orderNo) return null;
    final details = data.cast<String, dynamic>();
    final order = _one(details);
    return order == null ? null : (order: order, details: details);
  }

  Future<ReceiptEmail> previewReceiptEmail({
    String? orderNo,
    String? orderId,
  }) async {
    final data = await _client.post(
      '/client/order/receipt/preview',
      _receiptEmailBody(orderNo: orderNo, orderId: orderId),
    );
    return ReceiptEmail.from(data);
  }

  Future<ReceiptEmail> sendReceiptEmail({
    required String email,
    String? orderNo,
    String? orderId,
  }) async {
    final data = await _client.postLong(
      '/client/order/receipt/send',
      _receiptEmailBody(orderNo: orderNo, orderId: orderId, email: email),
    );
    return ReceiptEmail.from(data);
  }

  Future<String?> freshReceipt({String? orderNo, String? orderId}) async {
    final data = await _client.post('/client/order/receipt', {
      if (orderNo != null && orderNo.trim().isNotEmpty)
        'orderNo': orderNo.trim(),
      if (orderId != null && orderId.trim().isNotEmpty)
        'orderId': orderId.trim(),
    });
    final url = '${data ?? ''}'.trim();
    if (url.isEmpty || url == 'null') return null;
    return url;
  }

  Future<Map<String, dynamic>> detailById(String orderId) async {
    final data = await _client.get(
      '/client/order/detail',
      query: {'orderId': orderId},
    );
    return data is Map ? data.cast<String, dynamic>() : const {};
  }

  Future<Map<String, dynamic>> reschedule({
    required String orderNo,
    required String serviceTime,
    required int timeRange,
    required Session session,
    required int revision,
  }) async {
    final data = await _client.postForSession(
      '/client/order/reschedule',
      {'orderNo': orderNo, 'serviceTime': serviceTime, 'timeRange': timeRange},
      session: session,
      revision: revision,
    );
    if (data == false ||
        (data is Map &&
            data['orderNo'] != null &&
            data['orderNo'] != orderNo)) {
      throw ApiException('orders.rescheduleFailed'.tr);
    }
    return data is Map ? data.cast<String, dynamic>() : const {};
  }

  Future<void> rescheduleVisit({
    required String fulfillmentNo,
    required String serviceDate,
    required int timeRange,
    Session? session,
    int? revision,
  }) async {
    const path = '/client/order/package/fulfillment/reschedule';
    final body = <String, dynamic>{
      'fulfillmentNo': fulfillmentNo,
      'serviceDate': serviceDate,
      'timeRange': timeRange,
    };
    final data = session == null || revision == null
        ? await _client.post(path, body)
        : await _client.postForSession(
            path,
            body,
            session: session,
            revision: revision,
          );
    if (data == false) throw ApiException('orders.rescheduleFailed'.tr);
  }

  Future<void> cancelVisit({
    required String fulfillmentNo,
    required Session session,
    required int revision,
  }) {
    return _client.postForSession(
      '/client/order/package/fulfillment/cancel',
      {'fulfillmentNo': fulfillmentNo},
      session: session,
      revision: revision,
    );
  }

  Future<List<RefundReason>> refundReasons() async {
    final data = await _client.get('/client/order/refund-reasons');
    return [
      for (final row in _rows(data))
        RefundReason(
          code: (row['code'] ?? '').toString(),
          label: row['code'] == 'SERVICE_PROVIDER_CONCERN'
              ? 'orders.reasonOtherArrangements'.tr
              : _i18n(row['nameI18n']) ??
                    _systemText(row['name']) ??
                    (row['code'] ?? '').toString(),
          remarkRequired: row['remarkRequired'] == true,
        ),
    ].where((reason) => reason.code.isNotEmpty).toList();
  }

  Future<CancellationQuote> cancellationQuote(String orderNo) async {
    final data = await _client.get(
      '/client/order/refund-check',
      query: {'orderNo': orderNo},
    );
    final check = data is Map ? data : const {};
    final refund = check['canRefund'] == true;
    if (!refund && check['canCancelWithoutRefund'] != true) {
      throw ApiException(
        _i18n(check['cannotRefundReason']) ??
            _systemText(check['cannotRefundReason']) ??
            'orders.cancelUnavailable'.tr,
      );
    }
    if (!refund) return const CancellationQuote(refund: false);
    final quote = await _client.get(
      '/client/order/refund-amount',
      query: {'orderNo': orderNo},
    );
    if (quote is! Map) throw ApiException('orders.cancelUnavailable'.tr);
    num? number(dynamic value) => value is num ? value : num.tryParse('$value');
    final amount = number(quote['refundAmount']);
    final fee = number(quote['handlingFee']);
    if (amount == null || fee == null) {
      throw ApiException('orders.cancelUnavailable'.tr);
    }
    return CancellationQuote(refund: true, amount: amount, handlingFee: fee);
  }

  Future<void> refund({
    required String orderNo,
    required String reason,
    String? remark,
  }) {
    return _client.post('/client/order/refund', {
      'orderNo': orderNo,
      'refundReason': reason,
      if (remark != null && remark.isNotEmpty) 'refundReasonRemark': remark,
    });
  }

  Future<void> cancel({required String orderNo, String? reason}) {
    return _client.post('/client/order/cancel', {
      'orderNo': orderNo,
      if (reason != null && reason.isNotEmpty) 'cancelReason': reason,
    });
  }

  Future<void> review({
    required String orderNo,
    required int rating,
    required String content,
  }) {
    return _client.post('/client/order/review', {
      'orderNo': orderNo,
      'rating': rating,
      'content': content,
    });
  }

  Future<void> fulfillPackage(Map<String, dynamic> payload) {
    return _client.post('/client/order/package/fulfill', payload);
  }

  Future<PaymentLaunch> startPay(
    String orderId, {
    bool zeroPrice = false,
  }) async {
    final data = await _postCheckout('/client/payment/create', {
      'orderId': int.tryParse(orderId) ?? orderId,
      'paymentMethod': zeroPrice ? 'ZERO_PRICE' : 'stripe',
    });
    // The server confirms eligible bookings without creating a Stripe intent.
    // Never infer confirmation from the displayed price or a missing secret.
    if (data is Map) {
      final nested = data['payment'];
      final source = nested is Map ? nested : data;
      if (source['paid'] == true ||
          zeroPrice ||
          _nonNegativeAmount(source['amount']) == 0) {
        if (!PaymentLaunch.isPaidZero(source) ||
            (source['orderId'] != null && '${source['orderId']}' != orderId) ||
            (source['currency'] != null && source['currency'] != 'AED')) {
          PaymentIssue.mismatch.report();
          throw ApiException('pay.missing'.tr);
        }
        return PaymentLaunch(
          clientSecret: '',
          paid: true,
          amount: 0,
          orderId: orderId,
        );
      }
    }
    return _payment(data, orderId);
  }

  Future<List<AddonGroup>> addonCatalog(String orderId) async {
    if (orderId.trim().isEmpty) throw ApiException('extras.missing'.tr);
    final data = await _client.get(
      '/client/order/addon/attaches',
      query: {'orderId': int.tryParse(orderId) ?? orderId},
    );
    return orderAddonGroups(data);
  }

  Future<PaymentLaunch> startAddonPay(
    String orderId,
    Map<String, int> quantities,
  ) async {
    if (orderId.trim().isEmpty ||
        quantities.isEmpty ||
        quantities.entries.any(
          (entry) =>
              entry.key.trim().isEmpty || entry.value < 1 || entry.value > 99,
        )) {
      throw ApiException('extras.selectOne'.tr);
    }
    const path = '/client/order/addon/payment';
    final keys = quantities.keys.toList()..sort();
    final body = <String, dynamic>{
      'orderId': int.tryParse(orderId) ?? orderId,
      'paymentMethod': 'stripe',
      'attachItems': [
        for (final key in keys)
          {
            'attachValueId': int.tryParse(key) ?? key,
            'quantity': quantities[key],
          },
      ],
    };
    final request = await CheckoutRequest.begin(_requests, path, body);
    final data = await _postCheckout(path, {
      ...body,
      'checkoutRequestId': request.id,
    });
    return _payment(data, orderId, request: request);
  }

  Future<Map<String, dynamic>?> refundAmount(String orderNo) async {
    final data = await _client.get(
      '/client/order/refund-amount',
      query: {'orderNo': orderNo},
    );
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return data.cast<String, dynamic>();
    return null;
  }
}

PaymentLaunch _payment(
  dynamic data,
  String orderId, {
  CheckoutRequest? request,
}) {
  final map = data is Map ? data.cast<String, dynamic>() : <String, dynamic>{};
  final nested = map['payment'];
  final source = nested is Map ? nested.cast<String, dynamic>() : map;
  final secret = source['clientSecret']?.toString().trim() ?? '';
  final approval =
      (source['approvalUrl'] ?? source['redirectUrl'] ?? source['checkoutUrl'])
          ?.toString()
          .trim() ??
      '';
  final customer = source['customerSessionClientSecret']?.toString().trim();
  final addonId = _text(source['addonPaymentId']);
  final recovered = request != null && source['paid'] == true;
  final intent = _text(source['paymentIntentId']);
  final amount = aedFils(source['amount']);
  final currency = source['currency'];
  if ((source['orderId'] != null && '${source['orderId']}' != orderId) ||
      (currency != null && currency.toString().toUpperCase() != 'AED') ||
      (request != null &&
          ((int.tryParse(addonId ?? '') ?? 0) < 1 ||
              (secret.isEmpty && !recovered))) ||
      (request == null && addonId != null) ||
      (!recovered && secret.isEmpty && approval.isEmpty) ||
      (intent != null &&
          !recovered &&
          !secret.startsWith('${intent}_secret_')) ||
      (source['amount'] != null && amount == null)) {
    PaymentIssue.mismatch.report();
    throw ApiException('pay.missing'.tr);
  }
  if (amount != null && amount < minimumChargeFils) {
    throw ApiException('pay.minimum'.tr);
  }
  return PaymentLaunch(
    clientSecret: recovered ? '' : secret,
    addonPaymentId: addonId,
    request: request,
    paid: recovered,
    customerSession: customer == null || customer.isEmpty ? null : customer,
    approvalUrl: approval.isEmpty ? null : approval,
    orderId: orderId,
    amount: _nonNegativeAmount(source['amount']),
  );
}

String? _orderId(dynamic data) {
  if (data is num || data is String) {
    final text = data.toString().trim();
    return text.isEmpty ? null : text;
  }
  if (data is Map) {
    final id = data['orderId'] ?? data['id'];
    final text = id?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }
  return null;
}

String formatAed(num value) {
  final rounded = value == value.roundToDouble();
  final digits = rounded ? value.toStringAsFixed(0) : value.toStringAsFixed(2);
  return 'AED $digits';
}

String? formatDubaiDay(DateTime? instant) {
  if (instant == null) return null;
  final day = instant.toUtc().add(const Duration(hours: 4));
  return '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
}

({DateTime day, String label})? savedOrderAppointment(
  Map<String, dynamic> detail,
) {
  final serviceDateTime = detail['serviceDateTime'];
  if (serviceDateTime is! String) return null;
  final match = RegExp(
    r'^(\d{4}-\d{2}-\d{2})[ T](\d{1,2}:\d{2}(?:\s*[-–~]\s*\d{1,2}:\d{2})?)$',
  ).firstMatch(serviceDateTime.trim());
  if (match == null) return null;
  final day = DateTime.tryParse(match[1]!);
  return day == null ? null : (day: day, label: match[2]!);
}

List<Map<String, dynamic>> _rows(dynamic payload) {
  if (payload is List) {
    return [
      for (final item in payload)
        if (item is Map) item.cast<String, dynamic>(),
    ];
  }
  if (payload is Map) {
    for (final key in ['records', 'list', 'rows', 'content', 'items', 'data']) {
      final value = payload[key];
      if (value is List) return _rows(value);
    }
  }
  return const [];
}

String? _readOrderStatusName(Map<String, dynamic> row) =>
    _i18n(row['statusNameI18n']) ??
    _systemText(row['statusName']) ??
    _systemText(row['status']);

int? _readOrderStatusCode(Map<String, dynamic> row) {
  final labels = row['statusNameI18n'];
  return _statusCode(row['orderStatus']) ??
      _statusCode(row['status']) ??
      _statusCode(labels is Map ? labels['en'] : null) ??
      _statusCode(_readOrderStatusName(row)) ??
      _statusCode(row['statusName']) ??
      _statusCode(labels is Map ? labels['zh'] ?? labels['zh-CN'] : null);
}

RemoteOrder? _one(Map<String, dynamic> raw) {
  final row = withPackageOrderView(raw);
  final orderNo = (row['orderNo'] ?? '').toString().trim();
  final orderId = (row['orderId'] ?? row['id'] ?? '').toString().trim();
  final id = orderNo.isNotEmpty ? orderNo : orderId;
  if (id.isEmpty) return null;
  final isPackage =
      row['packageOrder'] == true ||
      row['orderType']?.toString() == '2' ||
      (row['packageId'] != null && '${row['packageId']}'.trim().isNotEmpty);
  final visitNumber = isPackage ? packageVisitLimit(row) : null;
  final productId = isPackage ? row['packageId'] : row['spuId'];
  final title = _localizedOrderName(
    maps: isPackage
        ? [row['packageNameI18n'], row['nameI18n'], row['spuNameI18n']]
        : [row['spuNameI18n'], row['nameI18n']],
    names: isPackage
        ? [row['packageEnglishName'], row['spuName'], row['name']]
        : [row['spuEnglishName'], row['spuName'], row['name']],
    productId: productId,
    isPackage: isPackage,
  );
  final statusCode = _readOrderStatusCode(row);
  final status = statusCode != null && statusCode >= 0 && statusCode <= 6
      ? 'orders.status$statusCode'.tr
      : 'orders.statusUnknown'.tr;
  final amountValue =
      row['orderAmount'] ?? row['amountWithTax'] ?? row['salePrice'];
  final amountNumber = amountValue is num
      ? amountValue
      : num.tryParse('${amountValue ?? ''}');
  final preciseTime =
      _text(row['serviceDateTime']) ?? _text(row['serviceTime']);
  final serviceTime = preciseTime ?? _systemText(row['serviceTimeDisplay']);
  final when = _when(serviceTime, includeTime: preciseTime != null);
  final address =
      [row['serviceAddress'], row['building'], row['roomNo'], row['community']]
          .map((part) => part?.toString().trim() ?? '')
          .where((part) => part.isNotEmpty)
          .join(', ');
  return RemoteOrder(
    id: id,
    orderId: orderId,
    spuId: (row['spuId'] ?? '').toString(),
    title: title,
    status: status,
    amount: amountNumber == null ? '' : formatAed(amountNumber),
    isFree:
        amountNumber == 0 &&
        (row['orderAmount'] != null || row['amountWithTax'] != null),
    originalTotal: amountNumber == 0
        ? _nonNegativeAmount(row['originalAmountWithTax'])
        : null,
    when: when,
    scheduledAt: _scheduledServiceStart(preciseTime),
    scheduledDay:
        _serviceDayStamp(row['serviceTime']) ?? _serviceDayStamp(preciseTime),
    scheduledRange: _asInt(row['timeRange']),
    statusCode: statusCode,
    fulfilmentStatus: statusCode == 1 && !isPackage
        ? BookingFulfilmentStatus.fromPayload(row)
        : null,
    refundStatus: OrderRefundInfo.fromPayload(row['refundInfo'])?.status,
    paymentStatus:
        row['paymentStatus'] == null || '${row['paymentStatus']}'.trim().isEmpty
        ? null
        : _asInt(row['paymentStatus']) ?? -1,
    canAddAttach: row['canAddAttach'] is bool
        ? row['canAddAttach'] as bool
        : null,
    isPackage: isPackage,
    reviewed: row['reviewed'] == true,
    visitNumber: visitNumber,
    cancelledTimes: _nonnegativeCount(row['cancelledTimes']),
    remainingTimes: visitNumber == null
        ? _asInt(row['remainingTimes'])
        : packageRemainingVisits(row, visitNumber),
    totalTimes: visitNumber ?? _asInt(row['redeemTimes']),
    validUntil: parseServiceDate(row['validUntil']),
    supplierServiceStatus: _asInt(row['supplierServiceStatus']),
    anySupplierStarted:
        row['serviceStarted'] == true ||
        _suppliersHaveStarted(row['assignedSuppliers'] ?? row['suppliers']),
    canFulfill: row['canFulfill'] is bool ? row['canFulfill'] as bool : null,
    packageId: isPackage ? _text(row['packageId']) : null,
    packageServices: _packageServices(row['packageItems'], visitNumber),
    packageNeverBooked: row['neverBooked'] is bool
        ? row['neverBooked'] as bool
        : null,
    packageFulfillments: isPackage && row['fulfillmentList'] is List
        ? OrderFulfillment.listFrom(row['fulfillmentList'])
        : null,
    address: address,
    imageUrl: _text(row['spuImage']) ?? _firstUrl(row['imageUrls']),
    addOns: bookingOptionLabels(row, addOns: true),
  );
}

/// Only actual service scheduling fields belong here, never order creation time.
DateTime? _scheduledServiceStart(String? value) {
  if (value == null || !RegExp(r'\d{1,2}:\d{2}').hasMatch(value)) {
    return null;
  }
  return parseServiceDate(value);
}

String? _serviceDayStamp(dynamic value) => value is String
    ? RegExp(r'^(\d{4}-\d{2}-\d{2})(?:[ T]|$)')
          .firstMatch(value.trim())
          ?.group(1)
    : null;

/// Only actual service scheduling fields belong here, never order creation time.
DateTime? parseServiceDate(dynamic value) {
  if (value is num && value > 1000000000) {
    return DateTime.fromMillisecondsSinceEpoch(
      value < 1000000000000 ? value.toInt() * 1000 : value.toInt(),
      isUtc: true,
    );
  }
  if (value is! String) return null;
  final text = value.trim();
  final range = RegExp(
    r'^(\d{4}-\d{2}-\d{2}) (\d{1,2}:\d{2})\s*[-–~]\s*\d{1,2}:\d{2}$',
  ).firstMatch(text);
  final direct = range == null
      ? DateTime.tryParse(text)
      : DateTime.tryParse('${range[1]}T${range[2]!.padLeft(5, '0')}:00');
  if (range == null &&
      direct != null &&
      RegExp(r'(?:Z|[+-]\d{2}:?\d{2})$', caseSensitive: false).hasMatch(text)) {
    return direct;
  }
  final match = RegExp(r'^(\d{4}-\d{2}-\d{2})[ T](\d{1,2}:\d{2})')
      .firstMatch(text);
  final parsed =
      direct ??
      (match == null
          ? null
          : DateTime.tryParse('${match[1]}T${match[2]!.padLeft(5, '0')}:00'));
  if (parsed == null) return null;
  // Service wall times are Dubai times, independent of the device timezone.
  return DateTime.utc(
    parsed.year,
    parsed.month,
    parsed.day,
    parsed.hour,
    parsed.minute,
    parsed.second,
    parsed.millisecond,
  ).subtract(const Duration(hours: 4));
}

int? _statusCode(dynamic value) {
  final numeric = _asInt(value);
  if (numeric != null) return numeric;
  return const {
    'CREATED': 0,
    'UNPAID': 0,
    'PENDING_PAYMENT': 0,
    '待支付': 0,
    '未支付': 0,
    'ACTION_NEEDED': 1,
    'CONFIRMED': 1,
    'PAID': 1,
    'IN_PROGRESS': 1,
    '已确认': 1,
    'COMPLETED': 2,
    '已完成': 2,
    'CANCELLED': 3,
    'CANCELED': 3,
    '已取消': 3,
    '取消': 3,
    'ملغى': 3,
    'ملغي': 3,
    'تم_الإلغاء': 3,
    'REFUNDING': 4,
    '退款中': 4,
    'REFUNDED': 5,
    '已退款': 5,
    'REFUND_REFUSE': 6,
    'REFUND_REJECTED': 6,
    'REFUNDREFUSE': 6,
    'REFUNDED_FAIL': 6,
    'REFUND_FAILED': 6,
    '退款失败': 6,
    '退款被拒绝': 6,
  }[value?.toString().trim().toUpperCase().replaceAll(RegExp(r'[\s-]+'), '_')];
}

List<PackageServiceLine> _packageServices(dynamic value, int? visitNumber) {
  if (value is! List) return const [];
  final lines = <PackageServiceLine>[];
  for (final item in value) {
    if (item is! Map) continue;
    final row = item.cast<String, dynamic>();
    final name = _localizedOrderName(
      maps: [row['spuNameI18n']],
      names: [row['spuEnglishName'], row['spuName']],
      productId: row['spuId'],
    );
    final specs = row['specI18n'];
    final specParts = <String>[];
    if (specs is List) {
      for (final spec in specs) {
        if (spec is! Map) continue;
        final text = [
          _i18n(spec['specTypeNameI18n']),
          _i18n(spec['specValueNameI18n']),
        ].whereType<String>().where((part) => part.isNotEmpty).join(': ');
        if (text.isNotEmpty) specParts.add(text);
      }
    }
    final total =
        visitNumber ?? _asInt(row['totalTimes']) ?? _asInt(row['redeemTimes']);
    final occupied = _asInt(row['occupiedTimes']);
    final explicitRemaining = visitNumber == null
        ? _asInt(row['remainingTimes'])
        : packageRemainingVisits(row, visitNumber);
    final remaining =
        explicitRemaining ??
        (total != null && occupied != null
            ? (total - occupied).clamp(0, total)
            : null);
    if (row['spuId'] == null && total == null && remaining == null) continue;
    lines.add(
      PackageServiceLine(
        name: name,
        spec: specParts.join(' / '),
        total: total,
        completed: _asInt(row['completedTimes']),
        cancelled: _nonnegativeCount(row['cancelledTimes']),
        inProgress: _asInt(row['inProgressTimes']),
        remaining: remaining,
      ),
    );
  }
  return lines;
}

class ReceiptEmail {
  const ReceiptEmail({required this.email, required this.count});
  final String email;
  final int count;

  static ReceiptEmail from(dynamic data) {
    final row = data is Map ? data : const {};
    return ReceiptEmail(
      email: _text(row['email']) ?? '',
      count: _asInt(row['receiptCount']) ?? 0,
    );
  }
}

Map<String, dynamic> _receiptEmailBody({
  String? orderNo,
  String? orderId,
  String? email,
}) {
  final number = orderNo?.trim() ?? '';
  final id = int.tryParse(orderId?.trim() ?? '');
  return {
    if (number.isNotEmpty) 'orderNo': number,
    'orderId': ?id,
    if (email != null) 'email': email.trim(),
  };
}

bool receiptEmailOk(String value) {
  final email = value.trim();
  return email.isNotEmpty &&
      email.length <= 254 &&
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email);
}

/// 与发送接口的邮箱报错一致。空邮箱和格式错误分开提示。
String? receiptEmailProblem(String value) {
  final email = value.trim();
  if (email.isEmpty) return 'receipt.emailRequired'.tr;
  if (!receiptEmailOk(email)) return 'receipt.emailInvalid'.tr;
  return null;
}

int? _nonnegativeCount(dynamic value) {
  final n = num.tryParse('$value');
  return n != null && n.isFinite && n >= 0 && n % 1 == 0 ? n.toInt() : null;
}

int? _asInt(dynamic value) {
  if (value is num) return value.toInt();
  if (value == null) return null;
  return int.tryParse(value.toString());
}

String? _text(dynamic value) {
  if (value is! String && value is! num) return null;
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

String? _firstUrl(dynamic value) {
  if (value is! List) return null;
  for (final item in value) {
    final text = _text(item);
    if (text != null) return text;
  }
  return null;
}

String _localizedOrderName({
  required List<dynamic> maps,
  required List<dynamic> names,
  dynamic productId,
  bool isPackage = false,
}) {
  final language = Get.locale?.languageCode ?? 'en';
  final keys = [language, if (language == 'zh') 'zh-CN', 'en'];
  bool usable(String value) =>
      language == 'zh' || !_hanCharacters.hasMatch(value);

  for (final map in maps) {
    if (map is! Map) continue;
    for (final key in keys) {
      final value = _text(map[key]);
      if (value != null && usable(value)) return value;
    }
  }

  if (language != 'zh' && names.isNotEmpty) {
    final explicitEnglish = _text(names.first);
    if (explicitEnglish != null && usable(explicitEnglish)) {
      return explicitEnglish;
    }
  }

  final id = _text(productId);
  if (id != null && Get.isRegistered<CatalogRepository>()) {
    final catalog = Get.find<CatalogRepository>();
    final localized = isPackage
        ? catalog.packageById(id)?.nameI18n
        : catalog.serviceById(id)?.nameI18n;
    if (localized != null) {
      for (final key in keys) {
        final value = _text(localized[key]);
        if (value != null && usable(value)) return value;
      }
    }
  }

  final fallbackNames = language == 'zh'
      ? [...names.skip(1), if (names.isNotEmpty) names.first]
      : names.skip(1);
  for (final raw in fallbackNames) {
    final value = _text(raw);
    if (value != null && usable(value)) return value;
  }
  final generic = isPackage ? 'orders.packageKind'.tr : 'orders.service'.tr;
  return id == null ? generic : '$generic #$id';
}

String? _systemText(dynamic value) {
  final text = _text(value);
  if (text == null) return null;
  return Get.locale?.languageCode != 'zh' && _hanCharacters.hasMatch(text)
      ? null
      : text;
}

String? _i18n(dynamic value) {
  if (value is! Map) return null;
  for (final key in catalogLocaleKeys()) {
    final text = _systemText(value[key]);
    if (text != null) return text;
  }
  for (final item in value.values) {
    final text = _systemText(item);
    if (text != null) return text;
  }
  return null;
}

String _when(dynamic value, {bool includeTime = false}) {
  if (value == null) return '';
  if (value is num) {
    final ms = value < 1000000000000 ? value.toInt() * 1000 : value.toInt();
    return _date(
      includeTime
          ? DateTime.fromMillisecondsSinceEpoch(
              ms,
              isUtc: true,
            ).add(const Duration(hours: 4))
          : DateTime.fromMillisecondsSinceEpoch(ms),
      includeTime: includeTime,
    );
  }
  final text = value.toString().trim();
  if (text.isEmpty) return '';
  if (RegExp(r'^\d{4}-\d{2}-\d{2}[ T]\d{1,2}:\d{2}\s*[-–~]\s*\d{1,2}:\d{2}$')
      .hasMatch(text)) {
    return text;
  }
  if (includeTime &&
      !RegExp(r'\d{2}:\d{2}\s*[-–]\s*\d{2}:\d{2}').hasMatch(text)) {
    final service = parseServiceDate(value);
    if (service != null) {
      return _date(
        service.toUtc().add(const Duration(hours: 4)),
        includeTime: true,
      );
    }
  }
  final parsed = DateTime.tryParse(text);
  if (parsed == null) return _systemText(text) ?? '';
  return _date(parsed, includeTime: includeTime);
}

String _date(DateTime date, {bool includeTime = false}) {
  final lang = Get.locale?.languageCode ?? 'en';
  if (!includeTime || lang == 'zh') {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    final stamp = lang == 'zh'
        ? '${date.year}年${date.month}月${date.day}日'
        : '${date.year}-$month-$day';
    if (!includeTime) return stamp;
    return '$stamp ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  const weekdays = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  final hour = date.hour;
  final clockHour = hour % 12 == 0 ? 12 : hour % 12;
  final minute = date.minute.toString().padLeft(2, '0');
  final period = hour < 12 ? 'AM' : 'PM';
  final weekday = weekdays[date.weekday - 1];
  return '$weekday, ${date.day} ${months[date.month - 1]} ${date.year} · $clockHour:$minute $period';
}

num? _nonNegativeAmount(dynamic raw) {
  final number = raw is num ? raw : num.tryParse('$raw');
  return number != null && number.isFinite && number >= 0 ? number : null;
}

enum VisitStatus { pending, scheduled, completed, cancelled }

enum ServiceStage {
  notStarted('fulfillment.notStarted'),
  accepted('fulfillment.accepted'),
  departed('fulfillment.departed'),
  arrived('fulfillment.arrived'),
  completed('fulfillment.completed');

  const ServiceStage(this.labelKey);
  final String labelKey;

  bool get hasStarted =>
      this == departed || this == arrived || this == completed;

  static ServiceStage? fromPayload(
    Object? code,
    Map<String, String> timeline,
  ) => switch (_asInt(code)) {
    0 => notStarted,
    4 => accepted,
    3 => departed,
    1 => arrived,
    2 => completed,
    _ =>
      values.reversed
          .where(
            (stage) =>
                stage != notStarted && timeline.containsKey(stage.labelKey),
          )
          .firstOrNull,
  };
}

const _visitTimes = {
  'departTime': 'fulfillment.departed',
  'arriveTime': 'fulfillment.arrived',
  'completeTime': 'fulfillment.completed',
  'cancelTime': 'orders.status3',
};

/// Accepts nested package metadata and the older flat wire shape. Order
/// identity, payment status and current supplier progress stay at the root.
Map<String, dynamic> withPackageOrderView(Map<String, dynamic> row) {
  final view = row['packageView'];
  if (view is! Map) return row;
  final fields = <String, dynamic>{
    if (_asInt(row['orderType']) == null && _asInt(view['orderType']) != null)
      'orderType': view['orderType'],
    if (row['packageOrder'] is! bool && view['packageOrder'] is bool)
      'packageOrder': view['packageOrder'],
    if ((_asInt(view['packageId']) ?? 0) > 0) 'packageId': view['packageId'],
    if (view['packageNameI18n'] case final Map names when names.isNotEmpty)
      'packageNameI18n': names,
    if (view['imageUrls'] case final List images when images.isNotEmpty)
      'imageUrls': images,
    'visitNumber': ?packageVisitLimit(view),
    'cancelledTimes': ?_nonnegativeCount(view['cancelledTimes']),
    for (final key in ['redeemTimes', 'occupiedTimes', 'remainingTimes'])
      if ((_asInt(view[key]) ?? -1) >= 0) key: view[key],
    if (parseServiceDate(view['validUntil']) != null)
      'validUntil': view['validUntil'],
    if (view['canFulfill'] is bool) 'canFulfill': view['canFulfill'],
    if (view['packageItems'] is List) 'packageItems': view['packageItems'],
    if (view['fulfillmentList'] is List)
      'fulfillmentList': view['fulfillmentList'],
    if (view['packageSnapshot'] case final Map snapshot
        when snapshot.isNotEmpty)
      'packageSnapshot': snapshot,
  };
  if (fields.entries.every((entry) => row[entry.key] == entry.value)) {
    return row;
  }
  return {...row, ...fields};
}

Map<String, String> _fulfillmentTimeline(Map raw, Map<String, String> fields) =>
    {
      for (final event in fields.entries)
        if (parseServiceDate(raw[event.key]) != null)
          event.value: _when(raw[event.key], includeTime: true),
    };

Map<String, String> _withAggregateServiceTimes(
  Map<String, String> timeline,
  ServiceStage? stage,
  Object? assignments,
) {
  if (stage == null || assignments is! List || assignments.isEmpty) {
    return timeline;
  }

  // Older responses can omit the aggregate timestamp. The milestone is reached
  // when the last assignment reached it, and every timestamp must be known.
  DateTime? lastTime(ServiceStage milestone, String field) {
    if (milestone.index > stage.index) return null;
    DateTime? latest;
    for (final row in assignments) {
      if (row is! Map) return null;
      final recorded = ServiceStage.fromPayload(row['serviceStatus'], const {});
      final time = parseServiceDate(row[field]);
      if (time == null ||
          (recorded != null && recorded.index < milestone.index)) {
        return null;
      }
      if (latest == null || time.isAfter(latest)) latest = time;
    }
    return latest;
  }

  String? milestoneTime(ServiceStage milestone, String field) =>
      timeline[milestone.labelKey] ??
      switch (lastTime(milestone, field)) {
        final time? => _when(time.toIso8601String(), includeTime: true),
        null => null,
      };

  return {
    for (final (milestone, field) in const [
      (ServiceStage.departed, 'departTime'),
      (ServiceStage.arrived, 'arriveTime'),
      (ServiceStage.completed, 'completeTime'),
    ])
      milestone.labelKey: ?milestoneTime(milestone, field),
    ...timeline,
  };
}

bool _suppliersHaveStarted(Object? raw) {
  if (raw is! List) return false;
  for (final provider in raw.whereType<Map>()) {
    final stage = ServiceStage.fromPayload(
      provider['serviceStatus'],
      _fulfillmentTimeline(provider, _visitTimes),
    );
    if (stage?.hasStarted == true) return true;
  }
  return false;
}

class OrderFulfillment {
  const OrderFulfillment({
    required this.sequence,
    required this.reference,
    required this.service,
    required this.status,
    required this.when,
    required this.address,
    required this.contact,
    this.id,
    this.serviceKey = '',
    this.state = VisitStatus.pending,
    this.notes,
    this.serviceStage,
    this.timeline = const {},
    this.spuId = '',
    this.scheduledDay,
    this.scheduledRange,
    bool? requiresLaterVisitLead,
    this.anySupplierStarted = false,
    this.rescheduleUsed = false,
    this.serverCanReschedule,
    this.cannotRescheduleReason,
  }) : requiresLaterVisitLead = requiresLaterVisitLead ?? (sequence > 1);
  final int sequence;
  final String reference;
  final String service;
  final String status;
  final String when;
  final String address;
  final String contact;
  final String? id;
  final String serviceKey;
  final VisitStatus state;
  final String? notes;
  final ServiceStage? serviceStage;
  final Map<String, String> timeline;
  final String spuId;
  final String? scheduledDay;
  final int? scheduledRange;
  final bool requiresLaterVisitLead;
  final bool anySupplierStarted;
  final bool rescheduleUsed;
  final bool? serverCanReschedule;
  final String? cannotRescheduleReason;

  bool get supplierHasStarted =>
      anySupplierStarted || serviceStage?.hasStarted == true;

  bool get showRescheduleOptions =>
      state == VisitStatus.scheduled &&
      !supplierHasStarted &&
      reference.isNotEmpty;

  DateTime? get rescheduleDeadline => _dubaiVisitStartUtc(
    scheduledDay,
    scheduledRange,
    appointment: when,
  )?.subtract(const Duration(hours: 2));

  // The order-level refund check can describe a different visit. Use only
  // this fulfillment's eligibility and recheck the clock before submitting.
  String? rescheduleBlockReason({DateTime? now}) {
    if (!showRescheduleOptions) return 'fulfillment.rescheduleUnavailable'.tr;
    if (rescheduleUsed) return 'fulfillment.rescheduleUsed'.tr;
    final deadline = rescheduleDeadline;
    if (deadline != null && (now ?? DateTime.now()).isAfter(deadline)) {
      return 'fulfillment.rescheduleTooLate'.tr;
    }
    if (serverCanReschedule == false) {
      return cannotRescheduleReason ?? 'fulfillment.rescheduleUnavailable'.tr;
    }
    return null;
  }

  bool get canReschedule => rescheduleBlockReason() == null;

  /// 服务人员已出发或已到达，这时可以取消这一次，取消后不能再改期。
  bool get enRouteOrArrived =>
      state == VisitStatus.scheduled &&
      (serviceStage == ServiceStage.departed ||
          serviceStage == ServiceStage.arrived ||
          timeline.containsKey(ServiceStage.departed.labelKey) ||
          timeline.containsKey(ServiceStage.arrived.labelKey));

  /// 距这次上门开始不足 2 小时，或时间解析不了。正好 2 小时不算以内。时区 Asia/Dubai。
  bool get withinTwoHours => packageVisitWithinTwoHours(
    serviceDate: scheduledDay,
    timeRange: scheduledRange,
  );

  static List<OrderFulfillment> listFrom(dynamic value) {
    if (value is! List) return const [];
    final items = <OrderFulfillment>[];
    for (final (index, raw) in value.indexed) {
      if (raw is! Map) continue;
      final schedule = _asInt(raw['scheduleStatus']);
      final service = _asInt(raw['serviceStatus']);
      final cancelled = schedule == 2;
      final timeline = _fulfillmentTimeline(raw, _visitTimes);
      final reported = cancelled
          ? null
          : ServiceStage.fromPayload(service, timeline);
      // 待预约的 0 仍显示预约状态。已经约上的 0 才是客人看到的「未开始」。
      final stage = reported == ServiceStage.notStarted && schedule != 1
          ? null
          : reported;
      final state = switch ((schedule, service)) {
        (2, _) => VisitStatus.cancelled,
        (_, 2) => VisitStatus.completed,
        (1, _) || (_, 1 || 3 || 4) => VisitStatus.scheduled,
        _ => VisitStatus.pending,
      };
      final status =
          stage?.labelKey.tr ??
          switch (state) {
            VisitStatus.pending => 'fulfillment.unscheduled'.tr,
            VisitStatus.scheduled => 'fulfillment.scheduled'.tr,
            VisitStatus.completed => 'fulfillment.completed'.tr,
            VisitStatus.cancelled => 'orders.status3'.tr,
          };
      String scheduleText(dynamic value) {
        final text = _text(value);
        if (text == null) return '';
        return RegExp(r'\d{1,2}:\d{2}').hasMatch(text)
            ? _when(value, includeTime: true)
            : text;
      }

      final displayTime = _systemText(raw['serviceTimeDisplay']);
      final fullTime = _text(raw['serviceDateTime']);
      final includesTime = RegExp(r'\d{1,2}:\d{2}');
      final reference = _text(raw['fulfillmentNo']) ?? '';
      final serviceName = _i18n(raw['spuNameI18n']) ?? 'orders.service'.tr;
      // The server encodes the per-service sequence in the fulfillment number.
      // A list index can also be the first visit of a different service.
      final quota = RegExp(r'-(SPU\d+|SKU\d+)-N(\d+)$').firstMatch(reference);
      final persisted = _asInt(raw['seqNo']);
      final sequence = persisted != null && persisted > 0
          ? persisted
          : _asInt(quota?.group(2));
      final skuId = _text(raw['skuId']);
      final spuId = _text(raw['spuId']);
      items.add(
        OrderFulfillment(
          id: _text(raw['fulfillmentId'] ?? raw['id']),
          sequence: sequence != null && sequence > 0 ? sequence : index + 1,
          requiresLaterVisitLead: sequence != null && sequence > 1,
          reference: reference,
          service: serviceName,
          status: status,
          state: state,
          serviceKey:
              quota?.group(1) ??
              (skuId != null
                  ? 'SKU$skuId'
                  : spuId != null
                  ? 'SPU$spuId'
                  : serviceName),
          when: displayTime != null && includesTime.hasMatch(displayTime)
              ? displayTime
              : fullTime != null
              ? scheduleText(fullTime)
              : displayTime ?? scheduleText(raw['serviceDate']),
          address: [
            raw['serviceAddress'],
            raw['building'],
            raw['roomNo'],
            raw['community'],
          ].map((v) => _text(v)).whereType<String>().toSet().join(', '),
          contact:
              [raw['firstName'], raw['lastName'], raw['phone'], raw['email']]
                  .map((v) => _text(v))
                  .whereType<String>()
                  .where((v) => v != '-')
                  .join(' · '),
          notes: _text(raw['remark']),
          serviceStage: stage,
          timeline: _withAggregateServiceTimes(
            timeline,
            stage,
            raw['suppliers'],
          ),
          spuId: spuId ?? '',
          scheduledDay:
              _serviceDayStamp(raw['serviceDate']) ??
              _serviceDayStamp(fullTime),
          scheduledRange: _asInt(raw['timeRange']),
          serverCanReschedule: raw['canReschedule'] is bool
              ? raw['canReschedule'] as bool
              : null,
          cannotRescheduleReason: _i18n(raw['cannotRescheduleReason']),
          rescheduleUsed: raw['rescheduleUsed'] is bool
              ? raw['rescheduleUsed'] as bool
              : raw['canReschedule'] != true && raw['rescheduled'] == true,
          anySupplierStarted:
              !cancelled &&
              (raw['serviceStarted'] == true ||
                  stage?.hasStarted == true ||
                  _suppliersHaveStarted(raw['suppliers'])),
        ),
      );
    }
    return items;
  }
}
