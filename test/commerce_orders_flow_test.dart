import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/core/config/app_config.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/ui/links.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/booking/booking_store.dart';
import 'package:hourx_app/features/commerce/cart_repository.dart';
import 'package:hourx_app/features/orders/order_repository.dart';
import 'package:hourx_app/features/orders/orders_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AuthController auth;
  late _Api api;

  setUp(() {
    Get.testMode = true;
    final store = MemoryStore();
    auth = Get.put(AuthController(store));
    auth.session.value = _session('alice');
    api = _Api();
    Get.put<ApiClient>(api);
    Get.put(BookingStore(store));
  });
  tearDown(Get.reset);

  test(
    'cart initial load coalesces and refresh preserves deselection',
    () async {
      final response = Completer<dynamic>();
      api.read = (_, _) => response.future;
      final cart = Get.put(CartRepository(api));
      final one = cart.load();
      expect(identical(one, cart.load()), isTrue);
      expect(api.reads, ['/client/cart/list']);
      response.complete([_line('one'), _line('two')]);
      await one;
      cart.selected.remove('two');
      api.read = (_, _) async => [_line('one'), _line('two'), _line('three')];
      await cart.load();
      expect(cart.selected, {'one', 'three'});
      api.read = (_, _) async => throw ApiException('offline');
      await cart.load();
      expect(cart.items, hasLength(3));
      expect(cart.error.value, isNotNull);
    },
  );

  test(
    'late cart response cannot replace another account or survive logout',
    () async {
      final alice = Completer<dynamic>();
      final bob = Completer<dynamic>();
      api.read = (_, _) =>
          auth.session.value!.account == 'alice' ? alice.future : bob.future;
      final cart = Get.put(CartRepository(api));
      final first = cart.load();
      await auth.adopt(_session('bob'));
      expect(cart.items, isEmpty);
      final next = cart.load();
      bob.complete([_line('bob-cart')]);
      await next;
      alice.complete([_line('alice-cart')]);
      await first;
      expect(cart.items.single.id, 'bob-cart');
      await auth.logout();
      expect(cart.items, isEmpty);
      expect(cart.selected, isEmpty);
      expect(cart.loading.value, isFalse);
    },
  );

  test(
    'cart checkout submits once and discards stale session result',
    () async {
      api.read = (_, _) async => [_line('one')];
      final response = Completer<dynamic>();
      api.write = (_, _) => response.future;
      final cart = Get.put(CartRepository(api));
      await cart.load();
      final first = cart.checkout(['one']);
      final second = cart.checkout(['one']);
      expect(identical(first, second), isTrue);
      expect(api.writes, hasLength(1));
      expect(cart.checkingOut.value, isTrue);
      final stale = expectLater(first, throwsA(isA<ApiException>()));
      await auth.logout();
      response.complete({
        'orderId': 'A',
        'totalAmount': 5.25,
        'payment': {'clientSecret': 'test-secret'},
      });
      await stale;
      expect(cart.checkingOut.value, isFalse);
    },
  );

  test('orders load coalesces and old session cannot restore orders', () async {
    final alice = Completer<List<RemoteOrder>>();
    final bob = Completer<List<RemoteOrder>>();
    final repository = _Orders(
      api,
      () => auth.session.value!.account == 'alice' ? alice.future : bob.future,
    );
    Get.put<OrderRepository>(repository);
    final controller = Get.put(OrdersController());
    final first = controller.reload();
    expect(identical(first, controller.reload()), isTrue);
    expect(repository.calls, 1);
    await auth.adopt(_session('bob'));
    final next = controller.reload();
    expect(repository.calls, 2);
    bob.complete([_order('bob')]);
    await next;
    alice.complete([_order('alice')]);
    await first;
    expect(controller.remote.single.id, 'bob');
    await auth.logout();
    expect(controller.remote, isEmpty);
    expect(controller.loading.value, isFalse);
  });

  test(
    'an order completed between list reads takes its history status',
    () async {
      api.read = (_, query) async => {
        'records': [
          {
            'orderNo': 'changing-order',
            'statusNameI18n': {
              'en': query?['tab'] == 'ACTIVE' ? 'Confirmed' : 'Completed',
            },
          },
        ],
      };
      final order = (await OrderRepository(api).fetch()).single;
      expect(order.id, 'changing-order');
      expect(order.statusCode, 2);
      expect(order.isUpcoming, isFalse);
    },
  );

  test('order lists fetch in parallel and deduplicate order numbers', () async {
    final active = Completer<dynamic>();
    final history = Completer<dynamic>();
    api.read = (_, query) =>
        query?['tab'] == 'ACTIVE' ? active.future : history.future;
    final result = OrderRepository(api).fetch();
    expect(api.reads, hasLength(2));
    active.complete([
      {'orderNo': 'HX1', 'orderStatus': 0},
    ]);
    history.complete([
      {'orderNo': 'HX1', 'orderStatus': 0},
      {'orderNo': 'HX2', 'orderStatus': 2},
    ]);
    expect((await result).map((item) => item.id), ['HX1', 'HX2']);
  });

  test('an unused package can be cancelled from manage booking', () {
    final confirmed = {
      'orderNo': 'PKG1',
      'orderStatus': 1,
      'paymentStatus': 1,
      'packageOrder': true,
    };
    final unused = RemoteOrder.listFrom([
      {...confirmed, 'neverBooked': true},
    ]).single;
    final booked = RemoteOrder.listFrom([
      {
        ...confirmed,
        'neverBooked': false,
        'fulfillmentList': [
          {'fulfillmentNo': 'F1', 'scheduleStatus': 1, 'seqNo': 1},
        ],
      },
    ]).single;
    final cancelledImmediately = RemoteOrder.listFrom([
      {
        ...confirmed,
        'fulfillmentList': [
          {'fulfillmentNo': 'F1', 'scheduleStatus': 2, 'seqNo': 1},
        ],
      },
    ]).single;
    final service = RemoteOrder.listFrom([
      {'orderNo': 'HX1', 'orderStatus': 1, 'paymentStatus': 1},
    ]).single;

    expect(unused.canManage, isTrue);
    expect(unused.canReschedule, isFalse);
    expect(cancelledImmediately.canManage, isTrue);
    expect(booked.canManage, isFalse);
    expect(service.canManage, isTrue);
    expect(service.canReschedule, isTrue);
    expect(service.canRebook, isFalse);
  });

  test('a one-time service past its start offers booking again', () {
    final past = RemoteOrder.listFrom([
      {
        'orderNo': 'BA-PAST',
        'orderStatus': 1,
        'paymentStatus': 1,
        'spuId': 8,
        'serviceDateTime': '2026-10-08 09:00-11:00',
      },
    ]).single;
    final upcoming = RemoteOrder.listFrom([
      {
        'orderNo': 'BA-NEXT',
        'orderStatus': 1,
        'paymentStatus': 1,
        'spuId': 8,
        'serviceDateTime': '2099-10-08 09:00-11:00',
      },
    ]).single;

    expect(past.serviceTimePassed, isTrue);
    expect(past.canManage, isFalse);
    expect(past.canReschedule, isFalse);
    expect(past.canRebook, isTrue);
    expect(upcoming.serviceTimePassed, isFalse);
    expect(upcoming.canManage, isTrue);
    expect(upcoming.canRebook, isFalse);
  });

  test('booking status distinguishes payment, acceptance and availability', () {
    final order = {'orderNo': 'HX1', 'orderStatus': 1, 'paymentStatus': 1};
    final rows = RemoteOrder.listFrom([
      order,
      {...order, 'supplierAssigned': true, 'supplierServiceStatus': 0},
      {...order, 'supplierAssigned': true, 'supplierServiceStatus': 4},
      {...order, 'bookingFulfilmentStatus': 'awaiting_acceptance'},
      {...order, 'bookingFulfilmentStatus': 'unable_to_fulfil'},
      {...order, 'packageOrder': true, 'supplierServiceStatus': 4},
      {
        ...order,
        'orderStatus': 3,
        'bookingFulfilmentStatus': 'unable_to_fulfil',
      },
    ]);
    expect(rows.map((row) => row.statusMessageKey), [
      'receipt.statusPaid',
      'receipt.statusAwaitingAcceptance',
      'receipt.statusConfirmed',
      'receipt.statusAwaitingAcceptance',
      'receipt.statusUnableToFulfil',
      'receipt.statusPackageActive',
      'receipt.statusCancelled',
    ]);
    expect(rows[4].statusCode, 1);
    expect(
      OrderReceipt.fromMap({}, rows[4]).order.fulfilmentStatus,
      BookingFulfilmentStatus.unableToFulfil,
    );
  });

  test(
    'customer order summaries display only localized order and service stages',
    () {
      const legacy = {
        'orderNo': 'HX1',
        'statusNameI18n': {'en': 'Dispatched by Example Supplier'},
        'supplierServiceStatusNameI18n': {
          'en': 'Example Supplier has departed',
        },
      };
      final orders = RemoteOrder.listFrom([
        legacy,
        {...legacy, 'orderStatus': 1, 'supplierServiceStatus': 3},
        {...legacy, 'orderStatus': 1, 'supplierServiceStatus': 1},
        {
          ...legacy,
          'orderStatus': 1,
          'paymentStatus': 0,
          'supplierServiceStatus': 3,
        },
        {
          ...legacy,
          'orderStatus': 1,
          'packageOrder': true,
          'supplierServiceStatus': 3,
        },
      ]);
      expect(orders.map((order) => order.displayStatus), [
        'orders.statusUnknown'.tr,
        'fulfillment.departed'.tr,
        'fulfillment.arrived'.tr,
        'orders.status0'.tr,
        'orders.packageActive'.tr,
      ]);
    },
  );

  test('claimed refund completion follows the payment provider status', () {
    final order = {'orderNo': 'HX1', 'orderStatus': 5};
    final rows = RemoteOrder.listFrom([
      for (final status in [
        'pending',
        'issued',
        'succeeded',
        'failed',
        'not_issued',
      ])
        {
          ...order,
          'refundInfo': {'status': status},
        },
      order,
    ]);
    expect(rows.map((row) => row.statusMessageKey), [
      'receipt.statusRefunding',
      'receipt.statusRefunding',
      'receipt.statusRefunded',
      'receipt.statusRefundFailed',
      'push.refundNotIssued',
      'receipt.statusRefundUnknown',
    ]);
  });

  test(
    'refund reason keeps its API code and neutralizes the legacy label',
    () async {
      api.read = (path, _) async {
        expect(path, '/client/order/refund-reasons');
        return [
          {
            'code': 'SERVICE_PROVIDER_CONCERN',
            'nameI18n': {'en': 'Found another provider'},
          },
        ];
      };
      final reason = (await OrderRepository(api).refundReasons()).single;
      expect(reason.code, 'SERVICE_PROVIDER_CONCERN');
      expect(reason.label, 'orders.reasonOtherArrangements'.tr);
    },
  );

  test('fresh detail status takes precedence over a cached list status', () {
    final previous = RemoteOrder.listFrom([
      {'orderNo': 'HX1', 'orderStatus': 1},
    ]).single;
    final receipt = OrderReceipt.fromMap({
      'statusNameI18n': {'en': 'Completed', 'zh': '已完成'},
    }, previous);
    expect(receipt.order.statusCode, 2);
    expect(receipt.order.statusMessageKey, 'receipt.statusCompleted');
    expect(OrderReceipt.fromMap({}, previous).order.statusCode, 1);
  });

  test(
    'package list loads every page before classifying visit progress',
    () async {
      api.read = (path, query) async {
        expect(path, '/client/order/list');
        expect(query?['orderType'], 2);
        expect(query?['pageSize'], 50);
        if (query?['tab'] == 'HISTORY') {
          return {
            'list': [
              {'orderNo': 'PK-OLD', 'packageOrder': true, 'orderStatus': 3},
            ],
            'total': 1,
            'pageNum': 1,
          };
        }
        if (query?['pageNum'] == 2) {
          return {
            'list': [
              {
                'orderNo': 'PK-LATER',
                'packageOrder': true,
                'orderStatus': 1,
                'redeemTimes': 2,
                'remainingTimes': 0,
                'packageItems': [
                  {'totalTimes': 2, 'completedTimes': 2, 'remainingTimes': 0},
                ],
              },
            ],
            'total': 51,
            'pageNum': 2,
          };
        }
        return {
          'list': [
            {
              'orderNo': 'PK-ACTIVE',
              'packageOrder': true,
              'orderStatus': 1,
              'redeemTimes': 3,
              'remainingTimes': 1,
              'validUntil': '2099-12-31',
            },
          ],
          'total': 51,
          'pageNum': 1,
        };
      };
      final orders = await OrderRepository(api).fetchPackages();
      expect(orders.map((order) => order.id), [
        'PK-ACTIVE',
        'PK-LATER',
        'PK-OLD',
      ]);
      expect(orders[0].packageState, PackageOrderState.active);
      expect(orders[1].packageState, PackageOrderState.completed);
      expect(orders[2].packageState, PackageOrderState.expired);
    },
  );

  test('receipt prefers a complete service slot over date-only display', () {
    final fallback = RemoteOrder.listFrom([
      {
        'orderNo': 'HX-SLOT',
        'orderStatus': 1,
        'serviceDateTime': '2026-12-05 09:00-11:00',
        'serviceTimeDisplay': 'Saturday, 5 Dec 2026',
      },
    ]).single;
    expect(fallback.when, contains('09:00-11:00'));
    final receipt = OrderReceipt.fromMap({
      'orderNo': 'HX-SLOT',
      'orderStatus': 1,
      'serviceDateTime': '2026-12-05 09:00-11:00',
      'serviceTimeDisplay': 'Saturday, 5 Dec 2026',
    }, fallback);
    expect(receipt.order.when, contains('09:00-11:00'));
    expect(receipt.order.scheduledAt, DateTime.utc(2026, 12, 5, 5));
  });

  test('English orders never fall back to a Chinese-only product name', () {
    Get.locale = const Locale('en');
    final orders = RemoteOrder.listFrom([
      {
        'orderNo': 'HX-CN-ONLY',
        'orderStatus': 1,
        'spuId': 123,
        'spuNameI18n': {'zh': '放松按摩'},
        'spuName': '放松按摩',
      },
      {
        'orderNo': 'HX-EN',
        'orderStatus': 1,
        'spuId': 124,
        'spuNameI18n': {'en': 'Home cleaning', 'zh': '基本家庭清洁'},
      },
    ]);
    expect(orders[0].title, contains('#123'));
    expect(orders[0].title, isNot(contains('放松按摩')));
    expect(orders[1].title, 'Home cleaning');
  });

  test(
    'legacy payments retain their order and hide disabled method labels',
    () {
      final row = {'orderNo': 'HX-OLD', 'orderStatus': 2};
      final order = RemoteOrder.listFrom([row]).single;
      for (final method in ['Tabby', 'TABBYHOLD', 'تابي']) {
        final receipt = OrderReceipt.fromMap({
          ...row,
          'paymentMethod': method,
          'receiptUrl': 'https://example.test/receipt',
        }, order);
        expect(receipt.order.statusCode, 2);
        expect(receipt.paymentMethod, AppConfig.tabbyEnabled ? method : null);
        expect(receipt.receiptUrl, 'https://example.test/receipt');
      }
      final legacy = OrderReceipt.fromMap({
        ...row,
        'paymentMethod': 'tabbyhold',
        'cardBrand': 'Visa',
        'cardLast4': '4242',
      }, order);
      if (!AppConfig.tabbyEnabled) expect(legacy.paymentMethod, isNull);
    },
  );

  test('English receipts keep localized dates and labels for older orders', () {
    Get.locale = const Locale('en');
    final payload = <String, dynamic>{
      'orderNo': 'PK-EN',
      'packageOrder': true,
      'packageId': 12,
      'statusNameI18n': {'zh-CN': '已确认'},
      'specSelections': [
        {
          'specTypeName': '房产大小',
          'specValueNameI18n': {'en': 'Studio', 'zh': '工作室'},
        },
        {'specValueName': '带材料'},
      ],
      'attachSelections': [
        {
          'attachValueNameI18n': {'en': 'Oven cleaning', 'zh': '烤箱清洁'},
          'quantity': 2,
        },
        {'attachValueName': '额外清洁'},
      ],
      'paymentMethodDetail': '银行卡',
      'paymentMethod': 'Visa',
      'coupon': {
        'offerText': '首次优惠',
        'lines': [
          {'name': '清洁', 'nameEn': 'Cleaning', 'originalWithTax': 40},
          {'name': '厨房', 'originalWithTax': 15},
        ],
      },
      'campaign': {
        'nameI18n': {'en': 'Winter offer', 'zh': '冬日优惠'},
        'offerText': '限时促销',
      },
      'fulfillmentList': [
        {
          'scheduleStatus': 1,
          'scheduleStatusI18n': {'zh': '已预约'},
          'serviceTimeDisplay': '星期三，2026年12月9日 09:00',
          'serviceDateTime': '2026-12-09 09:00-11:00',
          'spuNameI18n': {'zh': '基础家庭清洁'},
          'firstName': '张',
          'lastName': '三',
          'serviceAddress': '用户填写的地址',
          'remark': '客户备注',
        },
      ],
    };
    final order = RemoteOrder.listFrom([payload]).single;
    final receipt = OrderReceipt.fromMap(payload, order);
    final visit = receipt.fulfillments.single;

    expect(order.statusCode, 1);
    expect(receipt.options, ['Studio']);
    expect(receipt.addOns, ['Oven cleaning × 2']);
    expect(receipt.paymentMethod, 'Visa');
    expect(receipt.coupon?.offer, isNull);
    expect(receipt.coupon?.lines.map((line) => line.name), ['Cleaning', null]);
    expect(receipt.campaign?.name, 'Winter offer');
    expect(receipt.campaign?.offer, isNull);
    expect(visit.when, '2026-12-09 09:00-11:00');
    expect(visit.status, 'fulfillment.scheduled'.tr);
    expect(visit.service, 'orders.service'.tr);
    expect(visit.contact, '张 · 三');
    expect(visit.address, '用户填写的地址');
    expect(visit.notes, '客户备注');
  });

  test('bundle progress counts combined appointments once', () {
    final order = RemoteOrder.listFrom([
      {
        'orderNo': 'PK-BUNDLE',
        'orderStatus': 1,
        'packageOrder': true,
        'redeemTimes': 4,
        'remainingTimes': 1,
        'packageItems': [
          {
            'spuNameI18n': {'en': 'Cleaning'},
            'totalTimes': 3,
            'completedTimes': 2,
            'remainingTimes': 1,
          },
          {
            'spuNameI18n': {'en': 'AC care'},
            'totalTimes': 1,
            'completedTimes': 1,
            'remainingTimes': 0,
          },
        ],
      },
    ]).single;
    expect(order.packageVisitTotal, 3);
    expect(order.packageVisitCompleted, 2);
    expect(order.packageVisitRemaining, 1);
    expect(order.packageState, PackageOrderState.active);
  });

  test(
    'package status distinguishes remaining, completed and expired visits',
    () {
      RemoteOrder package({
        int status = 1,
        required int completed,
        required int remaining,
        int scheduled = 0,
        bool expired = false,
      }) => RemoteOrder.listFrom([
        {
          'orderNo': 'PK-PROGRESS',
          'packageOrder': true,
          'orderStatus': status,
          'validUntil': expired ? '2000-01-01' : '2099-12-31',
          'packageView': {
            'fulfillmentList': [],
            'packageItems': [
              {
                'totalTimes': 3,
                'completedTimes': completed,
                'inProgressTimes': scheduled,
                'remainingTimes': remaining,
              },
            ],
          },
        },
      ]).single;

      for (final completed in [1, 2]) {
        final partial = package(completed: completed, remaining: 3 - completed);
        expect(partial.displayStatus, 'orders.packageActive'.tr);
        expect(partial.packageVisitCompleted, completed);
        expect(partial.canBookVisit, isTrue);
      }
      final blocked = RemoteOrder.listFrom([
        {
          'orderNo': 'PK-WAITING',
          'packageOrder': true,
          'orderStatus': 1,
          'validUntil': '2099-12-31',
          'canFulfill': false,
          'packageItems': [
            {
              'totalTimes': 3,
              'completedTimes': 1,
              'inProgressTimes': 1,
              'remainingTimes': 1,
            },
          ],
          'fulfillmentList': [
            {'seqNo': 2, 'scheduleStatus': 1, 'serviceStatus': 0},
          ],
        },
      ]).single;
      expect(blocked.canBookVisit, isFalse);
      final legacy = package(status: 2, completed: 2, remaining: 1);
      expect(legacy.displayStatus, 'orders.packageActive'.tr);
      expect(legacy.isUpcoming, isTrue);
      expect(legacy.canBookVisit, isFalse);

      final scheduled = package(
        completed: 2,
        remaining: 0,
        scheduled: 1,
        expired: true,
      );
      expect(scheduled.displayStatus, 'orders.packageActive'.tr);
      expect(scheduled.canBookVisit, isFalse);

      final finished = package(completed: 3, remaining: 0, expired: true);
      expect(finished.displayStatus, 'orders.packageCompleted'.tr);
      expect(finished.progressStatusCode, 2);

      final expired = package(
        status: 2,
        completed: 2,
        remaining: 1,
        expired: true,
      );
      expect(expired.displayStatus, 'orders.packageEnded'.tr);
      expect(expired.statusMessageKey, 'receipt.statusPackageExpired');
      expect(expired.canBookVisit, isFalse);

      final cancelled = package(status: 3, completed: 2, remaining: 1);
      expect(cancelled.displayStatus, 'orders.status3'.tr);
    },
  );

  test('paged order payload keeps each package service count', () {
    final parsed = RemoteOrder.listFrom({
      'list': [
        {
          'orderNo': 'PKG1',
          'orderStatus': 1,
          'packageOrder': true,
          'packageItems': [
            {
              'spuNameI18n': {'en': 'Cleaning', 'zh': '保洁'},
              'specI18n': [
                {
                  'specTypeNameI18n': {'en': 'Hours'},
                  'specValueNameI18n': {'en': '2 hours'},
                },
              ],
              'totalTimes': 5,
              'completedTimes': 1,
              'inProgressTimes': 2,
              'remainingTimes': 2,
            },
          ],
        },
      ],
      'total': 24,
      'pageNum': 1,
      'pageSize': 10,
    });
    final service = parsed.single.packageServices.single;
    expect(service.name, 'Cleaning');
    expect(service.spec, 'Hours: 2 hours');
    expect(service.total, 5);
    expect(service.completed, 1);
    expect(service.inProgress, 2);
    expect(service.remaining, 2);
  });

  test('unpaid enum remains actionable and service time retains minutes', () {
    final parsed = RemoteOrder.listFrom([
      {
        'orderNo': 'HX1',
        'orderStatus': 'UNPAID',
        'serviceDateTime': '2026-10-24T11:30:00',
      },
      {'orderNo': 'HX2', 'orderStatus': 'COMPLETED'},
      {'orderNo': 'HX3', 'orderStatus': 'CANCELLED'},
      {
        'orderNo': 'HX4',
        'statusName': '退款失败',
        'statusNameI18n': {'en': 'RefundRefuse', 'zh': '退款失败'},
      },
    ]);
    expect(parsed[0].canContinue, isTrue);
    expect(parsed[0].isUpcoming, isTrue);
    expect(parsed[0].when, contains('11:30'));
    expect(parsed[1].statusCode, 2);
    expect(parsed[2].statusCode, 3);
    expect(parsed[3].isUpcoming, isFalse);
    expect(parsed[3].status, 'orders.status6'.tr);
  });

  test('order ID lookup never falls back to a different order', () async {
    api.write = (_, _) async => {
      'records': [
        {'orderNo': 'OTHER', 'orderId': 'wrong'},
      ],
    };
    final repository = OrderRepository(api);
    expect(await repository.lookupOrderId('HX1'), isNull);
    api.write = (_, _) async => {
      'records': [
        {'orderNo': ' HX1 ', 'orderId': 72},
      ],
    };
    expect(await repository.lookupOrderId('HX1'), '72');
  });

  test(
    'booking drafts isolate accounts and retain standalone guest behavior',
    () async {
      final memory = MemoryStore();
      final scoped = BookingStore(memory, auth: auth);
      BookingDraft draft(String id) => BookingDraft(
        id: id,
        title: id,
        priceAed: 100,
        day: DateTime(2026, 10, 24),
        slot: '11:00',
        address: '$id address',
        contact: '$id contact',
        note: '',
      );
      await scoped.add(draft('alice'));
      await auth.logout();
      expect(scoped.read(), isEmpty);
      await scoped.add(draft('guest'));
      await auth.adopt(_session('bob'));
      expect(scoped.read(), isEmpty);
      await scoped.add(draft('bob'));
      await auth.adopt(_session('alice'));
      expect(scoped.read().single.id, 'alice');
      await scoped.add(draft('alice'));
      expect(scoped.read(), hasLength(1));
      await auth.logout();
      expect(scoped.read().single.id, 'guest');
      final standalone = BookingStore(MemoryStore());
      await standalone.add(draft('offline'));
      expect(standalone.read().single.id, 'offline');
    },
  );

  test(
    'receipt parses named options and actual money without inventing tax',
    () {
      final receipt = OrderReceipt.fromMap({
        'orderNo': 'real',
        'orderStatus': 1,
        'specSelections': [
          {'specTypeName': 'Rooms', 'specValueName': '2 bedrooms'},
          {'specValueId': 12},
        ],
        'attachSelections': [
          {'attachValueName': 'Windows', 'quantity': '2'},
          {'attachValueName': 'Not selected', 'quantity': 0},
        ],
        'supplier': {'name': 'Actual supplier'},
        'amountWithoutTax': '100',
        'amountWithTax': '105',
        'receiptUrl': 'javascript:alert(1)',
      }, _order('real'));
      expect(receipt.options, ['Rooms: 2 bedrooms']);
      expect(receipt.addOns, ['Windows × 2']);
      expect(receipt.receiptUrl, isNull);
      expect(receipt.amounts.tax, 5);
      final absent = OrderReceipt.fromMap({
        'salePrice': 100,
      }, _order('fallback'));
      expect(absent.amounts.tax, isNull);
      expect(absent.amounts.total, isNull);
      expect(
        BookingAmounts.fromMap({'subtotal': 100, 'total': 105}).tax,
        isNull,
      );
    },
  );

  test('receipt email preview and send use the order and address', () async {
    api.write = (path, body) async {
      if (path.endsWith('/preview')) {
        expect(body['orderNo'], 'HX42');
        expect(body['orderId'], 42);
        expect(body.containsKey('email'), isFalse);
        return {'email': 'yao@example.com', 'receiptCount': 2};
      }
      expect(path, '/client/order/receipt/send');
      expect(body['email'], 'yao@example.com');
      return {'email': body['email'], 'receiptCount': 2};
    };
    final orders = OrderRepository(api);
    final preview = await orders.previewReceiptEmail(
      orderNo: 'HX42',
      orderId: '42',
    );
    expect(preview.email, 'yao@example.com');
    expect(preview.count, 2);
    expect(receiptEmailOk('yao@example.com'), isTrue);
    expect(receiptEmailOk('not-an-email'), isFalse);
    final sent = await orders.sendReceiptEmail(
      email: ' yao@example.com ',
      orderNo: 'HX42',
      orderId: '42',
    );
    expect(sent.email, 'yao@example.com');
    expect(api.writes.map((write) => write.$1), [
      '/client/order/receipt/preview',
      '/client/order/receipt/send',
    ]);
  });

  test('payment summary lists the service and each add-on amount', () {
    final receipt = OrderReceipt.fromMap({
      'orderNo': 'spa',
      'spuName': 'Test Product _ Spa',
      'orderStatus': 1,
      'orderAmount': '7.35',
      'attachSelections': [
        {
          'attachValueName': '1 More Hour',
          'quantity': 1,
          'amountWithTax': '3.15',
        },
        {
          'attachValueName': '1 More Hour',
          'quantity': 1,
          'amountWithTax': '3.15',
          'addedAfterPay': true,
        },
        {'attachValueName': 'Skipped', 'quantity': 0, 'amountWithTax': '9'},
      ],
    }, _order('spa'));
    expect(receipt.chargeLines.map((line) => line.label), [
      'Test Product _ Spa',
      '1 More Hour × 1',
      '1 More Hour × 1 · ${'extras.addedAfterPay'.tr}',
    ]);
    expect(receipt.chargeLines.map((line) => line.amount), [1.05, 3.15, 3.15]);
    final missing = OrderReceipt.fromMap({
      'orderNo': 'spa',
      'spuName': 'Test Product _ Spa',
      'orderAmount': '7.35',
      'attachSelections': [
        {'attachValueName': '1 More Hour', 'quantity': 1},
      ],
    }, _order('spa'));
    expect(missing.chargeLines, isEmpty);
  });

  test('service dates use Dubai timezone and never order creation time', () {
    expect(parseServiceDate('2026-10-25 10:00'), DateTime.utc(2026, 10, 25, 6));
    expect(
      parseServiceDate('2026-10-25T10:00:00+04:00'),
      DateTime.utc(2026, 10, 25, 6),
    );
    expect(
      parseServiceDate('2026-10-25 10:00-12:00'),
      DateTime.utc(2026, 10, 25, 6),
    );
    final order = RemoteOrder.listFrom([
      {'orderNo': 'old', 'createTime': '2026-10-25T10:00:00'},
    ]).single;
    expect(order.scheduledAt, isNull);
  });

  test('voucher VAT uses the matching snapshot, including zero tax', () {
    const coupon = {
      'payableWithTax': '90',
      'payableWithoutTax': '90',
      'payableTax': '0',
    };
    final original = BookingAmounts.fromMap({
      'orderAmount': '90',
      'coupon': coupon,
    });
    expect(original.subtotal, 90);
    expect(original.tax, 0);
    expect(original.total, 90);

    final withPaidAddOn = BookingAmounts.fromMap({
      'orderAmount': '111',
      'subtotalAmount': '110',
      'taxAmount': '1',
      'coupon': coupon,
    });
    expect(withPaidAddOn.subtotal, 110);
    expect(withPaidAddOn.tax, 1);
    expect(withPaidAddOn.total, 111);

    final invalidSnapshot = BookingAmounts.fromMap({
      'orderAmount': '90',
      'coupon': {...coupon, 'payableTax': 1},
    });
    expect(invalidSnapshot.subtotal, isNull);
    expect(invalidSnapshot.tax, isNull);
    expect(invalidSnapshot.total, 90);
  });

  test(
    'order WhatsApp context contains only reference service and schedule',
    () {
      final uri = orderWhatsAppUri(
        orderNo: 'HX 1',
        service: 'تنظيف المنزل',
        when: '2026-10-25 11:00',
      );
      final text = uri.queryParameters['text']!;
      expect(uri.host, 'wa.me');
      expect(text, contains('HX 1'));
      expect(text, contains('تنظيف المنزل'));
      expect(text, contains('2026-10-25 11:00'));
      expect(text, isNot(contains('address')));
      expect(text, isNot(contains('phone')));
    },
  );

  test('package selections match the existing API payload', () async {
    api.write = (_, _) async => {'orderId': 72};
    await OrderRepository(api).placePackage(
      '5',
      selections: [
        {'spuId': 8, 'skuId': 9},
      ],
    );
    expect(api.writes.single.$1, '/client/order/placePackage');
    expect(api.writes.single.$2['orderSource'], 'APP');
    expect(api.writes.single.$2['selections'], [
      {'spuId': 8, 'skuId': 9},
    ]);
  });

  test(
    'cancellation eligibility selects cancel without requesting money quote',
    () async {
      api.read = (_, _) async => {
        'canRefund': false,
        'canCancelWithoutRefund': true,
      };
      final quote = await OrderRepository(api).cancellationQuote('HX1');
      expect(quote.refund, isFalse);
      expect(api.reads, ['/client/order/refund-check']);
      expect(api.writes, isEmpty);
    },
  );

  test(
    'refund quote requires eligibility and exposes exact backend fee',
    () async {
      api.read = (path, _) async => path.endsWith('refund-check')
          ? {'canRefund': true}
          : {'refundAmount': '95.00', 'handlingFee': 5};
      final quote = await OrderRepository(api).cancellationQuote('HX1');
      expect(quote.refund, isTrue);
      expect(quote.amount, 95);
      expect(quote.handlingFee, 5);
      expect(api.writes, isEmpty);
      api.read = (_, _) async => {'canRefund': false};
      await expectLater(
        OrderRepository(api).cancellationQuote('HX1'),
        throwsA(isA<ApiException>()),
      );
    },
  );
}

