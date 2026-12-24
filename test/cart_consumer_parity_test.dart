import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/commerce/cart_page.dart';
import 'package:hourx_app/features/commerce/cart_repository.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/orders/order_repository.dart';

class _Api extends ApiClient {
  final reads = <({String path, Map<String, dynamic>? query})>[];
  final writes = <({String path, Map<String, dynamic> body})>[];
  Future<dynamic> Function(String, Map<String, dynamic>?) read = (_, _) async =>
      [];
  Future<dynamic> Function(Map<String, dynamic>?) availability = (_) async => [
    {'time': '11:00-11:30', 'timeRange': 11, 'available': true},
  ];
  Future<dynamic> Function(String, Map<String, dynamic>) write = (_, _) async =>
      {};
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) {
    reads.add((path: path, query: query));
    if (path == '/client/product/availableSelectTime') {
      return availability(query);
    }
    return read(path, query);
  }

  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) {
    writes.add((path: path, body: body));
    return write(path, body);
  }

  @override
  Future<dynamic> postForSession(
    String path,
    Map<String, dynamic> body, {
    required Session session,
    required int revision,
  }) => post(path, body);
}

const _package = {
  'cartItemId': 'package-row',
  'packageId': 9,
  'orderType': 2,
  'nameI18n': {'en': 'Care package', 'ar': 'باقة العناية'},
  'amountWithTax': 315,
  'amountWithoutTax': 300,
  'taxAmount': 15,
  'packageSelections': [
    {'packageItemId': 91, 'spuId': 10, 'skuId': 11},
  ],
  'packageItems': [
    {'spuId': 10, 'totalTimes': 3},
  ],
  'packageSnapshot': {'id': 9, 'version': 2},
};

final _service = {
  'cartItemId': 'service-row',
  'spuId': 10,
  'productNameI18n': {'en': 'Cleaning'},
  'amountWithTax': 105,
  'specValueIds': [11],
  'attachItems': [
    {'attachValueId': 21, 'quantity': 12},
  ],
  'serviceTime': _nextDubaiDay(),
  'timeRange': 11,
  'addressId': 5,
  'serviceAddress': 'Dubai Marina',
};

String _nextDubaiDay() => DateTime.now()
    .toUtc()
    .add(const Duration(hours: 28))
    .toIso8601String()
    .split('T')
    .first;

Map<String, dynamic> _scheduledPackage({String id = 'package-row'}) {
  return {
    ..._package,
    'cartItemId': id,
    'serviceTime': _nextDubaiDay(),
    'timeRange': 11,
    'addressId': 5,
    'serviceAddress': 'Dubai Marina',
  };
}

final _freeService = {
  ..._service,
  'amountWithoutTax': 0,
  'amountWithTax': '0.00',
  'originalPrice': '100.00',
  'originalPriceWithTax': '105.00',
};

