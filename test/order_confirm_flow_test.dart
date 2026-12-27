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
import 'package:hourx_app/core/config/app_config.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/address/address_book.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/booking/booking_store.dart';
import 'package:hourx_app/features/booking/confirmation_rules.dart';
import 'package:hourx_app/features/booking/confirmed_page.dart';
import 'package:hourx_app/features/booking/order_confirm_page.dart';
import 'package:hourx_app/features/commerce/cart_repository.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/commerce/native_payment.dart';
import 'package:hourx_app/features/commerce/payment_page.dart';
import 'package:hourx_app/features/commerce/voucher_quote.dart';
import 'package:hourx_app/features/orders/order_repository.dart';
import 'package:hourx_app/features/shell/shell_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(Get.reset);
  setUpAll(() async {
    for (final font in {
      'Inter': 'InterLatin',
      'HourxIcons': 'HourxIcons',
    }.entries) {
      await (FontLoader(
        font.key,
      )..addFont(rootBundle.load('assets/fonts/${font.value}.ttf'))).load();
    }
    if (const bool.fromEnvironment('UPDATE_UI_PREVIEWS') && Platform.isMacOS) {
      final font = File('/System/Library/Fonts/Supplemental/Arial Unicode.ttf');
      if (await font.exists()) {
        final bytes = await font.readAsBytes();
        await (FontLoader(
          'PingFang SC',
        )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
      }
    }
    for (final font in ['Manrope', 'NotoSansArabic']) {
      final family = font == 'Manrope' ? font : 'Noto Sans Arabic';
      await (FontLoader(
        family,
      )..addFont(rootBundle.load('assets/fonts/$font.ttf'))).load();
    }
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  Future<_CheckoutApi> open(
    WidgetTester tester, {
    String mode = 'cart',
    bool heldSlots = false,
    DateTime Function() now = DateTime.now,
    bool guest = false,
    bool withAddress = true,
    num quoteTotal = 105,
    bool free = false,
    String language = 'en',
    double width = 390,
    double scale = 1,
    bool packageVisit = false,
    DateTime? serviceDay,
    int? timeRange = 11,
    String? timeLabel,
    VoucherQuote? voucher,
    bool usePaymentPage = false,
    List<Object>? addressResponses,
    void Function(String)? onPackageOrderCreated,
  }) async {
    Get.testMode = true;
    tester.view.physicalSize = Size(width, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = MemoryStore();
    Get.put<KeyValueStore>(store);
    final auth = Get.put(AuthController(store));
    if (!guest) {
      auth.session.value = const Session(
        token: 'fixture',
        account: 'test@example.com',
        userId: '1',
      );
    }
    final api = Get.put<ApiClient>(
      _CheckoutApi(heldSlots: heldSlots, quoteTotal: free ? 0 : quoteTotal)
        ..zeroConfirmed = free
        ..addressResponses = addressResponses,
    ) as _CheckoutApi;
    final book = Get.put<AddressBook>(
      addressResponses == null
          ? _Book(store)
          : AddressBook(store, eagerSync: false),
    );
    book.saved.assignAll([
      if (withAddress)
        const SavedAddress(
          id: '1',
          label: 'home',
          title: 'Dubai Marina',
          line: 'Marina',
          building: 'Building',
          unit: '1204',
          firstName: 'Test',
          lastName: 'User',
          phone: '501234567',
          access: '',
          placeId: '',
        ),
    ]);
    if (withAddress) book.selectedId.value = '1';
    Get.put(OrderRepository(api));
    Get.put(CartRepository(api));
    Get.put(BookingStore(store));
    Get.put(ShellController());
    await tester.pumpWidget(
      GetMaterialApp(
        theme: AppTheme.light,
        translations: AppTranslations(),
        locale: Locale(language),
        supportedLocales: const [Locale('en'), Locale('zh'), Locale('ar')],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: RepaintBoundary(
            key: const ValueKey('confirmation-preview'),
            child: child!,
          ),
        ),
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const Scaffold(body: Text('Home fixture')),
        getPages: [
          GetPage(
            name: AppRoutes.login,
            page: () => Scaffold(
              body: Column(
                children: [
                  FilledButton(
                    onPressed: () async {
                      await auth.adopt(
                        const Session(
                          token: 'signed-in',
                          account: 'guest@example.com',
                          userId: '2',
                        ),
                      );
                      Get.back();
                    },
                    child: const Text('Complete guest login'),
                  ),
                  TextButton(
                    onPressed: Get.back,
                    child: const Text('Cancel login'),
                  ),
                ],
              ),
            ),
          ),
          GetPage(
            name: AppRoutes.confirm,
            page: () => OrderConfirmPage(now: now),
          ),
          GetPage(name: AppRoutes.confirmed, page: () => const ConfirmedPage()),
          GetPage(
            name: AppRoutes.bookingDetail,
            page: () => Scaffold(body: Text((Get.arguments as RemoteOrder).id)),
          ),
          GetPage(
            name: AppRoutes.pay,
            page: () => usePaymentPage
                ? const PaymentPage()
                : Scaffold(
                    body: FilledButton(
                      onPressed: () => Get.back(result: true),
                      child: const Text('Simulated verified payment'),
                    ),
                  ),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    unawaited(
      Get.toNamed(
        AppRoutes.confirm,
        arguments: CheckoutDraft(
          mode: mode,
          title: free
              ? switch (language) {
                  'zh' => '家庭深度清洁',
                  'ar' => 'تنظيف عميق للمنزل',
                  _ => 'Home deep cleaning',
                }
              : 'Fixture service',
          spuId: '101',
          skuDetail: mode == 'bookPackage'
              ? const {
                  'packageMode': true,
                  'packageId': 5,
                  'packageSelections': _packageSelections,
                }
              : {
                  'spuId': 101,
                  'specValueIds': [1001],
                  'packageSkuId': 1001,
                  if (packageVisit) 'packageVisit': true,
                },
          onOrderCreated: onPackageOrderCreated,
          orderId: mode == 'pay' ? '123' : null,
          subtotal: packageVisit
              ? null
              : free
              ? 0
              : 100,
          tax: packageVisit
              ? null
              : free
              ? 0
              : 5,
          total: packageVisit
              ? null
              : free
              ? 0
              : 105,
          originalSubtotal: free ? 280 : null,
          originalTotal: free ? 294 : null,
          voucher: voucher,
          selections: switch (language) {
            'zh' => const [
              CheckoutSelection(label: '服务人数', value: '1'),
              CheckoutSelection(label: '时长', value: '2 小时'),
            ],
            'ar' => const [
              CheckoutSelection(label: 'عدد العاملين', value: '1'),
              CheckoutSelection(label: 'المدة', value: 'ساعتان'),
            ],
            _ => const [
              CheckoutSelection(label: 'Professionals', value: '1'),
              CheckoutSelection(label: 'Duration', value: '2 hours'),
            ],
          },
          serviceDay: serviceDay ?? dubaiToday().add(const Duration(days: 2)),
          timeRange: timeRange,
          timeLabel: timeLabel,
        ),
      )!,
    );
    if (heldSlots) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    } else {
      await tester.pumpAndSettle();
    }
    return api;
  }

  Future<void> savePreview(WidgetTester tester, String name) async {
    if (!const bool.fromEnvironment('UPDATE_UI_PREVIEWS')) return;
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('confirmation-preview')),
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('output/ui-preview/$name.png');
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(data!.buffer.asUint8List());
      image.dispose();
    });
  }

  Future<void> confirmFree(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, 'confirm.title'.tr));
    await tester.pumpAndSettle();
    final consent = find.byType(CheckboxListTile);
    await tester.ensureVisible(consent);
    await tester.tap(consent);
    await tester.pumpAndSettle();
    final confirm = find.byKey(const ValueKey('booking-policy-continue'));
    await tester.ensureVisible(confirm);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
  }

  for (final mode in ['book', 'bookPackage', 'pay']) {
    testWidgets(
      'zero price $mode saves the visit before free confirmation and skips providers',
      (tester) async {
        final api = await open(tester, mode: mode, free: true);
        if (mode == 'bookPackage') api.packageSnapshotTotal = 0;
        expect(find.text('Confirm & Pay Securely'), findsNothing);
        expect(find.text('Promo code'), findsNothing);
        expect(find.text('No payment required'), findsWidgets);
        expect(find.text('receipt.policySummary'.tr), findsNothing);
        expect(find.text('AED 294.00'), findsWidgets);
        expect(
          tester.widget<Text>(find.text('AED 294.00').first).style?.decoration,
          TextDecoration.lineThrough,
        );
        await confirmFree(tester);
        final paths = api.posts.map((call) => call.path).toList();
        final save = paths.indexOf('/client/order/saveContactAddress');
        expect(save, greaterThanOrEqualTo(0));
        expect(save, lessThan(paths.indexOf('/client/payment/create')));
        expect(
          api.posts
              .singleWhere((call) => call.path == '/client/payment/create')
              .body['paymentMethod'],
          'ZERO_PRICE',
        );
        expect(api.tabbyChecks, 0);
        expect(find.byType(ConfirmedPage), findsOneWidget);
        expect(find.text('No payment required'), findsOneWidget);
        expect(find.text('Simulated verified payment'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'zero without confirmation cannot open a provider or signal success',
    (tester) async {
      final api = await open(tester, mode: 'book', free: true);
      api.zeroConfirmed = false;
      await confirmFree(tester);
      expect(find.byType(ConfirmedPage), findsNothing);
      expect(find.text('Simulated verified payment'), findsNothing);
      expect(find.text('pay.missing'.tr), findsOneWidget);
    },
  );

  testWidgets('switching to a zero quote requires review before confirmation', (
    tester,
  ) async {
    final api = await open(tester, mode: 'book', quoteTotal: 0);
    await tester.tap(find.text('Confirm & Pay Securely').first);
    await tester.pumpAndSettle();
    expect(api.posts.where((p) => p.path == '/client/order/place'), isEmpty);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(find.text('No payment required'), findsWidgets);
    expect(find.text('AED 294.00'), findsWidgets);
    expect(find.text('Promo code'), findsNothing);
    api.zeroConfirmed = true;
    await confirmFree(tester);
    expect(api.tabbyChecks, 0);
    expect(find.byType(ConfirmedPage), findsOneWidget);
  });

  testWidgets('a zero quote that becomes payable cannot auto-charge', (
    tester,
  ) async {
    final api = await open(tester, mode: 'book', free: true);
    api.quoteTotal = 105;
    await tester.tap(find.widgetWithText(FilledButton, 'confirm.title'.tr));
    await tester.pumpAndSettle();
    expect(api.posts.where((p) => p.path == '/client/order/place'), isEmpty);
    expect(api.posts.where((p) => p.path == '/client/payment/create'), isEmpty);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(find.text('No payment required'), findsNothing);
    expect(find.text('AED 294.00'), findsNothing);
    expect(find.text('AED 105.00'), findsWidgets);
    expect(find.text('Confirm & Pay Securely'), findsWidgets);
  });

  for (final lang in ['en', 'zh', 'ar']) {
    testWidgets('zero price totals fit narrow $lang', (tester) async {
      await open(
        tester,
        mode: 'book',
        free: true,
        language: lang,
        width: lang == 'en' ? 390 : 320,
        scale: lang == 'en' ? 1 : 1.3,
      );
      await tester.scrollUntilVisible(
        find.text('confirm.summary'.tr),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await savePreview(tester, 'free-confirmation-$lang');
    });
  }

  for (final language in ['en', 'zh', 'ar']) {
    for (final width in [320.0, 390.0]) {
      testWidgets('confirmation fits $language at $width with large text', (
        tester,
      ) async {
        final api = await open(
          tester,
          mode: 'book',
          guest: true,
          language: language,
          width: width,
          scale: 1.4,
        );
        expect(tester.takeException(), isNull);
        if (width == 390 && language != 'zh') {
          final suffix = language == 'en' ? '' : '-$language';
          await savePreview(tester, 'confirmation$suffix');
        }
        await tester.scrollUntilVisible(
          find.byIcon(Icons.access_time),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        final datePicker = tester.getCenter(
          find.byIcon(Icons.calendar_today_outlined),
        );
        final timePicker = tester.getCenter(find.byIcon(Icons.access_time));
        if (width <= 360) {
          expect(datePicker.dx, closeTo(timePicker.dx, 0.1));
          expect(datePicker.dy, lessThan(timePicker.dy));
        } else if (language == 'ar') {
          expect(datePicker.dx, greaterThan(timePicker.dx));
        } else {
          expect(datePicker.dx, lessThan(timePicker.dx));
        }
        expect(tester.takeException(), isNull);
        expect(api.posts, isEmpty);
      });
    }
  }

  testWidgets('checkout Home returns to the Home tab from another tab', (
    tester,
  ) async {
    final api = await open(tester, mode: 'book', width: 320);
    final shell = Get.find<ShellController>();
    shell.go(2);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Home'));
    await tester.pumpAndSettle();
    expect(find.text('Home fixture'), findsOneWidget);
    expect(shell.index.value, 0);
    expect(api.posts, isEmpty);
  });

  testWidgets(
    'a prepaid package visit does not display a payment price or payment CTA',
    (tester) async {
      final api = await open(tester, mode: 'pay', packageVisit: true);
      expect(find.text('Included in package'), findsOneWidget);
      expect(find.text('AED 0.00'), findsNothing);
      expect(find.text('Confirm & Pay Securely'), findsNothing);
      expect(find.text('Confirm visit'), findsOneWidget);
      expect(api.posts, isEmpty);
    },
  );

  testWidgets('a saved appointment can restore an open slot by time label', (
    tester,
  ) async {
    final api = await open(
      tester,
      mode: 'pay',
      heldSlots: true,
      timeRange: null,
      timeLabel: '9:30',
    );
    api.slotRequests.single.complete([
      {'time': '09:00', 'timeRange': 7, 'available': true},
      {'time': '09:30', 'timeRange': 8, 'available': true},
    ]);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byIcon(Icons.access_time),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('09:30'), findsOneWidget);
    expect(find.text('09:00'), findsNothing);
  });

  testWidgets('an expired saved date starts fresh on the current Dubai date', (
    tester,
  ) async {
    final today = dubaiToday();
    final api = await open(
      tester,
      mode: 'pay',
      heldSlots: true,
      serviceDay: DateTime(today.year, today.month, today.day - 8),
    );
    expect(api.slotQueries.single?['serviceTime'], _stamp(today));
    api.slotRequests.single.complete([]);
    await tester.pump();
    final next = _stamp(DateTime(today.year, today.month, today.day + 1));
    expect(api.slotQueries.last?['serviceTime'], next);
    api.slotRequests.last.complete([
      {'time': '09:30', 'timeRange': 8, 'available': true},
    ]);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byIcon(Icons.access_time),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text(next), findsOneWidget);
    expect(find.text('09:30'), findsOneWidget);
    expect(find.text('Confirm & Pay Securely'), findsOneWidget);
  });

  testWidgets(
    'confirmation locks duplicate cart submissions and preserves selected date/SKU',
    (tester) async {
      final api = await open(tester);
      final button = find.text('Add to cart');
      await tester.tap(button);
      await tester.tap(button);
      await tester.pump();
      final adds = api.posts
          .where((call) => call.path == '/client/cart/add')
          .toList();
      expect(adds, hasLength(1));
      expect(adds.single.body['timeRange'], 11);
      expect((adds.single.body['skuDetail'] as Map)['specValueIds'], [1001]);
      api.add.complete(null);
      await tester.pumpAndSettle();
      expect(Get.find<ShellController>().index.value, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'guests can review a booking and cancel sign-in without creating orders',
    (tester) async {
      final api = await open(tester, mode: 'book', guest: true);
      expect(find.text('Fixture service'), findsOneWidget);
      expect(find.textContaining('Marina'), findsOneWidget);
      expect(api.posts, isEmpty);
      await tester.tap(find.text('Sign in & continue'));
      await tester.pumpAndSettle();
      expect(find.text('Complete guest login'), findsOneWidget);
      expect(api.posts, isEmpty);
      await tester.tap(find.text('Cancel login'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Marina'), findsOneWidget);
      expect(find.text('Sign in & continue'), findsOneWidget);
      expect(api.posts, isEmpty);
    },
  );

  testWidgets('sign in & continue opens login before address validation', (
    tester,
  ) async {
    final api = await open(
      tester,
      mode: 'book',
      guest: true,
      withAddress: false,
    );
    await tester.tap(find.text('Sign in & continue'));
    await tester.pumpAndSettle();
    expect(find.text('Complete guest login'), findsOneWidget);
    expect(api.posts, isEmpty);
    await tester.tap(find.text('Complete guest login'));
    await tester.pumpAndSettle();
    expect(find.text('flow.needAddress'.tr), findsWidgets);
    expect(api.posts.where((p) => p.path == '/client/order/place'), isEmpty);
  });

  testWidgets(
    'a failed address refresh offers retry and restores the saved address',
    (tester) async {
      await open(
        tester,
        withAddress: false,
        addressResponses: [
          {'unexpected': 'response'},
          [
            {'id': 7, 'address': 'Restored Street', 'fullName': 'Test User'},
          ],
        ],
      );
      final retry = find.widgetWithText(TextButton, 'common.retry'.tr);
      await tester.ensureVisible(retry);
      expect(find.text('No service address yet'), findsNothing);
      expect(find.text('Could not load addresses.'), findsOneWidget);
      await tester.tap(retry);
      await tester.pumpAndSettle();

      expect(Get.find<AddressBook>().selected?.id, '7');
      expect(find.text('Could not load addresses.'), findsNothing);
    },
  );

  testWidgets(
    'guest login preserves the chosen address and creates only after consent',
    (tester) async {
      final api = await open(tester, mode: 'book', guest: true);
      await tester.tap(find.text('Sign in & continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Complete guest login'));
      await tester.pumpAndSettle();
      expect(
        api.posts.where((p) => p.path == '/client/address/add'),
        hasLength(1),
      );
      expect(api.posts.where((p) => p.path == '/client/order/place'), isEmpty);
      final consent = find.byType(CheckboxListTile);
      await tester.ensureVisible(consent);
      await tester.pumpAndSettle();
      await tester.tap(consent);
      await tester.pumpAndSettle();
      final continuePay = find.byKey(const ValueKey('booking-policy-continue'));
      await tester.ensureVisible(continuePay);
      await tester.pumpAndSettle();
      await tester.tap(continuePay);
      await tester.pumpAndSettle();
      expect(
        api.posts.where((p) => p.path == '/client/order/place'),
        hasLength(1),
      );
      final saved = api.posts
          .firstWhere((p) => p.path == '/client/order/saveContactAddress')
          .body;
      expect(saved['addressId'], 1002);
      expect(saved['building'], 'Building');
      expect(saved['timeRange'], 11);
      expect(
        saved['serviceTime'],
        _stamp(dubaiToday().add(const Duration(days: 2))),
      );
      expect(find.text('Simulated verified payment'), findsOneWidget);
    },
  );

  testWidgets(
    'failed guest address upload keeps the chosen address for a safe retry',
    (tester) async {
      final api = await open(tester, mode: 'book', guest: true);
      api.failNextAddress = true;
      await tester.tap(find.text('Sign in & continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Complete guest login'));
      await tester.pumpAndSettle();
      expect(find.text('Temporary address failure'), findsOneWidget);
      expect(find.textContaining('Marina'), findsOneWidget);
      expect(api.posts.where((p) => p.path == '/client/order/place'), isEmpty);
      await tester.tap(find.text('Confirm & Pay Securely').first);
      await tester.pumpAndSettle();
      expect(
        api.posts.where((p) => p.path == '/client/address/add'),
        hasLength(2),
      );
      expect(Get.find<AddressBook>().selected?.building, 'Building');
      expect(find.byType(CheckboxListTile), findsOneWidget);
      expect(api.posts.where((p) => p.path == '/client/order/place'), isEmpty);
    },
  );

  testWidgets('changed quotes require review before an order can be created', (
    tester,
  ) async {
    final api = await open(tester, mode: 'book', quoteTotal: 126);
    await tester.tap(find.text('Confirm & Pay Securely').first);
    await tester.pumpAndSettle();
    expect(api.posts.where((p) => p.path == '/client/order/place'), isEmpty);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(find.text('AED 126.00'), findsWidgets);
    await tester.tap(find.text('Confirm & Pay Securely').first);
    await tester.pumpAndSettle();
    expect(find.byType(CheckboxListTile), findsOneWidget);
    final consent = find.byType(CheckboxListTile);
    await tester.ensureVisible(consent);
    await tester.pumpAndSettle();
    await tester.tap(consent);
    await tester.pumpAndSettle();
    final continuePay = find.byKey(const ValueKey('booking-policy-continue'));
    await tester.ensureVisible(continuePay);
    await tester.pumpAndSettle();
    await tester.tap(continuePay);
    await tester.pumpAndSettle();
    expect(
      api.posts.where((p) => p.path == '/client/order/place'),
      hasLength(1),
    );
  });

  testWidgets(
    'package payment continues when the order only publishes its total',
    (tester) async {
      final api = await open(tester, mode: 'bookPackage');
      api.orderAmountOnly = true;
      await tester.tap(find.text('Confirm & Pay Securely').first);
      await tester.pumpAndSettle();
      final consent = find.byType(CheckboxListTile);
      await tester.ensureVisible(consent);
      await tester.tap(consent);
      await tester.pumpAndSettle();
      final continuePayment = find.byKey(
        const ValueKey('booking-policy-continue'),
      );
      await tester.ensureVisible(continuePayment);
      await tester.tap(continuePayment);
      await tester.pumpAndSettle();
      expect(find.text('summary.quoteFailed'.tr), findsNothing);
      expect(find.text('Simulated verified payment'), findsOneWidget);
      expect(
        api.posts.where((call) => call.path == '/client/payment/create'),
        hasLength(1),
      );
    },
  );

  testWidgets('change package options returns before creating any order', (
    tester,
  ) async {
    final api = await open(tester, mode: 'bookPackage');
    final change = find.byKey(const ValueKey('checkout-edit-package-options'));
    await tester.ensureVisible(change);
    await tester.tap(change);
    await tester.pumpAndSettle();

    expect(find.text('Home fixture'), findsOneWidget);
    expect(api.posts, isEmpty);
  });

  testWidgets(
    'package price changes require review before order creation and payment',
    (tester) async {
      final created = <String>[];
      final api = await open(
        tester,
        mode: 'bookPackage',
        quoteTotal: 126,
        onPackageOrderCreated: created.add,
      );
      api.packageSnapshotTotal = 136.5;
      api.paymentAmount = 136.5;
      api.failNextPackageSnapshot = true;

      final payButton = find.text('Confirm & Pay Securely');
      final policy = find.byType(CheckboxListTile);
      final packageOrders = api.posts.where(
        (call) => call.path == '/client/order/placePackage',
      );
      final paymentRequests = api.posts.where(
        (call) => call.path == '/client/payment/create',
      );
      final savedVisits = api.posts.where(
        (call) => call.path == '/client/order/saveContactAddress',
      );
      Future<void> acceptPolicy() async {
        await tester.tap(payButton.first);
        await tester.pumpAndSettle();
        expect(policy, findsOneWidget);
        final consent = find.descendant(
          of: policy,
          matching: find.byType(Checkbox),
        );
        await tester.ensureVisible(consent);
        await tester.tap(consent);
        await tester.pumpAndSettle();
        final continuePayment = find.byKey(
          const ValueKey('booking-policy-continue'),
        );
        await tester.ensureVisible(continuePayment);
        await tester.tap(continuePayment);
        await tester.pumpAndSettle();
      }

      await tester.tap(payButton.first);
      await tester.pumpAndSettle();
      expect(find.text('summary.priceUpdated'.tr), findsOneWidget);
      expect(find.text('AED 126.00'), findsWidgets);
      expect(policy, findsNothing);
      expect(packageOrders, isEmpty);
      expect(created, isEmpty);

      await acceptPolicy();
      expect(find.text('Temporary package snapshot failure'), findsOneWidget);
      expect(packageOrders.single.body['selections'], _packageSelections);
      expect(created, ['123']);
      expect(savedVisits, isEmpty);
      expect(paymentRequests, isEmpty);

      await acceptPolicy();
      expect(find.text('summary.priceUpdated'.tr), findsOneWidget);
      expect(find.text('AED 136.50'), findsWidgets);
      expect(packageOrders, hasLength(1));
      expect(savedVisits, isEmpty);
      expect(paymentRequests, isEmpty);

      await acceptPolicy();
      expect(find.text('Simulated verified payment'), findsOneWidget);
      expect(packageOrders, hasLength(1));
      expect(created, ['123']);
      expect(savedVisits, hasLength(1));
      expect(paymentRequests, hasLength(1));
    },
  );

  testWidgets('switching an existing customer blocks checkout writes', (
    tester,
  ) async {
    final api = await open(tester, mode: 'book');
    await Get.find<AuthController>().adopt(
      const Session(token: 'other', account: 'other'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Confirm & Pay Securely'), findsNothing);
    expect(api.posts, isEmpty);
    expect(
      find.text(
        'Your account changed. Reopen this booking from your current account.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a retry after saving the visit fails reuses the created order', (
    tester,
  ) async {
    final api = await open(tester, mode: 'book');
    api.failNextSave = true;
    Future<void> confirm() async {
      await tester.tap(find.text('Confirm & Pay Securely').first);
      await tester.pumpAndSettle();
      final consent = find.byType(CheckboxListTile);
      await tester.ensureVisible(consent);
      await tester.pumpAndSettle();
      await tester.tap(consent);
      await tester.pumpAndSettle();
      final continuePay = find.byKey(const ValueKey('booking-policy-continue'));
      await tester.ensureVisible(continuePay);
      await tester.pumpAndSettle();
      await tester.tap(continuePay);
      await tester.pumpAndSettle();
    }

    await confirm();
    expect(
      api.posts.where((p) => p.path == '/client/order/place'),
      hasLength(1),
    );
    expect(find.text('Temporary scheduling failure'), findsOneWidget);
    await confirm();
    expect(
      api.posts.where((p) => p.path == '/client/order/place'),
      hasLength(1),
    );
    expect(
      api.posts.where((p) => p.path == '/client/order/saveContactAddress'),
      hasLength(2),
    );
    expect(find.text('Simulated verified payment'), findsOneWidget);

    Get.back();
    await tester.pumpAndSettle();
    await confirm();
    expect(
      api.posts.where((p) => p.path == '/client/order/saveContactAddress'),
      hasLength(2),
    );
    expect(find.text('Simulated verified payment'), findsOneWidget);
  });

  testWidgets('a service voucher is rechecked and sent in the order request', (
    tester,
  ) async {
    final api = await open(tester, mode: 'book', voucher: _serviceVoucher);
    await tester.tap(find.text('Confirm & Pay Securely').first);
    await tester.pumpAndSettle();
    final verify = api.posts.singleWhere(
      (call) => call.path == '/client/coupon/verify',
    );
    expect(verify.body['couponCode'], _serviceVoucher.code);
    expect(verify.body['specValueIds'], [1001]);
    expect(
      api.posts.where((call) => call.path == '/client/order/place'),
      isEmpty,
    );
    final consent = find.byType(CheckboxListTile);
    await tester.ensureVisible(consent);
    await tester.pumpAndSettle();
    await tester.tap(consent);
    await tester.pumpAndSettle();
    final continuePay = find.byKey(const ValueKey('booking-policy-continue'));
    await tester.ensureVisible(continuePay);
    await tester.pumpAndSettle();
    await tester.tap(continuePay);
    await tester.pumpAndSettle();
    final place = api.posts.singleWhere(
      (call) => call.path == '/client/order/place',
    );
    expect(place.body['couponCode'], _serviceVoucher.code);
    expect(find.text('Simulated verified payment'), findsOneWidget);
  });

  testWidgets(
    'a promo code entered on the payment page is sent with the order',
    (tester) async {
      final api = await open(tester, mode: 'book');
      await tester.ensureVisible(find.text('Enter code'));
      expect(
        tester.getTopLeft(find.text('Enter code')).dy,
        lessThan(tester.getTopLeft(find.text('Subtotal')).dy),
      );
      await tester.tap(find.text('Enter code'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.hintText == 'Enter promo code',
        ),
        'mint10',
      );
      await tester.pump();
      await tester.tap(find.text('voucher.apply'.tr));
      await tester.pumpAndSettle();
      expect(find.text('MINT10'), findsOneWidget);
      expect(find.text('AED 94.50'), findsWidgets);
      expect(
        api.posts
            .singleWhere((call) => call.path == '/client/coupon/verify')
            .body,
        containsPair('couponCode', 'mint10'),
      );

      await tester.tap(find.text('Confirm & Pay Securely').first);
      await tester.pumpAndSettle();
      final consent = find.byType(CheckboxListTile);
      await tester.ensureVisible(consent);
      await tester.pumpAndSettle();
      await tester.tap(consent);
      await tester.pumpAndSettle();
      final continuePay = find.byKey(const ValueKey('booking-policy-continue'));
      await tester.ensureVisible(continuePay);
      await tester.pumpAndSettle();
      await tester.tap(continuePay);
      await tester.pumpAndSettle();
      final place = api.posts.singleWhere(
        (call) => call.path == '/client/order/place',
      );
      expect(place.body['couponCode'], _serviceVoucher.code);
      expect(find.text('Simulated verified payment'), findsOneWidget);
    },
  );

  testWidgets('an existing order applies the promo code before payment', (
    tester,
  ) async {
    final api = await open(tester, mode: 'pay');
    await tester.ensureVisible(find.text('Enter code'));
    await tester.tap(find.text('Enter code'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.hintText == 'Enter promo code',
      ),
      'mint10',
    );
    await tester.pump();
    await tester.tap(find.text('voucher.apply'.tr));
    await tester.pumpAndSettle();
    final coupon = api.posts.singleWhere(
      (call) => call.path == '/client/order/coupon',
    );
    expect(coupon.body['orderId'], 123);
    expect(coupon.body['couponCode'], 'mint10');
    expect(
      api.posts.where((call) => call.path == '/client/coupon/verify'),
      isEmpty,
    );
    expect(find.text('AED 94.50'), findsWidgets);
  });

  testWidgets('a voucher rejection stops before order or payment creation', (
    tester,
  ) async {
    final api = await open(tester, mode: 'book', voucher: _serviceVoucher);
    api.rejectVoucher = true;
    await tester.tap(find.text('Confirm & Pay Securely').first);
    await tester.pumpAndSettle();
    expect(find.text('This voucher code cannot be used.'), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(api.posts.map((call) => call.path), [
      '/client/product/sku',
      '/client/coupon/verify',
    ]);
  });

  for (final voucher in [null, _serviceVoucher]) {
    testWidgets('a changed payment amount needs another confirmation '
        '${voucher == null ? 'without' : 'with'} a voucher', (tester) async {
      final api = await open(tester, mode: 'book', voucher: voucher);
      api.paymentAmount = 96;
      Future<void> confirm() async {
        await tester.tap(find.text('Confirm & Pay Securely').first);
        await tester.pumpAndSettle();
        final consent = find.byType(CheckboxListTile);
        await tester.ensureVisible(consent);
        await tester.pumpAndSettle();
        await tester.tap(consent);
        await tester.pumpAndSettle();
        final continuePay = find.byKey(
          const ValueKey('booking-policy-continue'),
        );
        await tester.ensureVisible(continuePay);
        await tester.pumpAndSettle();
        await tester.tap(continuePay);
        await tester.pumpAndSettle();
      }

      await confirm();
      expect(find.text('summary.priceUpdated'.tr), findsOneWidget);
      expect(find.text('Simulated verified payment'), findsNothing);
      await confirm();
      expect(find.text('Simulated verified payment'), findsOneWidget);
      expect(
        api.posts.where((call) => call.path == '/client/order/place'),
        hasLength(1),
      );
    });
  }

  testWidgets('Stripe requires a verified payable amount before opening', (
    tester,
  ) async {
    final api = await open(tester, mode: 'book', voucher: _serviceVoucher);
    api.omitPaymentAmount = true;
    await tester.tap(find.text('Confirm & Pay Securely').first);
    await tester.pumpAndSettle();
    final consent = find.byType(CheckboxListTile);
    await tester.ensureVisible(consent);
    await tester.pumpAndSettle();
    await tester.tap(consent);
    await tester.pumpAndSettle();
    final continuePay = find.byKey(const ValueKey('booking-policy-continue'));
    await tester.ensureVisible(continuePay);
    await tester.pumpAndSettle();
    await tester.tap(continuePay);
    await tester.pumpAndSettle();
    expect(find.text('summary.quoteFailed'.tr), findsOneWidget);
    expect(find.text('Simulated verified payment'), findsNothing);
    expect(
      api.posts.where((call) => call.path == '/client/payment/create'),
      hasLength(1),
    );
  });

  testWidgets(
    'ordinary booking uses Stripe directly unless Tabby is explicitly enabled',
    (tester) async {
      final api = await open(tester, mode: 'book');
      api.tabbyAvailable = true;
      await tester.tap(find.text('Confirm & Pay Securely').first);
      await tester.pumpAndSettle();
      final consent = find.byType(CheckboxListTile);
      await tester.ensureVisible(consent);
      await tester.pumpAndSettle();
      await tester.tap(consent);
      await tester.pumpAndSettle();
      final continuePay = find.byKey(const ValueKey('booking-policy-continue'));
      await tester.ensureVisible(continuePay);
      await tester.pumpAndSettle();
      await tester.tap(continuePay);
      await tester.pumpAndSettle();

      if (AppConfig.tabbyEnabled) {
        expect(find.text('Pay later with Tabby'), findsOneWidget);
        expect(
          api.posts.any((call) => call.path == '/client/payment/create'),
          isFalse,
        );
        await tester.tap(find.text('Pay later with Tabby'));
        await tester.pumpAndSettle();
        expect(find.text('pay.tabbyRejected'.tr), findsOneWidget);
        expect(
          api.posts
              .singleWhere((call) => call.path.endsWith('/tabby/session'))
              .body,
          {'orderId': '123', 'surface': 'app'},
        );

        await tester.tap(find.text('Card or mobile wallet'));
        await tester.pumpAndSettle();
      } else {
        expect(api.tabbyChecks, 0);
        expect(
          api.posts.where((call) => call.path.contains('/tabby/')),
          isEmpty,
        );
        expect(find.textContaining('Tabby'), findsNothing);
      }
      expect(find.text('Simulated verified payment'), findsOneWidget);
      expect(
        api.posts.where((call) => call.path == '/client/payment/create'),
        hasLength(1),
      );
      expect(
        api.posts.where((call) => call.path == '/client/order/place'),
        hasLength(1),
      );
    },
  );

  testWidgets('the last same-day time expires while checkout stays open', (
    tester,
  ) async {
    var clock = DateTime.utc(2026, 12, 17, 14); // 18:00 in Dubai
    final api = await open(
      tester,
      mode: 'book',
      free: true,
      heldSlots: true,
      serviceDay: dubaiToday(clock),
      timeRange: 29,
      now: () => clock,
    );
    const closingTime = [
      {'time': '20:00', 'timeRange': 29, 'available': true},
    ];
    api.slotRequests.single.complete(closingTime);
    await tester.pump();
    expect(find.text('20:00'), findsOneWidget);
    clock = clock.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(api.slotRequests, hasLength(2));
    api.slotRequests.last.complete(closingTime);
    await tester.pump();
    expect(api.slotQueries.last?['serviceTime'], '2026-12-18');
    api.slotRequests.last.complete([
      {'time': '09:00', 'timeRange': 7, 'available': true},
    ]);
    await tester.pumpAndSettle();
    expect(find.text('20:00'), findsNothing);
    expect(find.text('2026-12-18'), findsOneWidget);
    expect(find.text('09:00'), findsOneWidget);
    expect(api.posts, isEmpty);
  });

  testWidgets('free service automatically shows the earliest bookable time', (
    tester,
  ) async {
    final clock = DateTime.utc(2026, 12, 17, 14, 27);
    final today = dubaiToday(clock);
    final tomorrow = _stamp(DateTime(today.year, today.month, today.day + 1));
    final api = await open(
      tester,
      now: () => clock,
      mode: 'book',
      language: 'zh',
      free: true,
      serviceDay: today,
      timeRange: null,
      heldSlots: true,
    );
    api.slotRequests.single.complete([
      {'time': '00:00', 'timeRange': 1, 'available': true},
      {'time': '20:00', 'timeRange': 29, 'available': false},
    ]);
    await tester.pump();
    expect(api.slotQueries.map((q) => q?['serviceTime']), [
      _stamp(today),
      tomorrow,
    ]);
    expect(find.text('confirm.findNextDate'.tr), findsNothing);
    expect(find.text('checkout.noTimes'.tr), findsNothing);
    final button = find.widgetWithText(FilledButton, 'confirm.title'.tr);
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    const slots = [
      {'time': '14:00', 'timeRange': 17, 'available': true},
      {'time': '09:00', 'timeRange': 7, 'available': false},
      {'time': '09:30', 'timeRange': 8, 'avaiable': true},
    ];
    api.slotRequests.last.complete(slots);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byIcon(Icons.access_time),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text(tomorrow), findsOneWidget);
    expect(find.text('09:30'), findsOneWidget);
    expect(find.text('confirm.findNextDate'.tr), findsNothing);
    expect(find.text('checkout.noTimes'.tr), findsNothing);
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
    expect(api.posts, isEmpty);
    await savePreview(tester, 'next-available-zh');
    await confirmFree(tester);
    expect(api.slotQueries, hasLength(3));
    expect(api.slotQueries.last?['serviceTime'], tomorrow);
    api.slotRequests.last.complete(slots);
    await tester.pumpAndSettle();
    final saved = api.posts
        .singleWhere((p) => p.path == '/client/order/saveContactAddress')
        .body;
    expect(saved['serviceTime'], tomorrow);
    expect(saved['timeRange'], 8);
    expect(find.byType(ConfirmedPage), findsOneWidget);
  });

  testWidgets(
    'empty today checks nearby dates and stops at the first open day',
    (tester) async {
      final today = dubaiToday();
      final api = await open(tester, heldSlots: true, serviceDay: today);
      api.slotRequests.single.complete([]);
      await tester.pump();
      expect(api.slotRequests, hasLength(2));
      api.slotRequests[1].complete([]);
      await tester.pump();
      expect(api.slotRequests, hasLength(3));
      api.slotRequests[2].complete([
        {'time': '12:00', 'timeRange': 12, 'available': true},
        {'time': '14:00', 'timeRange': 17, 'available': true},
      ]);
      await tester.pumpAndSettle();
      expect(api.slotRequests, hasLength(3));
      expect(
        find.text(_stamp(DateTime(today.year, today.month, today.day + 2))),
        findsOneWidget,
      );
      await tester.ensureVisible(find.byIcon(Icons.access_time));
      await tester.pump();
      expect(find.text('12:00'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.access_time));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, '14:00'));
      await tester.pumpAndSettle();
      expect(find.text('14:00'), findsOneWidget);
      expect(find.text('12:00'), findsNothing);
      expect(api.posts, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a failed day is retried without skipping it or claiming it is full',
    (tester) async {
      final today = dubaiToday();
      final api = await open(
        tester,
        mode: 'book',
        heldSlots: true,
        serviceDay: today,
      );
      api.slotRequests.single.complete([]);
      await tester.pump();
      api.slotRequests.last.complete([]);
      await tester.pump();
      api.slotRequests.last.completeError(ApiException('offline'));
      await tester.pumpAndSettle();
      expect(api.slotRequests, hasLength(3));
      expect(find.text('confirm.nextDateFailed'.tr), findsOneWidget);
      expect(find.text('checkout.noTimes'.tr), findsNothing);
      final retry = find.text('confirm.refreshTimes'.tr);
      await tester.ensureVisible(retry);
      await tester.pumpAndSettle();
      await tester.tap(retry);
      await tester.pump();
      expect(api.slotQueries, hasLength(4));
      expect(api.slotQueries.last, api.slotQueries[2]);
      api.slotRequests.last.complete([
        {'time': '10:00', 'timeRange': 9, 'available': true},
      ]);
      await tester.pumpAndSettle();
      expect(find.text('10:00'), findsOneWidget);
      expect(find.text('confirm.nextDateFailed'.tr), findsNothing);
      expect(api.posts, isEmpty);
    },
  );

  testWidgets(
    'a last-minute sellout suggests the next day and requires new consent',
    (tester) async {
      final api = await open(tester, mode: 'book', free: true, heldSlots: true);
      api.slotRequests.single.complete([
        {'time': '11:00', 'timeRange': 11, 'available': true},
      ]);
      await tester.pumpAndSettle();
      await confirmFree(tester);
      final firstDay = api.slotQueries.first?['serviceTime'];
      expect(api.slotQueries.last?['serviceTime'], firstDay);
      api.slotRequests.last.complete([]);
      await tester.pump();
      final next = _stamp(dubaiToday().add(const Duration(days: 3)));
      expect(api.slotQueries.map((q) => q?['serviceTime']), [
        firstDay,
        firstDay,
        next,
      ]);
      api.slotRequests.last.complete([
        {'time': '09:30', 'timeRange': 8, 'available': true},
      ]);
      await tester.pumpAndSettle();
      expect(find.text('confirm.slotChanged'.tr), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byIcon(Icons.access_time),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(next), findsOneWidget);
      expect(find.text('09:30'), findsOneWidget);
      expect(api.posts.map((p) => p.path), ['/client/product/sku']);
      expect(find.byType(ConfirmedPage), findsNothing);
    },
  );

  testWidgets('next date search stops after seven empty days', (tester) async {
    final today = dubaiToday();
    final api = await open(tester, heldSlots: true, serviceDay: today);
    api.slotRequests.single.complete([]);
    await tester.pump();
    for (var offset = 1; offset <= 7; offset++) {
      expect(api.slotRequests, hasLength(offset + 1));
      api.slotRequests[offset].complete([]);
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(api.slotRequests, hasLength(8));
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Add to cart'),
          )
          .onPressed,
      isNull,
    );
    expect(find.text(_stamp(today)), findsOneWidget);
    final lastDay = _stamp(DateTime(today.year, today.month, today.day + 7));
    expect(
      find.text('No times are open through $lastDay. Choose another date.'),
      findsOneWidget,
    );
    final more = find.text('confirm.findNextDate'.tr);
    await tester.ensureVisible(more);
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pump();
    final eighth = _stamp(DateTime(today.year, today.month, today.day + 8));
    expect(api.slotQueries.last?['serviceTime'], eighth);
    api.slotRequests.last.complete([
      {'time': '09:00', 'timeRange': 7, 'available': true},
    ]);
    await tester.pumpAndSettle();
    expect(find.text(eighth), findsOneWidget);
    expect(find.text('09:00'), findsOneWidget);
    expect(more, findsNothing);
    expect(api.posts, isEmpty);
  });

  testWidgets('late automatic suggestion cannot replace the newly chosen day', (
    tester,
  ) async {
    final api = await open(tester, heldSlots: true);
    expect(api.slotRequests, hasLength(1));
    api.slotRequests.single.complete([]);
    await tester.pump();
    expect(api.slotRequests, hasLength(2));
    await tester.ensureVisible(find.byIcon(Icons.calendar_today_outlined));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.calendar_today_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final next = dubaiToday().add(const Duration(days: 5));
    Navigator.of(tester.element(find.byType(DatePickerDialog))).pop(next);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(api.slotRequests, hasLength(3));
    api.slotRequests[2].complete([
      {'time': '12:00', 'timeRange': 12, 'available': true},
    ]);
    await tester.pumpAndSettle();
    api.slotRequests[1].complete([
      {'time': '11:00', 'timeRange': 11, 'available': true},
    ]);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byIcon(Icons.access_time));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.access_time));
    await tester.pumpAndSettle();
    expect(find.text('12:00'), findsOneWidget);
    expect(find.text('11:00'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'verified payment shows the booked visit and opens its exact order',
    (tester) async {
      final native = _FakeNativePayment();
      Get.put<NativePayment>(native);
      final api = await open(tester, mode: 'pay', usePaymentPage: true);
      await tester.tap(find.text('Confirm & Pay Securely').first);
      await tester.pumpAndSettle();
      final review = find.byType(BottomSheet);
      expect(
        find.descendant(of: review, matching: find.text('Fixture service')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: review,
          matching: find.textContaining('11:00 · Dubai time'),
        ),
        findsOneWidget,
      );
      final consent = find.byType(CheckboxListTile);
      await tester.ensureVisible(consent);
      await tester.pumpAndSettle();
      await tester.tap(consent);
      await tester.pumpAndSettle();
      final continuePay = find.byKey(const ValueKey('booking-policy-continue'));
      await tester.ensureVisible(continuePay);
      await tester.pumpAndSettle();
      await tester.tap(continuePay);
      await tester.pumpAndSettle();
      expect(
        api.posts
            .firstWhere(
              (call) => call.path == '/client/order/saveContactAddress',
            )
            .body['packageSkuId'],
        1001,
      );
      expect(find.byType(PaymentPage), findsOneWidget);
      expect(find.text('Stripe Payment'), findsOneWidget);
      expect(native.attempts, 1);
      expect(find.byType(PaymentPage), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Pay'))
            .onPressed,
        isNull,
      );
      native.reading = const PaymentStatus(
        'pi_test',
        PaymentPhase.succeeded,
        amountMinor: 10500,
        currency: 'aed',
      );
      await tester.tap(find.text('Check status'));
      await tester.pumpAndSettle();
      expect(find.text('Payment successful'), findsOneWidget);
      expect(find.text('pay.bookingSyncing'.tr), findsNothing);
      expect(
        find.text('Payment received. We are arranging your service.'),
        findsOneWidget,
      );
      expect(find.text('Your booking is confirmed.'), findsNothing);
      expect(find.text('HX123'), findsOneWidget);
      expect(find.text('AED 105.00'), findsOneWidget);
      expect(find.text('Home cleaning'), findsOneWidget);
      expect(find.textContaining('11:00-12:00'), findsOneWidget);
      expect(find.textContaining('Dubai Marina'), findsOneWidget);
      await tester.ensureVisible(find.text('View booking'));
      await tester.tap(find.text('View booking'));
      await tester.pumpAndSettle();
      expect(find.text('HX123'), findsOneWidget);
      expect(api.detailQuery, {'orderId': '123'});
      expect(tester.takeException(), isNull);
    },
  );
}

class _FakeNativePayment implements NativePayment {
  PaymentStatus reading = const PaymentStatus(
    'pi_test',
    PaymentPhase.ready,
    amountMinor: 10500,
    currency: 'aed',
  );
  int attempts = 0;

  @override
  Future<PaymentStatus> status(PaymentLaunch launch) async => reading;

  @override
  Future<bool> present(
    PaymentLaunch launch,
    Session session,
    int revision,
  ) async {
    attempts++;
    reading = const PaymentStatus('pi_unrelated', PaymentPhase.succeeded);
    return true;
  }

  @override
  Future<bool> authenticate(
    PaymentLaunch launch,
    Session session,
    int revision,
  ) async => true;

  @override
  Future<void> allowCardReuse(
    String paymentMethodId,
    Session session,
    int revision,
  ) async {}
}

class _Book extends AddressBook {
  _Book(super.store);
  @override
  Future<void> syncRemote() async {}
}

class _CheckoutApi extends ApiClient {
  _CheckoutApi({this.heldSlots = false, this.quoteTotal = 105});
  final bool heldSlots;
  num quoteTotal;
  bool failNextSave = false;
  bool failNextAddress = false;
  bool failNextPackageSnapshot = false;
  bool rejectVoucher = false;
  bool tabbyAvailable = false;
  int tabbyChecks = 0;
  bool omitPaymentAmount = false;
  bool zeroConfirmed = false;
  bool _orderHasVoucher = false;
  List<Object>? addressResponses;
  num? paymentAmount;
  num? packageSnapshotTotal;
  bool orderAmountOnly = false;
  final slotRequests = <Completer<dynamic>>[];
  final slotQueries = <Map<String, dynamic>?>[];
  final posts = <({String path, Map<String, dynamic> body})>[];
  final add = Completer<dynamic>();
  Map<String, dynamic>? detailQuery;

  @override
  Future<dynamic> postForSession(
    String path,
    Map<String, dynamic> body, {
    required Session session,
    required int revision,
  }) async {
    expect(session, same(Get.find<AuthController>().session.value));
    expect(revision, Get.find<AuthController>().revision);
    if (path == '/client/payment/issue') return null;
    if (path.startsWith('/client/cart/') ||
        path == '/client/payment/create' ||
        path == '/client/order/placePackage') {
      return post(path, body);
    }
    posts.add((path: path, body: body));
    if (path == '/client/payment/tabby/session') {
      return {'status': 'rejected'};
    }
    if (path == '/client/order/place') {
      _orderHasVoucher = body['couponCode'] != null;
      return 123;
    }
    if (path == '/client/order/coupon') {
      final code = '${body['couponCode'] ?? ''}'.trim();
      _orderHasVoucher = code.isNotEmpty;
      if (code.isEmpty) {
        return {
          'couponCode': '',
          'discountAmount': 0,
          'amountWithoutTax': 100,
          'taxAmount': 5,
          'amountWithTax': 105,
        };
      }
      return {
        'couponCode': _serviceVoucher.code,
        'discountAmount': _serviceVoucher.discount,
        'amountWithoutTax': _serviceVoucher.subtotal,
        'taxAmount': _serviceVoucher.tax,
        'amountWithTax': _serviceVoucher.total,
      };
    }
    expect(path, '/client/coupon/verify');
    return {
      'usable': !rejectVoucher,
      'couponCode': _serviceVoucher.code,
      'discountAmount': _serviceVoucher.discount,
      'payableWithoutTax': _serviceVoucher.subtotal,
      'payableTax': _serviceVoucher.tax,
      'payableWithTax': _serviceVoucher.total,
    };
  }

  @override
  Future<dynamic> getForSession(
    String path, {
    required Session session,
    required int revision,
    Map<String, dynamic>? query,
  }) async {
    if (path == '/client/payment/tabby/availability') {
      tabbyChecks++;
      expect(query, {'orderId': '123'});
      return {'available': tabbyAvailable, 'active': false};
    }
    return get(path, query: query);
  }

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) {
    if (path == '/client/address/list' && addressResponses != null) {
      return Future.value(addressResponses!.removeAt(0));
    }
    if (path.endsWith('availableSelectTime')) {
      final result = Completer<dynamic>();
      slotRequests.add(result);
      slotQueries.add(query);
      if (!heldSlots) {
        result.complete([
          {'time': '11:00', 'timeRange': 11, 'available': true},
        ]);
      }
      return result.future;
    }
    if (path == '/client/package/detail/5') {
      return Future.value({
        'id': 5,
        'items': [
          {
            ..._packageItem,
            'skuOptions': [
              {'skuId': 1001},
            ],
          },
        ],
      });
    }
    if (path == '/client/order/detail') {
      detailQuery = query;
      if (orderAmountOnly) {
        return Future.value({
          'orderId': 123,
          'orderNo': 'HX123',
          'status': 0,
          'packageOrder': true,
          'orderAmount': quoteTotal,
          'packageSnapshot': {
            'packageId': 5,
            'items': [
              {..._packageItem, 'chosenSkuId': 1001},
            ],
          },
        });
      }
      if (packageSnapshotTotal case final total?) {
        if (failNextPackageSnapshot) {
          failNextPackageSnapshot = false;
          return Future.error(
            ApiException('Temporary package snapshot failure'),
          );
        }
        final subtotal = total / 1.05;
        return Future.value({
          'orderId': 123,
          'orderNo': 'HX123',
          'status': 0,
          'packageOrder': true,
          'packageSnapshot': {
            'packageId': 5,
            'items': [
              {..._packageItem, 'chosenSkuId': 1001},
            ],
          },
          'amountWithoutTax': subtotal,
          'taxAmount': total - subtotal,
          'amountWithTax': total,
        });
      }
      return Future.value({
        'orderId': 123,
        'orderNo': 'HX123',
        'spuName': 'Home cleaning',
        'orderAmount': '105.00',
        'statusName': 'Confirmed',
        'serviceDateTime': '${_stamp(dubaiToday())} 11:00-12:00',
        'serviceTimeDisplay': 'Date only',
        'serviceAddress': 'Dubai Marina',
      });
    }
    return Future.value(<dynamic>[]);
  }

  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    posts.add((path: path, body: body));
    if (path == '/client/product/sku') {
      return {
        if (quoteTotal == 0) 'totalOriginalPrice': 280,
        if (quoteTotal == 0) 'totalOriginalPriceWithTax': 294,
        'totalPrice': quoteTotal / 1.05,
        'totalTaxPrice': quoteTotal - quoteTotal / 1.05,
        'totalPriceWithTax': quoteTotal,
      };
    }
    if (path == '/client/package/price') {
      return {
        if (quoteTotal == 0) 'originalPrice': 280,
        'salePrice': quoteTotal / 1.05,
        'taxPrice': quoteTotal - quoteTotal / 1.05,
        'totalPriceWithTax': quoteTotal,
      };
    }
    if (path == '/client/address/add') {
      if (failNextAddress) {
        failNextAddress = false;
        throw ApiException('Temporary address failure');
      }
      return 1002;
    }
    if (path == '/client/order/place' || path == '/client/order/placePackage') {
      return 123;
    }
    if (path == '/client/order/saveContactAddress' && failNextSave) {
      failNextSave = false;
      throw ApiException('Temporary scheduling failure');
    }
    if (path == '/client/cart/add') return add.future;
    if (path == '/client/payment/create' && zeroConfirmed) {
      return {
        'orderId': 123,
        'paymentMethod': 'ZERO_PRICE',
        'amount': '0.00',
        'paid': true,
      };
    }
    if (path == '/client/order/pay') {
      return {'clientSecret': 'pi_test_secret_fixture'};
    }
    return {
      'clientSecret': 'pi_test_secret_fixture',
      if (path == '/client/payment/create' && !omitPaymentAmount)
        'amount':
            paymentAmount ??
            (_orderHasVoucher ? _serviceVoucher.total : quoteTotal),
    };
  }
}

const _packageSelections = [
  {'packageItemId': 11, 'spuId': 101, 'skuId': 1001},
];

const _packageItem = {
  'packageItemId': 11,
  'spuId': 101,
  'bindType': 1,
  'redeemTimes': 2,
  'spuNameI18n': {'en': 'Home cleaning'},
};

const _serviceVoucher = VoucherQuote(
  code: 'MINT10',
  discount: 10.50,
  subtotal: 90,
  tax: 4.50,
  total: 94.50,
);

String _stamp(DateTime day) =>
    '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
