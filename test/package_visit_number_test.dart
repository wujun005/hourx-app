import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/features/orders/order_repository.dart';
import 'package:hourx_app/features/orders/package_order_visit.dart';
import 'package:hourx_app/features/packages/package_purchase.dart';

Map<String, dynamic> _service(int id) => {
  'spuId': id,
  'skuId': id + 10,
  'bindType': 2,
  'redeemTimes': 8,
  'totalTimes': 8,
  'remainingTimes': 7,
};

Map<String, dynamic> _detail({
  bool closed = false,
  bool inProgress = false,
  bool includeHistory = true,
}) => {
  'orderId': 42,
  'packageOrder': true,
  'orderStatus': closed ? 2 : 1,
  'packageView': {
    'packageId': 8,
    'visitNumber': '3',
    'redeemTimes': 16,
    'remainingTimes': closed || inProgress ? 0 : 1,
    'canFulfill': !closed && !inProgress,
    'packageItems': [
      for (final id in [1, 2])
        {
          ..._service(id),
          'completedTimes': closed && !inProgress ? 2 : 1,
          'inProgressTimes': inProgress ? 1 : 0,
        },
    ],
    if (includeHistory)
      'fulfillmentList': [
        for (final id in [1, 2])
          for (final seq in [1, 2, if (closed || inProgress) 3])
            {
              'seqNo': seq,
              'spuId': id,
              'skuId': id + 10,
              'fulfillmentNo': 'PK-SPU$id-N$seq',
              'scheduleStatus': seq == 2 ? 2 : 1,
              'serviceStatus': seq == 3 && inProgress ? 1 : 2,
            },
      ],
  },
};

