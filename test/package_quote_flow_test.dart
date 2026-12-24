import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/core/widgets/booking_detail_widgets.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/commerce/cart_repository.dart';
import 'package:hourx_app/features/home/home_page.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/orders/order_repository.dart';
import 'package:hourx_app/features/packages/packages_page.dart';
import 'package:hourx_app/features/packages/package_purchase.dart'
    show PackageOptions;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => Get.testMode = true);
  tearDown(Get.reset);

  for (final toCart in [false, true]) {
    testWidgets(
      'free package keeps original selection prices at checkout (cart $toCart)',
      (tester) async {
        final api = _PackageApi(
          pending: Completer<dynamic>()
            ..complete({
              'originalPrice': '111.10',
              'salePrice': '0',
              'savedPrice': '111.10',
              'taxPrice': 0,
              'totalPriceWithTax': '0.00',
            }),
        );
        CheckoutDraft? confirmation;
        final orders = await _pumpPackages(
          tester,
          api,
          language: toCart ? 'ar' : 'en',
          width: 320,
          onConfirm: (draft) => confirmation = draft,
        );
        await _openPackageDetails(tester);
        final footer = find.byType(BookingDetailFooter);
        final oldPrice = find.descendant(
          of: footer,
          matching: find.text('AED 116.66'),
        );
        expect(
          tester.widget<Text>(oldPrice).style?.decoration,
          TextDecoration.lineThrough,
        );
        expect(
          find.descendant(of: footer, matching: find.text('AED 0.00')),
          findsOneWidget,
        );
        await tester.tap(toCart ? _cartPackage : _bookPackage);
        await tester.pumpAndSettle();
        if (!toCart) {
          expect(_reviewText('AED 116.66'), findsOneWidget);
          expect(_reviewText('pay.noPaymentRequired'.tr), findsOneWidget);
          await tester.tap(_reviewText('orders.continue'.tr));
          await tester.pumpAndSettle();
        }
        expect(confirmation?.mode, toCart ? 'cartPackage' : 'bookPackage');
        expect(confirmation?.subtotal, 0);
        expect(confirmation?.tax, 0);
        expect(confirmation?.total, 0);
        expect(confirmation?.originalSubtotal, 111.10);
        expect(confirmation?.originalTotal, 116.66);
        expect(orders.creationCalls, 0);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'review package server quote and cancel performs no order write',
    (tester) async {
      final api = _PackageApi();
      final orders = await _pumpPackages(tester, api);
      await _choosePackage(tester);
      expect(api.priceCalls, 1);
      expect(api.requests.single, {
        'packageId': 5,
        'selections': [
          {'packageItemId': 11, 'spuId': 101, 'skuId': 1001},
        ],
      });
      expect(_reviewText('AED 111.10'), findsWidgets);
      expect(_reviewText('AED 7.77'), findsOneWidget);
      expect(_reviewText('AED 118.87'), findsOneWidget);
      expect(find.textContaining('Rooms: 2 bedrooms'), findsWidgets);
      expect(find.text('flow.policy'.tr), findsOneWidget);
      expect(orders.creationCalls, 0);
      await tester.tap(find.text('account.cancel'.tr));
      await tester.pumpAndSettle();
      expect(orders.creationCalls, 0);
      expect(api.otherWrites, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  for (final language in ['en', 'zh', 'ar']) {
    for (final width in [320.0, 390.0]) {
      testWidgets(
        'package review fits $width px in $language without an order write',
        (tester) async {
          final api = _PackageApi();
          final orders = await _pumpPackages(
            tester,
            api,
            language: language,
            width: width,
          );
          await _choosePackage(tester);
          expect(_reviewText('AED 118.87'), findsOneWidget);
          expect(tester.takeException(), isNull);
          if (language == 'ar') {
            expect(
              Directionality.of(
                tester.element(find.byType(PackagePurchasePage)),
              ),
              TextDirection.rtl,
            );
          }
          await tester.tap(find.text('account.cancel'.tr));
          await tester.pumpAndSettle();
          expect(orders.creationCalls, 0);
          expect(api.otherWrites, isEmpty);
        },
      );
    }
  }

  testWidgets(
    'price change requires another review before any order creation',
    (tester) async {
      final api = _PackageApi(changeOnRevalidation: true);
      final orders = await _pumpPackages(tester, api);
      await _choosePackage(tester);
      await tester.tap(find.text('orders.continue'.tr));
      await _advance(tester);
      await _advance(tester);
      expect(api.priceCalls, 2);
      expect(find.text('summary.priceUpdated'.tr), findsOneWidget);
      expect(_reviewText('AED 126.12'), findsOneWidget);
      expect(orders.creationCalls, 0);
      await tester.tap(find.text('account.cancel'.tr));
      await tester.pumpAndSettle();
      expect(orders.creationCalls, 0);
      expect(api.otherWrites, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('package options leave the promo code for the payment page', (
    tester,
  ) async {
    final api = _PackageApi(
      orderSnapshot: {
        'orderId': 901,
        'orderNo': 'PKG-901',
        'status': 0,
        'amountWithoutTax': 111.10,
        'taxAmount': 7.77,
        'amountWithTax': 118.87,
      },
    );
    CheckoutDraft? confirmation;
    final orders = await _pumpPackages(
      tester,
      api,
      createdOrderId: '901',
      onConfirm: (draft) => confirmation = draft,
    );
    await _openPackageDetails(tester);
    expect(find.text('voucher.add'.tr), findsNothing);

    await tester.tap(_bookPackage);
    await _advance(tester);
    expect(_reviewText('AED 118.87'), findsOneWidget);
    await tester.tap(find.text('orders.continue'.tr));
    await _advance(tester);
    await _advance(tester);
    expect(api.voucherRequests, isEmpty);
    expect(orders.createdCoupon, isNull);
    expect(orders.creationCalls, 0);
    expect(api.orderDetailQueries, isEmpty);
    expect(confirmation?.total, 118.87);
    expect(confirmation?.voucher, isNull);
  });

  testWidgets(
    'late quote from an old session opens no review and creates no order',
    (tester) async {
      final pending = Completer<dynamic>();
      final api = _PackageApi(pending: pending);
      final orders = await _pumpPackages(tester, api);
      await _choosePackage(tester);
      expect(api.priceCalls, 1);
      await Get.find<AuthController>().logout();
      pending.complete(_quote);
      await tester.pumpAndSettle();
      expect(find.text('flow.reviewTitle'.tr), findsNothing);
      expect(orders.creationCalls, 0);
      expect(api.otherWrites, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('back before submitting allows a new package SKU and quote', (
    tester,
  ) async {
    final api = _PackageApi(
      detailPayload: _selectablePackage,
      quoteBySku: {
        '1001': Completer<dynamic>()..complete(_quote),
        '1002': Completer<dynamic>()
          ..complete({
            'salePrice': 118,
            'taxPrice': 8.12,
            'totalPriceWithTax': 126.12,
          }),
      },
    );
    CheckoutDraft? confirmation;
    final orders = await _pumpPackages(
      tester,
      api,
      createdOrderId: '901',
      onConfirm: (draft) => confirmation = draft,
    );
    await _choosePackage(tester);
    await tester.tap(_reviewText('orders.continue'.tr));
    await tester.pumpAndSettle();
    expect(confirmation?.mode, 'bookPackage');
    expect(confirmation?.orderId, isNull);
    expect(confirmation?.total, 118.87);
    expect(orders.creationCalls, 0);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _chooseBedrooms(tester, '3 bedrooms');
    await tester.tap(_bookPackage);
    await tester.pumpAndSettle();
    expect(_reviewText('AED 126.12'), findsOneWidget);
    await tester.tap(_reviewText('orders.continue'.tr));
    await tester.pumpAndSettle();

    const selections = [
      {'packageItemId': 11, 'spuId': 101, 'skuId': 1002},
    ];
    expect(confirmation?.total, 126.12);
    expect(confirmation?.skuDetail['packageSelections'], selections);
    expect(orders.creationCalls, 0);
    expect(api.orderDetailQueries, isEmpty);
    await tester.tap(find.byKey(_submitCheckout));
    await tester.pumpAndSettle();
    expect(orders.creationCalls, 1);
    expect(orders.createdSelections, selections);
    expect(api.otherWrites, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'failed package snapshot retry reuses the known order instead of creating twice',
    (tester) async {
      final api = _PackageApi(
        snapshotFailures: 1,
        orderSnapshot: {
          'orderId': 901,
          'orderNo': 'PKG-901',
          'status': 0,
          'amountWithTax': 118.87,
          'serviceDateTime': '2099-12-09 9:30',
          'addressId': 17,
        },
      );
      CheckoutDraft? confirmation;
      final orders = await _pumpPackages(
        tester,
        api,
        createdOrderId: '901',
        onConfirm: (draft) => confirmation = draft,
      );
      await _choosePackage(tester);
      await tester.tap(find.text('orders.continue'.tr));
      await _advance(tester);
      await _advance(tester);
      expect(confirmation?.mode, 'bookPackage');
      expect(orders.creationCalls, 0);
      expect(api.orderDetailQueries, isEmpty);
      await tester.tap(find.byKey(_submitCheckout));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      confirmation = null;
      await tester.tap(_bookPackage);
      await _advance(tester);
      expect(api.orderDetailQueries.length, 1);
      expect(orders.creationCalls, 1);
      expect(confirmation, isNull);

      api.quoteUnavailable = true;
      Get.find<LocaleController>().locale.value = const Locale('zh');
      await _advance(tester);
      expect(api.priceCalls, 3);
      await tester.tap(find.text('orders.continue'.tr));
      await _advance(tester);
      expect(api.orderDetailQueries, [
        {'orderId': 901},
        {'orderId': 901},
      ]);
      expect(api.priceCalls, 3);
      expect(api.packageDetailCalls, 2);
      expect(orders.creationCalls, 1);
      expect(_reviewText('AED 118.87'), findsOneWidget);
      expect(confirmation, isNull);
      await tester.tap(_reviewText('orders.continue'.tr));
      await _advance(tester);
      expect(confirmation?.orderId, '901');
      expect(confirmation?.total, 118.87);
      expect(confirmation?.serviceDay, DateTime(2099, 12, 9));
      expect(confirmation?.timeLabel, '9:30');
      expect(confirmation?.addressId, '17');
      expect(orders.creationCalls, 1);
      expect(api.otherWrites, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'editing a submitted package waits until its unpaid checkout is closed',
    (tester) async {
      final api = _PackageApi(
        detailPayload: _selectablePackage,
        abandonCheckoutFailure: 'Payment confirmation is pending',
      );
      final orders = await _pumpPackages(tester, api, createdOrderId: '901');
      await _choosePackage(tester);
      await tester.tap(_reviewText('orders.continue'.tr));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_submitCheckout));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      final edit = find.byKey(const ValueKey('package-edit-options'));
      final confirmEdit = find.byKey(
        const ValueKey('package-confirm-edit-options'),
      );
      final options = find.byType(PackageOptions);
      expect(tester.widget<PackageOptions>(options).enabled, isFalse);
      await Scrollable.ensureVisible(tester.element(edit), alignment: .4);
      await tester.pumpAndSettle();
      await tester.tap(edit);
      await tester.pumpAndSettle();
      expect(api.abandonedCheckouts, isEmpty);
      await tester.tap(find.text('orders.keepBooking'.tr));
      await tester.pumpAndSettle();
      expect(api.abandonedCheckouts, isEmpty);
      expect(tester.widget<PackageOptions>(options).enabled, isFalse);

      await tester.tap(edit);
      await tester.pumpAndSettle();
      await tester.tap(confirmEdit);
      await tester.pumpAndSettle();
      expect(api.abandonedCheckouts, [
        {'orderId': 901},
      ]);
      expect(tester.widget<PackageOptions>(options).enabled, isFalse);
      expect(edit, findsOneWidget);
      expect(orders.creationCalls, 1);

      api.abandonCheckoutFailure = null;
      final closing = Completer<void>();
      api.awaitAbandonCheckout = closing;
      await Scrollable.ensureVisible(tester.element(edit), alignment: .4);
      await tester.pumpAndSettle();
      await tester.tap(edit);
      await tester.pumpAndSettle();
      await tester.tap(confirmEdit);
      await _advance(tester);
      expect(tester.widget<PackageOptions>(options).enabled, isFalse);
      closing.complete();
      await tester.pumpAndSettle();
      expect(api.abandonedCheckouts, [
        {'orderId': 901},
        {'orderId': 901},
      ]);
      expect(edit, findsNothing);
      expect(tester.widget<PackageOptions>(options).enabled, isTrue);
      await _chooseBedrooms(tester, '3 bedrooms');
      expect(api.requests.last['selections'], [
        {'packageItemId': 11, 'spuId': 101, 'skuId': 1002},
      ]);
      expect(orders.creationCalls, 1);
      expect(api.otherWrites, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('package details are browsable without an account', (
    tester,
  ) async {
    final api = _PackageApi();
    final orders = await _pumpPackages(tester, api, signedIn: false);
    await _openPackageDetails(tester);
    expect(find.byType(PackagePurchasePage), findsOneWidget);
    expect(find.byType(PackageOptions), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(PackageOptions),
        matching: find.text('Deep cleaning'),
      ),
      findsOneWidget,
    );
    expect(api.priceCalls, 1);
    expect(Get.find<AuthController>().isLoggedIn, isFalse);
    expect(orders.creationCalls, 0);
    expect(api.otherWrites, isEmpty);
  });

  testWidgets('login resumes the guest package with the selected SKU', (
    tester,
  ) async {
    final api = _PackageApi(
      requireLoginForQuote: true,
      detailPayload: _selectablePackage,
      snapshotSku: 1002,
    );
    CheckoutDraft? confirmation;
    final orders = await _pumpPackages(
      tester,
      api,
      signedIn: false,
      createdOrderId: '901',
      onConfirm: (draft) => confirmation = draft,
    );
    await _openPackageDetails(tester);
    await _chooseBedrooms(tester, '3 bedrooms');
    await _advance(tester);
    final proceed = _bookPackage;
    await tester.tap(proceed);
    await tester.pumpAndSettle();
    expect(find.text('Offline login probe'), findsOneWidget);
    Get.back<void>();
    await tester.pumpAndSettle();
    expect(find.byType(PackageOptions), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    await tester.tap(proceed);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Offline login probe'));
    await tester.pumpAndSettle();
    expect(api.requests.last['selections'], [
      {'packageItemId': 11, 'spuId': 101, 'skuId': 1002},
    ]);
    expect(_reviewText('AED 118.87'), findsOneWidget);
    expect(find.textContaining('Rooms: 3 bedrooms'), findsWidgets);
    expect(orders.creationCalls, 0);
    await tester.tap(find.text('orders.continue'.tr));
    await _advance(tester);
    await _advance(tester);
    expect(confirmation?.mode, 'bookPackage');
    expect(confirmation?.skuDetail['packageSelections'], [
      {'packageItemId': 11, 'spuId': 101, 'skuId': 1002},
    ]);
    expect(orders.creationCalls, 0);
    await tester.tap(find.byKey(_submitCheckout));
    await tester.pumpAndSettle();
    expect(orders.creationCalls, 1);
    expect(orders.createdSelections, api.requests.last['selections']);
    expect(api.otherWrites, isEmpty);
  });

  testWidgets(
    'add package to cart opens the first-visit picker with the exact selection',
    (tester) async {
      final api = _PackageApi(allowCart: true);
      final orders = await _pumpPackages(tester, api, withCart: true);
      await _openPackageDetails(tester);
      final continueAction = tester
          .widget<OutlinedButton>(_cartPackage)
          .onPressed!;
      continueAction();
      continueAction();
      await tester.pumpAndSettle();
      expect(find.text('Offline checkout probe'), findsOneWidget);
      final draft = Get.arguments as CheckoutDraft;
      expect(draft.mode, 'cartPackage');
      expect(draft.skuDetail['packageMode'], true);
      expect(draft.skuDetail['packageSelections'], [
        {'packageItemId': 11, 'spuId': 101, 'skuId': 1001},
      ]);
      expect(api.cartWrites, isEmpty);
      expect(orders.creationCalls, 0);
      expect(api.otherWrites, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  for (final duringTransition in [false, true]) {
    testWidgets(
      'leaving package details during cart revalidation never writes ($duringTransition)',
      (tester) async {
        final pending = Completer<dynamic>();
        final api = _PackageApi(allowCart: true, pendingRevalidation: pending);
        final orders = await _pumpPackages(tester, api, withCart: true);
        await _openPackageDetails(tester);
        expect(find.byType(PackageOptions), findsOneWidget);
        await tester.tap(_cartPackage);
        await _advance(tester);
        expect(api.priceCalls, 2);
        await tester.binding.handlePopRoute();
        if (!duringTransition) await _advance(tester);
        pending.complete(_quote);
        await _advance(tester);
        expect(find.byType(PackagePurchasePage), findsNothing);
        expect(find.byType(BottomSheet), findsNothing);
        expect(orders.creationCalls, 0);
        expect(api.cartWrites, isEmpty);
        expect(api.otherWrites, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('guest cart signs in and writes the exact requoted selection', (
    tester,
  ) async {
    final api = _PackageApi(
      allowCart: true,
      requireLoginForQuote: true,
      detailPayload: _selectablePackage,
    );
    final orders = await _pumpPackages(
      tester,
      api,
      signedIn: false,
      withCart: true,
    );
    await _openPackageDetails(tester);
    await _chooseBedrooms(tester, '3 bedrooms');
    await tester.tap(_cartPackage);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Offline login probe'));
    await tester.pumpAndSettle();
    const selected = [
      {'packageItemId': 11, 'spuId': 101, 'skuId': 1002},
    ];
    expect(api.requests.last['selections'], selected);
    expect(find.text('Offline checkout probe'), findsOneWidget);
    final draft = Get.arguments as CheckoutDraft;
    expect(draft.mode, 'cartPackage');
    expect(draft.skuDetail['packageSelections'], selected);
    expect(api.cartWrites, isEmpty);
    expect(orders.creationCalls, 0);
  });

  for (final addToCart in [false, true]) {
    testWidgets(
      'sign-in never substitutes a removed package SKU ($addToCart)',
      (tester) async {
        final api = _PackageApi(
          allowCart: true,
          detailPayload: _selectablePackage,
          detailAfterLogin: const {
            'id': 5,
            'displaySalePrice': 100,
            'items': [
              {
                'packageItemId': 11,
                'spuId': 101,
                'bindType': 1,
                'redeemTimes': 3,
                'spuNameI18n': {'en': 'Deep cleaning'},
                'skuOptions': [
                  {
                    'skuId': 1001,
                    'specI18n': [
                      {
                        'specTypeId': 1,
                        'specValueId': 2,
                        'specTypeNameI18n': {'en': 'Rooms'},
                        'specValueNameI18n': {'en': '2 bedrooms'},
                      },
                    ],
                  },
                ],
              },
            ],
          },
        );
        final orders = await _pumpPackages(
          tester,
          api,
          signedIn: false,
          withCart: true,
        );
        await _openPackageDetails(tester);
        await _chooseBedrooms(tester, '3 bedrooms');
        await tester.tap(addToCart ? _cartPackage : _bookPackage);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Offline login probe'));
        await tester.pumpAndSettle();
        expect(find.byType(PackagePurchasePage), findsOneWidget);
        expect(find.byType(BottomSheet), findsNothing);
        expect(api.cartWrites, isEmpty);
        expect(orders.creationCalls, 0);
        expect(api.requests.last['selections'], [
          {'packageItemId': 11, 'spuId': 101, 'skuId': 1001},
        ]);
      },
    );
  }

  testWidgets('rapid SKU changes ignore an older quote arriving last', (
    tester,
  ) async {
    final old = Completer<dynamic>();
    final next = Completer<dynamic>();
    final api = _PackageApi(
      quoteBySku: {'1001': old, '1002': next},
      detailPayload: _selectablePackage,
    );
    final orders = await _pumpPackages(tester, api);
    await _openPackageDetails(tester);
    await _chooseBedrooms(tester, '3 bedrooms');
    await _advance(tester);
    expect(api.priceCalls, 2);
    next.complete({
      'salePrice': 118,
      'taxPrice': 8.12,
      'totalPriceWithTax': 126.12,
    });
    await _advance(tester);
    old.complete(_quote);
    await _advance(tester);
    expect(
      find.descendant(
        of: find.byType(BookingDetailFooter),
        matching: find.text('AED 126.12'),
      ),
      findsOneWidget,
    );
    expect(find.text('AED 118.87'), findsNothing);
    expect(api.requests.last['selections'], [
      {'packageItemId': 11, 'spuId': 101, 'skuId': 1002},
    ]);
    expect(orders.creationCalls, 0);
    expect(api.otherWrites, isEmpty);
    expect(tester.takeException(), isNull);
  });
}

Future<_NoWriteOrders> _pumpPackages(
  WidgetTester tester,
  _PackageApi api, {
  String language = 'en',
  double width = 390,
  String? createdOrderId,
  void Function(CheckoutDraft)? onConfirm,
  bool signedIn = true,
  bool withCart = false,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final store = MemoryStore({LocaleController.storageKey: language});
  Get.put(LocaleController(store));
  final auth = Get.put(AuthController(store));
  if (signedIn) {
    auth.session.value = const Session(
      token: 'test-only',
      account: 'customer@example.com',
    );
  }
  Get.put<ApiClient>(api);
  if (withCart) Get.put(CartRepository(api));
  Get.put<CatalogRepository>(const LocalCatalogRepository());
  final orders = Get.put<OrderRepository>(
    _NoWriteOrders(api, createdOrderId: createdOrderId),
  ) as _NoWriteOrders;
  final home = Get.put(HomeController());
  home.packageGroups.assignAll(const [
    PackageGroup(
      id: 'home',
      name: 'Home care',
      cards: [PackageCard(id: '5', title: 'Home care package', price: 100)],
    ),
  ]);
  await tester.pumpWidget(
    GetMaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      translations: AppTranslations(),
      getPages: [
        GetPage(
          name: AppRoutes.login,
          page: () => Scaffold(
            body: TextButton(
              onPressed: () async {
                await auth.adopt(
                  const Session(token: 'test-only', account: 'test'),
                );
                Get.back<void>();
              },
              child: const Text('Offline login probe'),
            ),
          ),
        ),
        GetPage(
          name: AppRoutes.confirm,
          page: () {
            final draft = Get.arguments as CheckoutDraft;
            onConfirm?.call(draft);
            return Scaffold(
              body: Center(
                child: draft.onOrderCreated == null
                    ? const Text('Offline checkout probe')
                    : TextButton(
                        key: _submitCheckout,
                        onPressed: () async {
                          final orderId = await orders.placePackage(
                            draft.skuDetail['packageId'] as String,
                            selections:
                                (draft.skuDetail['packageSelections'] as List)
                                    .cast<Map<String, dynamic>>(),
                          );
                          draft.onOrderCreated!(orderId);
                        },
                        child: const Text('Submit checkout'),
                      ),
              ),
            );
          },
        ),
      ],
      locale: Locale(language),
      supportedLocales: LocaleController.supportedLocales,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const PackagesPage(),
    ),
  );
  await tester.pumpAndSettle();
  return orders;
}

Future<void> _advance(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump();
}

Finder _reviewText(String text) =>
    find.descendant(of: find.byType(BottomSheet), matching: find.text(text));

Future<void> _openPackageDetails(WidgetTester tester) async {
  final card = find.byKey(const ValueKey('package-catalog-card-5'));
  await tester.ensureVisible(card);
  await tester.pump();
  await tester.tap(card);
  await _advance(tester);
}

final _bookPackage = find.byKey(const ValueKey('package-open-book'));
final _cartPackage = find.byKey(const ValueKey('package-open-cart'));
const _submitCheckout = ValueKey('test-submit-package-checkout');

Future<void> _chooseBedrooms(WidgetTester tester, String label) async {
  final option = find.descendant(
    of: find.byType(PackageOptions),
    matching: find.text(label),
  );
  await Scrollable.ensureVisible(tester.element(option), alignment: .4);
  await _advance(tester);
  await tester.tap(option);
  await _advance(tester);
}

Future<void> _choosePackage(WidgetTester tester) async {
  await _openPackageDetails(tester);
  tester.widget<FilledButton>(_bookPackage).onPressed?.call();
  await _advance(tester);
}

final _selectablePackage = {
  'id': 5,
  'displaySalePrice': 100,
  'items': [
    {
      'packageItemId': 11,
      'spuId': 101,
      'bindType': 1,
      'redeemTimes': 3,
      'spuNameI18n': {'en': 'Deep cleaning'},
      'skuOptions': [
        for (final (sku, value, label) in [
          (1001, 2, '2 bedrooms'),
          (1002, 3, '3 bedrooms'),
        ])
          {
            'skuId': sku,
            'specI18n': [
              {
                'specTypeId': 1,
                'specValueId': value,
                'specTypeNameI18n': {'en': 'Rooms'},
                'specValueNameI18n': {'en': label},
              },
            ],
          },
      ],
    },
  ],
};

const _quote = {
  'salePrice': '111.10',
  'taxPrice': '7.77',
  'totalPriceWithTax': '118.87',
};

class _PackageApi extends ApiClient {
  _PackageApi({
    this.changeOnRevalidation = false,
    this.pending,
    this.pendingRevalidation,
    this.orderSnapshot,
    this.snapshotSku = 1001,
    this.snapshotFailures = 0,
    this.allowCart = false,
    this.quoteBySku,
    this.detailPayload,
    this.detailAfterLogin,
    this.requireLoginForQuote = false,
    this.abandonCheckoutFailure,
  });
  final bool changeOnRevalidation;
  final Completer<dynamic>? pending;
  final Completer<dynamic>? pendingRevalidation;
  final Map<String, dynamic>? orderSnapshot;
  final int snapshotSku;
  int snapshotFailures;
  final bool allowCart;
  final Map<String, Completer<dynamic>>? quoteBySku;
  final Map<String, dynamic>? detailPayload;
  final Map<String, dynamic>? detailAfterLogin;
  final bool requireLoginForQuote;
  String? abandonCheckoutFailure;
  Completer<void>? awaitAbandonCheckout;
  final voucherRequests = <Map<String, dynamic>>[];
  final cartWrites = <Map<String, dynamic>>[];
  final abandonedCheckouts = <Map<String, dynamic>>[];
  final requests = <Map<String, dynamic>>[];
  final orderDetailQueries = <Map<String, dynamic>?>[];
  final otherWrites = <String>[];
  var priceCalls = 0;
  var packageDetailCalls = 0;
  var quoteUnavailable = false;

  @override
  Future<dynamic> postForSession(
    String path,
    Map<String, dynamic> body, {
    required Session session,
    required int revision,
  }) async {
    if (path == '/client/cart/add' && allowCart) return post(path, body);
    if (path == '/client/order/package/checkout/abandon') {
      abandonedCheckouts.add(body);
      if (abandonCheckoutFailure case final message?) {
        throw ApiException(message);
      }
      await awaitAbandonCheckout?.future;
      return null;
    }
    expect(path, '/client/coupon/verify');
    voucherRequests.add(body);
    return null;
  }

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    if (path == '/client/cart/list' && allowCart) return [];
    if (path == '/client/order/detail') {
      orderDetailQueries.add(query);
      if (snapshotFailures > 0) {
        snapshotFailures--;
        throw ApiException('Temporary offline snapshot failure');
      }
      return {
        'packageOrder': true,
        'packageSnapshot': {
          'packageId': 5,
          'items': [
            {
              'packageItemId': 11,
              'bindType': 1,
              'spuId': 101,
              'chosenSkuId': snapshotSku,
              'redeemTimes': 2,
              'spuNameI18n': {'en': 'Deep cleaning'},
              'specs': [
                {
                  'specTypeNameI18n': {'en': 'Rooms'},
                  'specValueNameI18n': {
                    'en': snapshotSku == 1002 ? '3 bedrooms' : '2 bedrooms',
                  },
                },
              ],
            },
          ],
        },
        ...orderSnapshot ??
            {
              'orderId': 901,
              'orderNo': 'PKG-901',
              'status': 0,
              'amountWithoutTax': 111.1,
              'taxAmount': 7.77,
              'amountWithTax': 118.87,
            },
      };
    }
    if (path != '/client/package/detail/5') {
      throw StateError('Unexpected GET $path');
    }
    packageDetailCalls++;
    if (detailAfterLogin != null && Get.find<AuthController>().isLoggedIn) {
      return detailAfterLogin;
    }
    if (detailPayload != null) return detailPayload;
    return {
      'displaySalePrice': 100,
      'items': [
        {
          'packageItemId': 11,
          'spuId': 101,
          'bindType': 1,
          'skuId': 1001,
          'skuOptions': [
            {
              'skuId': 1001,
              'specI18n': [
                {
                  'specTypeId': 1,
                  'specValueId': 2,
                  'specTypeNameI18n': {'en': 'Rooms'},
                  'specValueNameI18n': {'en': '2 bedrooms'},
                },
              ],
            },
          ],
          'redeemTimes': 2,
          'spuNameI18n': {'en': 'Deep cleaning'},
          'specI18n': [
            {
              'specTypeNameI18n': {'en': 'Rooms'},
              'specValueNameI18n': {'en': '2 bedrooms'},
            },
          ],
        },
      ],
    };
  }

  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    if (path == '/client/cart/add' && allowCart) {
      cartWrites.add(body);
      return {'id': 7};
    }
    if (path != '/client/package/price') {
      otherWrites.add(path);
      throw StateError('Smoke tests prohibit order/payment writes: $path');
    }
    requests.add(body);
    priceCalls++;
    if (quoteUnavailable) throw ApiException('Catalog price unavailable');
    if (requireLoginForQuote && !Get.find<AuthController>().isLoggedIn) {
      throw ApiException('Please login first');
    }
    if (quoteBySku != null) {
      return quoteBySku!['${(body['selections'] as List).first['skuId']}']!
          .future;
    }
    if (pending != null) return pending!.future;
    if (pendingRevalidation != null && priceCalls > 1) {
      return pendingRevalidation!.future;
    }
    if (changeOnRevalidation && priceCalls > 1) {
      return {'salePrice': 118, 'taxPrice': 8.12, 'totalPriceWithTax': 126.12};
    }
    return _quote;
  }
}

class _NoWriteOrders extends OrderRepository {
  _NoWriteOrders(super.client, {this.createdOrderId});
  final String? createdOrderId;
  var creationCalls = 0;
  List<Map<String, dynamic>>? createdSelections;
  String? createdCoupon;
  @override
  Future<String> placePackage(
    String packageId, {
    List<Map<String, dynamic>> selections = const [],
    String? couponCode,
  }) async {
    creationCalls++;
    createdSelections = selections;
    createdCoupon = couponCode;
    if (createdOrderId != null) return createdOrderId!;
    throw StateError('Smoke tests prohibit order creation');
  }
}
