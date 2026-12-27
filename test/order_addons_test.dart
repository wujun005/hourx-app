import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/booking/booking_store.dart';
import 'package:hourx_app/features/booking/confirmed_page.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/commerce/cart_repository.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/notifications/customer_push.dart';
import 'package:hourx_app/features/notifications/push_navigation.dart';
import 'package:hourx_app/features/orders/order_addons.dart';
import 'package:hourx_app/features/orders/order_addons_page.dart';
import 'package:hourx_app/features/orders/order_extras_menu.dart';
import 'package:hourx_app/features/orders/order_extras_cta.dart';
import 'package:hourx_app/features/orders/order_repository.dart';
import 'package:hourx_app/features/orders/order_review_dialog.dart';
import 'package:hourx_app/features/orders/booking_detail_page.dart';
import 'package:hourx_app/features/orders/orders_page.dart';

const _options = [
  {
    'attachTypeId': 3,
    'attachTypeNameI18n': {
      'en': 'A little extra care',
      'zh': '额外护理',
      'ar': 'عناية إضافية',
    },
    'attachValueId': 8,
    'attachValueNameI18n': {
      'en': 'Oven cleaning',
      'zh': '烤箱清洁',
      'ar': 'تنظيف الفرن',
    },
    'unitPriceWithoutTax': 10.01,
    'unitI18n': {'en': 'item', 'zh': '件', 'ar': 'قطعة'},
  },
  {
    'attachTypeId': 3,
    'attachTypeName': 'A little extra care',
    'attachValueId': 9,
    'attachValueNameI18n': {
      'en': 'Fresh towels',
      'zh': '干净毛巾',
      'ar': 'مناشف نظيفة',
    },
    'unitPriceWithoutTax': 3.5,
  },
];
const _startedVisit = {
  'serviceDateTime': '2020-01-01 09:00-11:00',
  'supplierServiceStatus': 1,
};

Map<String, dynamic> _raw([Map<String, dynamic> overrides = const {}]) => {
  'orderNo': 'HX42',
  'orderId': 42,
  'spuId': 8,
  'spuName': 'Home cleaning',
  'orderStatus': 1,
  'paymentStatus': 1,
  'availableAttaches': _options,
  'canAddAttach': true,
  'serviceDateTime': '2099-12-15 09:00-11:00',
  'orderAmount': 105,
  'attachModuleTitle': 'Make this visit yours',
  'attachModuleDesc': 'Choose the finishing touches for your booking.',
  'attachSelections': [
    {
      'attachValueId': 7,
      'attachValueName': 'Window cleaning',
      'quantity': 1,
      'addedAfterPay': true,
    },
  ],
  ...overrides,
};
RemoteOrder _order([Map<String, dynamic> overrides = const {}]) =>
    RemoteOrder.listFrom([_raw(overrides)]).single;