void main() {
  setUp(() {
    Get.testMode = true;
    Get.locale = const Locale('en');
  });
  tearDown(Get.reset);

  test(
    'catalog and checkout prioritize the unified limit over names and items',
    () {
      final catalog = {
        'visitNumber': 3,
        'redeemTimes': 16,
        'packageName': '8 visits',
        'items': [_service(1), _service(2)..remove('redeemTimes')],
      };
      expect(packageVisitCount(catalog), 3);
      final plan = PackagePurchasePlan.parse(catalog)!;
      expect(plan.visits, 3);
      expect(plan.items.map((item) => item.visits), [3, 3]);
      for (final invalid in [null, 0, -1, 1.2, '']) {
        expect(packageVisitCount({...catalog, 'visitNumber': invalid}), 8);
      }
    },
  );

  test('purchased snapshot supplies the limit when only occupied count is returned', () {
    final raw = {
      'orderId': 42,
      'packageOrder': true,
      'orderStatus': 1,
      'packageSnapshot': {
        'packageId': 8,
        'visitNumber': 3,
        'items': [_service(1), _service(2)..remove('redeemTimes')],
      },
      'occupiedTimes': 2,
    };
    final order = RemoteOrder.listFrom([raw]).single;
    expect(order.packageVisitTotal, 3);
    expect(order.packageVisitRemaining, 1);
    final purchased = purchasedPackageServices(
      raw,
      orderId: '42',
      packageId: '8',
    )!;
    expect(purchased.map((row) => row['redeemTimes']), [3, 3]);
    final plan = PackageVisitPlan(OrderReceipt.fromMap(raw, order), raw);
    expect(plan.nextVisit, 3);
  });

  test(
    'cancellation consumes its slot and the live order bounds follow-up visits',
    () {
      final raw = _detail();
      final order = RemoteOrder.listFrom([raw]).single;
      expect(order.packageVisitTotal, 3);
      expect(order.packageVisitRemaining, 1);
      expect(order.canBookVisit, isTrue);
      final plan = PackageVisitPlan(OrderReceipt.fromMap(raw, order), raw);
      expect(plan.total, 3);
      expect(plan.completed, 1);
      expect(plan.states[2], PackageVisitState.cancelled);
      expect(plan.available, 1);
      expect(plan.nextVisit, 3);
      final services = purchasedPackageServices(
        raw,
        orderId: '42',
        packageId: '8',
        remainingOnly: true,
      )!;
      expect(services.map((row) => row['remainingTimes']), [1, 1]);
    },
  );

  test('closed and exhausted bundle retains history without reporting every visit completed', () {
    for (final includeHistory in [false, true]) {
      final raw = _detail(closed: true, includeHistory: includeHistory);
      final order = RemoteOrder.listFrom([raw]).single;
      expect(order.packageState, PackageOrderState.completed);
      expect(order.statusMessageKey, 'receipt.statusPackageClosed');
      expect(order.isUpcoming, isFalse);
      expect(order.packageVisitCompleted, 2);
      expect(order.packageVisitRemaining, 0);
      expect(order.canBookVisit, isFalse);
      expect(
        purchasedPackageServices(
          raw,
          orderId: '42',
          packageId: '8',
          remainingOnly: true,
        ),
        isNull,
      );
      final receipt = OrderReceipt.fromMap(raw, order);
      final plan = PackageVisitPlan(receipt, raw);
      expect(plan.nextVisit, isNull);
      if (includeHistory) {
        expect(plan.states[2], PackageVisitState.cancelled);
        expect(plan.completed, 2);
        expect(receipt.fulfillments, hasLength(6));
      }
    }
  });

  test(
    'the last occupied visit remains active while service is in progress',
    () {
      for (final includeHistory in [false, true]) {
        final raw = _detail(
          closed: true,
          inProgress: true,
          includeHistory: includeHistory,
        );
        final order = RemoteOrder.listFrom([raw]).single;
        expect(order.packageState, PackageOrderState.active);
        expect(order.canBookVisit, isFalse);
      }
    },
  );

  test('summary-only cancellation counts stay separate from completion', () {
    final raw = <String, dynamic>{
      'orderId': 42,
      'packageOrder': true,
      'orderStatus': 2,
      'packageView': {
        'visitNumber': 3,
        'remainingTimes': 0,
        'cancelledTimes': '3',
        'fulfillmentList': [],
      },
    };
    final order = RemoteOrder.listFrom([raw]).single;
    expect(order.packageVisitCancelled, 3);
    expect(order.packageVisitCompleted, isNull);
    expect(order.statusMessageKey, 'receipt.statusPackageClosed');
    expect(order.isUpcoming, isFalse);
    expect(order.canBookVisit, isFalse);
    final receipt = OrderReceipt.fromMap({}, order);
    expect(receipt.order.packageVisitCancelled, 3);
    expect(PackageVisitPlan(receipt, raw).nextVisit, isNull);
  });

  test(
    'legacy service cancellations sum, unified cancellations use the maximum',
    () {
      final raw = <String, dynamic>{
        'orderId': 42,
        'packageOrder': true,
        'orderStatus': 1,
        'redeemTimes': 3,
        'remainingTimes': 0,
        'packageItems': [
          for (final count in [2, 1])
            {
              'spuId': count,
              'totalTimes': count,
              'remainingTimes': 0,
              'inProgressTimes': 0,
              'completedTimes': 0,
              'cancelledTimes': count,
            },
        ],
      };
      final legacy = RemoteOrder.listFrom([raw]).single;
      expect(legacy.packageVisitCancelled, 3);
      expect(legacy.packageVisitTotal, 2);
      expect(legacy.packageVisitCompleted, 0);
      expect(legacy.isUpcoming, isFalse);
      expect(legacy.statusMessageKey, 'receipt.statusPackageClosed');
      expect(legacy.canBookVisit, isFalse);
      expect(legacy.canManage, isFalse);
      final unified = RemoteOrder.listFrom([
        {...raw, 'visitNumber': 2},
      ]).single;
      expect(unified.packageVisitCancelled, 2);
      // The second service still lacks one terminal visit.
      expect(unified.packageState, PackageOrderState.active);
      final explicit = RemoteOrder.listFrom([
        {...raw, 'cancelledTimes': 0},
      ]).single;
      expect(explicit.packageVisitCancelled, 0);
    },
  );

  test('restored credits remain bookable and ongoing service blocks the next visit', () {
    final raw = _detail(includeHistory: false);
    final view = raw['packageView'] as Map;
    view['cancelledTimes'] = 2;
    final items = view['packageItems'] as List;
    for (final row in items) {
      row['cancelledTimes'] = 2;
      row['remainingTimes'] = 1;
    }
    final order = RemoteOrder.listFrom([raw]).single;
    expect(order.packageVisitRemaining, 1);
    expect(order.packageVisitCompleted, 1);
    expect(order.packageVisitCancelled, 2);
    expect(order.canBookVisit, isTrue);
    expect(
      PackageVisitPlan(OrderReceipt.fromMap(raw, order), raw).nextVisit,
      3,
    );
    items.first['inProgressTimes'] = 1;
    view.remove('canFulfill');
    final waiting = RemoteOrder.listFrom([raw]).single;
    expect(waiting.packageWaitingForPreviousVisit, isTrue);
    expect(waiting.canBookVisit, isFalse);
    expect(
      PackageVisitPlan(OrderReceipt.fromMap(raw, waiting), raw).nextVisit,
      isNull,
    );
  });
}
