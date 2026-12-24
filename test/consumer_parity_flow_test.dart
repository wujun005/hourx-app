import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/account/partner_application.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/auth/reset_password_page.dart';
import 'package:hourx_app/features/booking/booking_store.dart';
import 'package:hourx_app/features/orders/order_repository.dart';
import 'package:hourx_app/features/orders/orders_page.dart';
import 'package:hourx_app/features/orders/package_order_visit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    Get.testMode = true;
    Get.addTranslations(AppTranslations().keys);
    Get.locale = const Locale('en');
  });
  tearDown(Get.reset);

  test(
    'reset uses the account-specific API and never changes password text',
    () async {
      final api = _Api();
      final auth = Get.put(AuthController(MemoryStore()));
      final repository = Get.put(AuthRepository(api));
      final controller = Get.put(
        ResetPasswordController(initialAccount: 'user@example.com'),
      );
      controller.codeController.text = '١٢٣٤٥٦';
      controller.password.text = 'Secret٠١٢٣';
      controller.confirmation.text = controller.password.text;
      expect(await controller.submit(), isTrue);
      expect(api.writes.single.$1, '/api/client/auth/reset-password-by-email');
      expect(api.writes.single.$2, {
        'email': 'user@example.com',
        'verifyCode': '123456',
        'newPassword': 'Secret٠١٢٣',
      });
      expect(auth.session.value, isNull);
      controller.usePhone();
      controller.accountController.text = '٠٥٠١٢٣٤٥٦٧';
      controller.codeController.text = '١٢٣٤٥٦';
      expect(await controller.submit(), isTrue);
      expect(api.writes.last.$1, '/api/client/auth/reset-password');
      expect(api.writes.last.$2['phone'], '+971501234567');
      await repository.sendResetCode(account: 'user@example.com');
      expect(api.writes.last.$1, '/api/client/auth/sendCode');
    },
  );

  test(
    'reset validation and pending guards prevent duplicate or invalid requests',
    () async {
      final api = _Api();
      final pending = Completer<dynamic>();
      api.write = (_, _) => pending.future;
      Get.put(AuthRepository(api));
      final controller = Get.put(
        ResetPasswordController(initialAccount: 'not-an-account'),
      );
      expect(await controller.submit(), isFalse);
      expect(api.writes, isEmpty);
      controller.useEmail();
      controller.accountController.text = 'user@example.com';
      final sending = controller.sendCode();
      await controller.sendCode();
      expect(api.writes, hasLength(1));
      pending.complete({});
      await sending;
      expect(controller.secondsLeft.value, 60);
      controller.codeController.text = '12x456';
      controller.password.text = 'password';
      controller.confirmation.text = 'password';
      expect(await controller.submit(), isFalse);
      expect(api.writes, hasLength(1));
    },
  );

  test(
    'partner enrollment enforces future real dates, explicit choices and notes',
    () {
      final payload = <String, dynamic>{
        'companyName': 'Home Team',
        'tradeLicenseNo': 'L1',
        'officeAddress': 'Dubai',
        'contactPerson': 'Test',
        'licenseExpiry': '2027-02-28',
        'email': 'team@example.com',
        'mobile': '+971501234567',
        'whatsapp': '+971501234567',
        'workingHours': '08:00-20:00',
        'saturdayService': 1,
        'sundayService': 0,
        'publicHolidayService': 0,
        'emergencyService': 0,
        'wearUniform': 1,
      };
      final today = DateTime(2026, 10, 31);
      expect(partnerApplicationError(payload, now: today), isNull);
      expect(
        partnerApplicationError({
          ...payload,
          'licenseExpiry': '2026-10-31',
        }, now: today),
        'partner.licenseInvalid',
      );
      expect(
        partnerApplicationError({
          ...payload,
          'licenseExpiry': '2027-02-30',
        }, now: today),
        'partner.licenseInvalid',
      );
      expect(
        partnerApplicationError({
          ...payload,
          'emergencyService': null,
        }, now: today),
        'partner.required',
      );
      expect(
        partnerApplicationError({
          ...payload,
          'otherCommunityOnboarded': 1,
        }, now: today),
        'partner.communityNote',
      );
      expect(
        partnerApplicationError({
          ...payload,
          'yearsInBusiness': -1,
        }, now: today),
        'partner.invalidNumber',
      );
    },
  );

  test('order keyword/type filtering goes to the paginated API', () async {
    final api = _Api();
    api.read = (_, _) async => {
      'records': [
        {..._row('HX99'), 'orderStatus': 2},
      ],
      'total': 23,
      'pageNum': 2,
      'excludeCancelledApplied': true,
    };
    final page = await OrderRepository(api).fetchFiltered(
      tab: 'HISTORY',
      pageNum: 2,
      keyWord: ' HX99 ',
      orderType: 2,
    );
    expect(api.queries.single, {
      'tab': 'HISTORY',
      'pageNum': 2,
      'pageSize': 10,
      'orderType': 2,
      'keyWord': 'HX99',
      'excludeCancelled': true,
    });
    expect(page.total, 23);
    expect(page.orders.single.id, 'HX99');
  });

  test('supported history uses the server count for visible orders', () async {
    final api = _Api();
    api.read = (_, query) async {
      if (query?['tab'] == 'ACTIVE') {
        expect(query, isNot(contains('excludeCancelled')));
        return {
          'records': [_row('ACTIVE')],
          'total': 1,
          'pageNum': 1,
        };
      }
      expect(query?['excludeCancelled'], isTrue);
      return {
        'records': [
          {..._row('COMPLETE'), 'orderStatus': 'COMPLETED'},
          {..._row('REFUNDED'), 'orderStatus': 'REFUNDED'},
        ],
        'total': 12,
        'pageNum': 1,
        'excludeCancelledApplied': true,
      };
    };
    final store = MemoryStore();
    final auth = Get.put(AuthController(store));
    await auth.adopt(const Session(token: 'a', account: 'a'));
    Get.put(BookingStore(store));
    Get.put(OrderRepository(api));
    final controller = Get.put(OrdersController(eagerLoad: false));
    await controller.reload();
    expect(controller.activeTotal.value, 1);
    expect(controller.historyCount, 12);
    expect(controller.hasMoreHistory, isTrue);
    expect(controller.remote.map((order) => order.id), [
      'ACTIVE',
      'COMPLETE',
      'REFUNDED',
    ]);
  });

  test(
    'legacy history skips cancelled-only pages and resets after search',
    () async {
      final api = _Api();
      final historyQueries = <Map<String, dynamic>>[];
      api.read = (_, query) async {
        if (query?['tab'] == 'ACTIVE') {
          return {'records': <dynamic>[], 'total': 0, 'pageNum': 1};
        }
        historyQueries.add(query!);
        final pageNum = query['pageNum'] as int;
        if (query['keyWord'] == 'gone') {
          return {
            'records': [
              {..._row('GONE'), 'orderStatus': 'CANCELLED'},
            ],
            'total': 1,
            'pageNum': 1,
          };
        }
        return {
          'records': pageNum <= 2
              ? [
                  for (var i = 0; i < OrderRepository.pageSize; i++)
                    {
                      ..._row('CANCEL-$pageNum-$i'),
                      'orderStatus': [3, 'CANCELED', '已取消', 'ملغى'][i % 4],
                    },
                ]
              : [
                  {..._row('REFUND'), 'orderStatus': 5},
                  {..._row('DONE'), 'orderStatus': 2},
                ],
          'total': 2 * OrderRepository.pageSize + 2,
          'pageNum': pageNum,
        };
      };
      final store = MemoryStore();
      final auth = Get.put(AuthController(store));
      await auth.adopt(const Session(token: 'a', account: 'a'));
      Get.put(BookingStore(store));
      Get.put(OrderRepository(api));
      final controller = Get.put(OrdersController(eagerLoad: false));
      await controller.reload();
      expect(controller.remote, isEmpty);
      expect(controller.hasMoreHistory, isTrue);
      expect(controller.historyCount, isNull);

      await controller.selectSegment(1);
      expect(historyQueries.map((query) => query['pageNum']), [1, 2, 3]);
      expect(
        historyQueries.map((query) => query['excludeCancelled']),
        everyElement(isTrue),
      );
      expect(controller.remote.map((order) => order.id), ['REFUND', 'DONE']);
      expect(controller.historyCount, 2);
      expect(controller.hasMoreHistory, isFalse);

      controller.query.value = '  gone  ';
      await controller.reload();
      expect(historyQueries.last['keyWord'], 'gone');
      expect(historyQueries.last['excludeCancelled'], isTrue);
      expect(controller.segment.value, 1);
      expect(controller.remote, isEmpty);
      expect(controller.historyCount, 0);
      expect(controller.hasMoreHistory, isFalse);
    },
  );

  test('late pagination cannot restore another account orders', () async {
    final store = MemoryStore();
    final auth = Get.put(AuthController(store));
    await auth.adopt(const Session(token: 'a', account: 'a'));
    Get.put(BookingStore(store));
    final repository = Get.put<OrderRepository>(_PagedOrders());
    final controller = Get.put(OrdersController());
    await controller.reload();
    final more = controller.loadMore();
    await auth.logout();
    (repository as _PagedOrders).page.complete(
      OrderPage(
        orders: RemoteOrder.listFrom([_row('PRIVATE')]),
        total: 20,
        pageNum: 2,
      ),
    );
    await more;
    expect(controller.remote, isEmpty);
    expect(controller.loadingMore.value, isFalse);
  });

  test(
    'package followup keeps every remaining snapshot service and real identity',
    () {
      final order = RemoteOrder.listFrom([
        {'orderNo': 'HX100', 'orderId': 100, 'orderType': 2},
      ]).single;
      final detail = <String, dynamic>{
        'orderNo': 'HX100',
        'orderId': 100,
        'packageOrder': true,
        'packageId': 20,
        'packageSnapshot': {
          'packageId': 20,
          'items': [
            {'spuId': 1, 'chosenSkuId': 11, 'bindType': 1, 'redeemTimes': 4},
            {'spuId': 2, 'skuId': 22, 'bindType': 0, 'redeemTimes': 2},
          ],
        },
        'packageItems': [
          {'spuId': 1, 'bindType': 1, 'redeemTimes': 4, 'remainingTimes': 2},
          {'spuId': 2, 'skuId': 22, 'redeemTimes': 2, 'remainingTimes': 1},
        ],
      };
      final draft = packageFollowUpDraft(
        order: order,
        detail: detail,
        orderId: '100',
      );
      expect(draft, isNotNull);
      expect(draft!.skuDetail['packageServices'], hasLength(2));
      expect(draft.skuDetail['packageVisit'], isTrue);
      expect(draft.skuDetail['packageId'], '20');
      expect(
        packageFollowUpDraft(order: order, detail: detail, orderId: '200'),
        isNull,
      );
      expect(
        packageFollowUpDraft(
          order: order,
          detail: {...detail, 'orderNo': 'OTHER'},
          orderId: '100',
        ),
        isNull,
      );
    },
  );

  test(
    'fulfillment uses actual timeline fields and cancellation takes priority',
    () {
      final visits = OrderFulfillment.listFrom([
        {
          'seqNo': 2,
          'fulfillmentNo': 'F2',
          'spuNameI18n': {'en': 'AC'},
          'scheduleStatus': 2,
          'scheduleStatusI18n': {'en': 'Cancelled by Team A'},
          'serviceStatus': 2,
          'serviceTimeDisplay': '2026-10-31 09:00–11:00',
          'supplierName': 'Team A',
          'cancelReason': 'Customer request',
          'cancelTime': '2026-10-30T08:00:00Z',
        },
      ]);
      expect(visits.single.status, 'Cancelled');
      expect(visits.single.when, '2026-10-31 09:00–11:00');
      expect(visits.single.serviceStage, isNull);
      expect(visits.single.timeline.keys, ['orders.status3']);
      expect(visits.single.timeline.values.single, contains('12:00'));
    },
  );

  test('aggregate progress uses the latest complete milestone when needed', () {
    final visit = OrderFulfillment.listFrom([
      {
        'scheduleStatus': 1,
        'serviceStatus': 3,
        'suppliers': [
          {
            'supplierName': 'Cleaning team',
            'serviceStatus': 3,
            'departTime': '2026-10-30T07:50:00Z',
          },
          {
            'supplierName': 'Maintenance team',
            'serviceStatus': 1,
            'departTime': '2026-10-30T08:00:00Z',
            'arriveTime': '2026-10-30T08:30:00Z',
          },
        ],
      },
    ]).single;
    expect(visit.serviceStage, ServiceStage.departed);
    expect(visit.timeline.keys, ['fulfillment.departed']);
    expect(visit.timeline.values.single, contains('12:00'));
  });

  test('customer progress keeps not started and blocks a moving provider', () {
    final order = RemoteOrder.listFrom([
      {'orderNo': 'HX', 'orderStatus': 1, 'supplierServiceStatus': 0},
      {'orderNo': 'HX2', 'orderStatus': 1, 'supplierServiceStatus': 4},
      {'orderNo': 'HX3', 'orderStatus': 1, 'supplierServiceStatus': 3},
      {'orderNo': 'HX4', 'orderStatus': 1, 'supplierServiceStatus': 1},
      {'orderNo': 'HX5', 'orderStatus': 1, 'supplierServiceStatus': 2},
      {
        'orderNo': 'HX6',
        'orderStatus': 1,
        'supplierServiceStatus': 4,
        'assignedSuppliers': [
          {'supplierName': 'One team', 'serviceStatus': 4},
          {'supplierName': 'Another team', 'serviceStatus': 3},
        ],
      },
      {
        'orderNo': 'HX7',
        'orderStatus': 1,
        'supplierServiceStatus': 4,
        'serviceStarted': true,
      },
    ]);
    expect(order.map((item) => item.canReschedule), [
      true,
      true,
      false,
      false,
      false,
      false,
      false,
    ]);
    final visit = OrderReceipt.fromMap({
      'supplierServiceStatus': 0,
      'packageView': {
        'fulfillmentList': [
          {
            'scheduleStatus': 1,
            'serviceStatus': 0,
            'fulfillmentNo': 'F-OPEN',
            'spuId': 7,
            'serviceStarted': true,
          },
        ],
      },
    }, order.first).fulfillments.single;
    expect(visit.serviceStage, ServiceStage.notStarted);
    expect(visit.canReschedule, isFalse);
    expect(visit.timeline, isEmpty);
    final now = DateTime.utc(2026, 12, 10, 5);
    expect(
      packageVisitWithinTwoHours(
        serviceDate: '2026-12-10',
        timeRange: 9,
        now: now,
      ),
      isTrue,
    );
    expect(
      packageVisitWithinTwoHours(
        serviceDate: '2026-12-10',
        timeRange: 11,
        now: now,
      ),
      isFalse,
    );
    expect(
      packageVisitWithinTwoHours(
        serviceDate: '2026-12-10',
        timeRange: 15,
        now: now,
      ),
      isFalse,
    );
  });

  test(
    'package visit reschedule posts the visit, not the whole order',
    () async {
      final api = _Api();
      await OrderRepository(api).rescheduleVisit(
        fulfillmentNo: 'F1',
        serviceDate: '2026-12-20',
        timeRange: 2,
      );
      expect(
        api.writes.single.$1,
        '/client/order/package/fulfillment/reschedule',
      );
      expect(api.writes.single.$2, {
        'fulfillmentNo': 'F1',
        'serviceDate': '2026-12-20',
        'timeRange': 2,
      });
    },
  );
}

Map<String, dynamic> _row(String id) => {
  'orderNo': id,
  'orderId': 100,
  'orderStatus': 1,
  'spuName': 'Cleaning',
  'orderAmount': 100,
};

class _Api extends ApiClient {
  @override
  Future<dynamic> postEnvelope(String path, Map<String, dynamic> body) =>
      post(path, body);

  Future<dynamic> Function(String, Map<String, dynamic>?)? read;
  Future<dynamic> Function(String, Map<String, dynamic>)? write;
  final queries = <Map<String, dynamic>?>[];
  final writes = <(String, Map<String, dynamic>)>[];
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) {
    queries.add(query);
    return read?.call(path, query) ?? Future.value({});
  }

  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) {
    writes.add((path, body));
    return write?.call(path, body) ?? Future.value({});
  }
}

class _PagedOrders extends OrderRepository {
  _PagedOrders() : super(_Api());
  final page = Completer<OrderPage>();
  @override
  Future<List<RemoteOrder>> fetch() async {
    activeTotal = 20;
    return RemoteOrder.listFrom([_row('FIRST')]);
  }

  @override
  Future<OrderPage> fetchTab({
    required String tab,
    required int pageNum,
    String? keyWord,
  }) => page.future;
}