Session _session(String account) =>
    Session(token: '$account-token', account: account);
Map<String, dynamic> _line(String id) => {
  'cartItemId': id,
  'productName': id,
  'amountWithTax': 100,
  'spuId': 1,
  'serviceTime': DateTime.now()
      .toUtc()
      .add(const Duration(hours: 28))
      .toIso8601String()
      .split('T')
      .first,
  'timeRange': 11,
  'serviceAddress': 'Dubai Marina',
};
RemoteOrder _order(String id) => RemoteOrder(
  id: id,
  title: id,
  status: 'Confirmed',
  statusCode: 1,
  amount: 'AED 100',
  when: '',
);

class _Api extends ApiClient {
  Future<dynamic> Function(String path, Map<String, dynamic>? query)? read;
  Future<dynamic> Function(String path, Map<String, dynamic> body)? write;
  final reads = <String>[];
  final writes = <(String, Map<String, dynamic>)>[];

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) {
    reads.add(path);
    return read?.call(path, query) ??
        Future.error(StateError('Unexpected GET $path'));
  }

  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) {
    writes.add((path, body));
    return write?.call(path, body) ??
        Future.error(StateError('Unexpected POST $path'));
  }

  @override
  Future<dynamic> postLong(String path, Map<String, dynamic> body) =>
      post(path, body);

  @override
  Future<dynamic> postForSession(
    String path,
    Map<String, dynamic> body, {
    required Session session,
    required int revision,
  }) => post(path, body);
}

class _Orders extends OrderRepository {
  _Orders(super.client, this.next);
  final Future<List<RemoteOrder>> Function() next;
  var calls = 0;
  @override
  Future<List<RemoteOrder>> fetch() {
    calls++;
    return next();
  }
}
