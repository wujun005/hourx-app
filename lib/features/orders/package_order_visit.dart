import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/booking/confirmation_rules.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/orders/order_repository.dart';
import 'package:hourx_app/features/packages/package_purchase.dart';

enum PackageVisitState { completed, scheduled, partial, pending, cancelled }

class PackageVisitPlan {
  PackageVisitPlan(OrderReceipt receipt, Map<String, dynamic> raw) {
    final detail = withPackageOrderView(raw);
    // 取消会作废这一次，序号不回收。第 2 次取消后再约，新的预约显示为第 3 次。
    // 即使库里的序号撞车，已取消的那次也先占住原来的次数。
    final ranked = [...receipt.fulfillments]
      ..sort((left, right) {
        final sequence = left.sequence.compareTo(right.sequence);
        if (sequence != 0) return sequence;
        final leftCancelled = left.state == VisitStatus.cancelled;
        final rightCancelled = right.state == VisitStatus.cancelled;
        if (leftCancelled != rightCancelled) return leftCancelled ? -1 : 1;
        return (left.id ?? '').compareTo(right.id ?? '');
      });
    final byNumber = <int, List<OrderFulfillment>>{};
    final usedByService = <String, Set<int>>{};
    var maxSequence = 0;
    for (final visit in ranked) {
      final used = usedByService.putIfAbsent(visit.serviceKey, () => <int>{});
      var number = visit.sequence > 0 ? visit.sequence : 1;
      if (used.contains(number)) {
        number = used.reduce((left, right) => left > right ? left : right) + 1;
      }
      used.add(number);
      if (number > maxSequence) maxSequence = number;
      numbers[visit] = number;
      byNumber.putIfAbsent(number, () => []).add(visit);
    }

    final order = receipt.order;
    final quotas = <({int total, int remaining})>[];
    if (order.visitNumber case final limit?) {
      total = limit;
      if (order.packageVisitRemaining case final remaining?) {
        quotas.add((total: limit, remaining: remaining.clamp(0, limit)));
      }
    } else {
      for (final line in order.packageServices) {
        final count = line.total;
        if (count == null || count <= 0) continue;
        if (count > total) total = count;
        final remaining = line.remaining;
        if (remaining != null) {
          quotas.add((total: count, remaining: remaining.clamp(0, count)));
        }
      }
      if (order.packageServices.isEmpty && byNumber.length <= 1) {
        final count = int.tryParse('${detail['redeemTimes']}');
        if (count != null && count > 0) {
          total = count;
          if (order.remainingTimes case final remaining?) {
            quotas.add((total: count, remaining: remaining.clamp(0, count)));
          }
        }
      }
      if (total < maxSequence) total = maxSequence;
      if (total == 0) total = byNumber.length;
    }

    final expiry = parseServiceDate(detail['validUntil']);
    final today = dubaiToday();
    final expired =
        expiry != null &&
        expiry
            .toUtc()
            .add(const Duration(hours: 4))
            .isBefore(DateTime.utc(today.year, today.month, today.day));
    unavailable =
        !order.canBookVisit || detail['canFulfill'] == false || expired;
    var earlierVisitOpen = false;
    for (var number = 1; number <= total; number++) {
      final visits = byNumber[number];
      final live =
          visits
              ?.where((visit) => visit.state != VisitStatus.cancelled)
              .toList() ??
          const <OrderFulfillment>[];
      final cancelledOnly = visits != null && visits.isNotEmpty && live.isEmpty;
      final open =
          !cancelledOnly &&
          quotas.any(
            (quota) =>
                number <= quota.total && number > quota.total - quota.remaining,
          );
      final unfinished = live.any(
        (visit) => visit.state == VisitStatus.scheduled,
      );
      if (open && !unavailable && !earlierVisitOpen && !unfinished) {
        nextVisit ??= number;
        available++;
      }
      if (unfinished) earlierVisitOpen = true;
      if (cancelledOnly) {
        states[number] = PackageVisitState.cancelled;
      } else if (visits == null || live.isEmpty) {
        if (!open &&
            quotas.any((quota) => number <= quota.total - quota.remaining)) {
          states[number] = PackageVisitState.pending;
        }
      } else if (open) {
        states[number] = PackageVisitState.partial;
      } else if (live.every((visit) => visit.state == VisitStatus.completed)) {
        states[number] = PackageVisitState.completed;
        completed++;
      } else if (live.any(
        (visit) =>
            visit.state == VisitStatus.scheduled ||
            visit.state == VisitStatus.completed,
      )) {
        states[number] = PackageVisitState.scheduled;
        scheduled++;
      } else {
        states[number] = PackageVisitState.pending;
      }
    }
  }