class _Api extends ApiClient {
  final reads = <({String path, Map<String, dynamic>? query})>[];
  final writes = <({String path, Map<String, dynamic> body})>[];
  Future<dynamic> Function(String, Map<String, dynamic>?)? read;
  Future<dynamic> Function(String, Map<String, dynamic>)? write;
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    reads.add((path: path, query: query));
    if (read != null) return read!(path, query);
    if (path == '/client/order/detail') return _raw();
    if (path == '/client/order/addon/attaches') return _options;
    throw StateError('Unexpected read $path');
  }

  @override
  Future<dynamic> getForSession(
    String path, {
    required Session session,
    required int revision,
    Map<String, dynamic>? query,
  }) => get(path, query: query);

  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    writes.add((path: path, body: body));
    if (write != null) return write!(path, body);
    if (path == '/client/order/addon/payment') {
      final quantities = {
        for (final item in body['attachItems'] as List<dynamic>)
          '${item['attachValueId']}': item['quantity'] as int,
      };
      final amount = orderAddonCharges(
        orderAddonGroups(_options),
        quantities,
      ).fold<int>(0, (total, line) => total + line.totalCents);
      return {
        'addonPaymentId': 71,
        'clientSecret': 'pi_extras_secret_fixture',
        'customerSessionClientSecret': 'cuss_fixture',
        'amount': (amount / 100).toStringAsFixed(2),
      };
    }
    throw StateError('Unexpected write $path');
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AuthController auth;
  late _Api api;
  setUp(() {
    Get.testMode = true;
    final store = MemoryStore();
    auth = Get.put(AuthController(store), permanent: true);
    auth.session.value = const Session(
      token: 'fixture',
      account: 'alice@example.com',
      userId: '1',
    );
    api = _Api();
    Get.put<ApiClient>(api, permanent: true);
    Get.put(OrderRepository(api), permanent: true);
    Get.put(BookingStore(store), permanent: true);
    Get.put(LocaleController(store), permanent: true);
  });
  tearDown(Get.reset);
  setUpAll(() async {
    for (final font in {
      'Inter': 'assets/fonts/InterLatin.ttf',
      'HourxIcons': 'assets/fonts/HourxIcons.ttf',
      'Manrope': 'assets/fonts/Manrope.ttf',
      'Noto Sans Arabic': 'assets/fonts/NotoSansArabic.ttf',
      'MaterialIcons': 'fonts/MaterialIcons-Regular.otf',
    }.entries) {
      await (FontLoader(font.key)..addFont(rootBundle.load(font.value))).load();
    }
    // Headless Flutter has no platform font fallback. Use the local OS font
    // for Chinese previews without adding a second Chinese font to the app.
    final chineseFont = File(
      '/System/Library/Fonts/Supplemental/Arial Unicode.ttf',
    );
    if (await chineseFont.exists()) {
      final bytes = await chineseFont.readAsBytes();
      await (FontLoader(
        'PingFang SC',
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });

  test('extras require an active visit and server availability', () {
    for (final status in [1, 6]) {
      expect(
        orderAddonGate(_order({'orderStatus': status, 'canAddAttach': null})),
        OrderAddonGate.allowed,
      );
    }
    for (final status in [2, 3, 4, 5]) {
      expect(
        orderAddonGate(_order({'orderStatus': status, 'canAddAttach': null})),
        OrderAddonGate.blocked,
      );
    }
    expect(
      orderAddonGate(_order({'orderStatus': 0, 'canAddAttach': null})),
      OrderAddonGate.syncing,
    );
    expect(
      orderAddonGate(_order({'paymentStatus': 0, 'canAddAttach': null})),
      OrderAddonGate.syncing,
    );
    expect(
      orderAddonGate(_order({'paymentStatus': 5, 'canAddAttach': null})),
      OrderAddonGate.blocked,
    );
    expect(
      orderAddonGate(
        _order({'paymentStatus': 'invalid', 'canAddAttach': null}),
      ),
      OrderAddonGate.blocked,
    );
    expect(
      orderAddonGate(_order({'paymentStatus': null, 'canAddAttach': null})),
      OrderAddonGate.allowed,
    );
    for (final package in [
      {'packageOrder': true},
      {'packageId': 9},
      {'orderType': 2},
    ]) {
      expect(
        orderAddonGate(_order({...package, 'canAddAttach': null})),
        OrderAddonGate.package,
      );
    }
    expect(_order({'canAddAttach': false}).canAddExtras, isFalse);
    for (final override in [
      {'orderStatus': 3},
      {'packageOrder': true},
    ]) {
      final authoritative = _order({...override, 'canAddAttach': true});
      expect(authoritative.canAddExtras, isFalse);
      expect(
        orderAddonGate(authoritative),
        override.containsKey('packageOrder')
            ? OrderAddonGate.package
            : OrderAddonGate.blocked,
      );
    }
    for (final serviceTime in [null, '', '2099-12-15', 'not-a-time']) {
      final order = _order({
        'serviceDateTime': serviceTime,
        'canAddAttach': true,
      });
      expect(order.canAddExtras, isFalse, reason: 'time: $serviceTime');
      expect(orderAddonGate(order), OrderAddonGate.blocked);
    }
    final futureOrder = _order();
    expect(futureOrder.canAddExtras, isTrue);
    expect(
      OrderReceipt.fromMap({
        'serviceDateTime': 'not-a-time',
      }, futureOrder).order.canAddExtras,
      isFalse,
    );
    expect(
      orderAddonGate(_order({'canAddAttach': false})),
      OrderAddonGate.blocked,
    );
    expect(
      _order({'packageId': '', 'canAddAttach': null}).canAddExtras,
      isTrue,
    );
    final receipt = OrderReceipt.fromMap({'canAddAttach': false}, _order());
    expect(receipt.order.canAddExtras, isFalse);
    expect(receipt.order.paymentStatus, 1);
  });

  test('extras remain available during service and respect server denials', () {
    final started = _order(_startedVisit);
    expect(started.canAddExtras, isTrue);
    expect(orderAddonGate(started), OrderAddonGate.allowed);
    expect(
      orderAddonGate(_order({..._startedVisit, 'canAddAttach': false})),
      OrderAddonGate.blocked,
    );
    for (final status in [2, 3, 4, 5]) {
      final closed = _order({..._startedVisit, 'orderStatus': status});
      expect(closed.canAddExtras, isFalse);
      expect(orderAddonGate(closed), OrderAddonGate.blocked);
    }
    final unpaid = _order({..._startedVisit, 'paymentStatus': 0});
    expect(unpaid.canAddExtras, isFalse);
    expect(orderAddonGate(unpaid), OrderAddonGate.syncing);
  });

  test('legacy order lists use actual arrival when eligibility is omitted', () {
    for (final stage in [0, 1, 2, 3, 4, null]) {
      final order = _order({
        ..._startedVisit,
        'supplierServiceStatus': stage,
        'canAddAttach': null,
      });
      expect(order.canAddExtras, stage == 1, reason: 'supplier stage $stage');
    }
    final detail = OrderReceipt.fromMap({
      ..._startedVisit,
      'supplierServiceStatus': 3,
    }, _order());
    expect(detail.order.canAddExtras, isFalse);
  });

  test('order extras use server-scoped options, preserve zero prices and reject invalid price data', () async {
    final groups = orderAddonGroups([
      ..._options,
      _options.first,
      {
        'attachTypeId': 4,
        'attachValueId': 10,
        'attachValueName': 'Free touch',
        'unitPriceWithoutTax': 0,
      },
      {
        'attachValueId': 11,
        'attachValueName': 'Unavailable',
        'unitPriceWithoutTax': -1,
      },
      {'attachValueId': 12, 'attachValueName': 'No price'},
    ]);
    expect(groups, hasLength(2));
    expect(groups.first.options.map((option) => option.id), ['8', '9']);
    expect(groups.last.options.single.price, 0);
    final fetched = await Get.find<OrderRepository>().addonCatalog('42');
    expect(fetched.first.options.first.price, 10.01);
    expect(api.reads.single.path, '/client/order/addon/attaches');
    expect(api.reads.single.query, {'orderId': 42});
  });

  test('tax is rounded per line and add-on payment reuses the existing Stripe launch contract', () async {
    final option = orderAddonGroups(_options).first.options.first;
    final line = OrderAddonCharge.from(option, 2)!;
    expect(line.subtotalCents, 2002);
    expect(line.taxCents, 100);
    expect(line.totalCents, 2102);
    const centsOption = AddonOption(
      id: 'small',
      nameI18n: {'en': 'Small extra'},
      price: .1,
    );
    expect(OrderAddonCharge.from(centsOption, 1)!.totalCents, 11);
    expect(
      OrderAddonCharge.from(centsOption, 3)!.totalCents,
      32,
      reason: 'Round VAT on the selected line, not the tax-inclusive unit × quantity',
    );
    expect(OrderAddonCharge.from(option, 0), isNull);
    expect(OrderAddonCharge.from(option, 100), isNull);
    final launch = await Get.find<OrderRepository>().startAddonPay('42', {
      '8': 2,
    });
    expect(api.writes.single.path, '/client/order/addon/payment');
    expect(api.writes.single.body, {
      'checkoutRequestId': isA<String>().having((s) => s.length, 'UUID length', 36),
      'orderId': 42,
      'paymentMethod': 'stripe',
      'attachItems': [
        {'attachValueId': 8, 'quantity': 2},
      ],
    });
    expect(launch.clientSecret, 'pi_extras_secret_fixture');
    expect(launch.customerSession, 'cuss_fixture');
    api.write = (_, _) async => {'approvalUrl': 'https://example.com/paid'};
    await expectLater(
      Get.find<OrderRepository>().startAddonPay('42', {'8': 1}),
      throwsA(isA<ApiException>()),
    );
  });

  test(
    'cart payment retains multiple-order scope for confirmation eligibility',
    () async {
      final cart = Get.put(CartRepository(api, eagerLoad: false));
      cart.items.assignAll([
        for (final id in ['a', 'b'])
          CartLine(
            id: id,
            title: id,
            when: '2099-12-15 11:00',
            address: 'Dubai Marina',
            amount: 100,
            spuId: '8',
            skuDetail: const {},
            serviceDay: DateTime.utc(2099, 12, 15),
            timeRange: 11,
          ),
      ]);
      api.write = (_, _) async => {
        'orderIds': [42, 43],
        'totalAmount': 200,
        'payment': {'clientSecret': 'pi_cart_secret_fixture'},
      };
      expect((await cart.checkout(['a', 'b'])).orderIds, ['42', '43']);
      api.write = (_, _) async => {
        'orderIds': [42],
        'totalAmount': 100,
        'payment': {'clientSecret': 'pi_cart_secret_fixture'},
      };
      expect((await cart.checkout(['a'])).orderIds, ['42']);
    },
  );

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    String language = 'en',
    double width = 390,
    double scale = 1,
    Widget Function()? payment,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      GetMaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        translations: AppTranslations(),
        locale: Locale(language),
        supportedLocales: const [Locale('en'), Locale('zh'), Locale('ar')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: RepaintBoundary(
            key: const ValueKey('extras-preview'),
            child: child!,
          ),
        ),
        home: home,
        getPages: [
          GetPage(
            name: AppRoutes.orderAddons,
            page: () => const OrderAddonsPage(),
          ),
          GetPage(
            name: AppRoutes.bookingDetail,
            page: () => const BookingDetailPage(),
          ),
          GetPage(name: AppRoutes.confirmed, page: () => const ConfirmedPage()),
          GetPage(
            name: AppRoutes.pay,
            page:
                payment ??
                () => Scaffold(
                  body: Column(
                    children: [
                      FilledButton(
                        onPressed: () => Get.back(result: true),
                        child: const Text('Simulate verified payment'),
                      ),
                      TextButton(
                        onPressed: () => Get.back(result: false),
                        child: const Text('Cancel fixture payment'),
                      ),
                    ],
                  ),
                ),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> add(WidgetTester tester, [String id = '8']) async {
    final control = find.byKey(ValueKey('extra-plus-$id'));
    await tester.scrollUntilVisible(
      control,
      180,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('extras-menu-scroll')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await Scrollable.ensureVisible(tester.element(control), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(control);
    await tester.pumpAndSettle();
  }

  Future<void> review(WidgetTester tester) async {
    if (find.byType(OrderExtrasReview).evaluate().isNotEmpty) return;
    await tester.tap(find.byKey(const ValueKey('extras-open-review')));
    await tester.pumpAndSettle();
  }

  Future<void> pay(WidgetTester tester) async {
    await review(tester);
    await tester.tap(find.byKey(const ValueKey('extras-confirm-pay')));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'native catalog lets users review quantities and VAT and pay for extras after arrival',
    (tester) async {
      api.read = (_, _) async => _raw(_startedVisit);
      await pump(tester, OrderAddonsPage(order: _order(_startedVisit)));
      expect(api.reads.map((read) => read.path), ['/client/order/detail']);
      expect(find.text('Make this visit yours'), findsOneWidget);
      expect(find.textContaining('Added after payment'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('extras-already-booked')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Added after payment'), findsOneWidget);
      await add(tester);
      await add(tester);
      expect(find.text('AED 10.51'), findsOneWidget);
      await review(tester);
      expect(find.text('Oven cleaning × 2'), findsOneWidget);
      expect(find.text('AED 21.02'), findsWidgets);
      expect(
        api.writes,
        isEmpty,
        reason: 'Selection and review do not submit payment',
      );
      await pay(tester);
      expect(api.reads.map((read) => read.path), [
        '/client/order/detail',
        '/client/order/detail',
      ]);
      expect(Get.arguments, isA<PaymentLaunch>());
      expect(api.writes.single.body['attachItems'], [
        {'attachValueId': 8, 'quantity': 2},
      ]);
      await tester.tap(find.text('Cancel fixture payment'));
      await tester.pumpAndSettle();
      expect(find.text('2', skipOffstage: false), findsWidgets);
      expect(find.text('AED 21.02'), findsOneWidget);
      expect(find.text('Payment successful'), findsNothing);
      expect(tester.takeException(), isNull);
      await _save(tester, 'redesign-menu-en');
    },
  );

  testWidgets('a changed extra price requires another review before payment', (
    tester,
  ) async {
    await pump(tester, OrderAddonsPage(order: _order()));
    await add(tester);
    api.read = (_, _) async => _raw({
      'availableAttaches': [
        {..._options.first, 'unitPriceWithoutTax': 12},
        _options.last,
      ],
    });
    await pay(tester);
    expect(api.writes, isEmpty);
    expect(find.text('summary.priceUpdated'.tr), findsOneWidget);
    await review(tester);
    expect(find.text('Oven cleaning × 1'), findsOneWidget);
    expect(find.text('AED 12.60'), findsWidgets);
  });

  testWidgets('an unverified extra charge cannot open Stripe', (tester) async {
    await pump(tester, OrderAddonsPage(order: _order()));
    await add(tester);
    api.write = (_, _) async => {
      'addonPaymentId': 72,
      'clientSecret': 'pi_extras_secret_fixture',
      'amount': '12.60',
    };
    await pay(tester);
    expect(api.writes, hasLength(1));
    expect(find.text('summary.quoteFailed'.tr), findsOneWidget);
    expect(find.text('Cancel fixture payment'), findsNothing);
  });

  testWidgets(
    'search and categories keep the basket, review changes quantities and empty review cannot pay',
    (tester) async {
      api.read = (_, _) async => _raw({
        'availableAttaches': [
          ..._options,
          {
            'attachTypeId': 4,
            'attachTypeName': 'Finishing touches',
            'attachValueId': 10,
            'attachValueName': 'Small extra',
            'unitPriceWithoutTax': .1,
          },
        ],
      });
      await pump(tester, OrderAddonsPage(order: _order()));
      expect(
        tester
            .widget<ElevatedButton>(
              find.byKey(const ValueKey('extras-open-review')),
            )
            .onPressed,
        isNull,
      );
      await add(tester);
      await tester.enterText(
        find.byKey(const ValueKey('extras-search')),
        'Fresh',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('extra-plus-8')), findsNothing);
      expect(
        find.text('AED 10.51'),
        findsOneWidget,
        reason: 'The fixed basket keeps a hidden selected option',
      );
      await tester.enterText(
        find.byKey(const ValueKey('extras-search')),
        'no matching extra',
      );
      await tester.pumpAndSettle();
      expect(find.text('extras.noMatches'.tr), findsOneWidget);
      await tester.tap(find.text('extras.resetSearch'.tr));
      await tester.pumpAndSettle();
      final finishing = find.widgetWithText(ChoiceChip, 'Finishing touches');
      await tester.ensureVisible(finishing);
      await tester.pumpAndSettle();
      await tester.tap(finishing);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('extra-plus-8')), findsNothing);
      expect(find.byKey(const ValueKey('extra-plus-10')), findsOneWidget);
      await add(tester, '10');
      await add(tester, '10');
      await add(tester, '10');
      expect(find.text('AED 10.83'), findsOneWidget);
      await review(tester);
      expect(find.text('Small extra × 3'), findsOneWidget);
      expect(find.text('AED 0.32'), findsOneWidget);
      expect(api.writes, isEmpty);
      await tester.tap(find.byKey(const ValueKey('review-remove-8')));
      await tester.pumpAndSettle();
      expect(find.text('Oven cleaning × 1'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('review-extra-minus-10')));
      await tester.pumpAndSettle();
      expect(find.text('Small extra × 2'), findsOneWidget);
      expect(find.text('extras.minAmount'.tr), findsOneWidget);
      expect(
        tester.widget<ElevatedButton>(find.byKey(const ValueKey('extras-confirm-pay'))).onPressed,
        isNull,
      );
      await tester.tap(find.byKey(const ValueKey('review-remove-10')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ElevatedButton>(
              find.byKey(const ValueKey('extras-confirm-pay')),
            )
            .onPressed,
        isNull,
      );
      expect(find.text('extras.selectOne'.tr), findsOneWidget);
      expect(api.writes, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'an account change hides the open review sheet and invalidates its confirmation',
    (tester) async {
      await pump(tester, OrderAddonsPage(order: _order()));
      await add(tester);
      await review(tester);
      expect(find.text('Oven cleaning × 1'), findsOneWidget);
      await tester.runAsync(auth.logout);
      await tester.pumpAndSettle();
      expect(find.text('extras.signIn'.tr), findsWidgets);
      expect(find.text('Oven cleaning × 1'), findsNothing);
      expect(find.byKey(const ValueKey('extras-confirm-pay')), findsNothing);
      expect(api.writes, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Chinese menu and review show actual extras and charges with a persistent basket',
    (tester) async {
      api.read = (_, _) async => _raw({
        'spuName': '家居日常清洁',
        'attachModuleTitle': '为家添一份细致',
        'attachModuleDesc': '选好追加项目，确认费用后支付。',
        'attachSelections': [
          {
            'attachValueId': 7,
            'attachValueName': '窗户清洁',
            'quantity': 1,
            'amountWithTax': 21,
          },
        ],
      });
      await pump(tester, OrderAddonsPage(order: _order()), language: 'zh');
      await add(tester);
      final scrolling = find
          .descendant(
            of: find.byKey(const ValueKey('extras-menu-scroll')),
            matching: find.byType(Scrollable),
          )
          .first;
      tester.state<ScrollableState>(scrolling).position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(find.text('为这次服务，再加一点'), findsOneWidget);
      expect(find.text('已选 1 项'), findsOneWidget);
      await _save(tester, 'redesign-menu-zh');
      await review(tester);
      expect(find.text('烤箱清洁 × 1'), findsOneWidget);
      expect(find.text('AED 10.51'), findsWidgets);
      await _save(tester, 'redesign-review-zh');
      expect(api.writes, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'missing embedded options use the order-specific endpoint; explicit empty options stay empty',
    (tester) async {
      api.read = (path, query) async {
        if (path == '/client/order/detail') {
          return _raw()..remove('availableAttaches');
        }
        if (path == '/client/order/addon/attaches') return _options;
        throw StateError(path);
      };
      await pump(tester, OrderAddonsPage(order: _order()));
      expect(api.reads.map((read) => read.path), [
        '/client/order/detail',
        '/client/order/addon/attaches',
      ]);
      expect(find.text('Oven cleaning'), findsOneWidget);
    },
  );

  testWidgets(
    'unavailable extras and package orders never load or submit extra options',
    (tester) async {
      api.read = (_, _) async => _raw({'canAddAttach': false});
      await pump(tester, OrderAddonsPage(order: _order()));
      expect(find.text('extras.ineligible'.tr), findsOneWidget);
      expect(api.reads, hasLength(1));
      expect(api.writes, isEmpty);
      expect(find.byKey(const ValueKey('extra-plus-8')), findsNothing);
    },
  );

  testWidgets(
    'the order is rechecked before payment and closed orders cannot submit old selections',
    (tester) async {
      var detailReads = 0;
      api.read = (_, _) async => ++detailReads == 1
          ? _raw(_startedVisit)
          : _raw({..._startedVisit, 'orderStatus': 4, 'canAddAttach': false});
      await pump(tester, OrderAddonsPage(order: _order(_startedVisit)));
      await add(tester);
      await pay(tester);
      expect(api.writes, isEmpty);
      expect(find.text('extras.ineligible'.tr), findsOneWidget);
      expect(find.text('Simulate verified payment'), findsNothing);
    },
  );

  testWidgets(
    'logout hides a late order response and never restores the previous customer selections',
    (tester) async {
      final pending = Completer<dynamic>();
      api.read = (_, _) => pending.future;
      await pump(tester, const Scaffold(body: Text('Home')));
      unawaited(Get.toNamed(AppRoutes.orderAddons, arguments: _order()));
      await tester.pump();
      await tester.runAsync(auth.logout);
      pending.complete(_raw());
      await tester.pumpAndSettle();
      expect(find.text('extras.signIn'.tr), findsOneWidget);
      expect(find.text('Oven cleaning'), findsNothing);
      expect(api.writes, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  void notifyBooking(String number, {bool package = false}) {
    notifyForegroundOrder(
      PushOrderLink(
        orderNo: number,
        isPackage: package,
        event: package ? 'PACKAGE_PURCHASED' : 'BOOKING_CONFIRMED',
        notificationId: 'notice-$number',
      ),
      () => true,
    );
  }

  const cancellation = PushOrderLink(
    orderNo: 'HX42',
    isPackage: true,
    event: 'CANCELLED',
    notificationId: 'cancel-visit',
    fulfillmentNo: 'HX42-SPU8-N2',
  );

  const reviewRequest = PushOrderLink(
    orderNo: 'HX42',
    isPackage: false,
    event: 'REVIEW_REQUESTED',
    notificationId: 'review-HX42',
  );
  const completed = {'orderStatus': 2, 'paymentStatus': 1, 'reviewed': false};

  testWidgets('review push opens the owned booking review and submits once', (
    tester,
  ) async {
    // Match the customer API, which may supply only localized status names.
    api.read = (_, _) async =>
        _raw({
            'statusNameI18n': {'en': 'Completed', 'zh': '已完成'},
            'reviewed': false,
          })
          ..remove('orderStatus')
          ..remove('paymentStatus');
    api.write = (_, _) async => 1;
    await pump(tester, const Scaffold(body: Text('Home')), language: 'zh');
    notifyForegroundOrder(reviewRequest, () => true);
    await tester.pumpAndSettle();
    expect(find.text('push.reviewRequested'.tr), findsOneWidget);
    expect(find.text('push.orderUpdated'.tr), findsNothing);
    expect(api.reads, isEmpty);

    await tester.tap(find.widgetWithText(SnackBarAction, 'orders.review'.tr));
    await tester.pumpAndSettle();
    expect(api.reads.single.path, '/client/order/detail');
    expect(api.reads.single.query, {'orderNo': 'HX42'});
    expect(find.byType(BookingDetailPage, skipOffstage: false), findsNothing);
    expect(find.byType(OrderReviewDialog), findsOneWidget);
    expect(find.text('HX42'), findsOneWidget);
    expect(api.writes, isEmpty);

    await tester.tap(find.byKey(const ValueKey('review-rating-5')));
    await tester.enterText(find.byType(TextField), 'Very helpful');
    await tester.pump();
    await tester.tap(find.widgetWithText(TextButton, 'orders.review'.tr));
    await tester.pumpAndSettle();
    expect(api.writes.single.path, '/client/order/review');
    expect(api.writes.single.body, {
      'orderNo': 'HX42',
      'rating': 5,
      'content': 'Very helpful',
    });
    expect(find.byType(OrderReviewDialog), findsNothing);
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('review push on the same package detail does not stack pages', (
    tester,
  ) async {
    const package = {
      ...completed,
      'orderType': 2,
      'packageId': 9,
      'remainingTimes': 0,
    };
    api.read = (_, _) async => _raw(package);
    await pump(tester, const Scaffold(body: Text('Home')));
    unawaited(Get.toNamed(AppRoutes.bookingDetail, arguments: _order(package)));
    await tester.pumpAndSettle();
    notifyForegroundOrder(
      const PushOrderLink(
        orderNo: 'HX42',
        isPackage: true,
        event: 'REVIEW_REQUESTED',
        notificationId: 'review-package',
      ),
      () => true,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SnackBarAction, 'orders.review'.tr));
    await tester.pumpAndSettle();
    expect(find.byType(OrderReviewDialog), findsOneWidget);
    expect(find.byType(BookingDetailPage, skipOffstage: false), findsOneWidget);
    expect(api.writes, isEmpty);
  });

  for (final (reason, override) in [
    ('already reviewed', {'reviewed': true}),
    ('cancelled', {'orderStatus': 3}),
    ('refunded', {'orderStatus': 5, 'paymentStatus': 5}),
    ('refund pending', {'paymentStatus': 4}),
    ('unknown review status', {'reviewed': null}),
    ('not completed', {'orderStatus': 1}),
    ('wrong order', {'orderNo': 'HX43'}),
    ('wrong kind', {'orderType': 2, 'packageId': 9}),
  ]) {
    testWidgets('review push skips a stale response: $reason', (tester) async {
      api.read = (_, _) async => _raw({...completed, ...override});
      await pump(tester, const Scaffold(body: Text('Home')));
      unawaited(openPushOrder(reviewRequest));
      await tester.pumpAndSettle();
      expect(api.reads.first.query, {'orderNo': 'HX42'});
      expect(find.byType(OrderReviewDialog), findsNothing);
      expect(api.writes, isEmpty);
    });
  }

  testWidgets('review push discards a lookup after switching accounts', (
    tester,
  ) async {
    final response = Completer<Map<String, dynamic>>();
    api.read = (_, _) => response.future;
    await pump(tester, const Scaffold(body: Text('Home')));
    unawaited(openPushOrder(reviewRequest));
    await tester.pump();
    expect(api.reads, hasLength(1));
    await tester.runAsync(
      () => auth.adopt(
        const Session(token: 'bob', account: 'bob@example.com', userId: '2'),
      ),
    );
    response.complete(_raw(completed));
    await tester.pumpAndSettle();
    expect(find.byType(OrderReviewDialog), findsNothing);
    expect(find.text('Home'), findsOneWidget);
    expect(api.writes, isEmpty);
  });

  testWidgets('system back returns a paid add-on result to the original page', (
    tester,
  ) async {
    await pump(tester, const Scaffold(body: Text('Source')), language: 'zh');
    final result = Get.toNamed(AppRoutes.orderAddons, arguments: _order());
    await tester.pumpAndSettle();
    await add(tester);
    await pay(tester);
    await tester.tap(find.text('Simulate verified payment'));
    await tester.pumpAndSettle();
    expect(find.text('支付成功'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(await result, isTrue);
    expect(find.text('Source'), findsOneWidget);
    expect(api.writes, hasLength(1));
  });

  testWidgets(
    'a verified extra payment returns changed=true and reloads the parent through its CTA',
    (tester) async {
      var changed = 0;
      await pump(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: OrderExtrasCta(
                order: _order(),
                onChanged: () => changed++,
              ),
            ),
          ),
        ),
      );
      await _save(tester, 'redesign-cta');
      await tester.tap(find.text('extras.title'.tr));
      await tester.pumpAndSettle();
      await add(tester);
      await pay(tester);
      await tester.tap(find.text('Simulate verified payment'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.byType(OrderAddonsPage), findsOneWidget);
      expect(find.text('Payment successful'), findsOneWidget);
      expect(find.text('extras.paymentReceived'.tr), findsOneWidget);
      expect(find.text('AED 10.51'), findsOneWidget);
      expect(find.text('AED 105.00'), findsNothing);
      expect(find.text('Oven cleaning × 1'), findsOneWidget);
      expect(find.text('HX42'), findsOneWidget);
      expect(find.byType(OrderExtrasBasket), findsNothing);
      await _save(tester, 'payment-success-extras');
      expect(changed, 0);
      notifyBooking('HX42');
      await tester.pumpAndSettle();
      expect(find.byType(SnackBarAction), findsNothing);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.byType(OrderAddonsPage), findsNothing);
      expect(changed, 1);
      expect(api.writes, hasLength(1));
    },
  );

  testWidgets('opening the order silences its banner and taps stay in place', (
    tester,
  ) async {
    await pump(tester, const Scaffold(body: Text('Home')));
    notifyBooking('HX42');
    await tester.pumpAndSettle();
    expect(find.byType(SnackBarAction), findsOneWidget);
    unawaited(Get.toNamed(AppRoutes.bookingDetail, arguments: _order()));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBarAction), findsNothing);

    notifyBooking('HX42');
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    unawaited(
      openPushOrder(
        const PushOrderLink(
          orderNo: 'HX42',
          isPackage: false,
          event: 'CANCELLED',
          notificationId: 'cancel-booking',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BookingDetailPage, skipOffstage: false), findsOneWidget);
    Get.back();
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    notifyBooking('HX42');
    await tester.pumpAndSettle();
    expect(find.byType(SnackBarAction), findsOneWidget);
  });

  testWidgets('a different booking can still open over an order detail', (
    tester,
  ) async {
    await pump(tester, const Scaffold(body: Text('Home')));
    unawaited(Get.toNamed(AppRoutes.bookingDetail, arguments: _order()));
    await tester.pumpAndSettle();
    notifyBooking('HX42', package: true);
    await tester.pumpAndSettle();
    expect(find.byType(SnackBarAction), findsOneWidget);
    api.read = (_, _) async => _raw({'orderNo': 'HX43', 'orderId': 43});
    notifyBooking('HX43');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SnackBarAction));
    await tester.pumpAndSettle();
    expect((Get.arguments as OrderDetailTarget).order.id, 'HX43');
    notifyBooking('HX42');
    await tester.pumpAndSettle();
    expect(find.byType(SnackBarAction), findsOneWidget);
  });

  testWidgets('an in-flight notification lookup cannot stack the same detail', (
    tester,
  ) async {
    final response = Completer<Map<String, dynamic>>();
    api.read = (_, _) => response.future;
    await pump(tester, const Scaffold(body: Text('Home')));
    unawaited(openPushOrder(cancellation));
    await tester.pump();
    expect(api.reads, hasLength(1));
    final data = _raw({'orderType': 2, 'packageId': 9});
    unawaited(
      Get.toNamed(
        AppRoutes.bookingDetail,
        arguments: OrderDetailTarget(
          order: RemoteOrder.listFrom([data]).single,
          details: data,
        ),
      ),
    );
    await tester.pumpAndSettle();
    response.complete(data);
    await tester.pumpAndSettle();
    expect(find.byType(BookingDetailPage, skipOffstage: false), findsOneWidget);
    Get.back();
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
  });

  for (final language in ['en', 'zh', 'ar']) {
    testWidgets('booking update can be closed in $language', (tester) async {
      await pump(
        tester,
        const Scaffold(body: Text('Home')),
        language: language,
        width: 320,
        scale: 1.4,
      );
      notifyBooking('HX42', package: true);
      await tester.pumpAndSettle();

      final banner = find.byType(SnackBar);
      final tooltip = MaterialLocalizations.of(tester.element(banner))
          .closeButtonTooltip;
      final close = find.descendant(
        of: banner,
        matching: find.byTooltip(tooltip),
      );
      expect(find.text('push.orderUpdated'.tr), findsOneWidget);
      expect(
        find
            .widgetWithText(SnackBarAction, 'home.viewBooking'.tr)
            .hitTestable(),
        findsOneWidget,
      );
      expect(close.hitTestable(), findsOneWidget);

      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(banner, findsNothing);
      expect(find.text('Home'), findsOneWidget);
      expect(api.reads, isEmpty);
      expect(api.writes, isEmpty);

      notifyBooking('HX43', package: true);
      await tester.pumpAndSettle();
      expect(banner, findsOneWidget);
    });
  }

  testWidgets(
    'a receipt replaces its earlier payment banner and keeps one detail action',
    (tester) async {
      await pump(tester, const Scaffold(body: Text('Home')));
      notifyBooking('HX42');
      await tester.pumpAndSettle();
      expect(find.byType(SnackBarAction), findsOneWidget);
      unawaited(
        Get.toNamed(
          AppRoutes.confirmed,
          arguments: PaymentConfirmation(
            orderIds: const ['42'],
            accountIdentity: auth.sessionIdentity,
            amountPaid: 105,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      notifyBooking('HX42');
      await tester.pumpAndSettle();
      expect(api.reads, hasLength(2));
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('View booking'), findsOneWidget);
      expect(find.text('View My Bookings'), findsNothing);
      expect(find.byType(OrderExtrasCta), findsOneWidget);
      expect(find.text('Payment successful'), findsOneWidget);
      expect(find.text('AED 105.00'), findsOneWidget);
      await _save(tester, 'payment-success-booking');
      await tester.ensureVisible(find.text('pay.backToHome'.tr));
      await tester.pumpAndSettle();
      await _save(tester, 'payment-one-booking');
      await tester.tap(find.text('pay.backToHome'.tr));
      await tester.pumpAndSettle();
      notifyBooking('HX42');
      await tester.pumpAndSettle();
      expect(find.byType(SnackBarAction), findsOneWidget);
    },
  );

  testWidgets(
    'an update during receipt loading is removed once the order is verified',
    (tester) async {
      final details = Completer<Map<String, dynamic>>();
      api.read = (_, _) => details.future;
      await pump(tester, const Scaffold(body: Text('Home')));
      unawaited(Get.toNamed(AppRoutes.confirmed, arguments: '42'));
      await tester.pump();
      notifyBooking('HX42');
      await tester.pump(const Duration(milliseconds: 50));
      details.complete(_raw());
      await tester.pumpAndSettle();
      expect(find.text('View booking'), findsOneWidget);
      expect(find.text('View My Bookings'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'receipt without order identifiers offers only the list fallback',
    (tester) async {
      await pump(tester, const Scaffold(body: Text('Home')));
      unawaited(
        Get.toNamed(
          AppRoutes.confirmed,
          arguments: PaymentConfirmation(
            orderIds: const [],
            accountIdentity: auth.sessionIdentity,
            amountPaid: 105,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('View My Bookings'), findsOneWidget);
      expect(find.text('View booking'), findsNothing);
      expect(api.reads, isEmpty);
    },
  );

  testWidgets(
    'verified payment shows first while package data syncs and hides on logout',
    (tester) async {
      api.read = (_, _) async => _raw({
        'packageOrder': true,
        'packageId': 7,
        'orderStatus': 0,
        'paymentStatus': 0,
      });
      await pump(
        tester,
        const Scaffold(body: Text('Home')),
        language: 'ar',
        width: 320,
        scale: 1.25,
      );
      unawaited(
        Get.toNamed(
          AppRoutes.confirmed,
          arguments: PaymentConfirmation(
            orderIds: const ['42'],
            accountIdentity: auth.sessionIdentity,
            amountPaid: 105,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('تم الدفع بنجاح'), findsOneWidget);
      expect(find.text('AED 105.00'), findsOneWidget);
      expect(find.text('pay.bookingSyncing'.tr), findsOneWidget);
      expect(find.text('flow.viewBooking'.tr), findsNothing);
      api.read = (_, _) async => _raw({'packageOrder': true, 'packageId': 7});
      notifyBooking('HX42', package: true);
      await tester.pumpAndSettle();
      expect(find.text('pay.bookingSyncing'.tr), findsNothing);
      expect(find.text('flow.viewBooking'.tr), findsOneWidget);
      expect(find.byType(OrderExtrasCta), findsNothing);
      await tester.runAsync(auth.logout);
      await tester.pumpAndSettle();
      expect(find.text('تم الدفع بنجاح'), findsNothing);
      expect(find.text('HX42'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'package receipt suppresses only matching updates and preserves other orders',
    (tester) async {
      api.read = (_, _) async => _raw({'packageOrder': true, 'packageId': 7});
      await pump(tester, const Scaffold(body: Text('Home')));
      unawaited(Get.toNamed(AppRoutes.confirmed, arguments: '42'));
      await tester.pumpAndSettle();
      notifyBooking('HX42', package: true);
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('View booking'), findsOneWidget);
      expect(find.text('View My Bookings'), findsNothing);
      notifyBooking('HX43', package: true);
      await tester.pumpAndSettle();
      expect(find.byType(SnackBarAction), findsOneWidget);
      expect(api.writes, isEmpty);
    },
  );

  testWidgets(
    'confirmation and detail place the prominent CTA on eligible orders',
    (tester) async {
      await pump(tester, const Scaffold(body: Text('Home')));
      unawaited(Get.toNamed(AppRoutes.confirmed, arguments: '42'));
      await tester.pumpAndSettle();
      expect(find.byType(OrderExtrasCta), findsOneWidget);
      expect(api.reads.last.query, {'orderId': '42'});
      Get.back();
      await tester.pumpAndSettle();
      unawaited(Get.toNamed(AppRoutes.bookingDetail, arguments: _order()));
      await tester.pumpAndSettle();
      expect(find.byType(OrderExtrasCta), findsOneWidget);
      expect(find.textContaining('Added after payment'), findsOneWidget);
      await _save(tester, 'redesign-detail');
    },
  );

  testWidgets(
    'order list places extras above secondary actions without stretching the card',
    (tester) async {
      final controller = Get.put(OrdersController(eagerLoad: false));
      await pump(tester, const Scaffold(body: OrdersPage()));
      controller.remote.assignAll([
        _order({..._startedVisit, 'canAddAttach': null}),
      ]);
      controller.activeTotal.value = 1;
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(OrderExtrasCta));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(OrderExtrasCta)).height, lessThan(190));
      expect(tester.takeException(), isNull);
      await _save(tester, 'redesign-orders');
    },
  );

  testWidgets('order detail shows voucher and deal snapshots', (tester) async {
    api.read = (_, _) async => _raw({
      'orderAmount': '94.50',
      'campaign': {
        'nameI18n': {'en': 'Weekend Deal'},
        'catalogAmountWithoutTax': '110',
        'discountAmountWithoutTax': '10',
      },
      'coupon': {
        'couponCode': 'SAVE',
        'amountBeforeDiscount': '105',
        'discountAmount': '10.50',
        'payableWithoutTax': '90',
        'payableTax': '4.50',
        'payableWithTax': '94.50',
        'lines': [
          {
            'nameEn': 'Service fee',
            'originalWithTax': '105',
            'discountedWithTax': '94.50',
            'discountAmount': '10.50',
          },
          {'nameEn': 'Unavailable price'},
        ],
      },
    });
    await pump(
      tester,
      const Scaffold(body: Text('Home')),
      width: 320,
      scale: 1.4,
    );
    unawaited(Get.toNamed(AppRoutes.bookingDetail, arguments: _order()));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('receipt.voucherBreakdown'.tr),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('Weekend Deal'), findsOneWidget);
    expect(find.text('Service fee'), findsOneWidget);
    expect(find.text('Unavailable price'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('summary.totalInclTax'.tr),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('Voucher · SAVE'), findsOneWidget);
    expect(find.text('AED 4.50'), findsOneWidget);
    expect(find.text('AED 94.50'), findsAtLeastNWidgets(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'order detail localizes a saved voucher without changing totals',
    (tester) async {
      api.read = (_, _) async => _raw({
        'orderAmount': '5.25',
        'paymentSummary': {
          'rows': [
            {'name': 'Painting', 'amount': '5.25'},
          ],
          'vat': '0.25',
          'total': '5.25',
          'savedAmount': '10.00',
          'voucherCode': 'TEST00',
          'voucherOffer': '二折优惠 · 最高优惠 10 迪拉姆',
        },
        'coupon': {
          'couponCode': 'TEST00',
          'offerI18n': {'en': '80% off, up to AED 10', 'zh': '二折优惠'},
        },
      });
      await pump(tester, const Scaffold(body: Text('Home')));
      unawaited(Get.toNamed(AppRoutes.bookingDetail, arguments: _order()));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Painting'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.text('Voucher · TEST00 · 80% off, up to AED 10'),
        findsOneWidget,
      );
      expect(find.textContaining('二折优惠'), findsNothing);
      expect(find.text('AED 0.25'), findsOneWidget);
      expect(find.text('AED 5.25'), findsAtLeastNWidgets(1));
      expect(tester.takeException(), isNull);
    },
  );

  test('voucher translations belong to the same nonempty code only', () {
    OrderPaymentSummary summary(
      String? code,
      String offer, {
      String? couponCode,
      String en = '80% off',
    }) {
      return OrderReceipt.fromMap(
        _raw({
          'paymentSummary': {
            'rows': [
              {'name': 'Painting', 'amount': 5.25},
            ],
            'voucherCode': code,
            'savedAmount': 10,
            'voucherOffer': offer,
          },
          'coupon': {
            'couponCode': couponCode,
            'offerI18n': {'en': en, 'zh-CN': '二折优惠', 'ar': 'خصم 80%'},
          },
        }),
        _order(),
      ).paymentSummary!;
    }

    Get.locale = const Locale('en');
    final matched = summary('TEST00', 'Saved offer', couponCode: ' TEST00 ');
    expect(matched.voucherOffer, '80% off');
    expect(matched.voucherCode, 'TEST00');
    expect(matched.savedAmount, 10);
    expect(
      summary(
        'TEST00',
        'Saved offer',
        couponCode: 'TEST00',
        en: '二折优惠',
      ).voucherOffer,
      'Saved offer',
    );
    expect(
      summary('TEST00', '二折优惠', couponCode: 'TEST00', en: '').voucherOffer,
      isNull,
    );
    expect(
      summary('TEST00', 'Saved offer', couponCode: 'OLD').voucherOffer,
      'Saved offer',
    );
    expect(summary('TEST00', '二折优惠', couponCode: 'OLD').voucherOffer, isNull);
    expect(summary(null, '二折优惠').voucherOffer, isNull);
    Get.locale = const Locale('ar');
    expect(
      summary('TEST00', '二折优惠', couponCode: 'TEST00').voucherOffer,
      'خصم 80%',
    );
    Get.locale = const Locale('zh');
    expect(
      summary('TEST00', '80% off', couponCode: 'TEST00').voucherOffer,
      '二折优惠',
    );
  });

  testWidgets('order detail uses the tax-inclusive payment summary', (
    tester,
  ) async {
    api.read = (_, _) async => _raw({
      'orderAmount': '94.50',
      'paymentSummary': {
        'rows': [
          {'name': 'Home cleaning', 'detail': '3 hours', 'amount': '84.00'},
          {'name': 'Home Size', 'detail': '1 BHK', 'amount': '10.50'},
        ],
        'vat': '4.50',
        'total': '94.50',
        'savedAmount': '10.50',
        'voucherCode': 'SAVE',
        'voucherOffer': '80% off, up to AED 10',
      },
      'coupon': {
        'couponCode': 'OLD',
        'amountBeforeDiscount': '105',
        'discountAmount': '10.50',
        'lines': [
          {
            'nameEn': 'Service fee',
            'originalWithTax': '105',
            'discountedWithTax': '94.50',
            'discountAmount': '10.50',
          },
        ],
      },
    });
    await pump(tester, const Scaffold(body: Text('Home')));
    unawaited(Get.toNamed(AppRoutes.bookingDetail, arguments: _order()));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Home cleaning · 3 hours'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Home Size · 1 BHK'), findsOneWidget);
    expect(find.text('receipt.voucherBreakdown'.tr), findsNothing);
    expect(find.text('Service fee'), findsNothing);
    expect(find.textContaining('Voucher · SAVE'), findsOneWidget);
    expect(find.textContaining('OLD'), findsNothing);
    expect(find.text('AED 84'), findsOneWidget);
    expect(find.text('AED 10.50'), findsAtLeastNWidgets(1));
    expect(find.text('AED 4.50'), findsOneWidget);
    expect(find.text('AED 94.50'), findsAtLeastNWidgets(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'an explicitly empty order catalog never falls back to product or extra option APIs',
    (tester) async {
      api.read = (_, _) async => _raw({'availableAttaches': []});
      await pump(tester, OrderAddonsPage(order: _order()));
      expect(find.text('extras.empty'.tr), findsOneWidget);
      expect(api.reads.map((read) => read.path), ['/client/order/detail']);
      expect(api.writes, isEmpty);
    },
  );

  testWidgets(
    'legacy package orders stay excluded even when manually opening the extras page',
    (tester) async {
      api.read = (_, _) async =>
          _raw({'packageOrder': true, 'canAddAttach': null});
      await pump(tester, OrderAddonsPage(order: _order()));
      expect(find.text('extras.packageBlocked'.tr), findsOneWidget);
      expect(api.reads, hasLength(1));
      expect(api.writes, isEmpty);
    },
  );

  testWidgets(
    'pending payment shows a page retry without enabling catalog or payment until the server allows extras',
    (tester) async {
      api.read = (_, _) async =>
          _raw({'orderStatus': 0, 'paymentStatus': 0, 'canAddAttach': false});
      await pump(tester, OrderAddonsPage(order: _order()));
      expect(find.text('extras.syncing'.tr), findsOneWidget);
      expect(find.byType(OrderExtrasMenu), findsNothing);
      expect(find.byKey(const ValueKey('extras-open-review')), findsNothing);
      expect(api.reads, hasLength(1));
      expect(api.writes, isEmpty);
      api.read = (_, _) async => _raw();
      await tester.tap(find.text('common.retry'.tr));
      await tester.pumpAndSettle();
      expect(find.byType(OrderExtrasMenu), findsOneWidget);
      expect(find.text('extras.syncing'.tr), findsNothing);
      expect(api.reads, hasLength(2));
      expect(api.writes, isEmpty);
    },
  );

  testWidgets(
    'confirmation offers sync retry for pending payment even when the server denies extras for now',
    (tester) async {
      api.read = (_, _) async =>
          _raw({'orderStatus': 0, 'paymentStatus': 0, 'canAddAttach': false});
      await pump(tester, const Scaffold(body: Text('Home')));
      unawaited(Get.toNamed(AppRoutes.confirmed, arguments: '42'));
      await tester.pumpAndSettle();
      expect(find.byType(OrderExtrasCta), findsNothing);
      expect(find.text('pay.bookingSyncing'.tr), findsOneWidget);
      expect(find.text('Payment successful'), findsNothing);
      expect(find.byIcon(Icons.check_rounded), findsNothing);
      expect(find.text('View My Bookings'), findsOneWidget);
      expect(find.text('View booking'), findsNothing);
      api.read = (_, _) async => _raw();
      await tester.ensureVisible(find.text('common.retry'.tr));
      await tester.pumpAndSettle();
      await tester.tap(find.text('common.retry'.tr));
      await tester.pumpAndSettle();
      expect(find.byType(OrderExtrasCta), findsOneWidget);
      expect(find.text('View My Bookings'), findsNothing);
      expect(find.text('View booking'), findsOneWidget);
      expect(api.reads, hasLength(2));
      expect(api.writes, isEmpty);
    },
  );

  testWidgets('a free booking never reports a payment received', (
    tester,
  ) async {
    api.read = (_, _) async => _raw({'orderAmount': 0});
    await pump(tester, const Scaffold(body: Text('Home')));
    unawaited(
      Get.toNamed(
        AppRoutes.confirmed,
        arguments: PaymentConfirmation(
          orderIds: const ['42'],
          accountIdentity: auth.sessionIdentity,
          amountPaid: 0,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('pay.noPaymentRequired'.tr), findsOneWidget);
    expect(find.text('orders.arrangingService'.tr), findsOneWidget);
    expect(find.text('pay.success'.tr), findsNothing);
    expect(find.text('receipt.statusPaid'.tr), findsNothing);
    expect(find.text('pay.receiptAmount'.tr), findsNothing);
    expect(find.text('View booking'), findsOneWidget);
  });

  testWidgets(
    'mixed receipt distinguishes free, paid and unknown order amounts',
    (tester) async {
      api.read = (_, query) async {
        final id = query!['orderId'];
        return _raw({
          'orderId': id,
          'orderNo': 'HX$id',
          'orderAmount': switch (id) {
            '42' => '0.00',
            '43' => 105,
            _ => null,
          },
          'salePrice': 555,
        });
      };
      await pump(tester, const Scaffold(body: Text('Home')));
      unawaited(
        Get.toNamed(
          AppRoutes.confirmed,
          arguments: PaymentConfirmation(
            orderIds: const ['42', '43', '44'],
            accountIdentity: auth.sessionIdentity,
            amountPaid: 125,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('pay.success'.tr), findsOneWidget);
      expect(find.text('AED 125.00'), findsOneWidget);
      expect(find.text('AED 105.00'), findsOneWidget);
      expect(find.text('AED 555.00'), findsNothing);
      expect(find.text('AED 0.00'), findsNothing);
      expect(find.text('pay.noPaymentRequired'.tr), findsOneWidget);
      expect(find.text('receipt.statusPaid'.tr), findsOneWidget);
      expect(find.text('orders.arrangingService'.tr), findsNWidgets(2));
      expect(find.text('View booking'), findsNWidgets(3));
    },
  );

  testWidgets(
    'cart confirmation lists each exact order and rejects an unrelated receipt',
    (tester) async {
      api.read = (_, query) async => query?['orderId'] == '42'
          ? _raw({'spuName': 'First booking'})
          : _raw({'spuName': 'Unrelated order'});
      await pump(tester, const Scaffold(body: Text('Home')));
      unawaited(
        Get.toNamed(
          AppRoutes.confirmed,
          arguments: PaymentConfirmation(
            orderIds: ['42', '43'],
            accountIdentity: Get.find<AuthController>().sessionIdentity,
            amountPaid: 225,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('AED 225.00'), findsOneWidget);
      expect(find.text('Payment successful'), findsOneWidget);
      expect(find.text('HX42'), findsOneWidget);
      expect(find.text('Unrelated order'), findsNothing);
      expect(find.text('View booking'), findsOneWidget);
      expect(find.byType(OrderExtrasCta), findsNothing);
      api.read = (_, query) async =>
          _raw({'orderId': 43, 'orderNo': 'HX43', 'spuName': 'Second booking'});
      await tester.ensureVisible(find.text('common.retry'.tr));
      await tester.pumpAndSettle();
      await tester.tap(find.text('common.retry'.tr));
      await tester.pumpAndSettle();
      expect(find.text('HX43'), findsOneWidget);
      expect(find.text('View booking'), findsNWidgets(2));
      expect(find.text('View My Bookings'), findsNothing);
      await tester.ensureVisible(find.text('View booking').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('View booking').last);
      await tester.pumpAndSettle();
      expect((Get.arguments as RemoteOrder).id, 'HX43');
      expect(api.reads.last.query, {'orderNo': 'HX43'});
      expect(api.writes, isEmpty);
    },
  );

  Future<void> openCancellation(
    WidgetTester tester, {
    double width = 390,
    double scale = 1,
  }) async {
    api.read = (path, _) async => switch (path) {
      '/client/order/refund-check' => {'canRefund': true},
      '/client/order/refund-amount' => {'handlingFee': 5, 'refundAmount': 100},
      '/client/order/refund-reasons' => [
        {'code': 'PLANS_CHANGED', 'name': 'Change of plans'},
        {
          'code': 'CHANGE_DATE_OR_TIME',
          'name': 'Booked the wrong date or time',
        },
        {'code': 'SERVICE_PROVIDER_CONCERN', 'name': 'Made other arrangements'},
        {'code': 'PRICE_CONCERN', 'name': 'Price is higher than expected'},
        {
          'code': 'SERVICE_TIME_NO_LONGER_WORKS',
          'name': 'Selected time no longer works',
        },
        {'code': 'OTHER', 'name': 'Other', 'remarkRequired': true},
      ],
      '/client/order/detail' => _raw({'supplierServiceStatus': 0}),
      _ => throw StateError('Unexpected read $path'),
    };
    api.write = (path, _) async {
      expect(path, '/client/order/refund');
      return true;
    };
    await pump(tester, const Scaffold(), width: width, scale: scale);
    unawaited(Get.toNamed(AppRoutes.bookingDetail, arguments: _order()));
    await tester.pumpAndSettle();
    final manage = find.text('orders.manage'.tr);
    await tester.scrollUntilVisible(
      manage,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(manage);
    // The order action shows a busy spinner until the dialog closes.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('orders.cancelBooking'.tr));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> tapInCancellation(WidgetTester tester, Finder control) async {
    await tester.ensureVisible(control);
    await tester.pump();
    await tester.tap(control);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  final reasonInput = find.byKey(const ValueKey('refund-reason-input'));
  final missingReason = find.text('Enter a reason to continue.');
  final submitCancellation = find.widgetWithText(
    FilledButton,
    'Cancel Booking',
  );

  testWidgets(
    'cancellation requires both a nonblank Other reason and policy consent',
    (tester) async {
      await openCancellation(tester);
      bool canSubmit() =>
          tester.widget<FilledButton>(submitCancellation).onPressed != null;

      expect(reasonInput, findsNothing);
      await tapInCancellation(tester, find.text('Other'));
      expect(find.text('Required'), findsOneWidget);
      expect(find.text('Reason for cancellation *'), findsOneWidget);
      expect(missingReason, findsOneWidget);
      expect(reasonInput, findsOneWidget);

      await tester.enterText(reasonInput, 'Out of town');
      await tester.pump();
      expect(missingReason, findsNothing);
      expect(canSubmit(), isFalse);
      await tapInCancellation(tester, find.byType(Checkbox));
      expect(canSubmit(), isTrue);
      for (final blank in ['', '   ']) {
        await tester.enterText(reasonInput, blank);
        await tester.pump();
        expect(missingReason, findsOneWidget);
        expect(canSubmit(), isFalse);
      }
      expect(api.writes, isEmpty);

      await tester.enterText(reasonInput, '  Out of town  ');
      await tester.pump();
      expect(missingReason, findsNothing);
      expect(canSubmit(), isTrue);
      await tapInCancellation(tester, submitCancellation);
      await tester.pumpAndSettle();
      expect(api.writes.single.body, {
        'orderNo': 'HX42',
        'refundReason': 'OTHER',
        'refundReasonRemark': 'Out of town',
      });
    },
  );

  testWidgets('cancellation omits the hidden Other remark after switching', (
    tester,
  ) async {
    await openCancellation(tester);
    await tapInCancellation(tester, find.text('Other'));
    await tester.enterText(reasonInput, 'Private details');
    await tapInCancellation(tester, find.text('Change of plans'));
    expect(reasonInput, findsNothing);
    expect(find.text('Required'), findsNothing);
    expect(missingReason, findsNothing);
    await tapInCancellation(tester, find.byType(Checkbox));
    await tapInCancellation(tester, submitCancellation);
    await tester.pumpAndSettle();
    expect(api.writes.single.body, {
      'orderNo': 'HX42',
      'refundReason': 'PLANS_CHANGED',
    });
  });

  testWidgets(
    'cancellation aligns refund amounts and keeps both actions reachable',
    (tester) async {
      await openCancellation(tester, width: 320, scale: 1.4);
      await tapInCancellation(tester, find.text('Other'));
      expect(reasonInput.hitTestable(), findsOneWidget);
      expect(missingReason.hitTestable(), findsOneWidget);
      final dialog = find.byType(Dialog);
      Finder inDialog(String text) =>
          find.descendant(of: dialog, matching: find.text(text));
      expect(
        tester.getRect(inDialog('AED 5')).right,
        tester.getRect(inDialog('AED 100')).right,
      );
      await tester.enterText(
        find.descendant(of: dialog, matching: find.byType(TextField)),
        'Changed plans',
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.ensureVisible(inDialog('orders.confirmCancel'.tr));
      await tester.pump();
      final keep = inDialog('orders.keepBooking'.tr);
      expect(keep.hitTestable(), findsOneWidget);
      expect(
        tester.getRect(inDialog('orders.confirmCancel'.tr)).bottom,
        lessThanOrEqualTo(544),
      );
      await tester.tap(keep);
      await tester.pumpAndSettle();
      expect(api.writes, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('payment receipt emails the confirmed address', (tester) async {
    api.read = (_, _) async => _raw({'orderStatus': 2});
    api.write = (path, body) async {
      if (path == '/client/order/receipt/preview') {
        return {'email': 'yao@example.com', 'receiptCount': 2};
      }
      if (path == '/client/order/receipt/send') {
        return {'email': body['email'], 'receiptCount': 2};
      }
      throw StateError('Unexpected write $path');
    };
    await pump(tester, const Scaffold(body: Text('Home')));
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    unawaited(Get.toNamed(AppRoutes.bookingDetail, arguments: _order()));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Payment receipt'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Payment receipt'));
    await tester.pumpAndSettle();
    expect(api.writes.single.path, '/client/order/receipt/preview');
    expect(api.writes.single.body['orderNo'], 'HX42');
    expect(find.text('Send payment receipt'), findsOneWidget);
    expect(find.text('yao@example.com'), findsOneWidget);
    tester.view.physicalSize = const Size(320, 640);
    await tester.pumpAndSettle();
    final email = find.byType(TextField);
    await tester.tap(email);
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    final send = find.widgetWithText(FilledButton, 'Send');
    expect(find.text('Open receipt'), findsNothing);
    expect(tester.getRect(send).left, tester.getRect(email).left);
    expect(tester.getRect(send).right, tester.getRect(email).right);
    expect(email.hitTestable(), findsOneWidget);
    expect(send.hitTestable(), findsOneWidget);
    expect(tester.getRect(send).bottom, lessThanOrEqualTo(360));
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(api.writes.last.path, '/client/order/receipt/send');
    expect(api.writes.last.body['email'], 'yao@example.com');
    expect(
      find.text('Payment receipt sent to yao@example.com'),
      findsOneWidget,
    );
  });

  testWidgets('a completed order can preview and send a receipt', (
    tester,
  ) async {
    api.read = (_, _) async => _raw({'orderStatus': 2});
    api.write = (path, body) async {
      if (path == '/client/order/receipt/preview') {
        return {'email': null, 'receiptCount': 1};
      }
      if (path == '/client/order/receipt/send') {
        throw ApiException('Could not send the payment receipt.');
      }
      throw StateError('Unexpected write $path');
    };
    await pump(tester, const Scaffold(body: Text('Home')));
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    unawaited(Get.toNamed(AppRoutes.bookingDetail, arguments: _order()));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Payment receipt'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Payment receipt'));
    await tester.pumpAndSettle();
    expect(api.writes.single.path, '/client/order/receipt/preview');
    expect(find.text('Open receipt'), findsNothing);
    await tester.enterText(find.byType(TextField), 'ada@hourx.test');
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(find.text('Could not send the payment receipt.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(find.text('Email is required'), findsOneWidget);
  });

  for (final total in [2, 3]) {
    testWidgets(
      'package cancellation forfeits visit 2 of $total without changing visit 1',
      (tester) async {
        const upcomingReference = 'HX42-SPU8-N2';
        var cancelled = false;
        final remaining = total - 2;
        api.read = (_, _) async => _raw({
          'orderType': 2,
          'packageId': 9,
          'remainingTimes': remaining,
          'packageItems': [
            {'spuId': 8, 'redeemTimes': total, 'remainingTimes': remaining},
          ],
          'fulfillmentList': [
            {
              'seqNo': 1,
              'fulfillmentNo': 'HX42-SPU8-N1',
              'scheduleStatus': 1,
              'serviceStatus': 2,
            },
            {
              'seqNo': 2,
              'fulfillmentNo': upcomingReference,
              'scheduleStatus': cancelled ? 2 : 1,
              'serviceStatus': 0,
            },
          ],
        });
        api.write = (_, _) async {
          cancelled = true;
          return true;
        };
        await pump(tester, const Scaffold(body: Text('Home')));
        tester.view.physicalSize = const Size(390, 3200);
        unawaited(Get.toNamed(AppRoutes.bookingDetail, arguments: _order()));
        await tester.pumpAndSettle();
        final cancel = find.text('fulfillment.cancelVisit'.tr);
        expect(cancel, findsOneWidget);
        expect(find.text('Schedule Visit 2'), findsNothing);
        expect(find.text('Schedule Visit 3'), findsNothing);

        await tester.tap(cancel);
        await tester.pumpAndSettle();
        await tester.tap(find.text('fulfillment.keepVisit'.tr));
        await tester.pumpAndSettle();
        expect(api.writes, isEmpty);

        await tester.tap(cancel);
        await tester.pumpAndSettle();
        await tester.tap(
          find.text('fulfillment.cancelVisitYes'.trParams({'count': '2'})),
        );
        await tester.pumpAndSettle();
        expect(
          api.writes.single.path,
          '/client/order/package/fulfillment/cancel',
        );
        expect(api.writes.single.body, {'fulfillmentNo': upcomingReference});
        notifyForegroundOrder(cancellation, () => true);
        await tester.pumpAndSettle();
        expect(find.text('fulfillment.visitCancelled'.tr), findsOneWidget);
        expect(find.text('push.orderUpdated'.tr), findsNothing);
        expect(find.byType(SnackBarAction), findsNothing);
        expect(cancel, findsNothing);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey(upcomingReference)),
            matching: find.text('Cancelled'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('HX42-SPU8-N1')),
            matching: find.text('fulfillment.completed'.tr),
          ),
          findsOneWidget,
        );
        expect(find.text('Schedule Visit 2'), findsNothing);
        expect(
          find.text('Schedule Visit 3'),
          total == 3 ? findsOneWidget : findsNothing,
        );
      },
    );
  }

  testWidgets(
    'a completed visit starts collapsed and expands from the header',
    (tester) async {
      api.read = (_, _) async => _raw({
        'orderType': 2,
        'packageId': 9,
        'redeemTimes': 2,
        'fulfillmentList': [
          {
            'seqNo': 1,
            'fulfillmentNo': 'PK202612051054332983-SPU194-N1',
            'spuNameI18n': {'en': 'Massage + Maid Service'},
            'scheduleStatus': 1,
            'serviceStatus': 2,
            'serviceAddress': 'ningwei street, 12, 1205, xiaoshanqu',
            'firstName': 'yao',
            'phone': '15957137583',
            'serviceTimeDisplay': 'Saturday, 5 Dec 2026 · 3:30 PM',
          },
          {
            'seqNo': 2,
            'fulfillmentNo': 'PK202612051054332983-SPU194-N2',
            'spuNameI18n': {'en': 'Massage + Maid Service'},
            'scheduleStatus': 1,
            'serviceStatus': 0,
            'serviceAddress': 'second visit street',
          },
        ],
      });
      await pump(tester, const Scaffold(body: Text('Home')));
      tester.view.physicalSize = const Size(390, 3200);
      unawaited(Get.toNamed(AppRoutes.bookingDetail, arguments: _order()));
      await tester.pumpAndSettle();
      expect(find.text('Visit 1'), findsWidgets);
      expect(find.text('Visit 2'), findsWidgets);
      expect(find.textContaining('ningwei street'), findsNothing);
      expect(find.textContaining('15957137583'), findsNothing);
      expect(find.textContaining('second visit street'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('visit-1-toggle')));
      await tester.pumpAndSettle();
      expect(find.textContaining('ningwei street'), findsOneWidget);
      expect(find.textContaining('15957137583'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('visit-1-toggle')));
      await tester.pumpAndSettle();
      expect(find.textContaining('ningwei street'), findsNothing);
    },
  );

  for (final language in ['en', 'zh', 'ar']) {
    testWidgets(
      'extras CTA and selection fit 320px at 1.3 text scale in $language',
      (tester) async {
        if (language != 'zh') {
          api.read = (_, _) async => _raw({
            'availableAttaches': [
              {
                ..._options.first,
                'attachValueNameI18n': {
                  'en': 'Detailed oven cleaning with careful attention to every removable shelf',
                  'ar': 'تنظيف شامل للفرن مع العناية الدقيقة بجميع الأرفف القابلة للإزالة',
                },
              },
              _options.last,
            ],
          });
        }
        await pump(
          tester,
          Scaffold(
            body: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: OrderExtrasCta(order: _order()),
              ),
            ),
          ),
          language: language,
          width: 320,
          scale: 1.3,
        );
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('extras.title'.tr));
        await tester.pumpAndSettle();
        await add(tester);
        expect(find.byType(OrderAddonsPage), findsOneWidget);
        expect(tester.takeException(), isNull);
        if (language == 'ar') await _save(tester, 'redesign-menu-ar');
        await review(tester);
        expect(find.byType(OrderExtrasReview), findsOneWidget);
        expect(tester.takeException(), isNull);
        if (language == 'ar') await _save(tester, 'redesign-review-ar');
      },
    );
  }
}

Future<void> _save(WidgetTester tester, String name) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('extras-preview')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final folder = Directory('output/ui-preview');
    await folder.create(recursive: true);
    await File('${folder.path}/$name.png')
        .writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}