const _paidZero = {
  'orderId': 71,
  'paymentMethod': 'ZERO_PRICE',
  'amount': '0.00',
  'currency': 'AED',
  'paid': true,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Api api;
  late AuthController auth;
  late LocaleController locale;
  setUp(() {
    Get.testMode = true;
    Get.locale = const Locale('en');
    final store = MemoryStore();
    auth = Get.put(AuthController(store));
    auth.session.value = const Session(token: 'fixture', account: 'alice');
    locale = Get.put(LocaleController(store));
    api = _Api();
    Get.put<ApiClient>(api);
  });
  tearDown(Get.reset);

  test('a zero estimate is not a confirmed free cart item', () async {
    api.read = (_, _) async => [
      {..._service, 'amountWithTax': null, 'salePrice': 0},
      {..._service, 'cartItemId': 'unknown', 'amountWithTax': 'NaN'},
      {..._freeService, 'cartItemId': 'free', 'salePrice': 99},
    ];
    final cart = Get.put(CartRepository(api));
    await cart.load();
    for (final item in cart.items.take(2)) {
      expect(item.isFree, isFalse);
      expect(cartEditDraft(item)?.total, isNull);
    }
    final free = cart.items.last;
    expect(free.isFree, isTrue);
    expect(free.voucherRequest, isNull);
    final draft = cartEditDraft(free)!;
    expect(draft.total, 0);
    expect(draft.originalSubtotal, 100);
    expect(draft.originalTotal, 105);
    await expectLater(
      cart.checkout(['free'], couponCode: 'SAVE'),
      throwsA(isA<ApiException>()),
    );
    expect(api.writes, isEmpty);
  });

  test(
    'zero cart requires an explicit consistent payment confirmation',
    () async {
      api.read = (_, _) async => [_freeService];
      final cart = Get.put(CartRepository(api));
      await cart.load();
      for (final payment in [
        {'clientSecret': 'fixture-secret'},
        {..._paidZero, 'paid': false},
        {..._paidZero, 'paid': 'true'},
        {..._paidZero, 'paymentMethod': 'STRIPE'},
        {..._paidZero, 'amount': 1},
        {..._paidZero, 'currency': 'USD'},
        {..._paidZero, 'orderId': 72},
      ]) {
        api.write = (_, _) async => {
          'orderIds': [71],
          'totalAmount': 0,
          'payment': payment,
        };
        await expectLater(
          cart.checkout(['service-row']),
          throwsA(isA<ApiException>()),
        );
      }
      api.write = (_, _) async => {
        'orderIds': [71],
        'totalAmount': 105,
        'payment': {'paid': true, 'clientSecret': 'fixture-secret'},
      };
      await expectLater(
        cart.checkout(['service-row']),
        throwsA(isA<ApiException>()),
      );
    },
  );

  Future<CartRepository> pumpCheckout(
    WidgetTester tester, {
    bool resume = false,
  }) async {
    final cart = Get.put(CartRepository(api));
    Get.put(OrderRepository(api));
    await cart.load();
    await tester.pumpWidget(
      GetMaterialApp(
        translations: AppTranslations(),
        locale: const Locale('en'),
        home: const Scaffold(body: CartPage()),
        getPages: [
          GetPage(
            name: AppRoutes.pay,
            page: () => const Scaffold(body: Text('Payment page')),
          ),
          GetPage(
            name: AppRoutes.confirmed,
            page: () => const Scaffold(body: Text('Booking confirmed')),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(resume ? 'Confirm booking' : 'Checkout'));
    await tester.pumpAndSettle();
    return cart;
  }

  Future<void> acceptCheckout(WidgetTester tester, String label) async {
    final agreement = find.byType(CheckboxListTile);
    await tester.ensureVisible(agreement);
    await tester.tap(agreement);
    await tester.pumpAndSettle();
    final button = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.text(label),
    );
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'free cart crosses out matching original prices and skips the payment page',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 750);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      api.read = (_, _) async => api.writes.isEmpty ? [_freeService] : [];
      api.write = (path, body) async {
        expect(path, '/client/cart/checkout');
        expect(body, {
          'cartItemIds': ['service-row'],
          'paymentMethod': 'ZERO_PRICE',
          'orderSource': 'APP',
        });
        return {
          'orderIds': [71],
          'totalAmount': '0.00',
          'payment': _paidZero,
        };
      };
      final cart = await pumpCheckout(tester);
      expect(find.text('Enter code'), findsNothing);
      expect(find.text('No payment required'), findsOneWidget);
      for (final amount in ['AED 100.00', 'AED 105.00']) {
        final price = find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text(amount),
        );
        expect(
          tester.widget<Text>(price).style?.decoration,
          TextDecoration.lineThrough,
        );
      }
      expect(find.text('AED 0.00'), findsWidgets);
      await acceptCheckout(tester, 'Confirm booking');
      expect(find.text('Payment page'), findsNothing);
      expect(find.text('Booking confirmed'), findsOneWidget);
      final confirmation = Get.arguments as PaymentConfirmation;
      expect(confirmation.orderIds, ['71']);
      expect(confirmation.amountPaid, 0);
      expect(cart.items, isEmpty);
      expect(api.writes, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('free pending cart order confirms only its original order', (
    tester,
  ) async {
    api.read = (_, _) async => [
      if (api.writes.isEmpty) {..._freeService, 'orderId': 71},
    ];
    api.write = (path, body) async {
      expect(path, '/client/payment/create');
      expect(body, {'orderId': 71, 'paymentMethod': 'ZERO_PRICE'});
      return _paidZero;
    };
    await pumpCheckout(tester, resume: true);
    expect(find.text('Payment pending'), findsNothing);
    await acceptCheckout(tester, 'Confirm booking');
    expect(find.text('Booking confirmed'), findsOneWidget);
    expect((Get.arguments as PaymentConfirmation).orderIds, ['71']);
    expect(api.writes, hasLength(1));
  });

  testWidgets(
    'mixed cart keeps all order IDs and refreshes after Stripe dismissal',
    (tester) async {
      api.read = (_, _) async => [
        if (api.writes.isEmpty) _freeService,
        _scheduledPackage(),
      ];
      api.write = (_, body) async {
        expect(body['paymentMethod'], 'STRIPE');
        return {
          'orderIds': [71, 72],
          'totalAmount': '315.00',
          'payment': {
            'orderId': 72,
            'amount': 315,
            'clientSecret': 'fixture-secret',
          },
        };
      };
      final cart = await pumpCheckout(tester);
      expect(find.text('No payment required'), findsNothing);
      await acceptCheckout(tester, 'Confirm checkout');
      expect(find.text('Payment page'), findsOneWidget);
      final launch = Get.arguments as PaymentLaunch;
      expect(launch.paid, isFalse);
      expect(launch.orderId, '72');
      expect(launch.orderIds, ['71', '72']);
      expect(launch.amount, 315);
      Get.back(result: false);
      await tester.pumpAndSettle();
      expect(cart.items.single.id, 'package-row');
      expect(cart.selected, {'package-row'});
      expect(api.writes, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  test('package-only cart preserves API snapshots and never requests service detail', () async {
    api.read = (_, _) async => [_package];
    final cart = Get.put(CartRepository(api));
    await cart.load();
    final item = cart.items.single;
    expect(item.isPackage, isTrue);
    expect(item.packageId, '9');
    expect(item.spuId, isEmpty);
    expect(item.skuDetail, isEmpty);
    expect(item.packageSelections.single['skuId'], 11);
    expect(item.packageItems.single['totalTimes'], 3);
    expect(item.packageSnapshot['version'], 2);
    expect(cartEditDraft(item), isNull);
    expect(await cart.detail(item.id), same(item));
    expect(api.reads, hasLength(1));
    await locale.setLocale(const Locale('ar'));
    expect(cart.items.single.title, 'باقة العناية');
  });

  test('mixed cart checkout uses exactly the reviewed IDs without requiring package service SKU', () async {
    api.read = (_, _) async => [_scheduledPackage(), _service];
    api.write = (_, _) async => {
      'orderIds': [71, 72],
      'totalAmount': '225.00',
      'payment': {'clientSecret': 'fixture-secret'},
    };
    final cart = Get.put(CartRepository(api));
    await cart.load();
    final launch = await cart.checkout(['package-row', 'service-row']);
    expect(launch.orderId, '71');
    expect(launch.orderIds, ['71', '72']);
    expect(launch.amount, 225);
    expect(api.writes.single.body['cartItemIds'], [
      'package-row',
      'service-row',
    ]);
    expect(api.writes.single.body.containsKey('skuDetail'), isFalse);
    cart.items.removeWhere((line) => line.id == 'package-row');
    await expectLater(
      cart.checkout(['package-row', 'service-row']),
      throwsA(isA<ApiException>()),
    );
    expect(api.writes, hasLength(1));
  });

  test(
    'different checkout selections never share an in-flight payment',
    () async {
      api.read = (_, _) async => [_scheduledPackage(), _service];
      final response = Completer<dynamic>();
      api.write = (_, _) => response.future;
      final cart = Get.put(CartRepository(api));
      await cart.load();

      final first = cart.checkout(['service-row'], couponCode: ' SAVE10 ');
      expect(cart.checkout(['service-row'], couponCode: 'SAVE10'), same(first));
      await expectLater(
        cart.checkout(['service-row']),
        throwsA(isA<ApiException>()),
      );
      await expectLater(
        cart.checkout(['package-row']),
        throwsA(isA<ApiException>()),
      );
      expect(api.writes, hasLength(1));

      response.complete({
        'orderIds': [77],
        'totalAmount': '95.00',
        'payment': {
          'orderId': 77,
          'amount': '95.00',
          'currency': 'aed',
          'clientSecret': 'fixture-secret',
        },
      });
      expect((await first).orderIds, ['77']);
      expect(cart.checkingOut.value, isFalse);
    },
  );

  test('invalid order or amount metadata cannot launch cart payment', () async {
    api.read = (_, _) async => [
      _scheduledPackage(),
      {..._service, 'orderId': 77},
    ];
    final cart = Get.put(CartRepository(api));
    await cart.load();

    const payment = {'clientSecret': 'fixture-secret'};
    for (final response in [
      {
        'orderIds': [77],
        'totalAmount': 420,
        'payment': payment,
      },
      {
        'orderIds': [77, 77],
        'totalAmount': 420,
        'payment': payment,
      },
      {
        'orderIds': [70, 71],
        'totalAmount': 420,
        'payment': payment,
      },
      {
        'orderIds': [77, 71],
        'payment': payment,
      },
      {
        'orderIds': [77, 71],
        'totalAmount': 420,
        'payment': {...payment, 'currency': 'USD'},
      },
      {
        'orderIds': [77, 71],
        'totalAmount': 420,
        'payment': {...payment, 'amount': 419},
      },
    ]) {
      api.write = (_, _) async => response;
      await expectLater(
        cart.checkout(['package-row', 'service-row']),
        throwsA(isA<ApiException>()),
      );
      expect(cart.checkingOut.value, isFalse);
    }
  });

  test(
    'checkout cannot send unscheduled packages to the payment API',
    () async {
      var packageRow = _package;
      api.read = (_, _) async => [packageRow, _service];
      final cart = Get.put(CartRepository(api));
      await cart.load();

      await expectLater(
        cart.checkout(['package-row', 'service-row']),
        throwsA(isA<ApiException>()),
      );
      expect(api.writes, isEmpty);
      expect(cart.selected.toSet(), {'package-row', 'service-row'});

      packageRow = {..._package, 'orderId': 77};
      await cart.load();
      await expectLater(
        cart.checkout(['package-row']),
        throwsA(isA<ApiException>()),
      );
      expect(api.writes, isEmpty);
    },
  );

  test('saving a first visit replaces the original cart row with its exact options', () async {
    final replacement = _scheduledPackage(id: 'scheduled-row');
    final visit = {
      for (final key in [
        'serviceTime',
        'timeRange',
        'addressId',
        'serviceAddress',
      ])
        key: replacement[key],
    };
    api.read = (_, _) async => [_package, _service];
    api.write = (path, body) async {
      if (path == '/client/cart/add') {
        expect(body, {
          ...visit,
          'packageId': 9,
          'packageSelections': _package['packageSelections'],
        });
        return replacement;
      }
      expect(path, '/client/cart/delete');
      expect(body, {'cartItemId': 'package-row'});
      return {};
    };
    final cart = Get.put(CartRepository(api));
    await cart.load();

    final id = await cart.savePackageVisit(
      'package-row',
      visit,
      packageId: '9',
      selections: cart.items.first.packageSelections,
    );

    expect(id, 'scheduled-row');
    expect(cart.items.first.hasVisitSchedule, isTrue);
    expect(cart.items.map((item) => item.id), ['scheduled-row', 'service-row']);
    expect(cart.selected.toSet(), {'scheduled-row', 'service-row'});
    expect(api.writes.map((call) => call.path), [
      '/client/cart/add',
      '/client/cart/delete',
    ]);
  });

  test(
    'service replacement restores the original after a failed delete',
    () async {
      final replacement = {..._service, 'cartItemId': 'new-service'};
      final rows = [_service];
      api.read = (_, _) async => rows;
      api.write = (path, body) async {
        if (path == '/client/cart/add') {
          rows.add(replacement);
          return replacement;
        }
        if (body['cartItemId'] == 'service-row') {
          throw ApiException('fixture delete failed');
        }
        expect(body['cartItemId'], 'new-service');
        rows.remove(replacement);
        return {};
      };
      final cart = Get.put(CartRepository(api));
      await cart.load();
      final original = cart.items.single;
      cart.selected.clear();

      await expectLater(
        cart.replaceServiceVisit(original.id, {
          'serviceTime': replacement['serviceTime'],
          'timeRange': replacement['timeRange'],
          'addressId': replacement['addressId'],
          'serviceAddress': replacement['serviceAddress'],
          'skuDetail': original.skuDetail,
        }),
        throwsA(isA<ApiException>()),
      );
      expect(cart.items.map((item) => item.id), ['service-row']);
      expect(cart.selected, isEmpty);
      expect(rows, [_service]);
    },
  );

  test(
    'refresh during a single package replacement cannot leave duplicates',
    () async {
      final replacement = _scheduledPackage(id: 'scheduled-row');
      final readBeforeDelete = Completer<void>();
      final delete = Completer<dynamic>();
      final rows = <Map<String, dynamic>>[_package];
      api.read = (_, _) async => rows;
      api.write = (path, body) async {
        if (path == '/client/cart/add') {
          rows.add(replacement);
          return replacement;
        }
        expect(body['cartItemId'], 'package-row');
        readBeforeDelete.complete();
        return delete.future;
      };
      final cart = Get.put(CartRepository(api));
      await cart.load();
      final original = cart.items.single;
      cart.selected.clear();
      final visit = {
        for (final key in [
          'serviceTime',
          'timeRange',
          'addressId',
          'serviceAddress',
        ])
          key: replacement[key],
      };
      Future<String> replace() => cart.savePackageVisit(
        original.id,
        visit,
        packageId: '9',
        selections: original.packageSelections,
      );

      final request = replace();
      await readBeforeDelete.future;
      await expectLater(replace(), throwsA(isA<ApiException>()));
      await cart.load();
      expect(cart.items, hasLength(2));
      await expectLater(
        cart.checkout(['scheduled-row']),
        throwsA(isA<ApiException>()),
      );
      expect(api.writes, hasLength(2));
      rows.remove(_package);
      delete.complete({});

      expect(await request, 'scheduled-row');
      expect(cart.items.map((item) => item.id), ['scheduled-row']);
      expect(cart.selected, isEmpty);
    },
  );

  test(
    'incomplete pending service scheduling keeps its existing order',
    () async {
      api.read = (_, _) async => [
        {..._service, 'orderId': 77, 'serviceTime': null, 'timeRange': null},
      ];
      final cart = Get.put(CartRepository(api));
      await cart.load();
      final item = cart.items.single;

      expect(item.needsServiceSchedule, isTrue);
      expect(item.canContinuePayment, isFalse);
      final draft = cartEditDraft(item)!;
      expect(draft.mode, 'pay');
      expect(draft.orderId, '77');
      expect(draft.cartItemId, isNull);
      await expectLater(cart.checkout([item.id]), throwsA(isA<ApiException>()));
      expect(api.writes, isEmpty);
    },
  );

  testWidgets('canceling a package first visit preserves the reviewed cart', (
    tester,
  ) async {
    api.read = (_, _) async => [_package, _service];
    final cart = Get.put(CartRepository(api));
    Get.put(OrderRepository(api));
    await cart.load();
    await tester.pumpWidget(
      GetMaterialApp(
        translations: AppTranslations(),
        locale: const Locale('en'),
        home: const Scaffold(body: CartPage()),
        getPages: [
          GetPage(
            name: AppRoutes.confirm,
            page: () => Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel first visit'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Checkout'));
    await tester.pumpAndSettle();

    expect(find.text('Cancel first visit'), findsOneWidget);
    final draft = Get.arguments as CheckoutDraft;
    expect(draft.mode, 'cartPackageSchedule');
    expect(draft.cartItemId, 'package-row');
    expect(draft.orderId, isNull);
    await tester.tap(find.text('Cancel first visit'));
    await tester.pumpAndSettle();

    expect(find.text('Checkout'), findsOneWidget);
    expect(find.text('Confirm checkout'), findsNothing);
    expect(cart.selected.toSet(), {'package-row', 'service-row'});
    expect(api.writes, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'an unpaid package without a visit opens its order confirmation',
    (tester) async {
      api.read = (_, _) async => [
        {..._package, 'orderId': 77},
        _service,
      ];
      final cart = Get.put(CartRepository(api));
      Get.put(OrderRepository(api));
      await cart.load();
      await tester.pumpWidget(
        GetMaterialApp(
          translations: AppTranslations(),
          locale: const Locale('en'),
          home: const Scaffold(body: CartPage()),
          getPages: [
            GetPage(
              name: AppRoutes.confirm,
              page: () =>
                  const Scaffold(body: Text('Choose first visit for order')),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      final resume = find.text('Choose first visit');
      await tester.ensureVisible(resume);
      await tester.tap(resume);
      await tester.pumpAndSettle();

      expect(find.text('Choose first visit for order'), findsOneWidget);
      final draft = Get.arguments as CheckoutDraft;
      expect(draft.mode, 'pay');
      expect(draft.orderId, '77');
      expect(draft.skuDetail['packageMode'], isTrue);
      expect(draft.skuDetail['packageId'], '9');
      expect(api.writes, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'editing a scheduled package restores its visit on the existing cart row',
    (tester) async {
      final package = _scheduledPackage();
      api.read = (_, _) async => [package];
      final cart = Get.put(CartRepository(api));
      await cart.load();
      await tester.pumpWidget(
        GetMaterialApp(
          translations: AppTranslations(),
          locale: const Locale('en'),
          home: const Scaffold(body: CartPage()),
          getPages: [
            GetPage(
              name: AppRoutes.confirm,
              page: () => const Scaffold(body: Text('Edit first visit')),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change first visit'));
      await tester.pumpAndSettle();

      expect(find.text('Edit first visit'), findsOneWidget);
      final draft = Get.arguments as CheckoutDraft;
      expect(draft.schedulesCartPackage, isTrue);
      expect(draft.cartItemId, 'package-row');
      expect(
        draft.skuDetail['packageSelections'],
        package['packageSelections'],
      );
      expect(
        draft.serviceDay!.toIso8601String().split('T').first,
        package['serviceTime'],
      );
      expect(draft.timeRange, 11);
      expect(draft.addressId, '5');
      expect(api.writes, isEmpty);
    },
  );

  testWidgets(
    'the cart reloads and stops payment if a confirmed visit has changed',
    (tester) async {
      final package = _scheduledPackage();
      api.read = (_, _) async => [package];
      final cart = Get.put(CartRepository(api));
      await cart.load();
      await tester.pumpWidget(
        GetMaterialApp(
          translations: AppTranslations(),
          locale: const Locale('en'),
          home: const Scaffold(body: CartPage()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Checkout'));
      await tester.pumpAndSettle();

      api.read = (_, _) async => [
        {...package, 'timeRange': 15},
      ];
      final agreement = find.byType(CheckboxListTile);
      await tester.ensureVisible(agreement);
      await tester.tap(agreement);
      final confirm = find.text('Confirm checkout');
      await tester.ensureVisible(confirm);
      await tester.pumpAndSettle();
      await tester.tap(confirm);
      await tester.pumpAndSettle();

      expect(cart.items.single.timeRange, 15);
      expect(find.text('Checkout'), findsOneWidget);
      expect(api.writes, isEmpty);
    },
  );

  for (final isPackage in [true, false]) {
    testWidgets(
      'a slot that filled before payment sends the ${isPackage ? 'package' : 'service'} back to scheduling',
      (tester) async {
        final row = isPackage ? _scheduledPackage() : _service;
        api.read = (_, _) async => [row];
        api.availability = (query) async {
          expect(query, {
            if (isPackage) 'packageId': 9 else 'spuId': 10,
            'serviceTime': row['serviceTime'],
          });
          return [
            {'time': '11:00-11:30', 'timeRange': 11, 'available': false},
          ];
        };
        final cart = Get.put(CartRepository(api));
        await cart.load();
        await tester.pumpWidget(
          GetMaterialApp(
            translations: AppTranslations(),
            locale: const Locale('en'),
            home: const Scaffold(body: CartPage()),
            getPages: [
              GetPage(
                name: AppRoutes.confirm,
                page: () => const Scaffold(body: Text('Select a new visit')),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Checkout'));
        await tester.pumpAndSettle();
        final agreement = find.byType(CheckboxListTile);
        await tester.ensureVisible(agreement);
        await tester.tap(agreement);
        final confirm = find.text('Confirm checkout');
        await tester.ensureVisible(confirm);
        await tester.pumpAndSettle();
        await tester.tap(confirm);
        await tester.pumpAndSettle();

        expect(find.text('Select a new visit'), findsOneWidget);
        expect((Get.arguments as CheckoutDraft).cartItemId, row['cartItemId']);
        expect(api.writes, isEmpty);
      },
    );
  }

  testWidgets(
    'mixed checkout keeps the ordinary service after first visit selection',
    (tester) async {
      var scheduled = false;
      api.read = (_, _) async => [
        if (scheduled) _scheduledPackage(id: 'scheduled-row') else _package,
        _service,
      ];
      api.write = (path, body) async {
        expect(path, '/client/cart/checkout');
        expect(body['cartItemIds'], ['scheduled-row', 'service-row']);
        return {
          'orderIds': ['71', '72'],
          'totalAmount': '420.00',
          'payment': {'clientSecret': 'fixture-secret'},
        };
      };
      final cart = Get.put(CartRepository(api));
      Get.put(OrderRepository(api));
      await cart.load();
      await tester.pumpWidget(
        GetMaterialApp(
          translations: AppTranslations(),
          locale: const Locale('en'),
          home: const Scaffold(body: CartPage()),
          getPages: [
            GetPage(
              name: AppRoutes.confirm,
              page: () => Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () async {
                      scheduled = true;
                      await cart.load();
                      if (context.mounted) {
                        Navigator.pop(context, 'scheduled-row');
                      }
                    },
                    child: const Text('Set first visit'),
                  ),
                ),
              ),
            ),
            GetPage(
              name: AppRoutes.pay,
              page: () => const Scaffold(body: Text('Payment page')),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Checkout'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Set first visit'));
      await tester.pumpAndSettle();

      final sheet = find.byType(BottomSheet);
      expect(
        find.descendant(of: sheet, matching: find.text('Care package')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Cleaning')),
        findsOneWidget,
      );
      expect(api.writes, isEmpty);
      final agreement = find.byType(CheckboxListTile);
      await tester.ensureVisible(agreement);
      await tester.tap(agreement);
      await tester.pumpAndSettle();
      final pay = find.text('Confirm checkout');
      await tester.ensureVisible(pay);
      await tester.tap(pay);
      await tester.pumpAndSettle();

      expect(find.text('Payment page'), findsOneWidget);
      expect(api.writes, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  test('only a single unbound cart item accepts a voucher', () async {
    api.read = (_, _) async => [
      _package,
      {..._service, 'orderId': 77},
    ];
    api.write = (path, body) async {
      expect(path, '/client/coupon/verify');
      expect(body, {
        'packageId': 9,
        'selections': _package['packageSelections'],
        'couponCode': 'CARE10',
      });
      return {
        'usable': true,
        'couponCode': 'CARE10',
        'discountAmount': 10,
        'payableWithoutTax': 290,
        'payableTax': 14.50,
        'payableWithTax': 304.50,
      };
    };
    final cart = Get.put(CartRepository(api));
    await cart.load();

    final order = await cart.verifyCartVoucher(cart.items.first, 'CARE10');
    expect(order.total, 304.50);
    await expectLater(
      cart.checkout(['package-row', 'service-row'], couponCode: order.code),
      throwsA(isA<ApiException>()),
    );
    await expectLater(
      cart.checkout(['service-row'], couponCode: order.code),
      throwsA(isA<ApiException>()),
    );
    expect(api.writes, hasLength(1));
  });

  testWidgets(
    'voucher checkout itemizes a VAT-inclusive discount before payment',
    (tester) async {
      api.read = (_, _) async => [_service];
      api.write = (path, body) async {
        if (path == '/client/coupon/verify') {
          expect(body, {
            'spuId': 10,
            'specValueIds': [11],
            'attachItems': _service['attachItems'],
            'couponCode': 'save10',
          });
          return {
            'usable': true,
            'couponCode': 'SAVE10',
            'discountAmount': 10,
            'payableWithoutTax': 90.48,
            'payableTax': 4.52,
            'payableWithTax': 95,
          };
        }
        expect(path, '/client/cart/checkout');
        expect(body['cartItemIds'], ['service-row']);
        expect(body['couponCode'], 'SAVE10');
        return {
          'orderIds': [71],
          'totalAmount': '95.50',
          'payment': {'clientSecret': 'fixture-secret'},
        };
      };
      final cart = Get.put(CartRepository(api));
      Get.put(OrderRepository(api));
      await cart.load();
      await tester.pumpWidget(
        GetMaterialApp(
          translations: AppTranslations(),
          locale: const Locale('en'),
          home: const Scaffold(body: CartPage()),
          getPages: [
            GetPage(
              name: AppRoutes.pay,
              page: () => Scaffold(
                body: Text(
                  'Payment for ${(Get.arguments as PaymentLaunch).amount}',
                ),
              ),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Checkout'));
      await tester.pumpAndSettle();
      final ticket = find.text('Enter code');
      await tester.ensureVisible(ticket);
      await tester.tap(ticket);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'save10');
      await tester.pump();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      expect(find.text('SAVE10'), findsOneWidget);
      expect(find.text('−AED 10.00'), findsOneWidget);
      final subtotal = find
          .ancestor(
            of: find.descendant(
              of: find.byType(BottomSheet),
              matching: find.text('Subtotal'),
            ),
            matching: find.byType(Row),
          )
          .first;
      expect(
        find.descendant(of: subtotal, matching: find.text('AED 90.48')),
        findsOneWidget,
      );
      expect(find.text('AED 4.52'), findsOneWidget);
      expect(find.text('AED 95.00'), findsOneWidget);

      final agreement = find.byType(CheckboxListTile);
      await tester.ensureVisible(agreement);
      await tester.tap(agreement);
      await tester.pumpAndSettle();
      final pay = find.text('Confirm checkout');
      await tester.ensureVisible(pay);
      await tester.tap(pay);
      await tester.pumpAndSettle();
      expect(find.textContaining('AED 95.50'), findsOneWidget);
      expect(find.text('Payment for 95.5'), findsNothing);
      await tester.tap(find.text('Continue to payment'));
      await tester.pumpAndSettle();
      expect(find.text('Payment for 95.5'), findsOneWidget);
      expect(api.writes, hasLength(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('cart confirms a revised charge without a voucher', (
    tester,
  ) async {
    api.read = (_, _) async => [_service];
    api.write = (path, body) async {
      expect(path, '/client/cart/checkout');
      expect(body['cartItemIds'], ['service-row']);
      expect(body.containsKey('couponCode'), isFalse);
      return {
        'orderIds': ['101'],
        'totalAmount': '115.25',
        'payment': {'clientSecret': 'fixture-secret'},
      };
    };
    final cart = Get.put(CartRepository(api));
    Get.put(OrderRepository(api));
    await cart.load();
    await tester.pumpWidget(
      GetMaterialApp(
        translations: AppTranslations(),
        locale: const Locale('en'),
        home: const Scaffold(body: CartPage()),
        getPages: [
          GetPage(
            name: AppRoutes.pay,
            page: () => const Scaffold(body: Text('Payment page')),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Checkout'));
    await tester.pumpAndSettle();
    final agreement = find.byType(CheckboxListTile);
    await tester.ensureVisible(agreement);
    await tester.tap(agreement);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm checkout'));
    await tester.pumpAndSettle();

    expect(find.textContaining('AED 115.25'), findsOneWidget);
    expect(find.text('Payment page'), findsNothing);
    await tester.tap(find.text('Continue to payment'));
    await tester.pumpAndSettle();
    expect(find.text('Payment page'), findsOneWidget);
    expect(api.writes, hasLength(1));
  });

  testWidgets('continue payment after restart opens only the existing order', (
    tester,
  ) async {
    api.read = (_, _) async => [
      {
        ..._service,
        'cartItemId': 'order-77',
        'orderId': 77,
        'timeRange': 2,
        'serviceAddress': 'Test building',
      },
      _package,
      {
        ..._service,
        'cartItemId': 'order-78',
        'orderId': 78,
        'timeRange': null,
        'productNameI18n': {'en': 'Incomplete visit'},
      },
    ];
    api.write = (path, body) async {
      expect(path, '/client/payment/create');
      expect(body, {'orderId': 77, 'paymentMethod': 'stripe'});
      return {'clientSecret': 'fixture-secret', 'amount': 105};
    };
    final cart = Get.put(CartRepository(api));
    Get.put(OrderRepository(api));
    await cart.load();
    final selection = cart.selected.toSet();
    expect(selection, {'order-77', 'package-row', 'order-78'});
    await tester.pumpWidget(
      GetMaterialApp(
        translations: AppTranslations(),
        locale: const Locale('en'),
        home: const Scaffold(body: CartPage()),
        getPages: [
          GetPage(
            name: AppRoutes.pay,
            page: () => Scaffold(
              body: Text(
                'Payment for ${(Get.arguments as PaymentLaunch).orderId}',
              ),
            ),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    final resume = find.text('Continue payment');
    expect(resume, findsOneWidget);
    expect(find.text('Payment pending'), findsWidgets);
    await tester.ensureVisible(resume);
    await tester.tap(resume);
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    expect(
      find.descendant(of: sheet, matching: find.text('Cleaning')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.text('Care package')),
      findsNothing,
    );
    expect(api.writes, isEmpty);

    final agreement = find.byType(CheckboxListTile);
    await tester.ensureVisible(agreement);
    await tester.tap(agreement);
    await tester.pumpAndSettle();
    final pay = find.text('Confirm checkout');
    await tester.ensureVisible(pay);
    await tester.tap(pay);
    await tester.pumpAndSettle();
    expect(find.text('Payment for 77'), findsOneWidget);
    expect(api.writes, hasLength(1));
    expect(cart.selected, selection);
    expect(tester.takeException(), isNull);
  });

  test(
    'service cart edit hydrates server detail and preserves booking context',
    () async {
      api.read = (path, query) async {
        if (path.endsWith('/list')) return [_service];
        expect(path, '/client/cart/detail');
        expect(query, {'cartItemId': 'service-row'});
        return {
          'addressId': 5,
          'remark': 'Call on arrival',
          'serviceDateTime': '2026-11-03',
          'timeRange': 2,
          'serviceAddress': 'Dubai',
          'community': 'JVC',
        };
      };
      final cart = Get.put(CartRepository(api));
      await cart.load();
      final item = (await cart.detail('service-row'))!;
      final draft = cartEditDraft(item)!;
      expect(draft.cartItemId, 'service-row');
      expect(draft.skuDetail['attachItems'], _service['attachItems']);
      expect(draft.serviceDay, DateTime(2026, 11, 3));
      expect(draft.timeRange, 2);
      expect(draft.addressId, '5');
      expect(draft.remark, 'Call on arrival');
      expect(item.when, '2026-11-03 11:00-13:00');
      expect(item.address, 'Dubai, JVC');
    },
  );

  test(
    'removed cart item cannot be reopened by its late detail response',
    () async {
      final detail = Completer<dynamic>();
      api.read = (path, _) {
        if (path.endsWith('/list')) return Future.value([_service]);
        return detail.future;
      };
      final cart = Get.put(CartRepository(api));
      await cart.load();
      expect(cart.items.single.isPackage, isFalse);
      final pending = cart.detail('service-row');
      expect(api.reads.last.path, '/client/cart/detail');
      await cart.remove('service-row');
      expect(cart.items, isEmpty);
      detail.complete({'spuId': 10});
      expect(await pending, isNull);
      expect(cart.items, isEmpty);
    },
  );

  test(
    'package add uses current C payload and rejects old session refresh',
    () async {
      api.read = (_, _) async => [];
      final cart = Get.put(CartRepository(api));
      await cart.load();
      const selections = [
        {'packageItemId': 91, 'spuId': 10, 'skuId': 11},
      ];
      await cart.addPackage('9', selections: selections);
      expect(api.writes.single.path, '/client/cart/add');
      expect(api.writes.single.body, {
        'packageId': 9,
        'packageSelections': selections,
      });
      expect(api.reads, hasLength(2));
      final response = Completer<dynamic>();
      api.write = (_, _) => response.future;
      final pending = cart.addPackage('9', selections: selections);
      await auth.logout();
      response.complete({});
      await pending;
      expect(api.reads, hasLength(2));
      expect(cart.items, isEmpty);
    },
  );
}