  int total = 0;
  int completed = 0;
  int scheduled = 0;
  int available = 0;
  int? nextVisit;
  late final bool unavailable;
  final states = <int, PackageVisitState>{};
  final numbers = <OrderFulfillment, int>{};
}

Future<void> schedulePackageVisit(
  RemoteOrder order, {
  int? expectedVisit,
  bool Function()? isCurrent,
}) async {
  final auth = Get.find<AuthController>();
  final owner = auth.session.value;
  final revision = auth.revision;
  bool active() =>
      auth.isLoggedIn &&
      revision == auth.revision &&
      identical(owner, auth.session.value) &&
      (isCurrent?.call() ?? true);
  if (!active()) return;
  final repository = Get.find<OrderRepository>();
  final detail = await repository.detail(order.id);
  if (!active()) return;
  final receipt = OrderReceipt.fromMap(detail, order);
  final plan = PackageVisitPlan(receipt, detail);
  if (receipt.fulfillments.any(
    (visit) => visit.state == VisitStatus.scheduled,
  )) {
    throw ApiException('orders.finishCurrentVisit'.tr);
  }
  if (detail.isEmpty || plan.unavailable) {
    throw ApiException('pkg.unavailable'.tr);
  }
  if (expectedVisit != null && plan.nextVisit != expectedVisit) {
    throw ApiException('confirm.packageChanged'.tr);
  }
  final orderId =
      packagePositiveId(receipt.order.orderId) ??
      await repository.lookupOrderId(order.id);
  if (!active()) return;
  final draft = orderId == null
      ? null
      : packageFollowUpDraft(
          order: order,
          detail: detail,
          orderId: orderId,
          visitNumber: plan.nextVisit,
        );
  if (draft == null) throw ApiException('pkg.unavailable'.tr);
  await Get.toNamed(AppRoutes.confirm, arguments: draft);
}

/// Uses the purchased snapshot and all remaining services, never the first SKU
/// as a substitute for a whole package. The caller resolves an actual order ID.
CheckoutDraft? packageFollowUpDraft({
  required RemoteOrder order,
  required Map<String, dynamic> detail,
  required String orderId,
  int? visitNumber,
}) {
  final data = packageOrderBookingData(
    order: order,
    detail: detail,
    orderId: orderId,
    remainingOnly: true,
  );
  if (data == null) return null;
  final services = data['packageServices'] as List<Map<String, dynamic>>;
  return CheckoutDraft(
    mode: 'pay',
    title: order.title,
    imageUrl: order.imageUrl,
    spuId: '${services.first['spuId']}', // Compatibility field; the list is authoritative.
    orderId: orderId,
    packageVisitNumber: visitNumber,
    skuDetail: data,
  );
}

Map<String, dynamic>? packageOrderBookingData({
  required RemoteOrder order,
  required Map<String, dynamic> detail,
  required String orderId,
  bool remainingOnly = false,
}) {
  final reference = '${detail['orderNo'] ?? ''}'.trim();
  if (reference.isNotEmpty && reference != order.id) return null;
  final metadata = withPackageOrderView(detail);
  final snapshot = metadata['packageSnapshot'];
  final packageId = packagePositiveId(
    metadata['packageId'] ?? (snapshot is Map ? snapshot['packageId'] : null),
  );
  if (packageId == null || packagePositiveId(orderId) == null) return null;
  final services = purchasedPackageServices(
    metadata,
    orderId: orderId,
    packageId: packageId,
    remainingOnly: remainingOnly,
  );
  if (services == null || services.isEmpty) return null;
  return {
    'packageMode': true,
    if (remainingOnly) 'packageVisit': true,
    'orderNo': order.id,
    'packageId': packageId,
    'packageServices': services,
  };
}
