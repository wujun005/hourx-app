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
import 'package:hourx_app/bootstrap.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/core/widgets/booking_detail_widgets.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/booking/visit_flow.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/commerce/voucher_quote.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/services/live_detail_view.dart';
import 'package:hourx_app/features/services/service_detail_page.dart';
import 'package:hourx_app/features/shell/shell_controller.dart';

class _QuoteApi extends ApiClient {
  final paths = <String>[];
  final selections = <Map<String, dynamic>>[];
  Set<String>? offers;
  bool free = false;
  Map<String, dynamic>? productDetail;
  Completer<dynamic>? pendingQuote;
  bool discounted = false;
  final voucherRequests = <Map<String, dynamic>>[];

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async =>
      path == '/client/product/detail/700' ? productDetail : [];

  @override
  Future<dynamic> postForSession(
    String path,
    Map<String, dynamic> body, {
    required Session session,
    required int revision,
  }) async {
    expect(path, '/client/coupon/verify');
    voucherRequests.add(body);
    return {
      'usable': true,
      'couponCode': 'MINT10',
      'discountAmount': '10',
      'payableWithoutTax': '92.60',
      'payableTax': '4.53',
      'payableWithTax': '97.13',
    };
  }

  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    paths.add(path);
    selections.add(body);
    if (pendingQuote != null) return pendingQuote!.future;
    if (offers?.contains((body['specValueIds'] as List).join(',')) == false) {
      return {'valid': false};
    }
    return {
      'skuId': 901,
      if (discounted) ...{'originalPrice': '130', 'price': '90'},
      'totalPrice': free ? 0 : 100,
      'totalTaxPrice': free ? 0 : 7.13,
      'totalPriceWithTax': free ? 0 : 107.13,
    };
  }
}

class _DetailCatalog extends RemoteCatalogRepository {
  _DetailCatalog(super.api);

  @override
  Future<LiveProduct?> product(String id, {bool force = false}) async =>
      _product;
}

const _fixedName = {
  'en': 'Materials supplied',
  'zh': '包含服务材料',
  'ar': 'تشمل مواد التنظيف',
};

const _product = LiveProduct(
  id: '700',
  nameI18n: {
    'en': 'Home cleaning with your preferred service options',
    'zh': '家庭清洁服务，可按需选择上门规格',
    'ar': 'خدمة تنظيف المنزل مع خيارات الخدمة المناسبة لك',
  },
  summary:
      'Full service introduction remains available in the service details.',
  descriptionHtml: '<p>Professional cleaning with the selected staff, time and materials. The full service description remains visible without truncation.</p>',
  contentHtml: '<p>Cleaning and the selected supplies.</p>',
  noticeHtml: '<p>Please prepare access to the property.</p>',
  includes: [],
  notice: '',
  images: [],
  minPrice: 200,
  specs: [
    SpecGroup(
      id: '10',
      nameI18n: {'en': 'Materials', 'zh': '材料', 'ar': 'المواد'},
      options: [
        SpecOption(
          id: '11',
          nameI18n: _fixedName,
          remark: 'Includes all necessary products and equipment for the selected service.',
        ),
      ],
    ),
    SpecGroup(
      id: '20',
      nameI18n: {'en': 'Home size', 'zh': '房屋大小', 'ar': 'حجم المنزل'},
      options: [
        SpecOption(
          id: '21',
          nameI18n: {'en': '2 BHK', 'zh': '两居室', 'ar': 'غرفتا نوم'},
        ),
        SpecOption(
          id: '22',
          nameI18n: {'en': '4 BHK', 'zh': '四居室', 'ar': 'أربع غرف نوم'},
          remark: 'Large properties retain their full service scope and are still selectable.',
        ),
      ],
    ),
  ],
  addons: [
    AddonOption(
      id: '31',
      nameI18n: {'en': 'Window cleaning', 'zh': '窗户清洁', 'ar': 'تنظيف النوافذ'},
      price: 20,
      unit: 'window',
    ),
  ],
  addonGroups: [
    AddonGroup(
      id: '30',
      nameI18n: {'en': 'Extras', 'zh': '附加服务', 'ar': 'إضافات'},
      options: [
        AddonOption(
          id: '31',
          nameI18n: {
            'en': 'Window cleaning',
            'zh': '窗户清洁',
            'ar': 'تنظيف النوافذ',
          },
          price: 20,
          unit: 'window',
        ),
      ],
    ),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(Get.reset);

  setUpAll(() async {
    for (final (family, file) in [
      ('Inter', 'assets/fonts/InterLatin.ttf'),
      ('Manrope', 'assets/fonts/Manrope.ttf'),
      ('Noto Sans Arabic', 'assets/fonts/NotoSansArabic.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(file))).load();
    }
    // Local preview QA may use an installed CJK fallback; tests/CI need no system font.
    if (const bool.fromEnvironment('UPDATE_UI_PREVIEWS')) {
      final cjkFont = File('/System/Library/Fonts/STHeiti Light.ttc');
      if (Platform.isMacOS && await cjkFont.exists()) {
        final bytes = await cjkFont.readAsBytes();
        await (FontLoader(
          'Heiti SC',
        )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
      }
    }
  });

  Future<({VisitFlow flow, _QuoteApi api, List<int> actions})> open(
    WidgetTester tester, {
    String language = 'en',
    double width = 390,
    double scale = 1.4,
    bool quoted = true,
    bool fixedSelected = true,
    bool pushedDetail = false,
    bool discounted = false,
    Set<String>? offers,
    bool free = false,
    LiveProduct product = _product,
    ServiceOffering? listing,
    bool signedIn = false,
    ValueChanged<VoucherQuote?>? onVoucher,
  }) async {
    Get.testMode = true;
    registerDependencies(MemoryStore({LocaleController.storageKey: language}));
    if (signedIn) {
      await Get.find<AuthController>().adopt(
        const Session(token: 'fixture', account: 'test'),
      );
    }
    final api = _QuoteApi()
      ..discounted = discounted
      ..offers = offers
      ..free = free;
    Get.replace<ApiClient>(api);
    final flow = Get.find<VisitFlow>();
    flow.beginService(
      const ServiceOffering(
        id: '700',
        categoryId: 'cleaning',
        nameKey: '',
        summaryKey: '',
        detailKey: '',
        timeKey: '',
        priceFromAed: 200,
        includeKeys: [],
      ),
    );
    if (quoted) {
      flow.useProduct(product);
      expect(await flow.ensureQuote(), isTrue);
    } else {
      flow.product = product;
      flow.specChoice.assignAll({'20': '21', if (fixedSelected) '10': '11'});
    }
    final actions = [0, 0];
    final detail = LiveDetailView(
      product: product,
      listing: listing,
      flow: flow,
      onCart: () async {
        actions[0]++;
      },
      onBook: (voucher) async {
        actions[1]++;
        onVoucher?.call(voucher);
      },
    );
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      GetMaterialApp(
        translations: AppTranslations(),
        locale: Locale(language),
        supportedLocales: const [Locale('en'), Locale('zh'), Locale('ar')],
        fallbackLocale: const Locale('en'),
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: RepaintBoundary(
            key: const ValueKey('live-service-preview'),
            child: child!,
          ),
        ),
        home: pushedDetail
            ? const Scaffold(
                body: Text(
                  'Underlying screen',
                  key: ValueKey('underlying-screen'),
                ),
              )
            : detail,
      ),
    );
    await tester.pumpAndSettle();
    if (pushedDetail) {
      unawaited(
        tester
            .state<NavigatorState>(find.byType(Navigator))
            .push(MaterialPageRoute<void>(builder: (_) => detail)),
      );
      await tester.pumpAndSettle();
    }
    return (flow: flow, api: api, actions: actions);
  }

  final options = find.byKey(const ValueKey('service-inline-options'));
  final addons = find.byKey(const ValueKey('service-inline-addons'));
  final book = find.byKey(const ValueKey('service-open-book'));
  final cart = find.byKey(const ValueKey('service-open-cart'));
  final removedSheet = find.byKey(const ValueKey('service-options-sheet'));

  Finder detailScroll() => find
      .descendant(
        of: find.byKey(const ValueKey('service-content-scroll')),
        matching: find.byType(Scrollable),
      )
      .first;

  Future<void> show(WidgetTester tester, Finder finder) async {
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(finder, 160, scrollable: detailScroll());
    }
    await Scrollable.ensureVisible(tester.element(finder), alignment: .3);
    await tester.pumpAndSettle();
  }

  for (final (configured, expected, hasSpecChoices) in [
    ('  Mattress Size and Quantity  ', 'Mattress Size and Quantity', false),
    ('Choose extras', 'Choose extras', true),
    ('   ', 'Optional Add-ons', true),
    (null, 'Optional Add-ons', false),
  ]) {
    testWidgets('service add-ons heading for API title "$configured"', (
      tester,
    ) async {
      final api = _QuoteApi()
        ..productDetail = {
          'nameI18n': {'en': 'Mattress Cleaning Service'},
          'attachModuleTitle': ?configured,
          if (hasSpecChoices)
            'specBindings': [
              {
                'specTypeId': 10,
                'specValueIds': [11, 12],
              },
            ],
          'attachBindings': [
            {
              'attachTypeId': 30,
              'attachValueIds': [31],
            },
          ],
          'attachTypeNameI18n': {
            '30': {'en': 'Select Mattress Size'},
          },
          'attachValueNameI18n': {
            '31': {'en': 'Single Mattress'},
          },
          'attachValuePriceMap': {'31': 70},
        };
      final repository = RemoteCatalogRepository(api);
      addTearDown(repository.dispose);
      final product = (await repository.product('700'))!;

      await open(tester, product: product);
      await show(tester, addons);
      expect(find.text(expected), findsOneWidget);
      if (hasSpecChoices) {
        await tester.tap(addons);
        await tester.pumpAndSettle();
      }
      expect(find.text('Select Mattress Size'), findsOneWidget);
    });
  }

  testWidgets('add-on-only services show the choices without a dropdown', (
    tester,
  ) async {
    const product = LiveProduct(
      id: '700',
      nameI18n: {'en': 'Mattress Cleaning'},
      summary: 'Mattress cleaning',
      includes: [],
      notice: '',
      images: [],
      specs: [
        SpecGroup(
          id: '10',
          nameI18n: {'en': 'Mattress Cleaning Service'},
          options: [
            SpecOption(
              id: '11',
              nameI18n: {'en': 'Standard Mattress Cleaning'},
            ),
          ],
        ),
      ],
      addons: [
        AddonOption(
          id: '31',
          nameI18n: {'en': 'Stain treatment'},
          price: 20,
          unit: 'item',
        ),
      ],
    );
    await open(tester, product: product, quoted: false, scale: 1);
    expect(find.byType(ExpansionTile), findsNothing);
    await show(tester, find.text('Stain treatment'));
    expect(find.text('Optional Add-ons'), findsOneWidget);
    expect(find.text('Stain treatment'), findsOneWidget);
    expect(find.byIcon(Icons.add), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the legacy detail header goes back to the selected tab', (
    tester,
  ) async {
    await open(tester, pushedDetail: true);
    final shell = Get.put(ShellController())..go(2);

    expect(find.byTooltip('nav.cart'.tr).hitTestable(), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back_ios_new));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('underlying-screen')), findsOneWidget);
    expect(shell.index.value, 2);
  });

  testWidgets('legacy detail uses the current listing price before VAT', (
    tester,
  ) async {
    await open(
      tester,
      quoted: false,
      listing: const ServiceOffering(
        id: '700',
        categoryId: 'cleaning',
        nameKey: '',
        summaryKey: '',
        detailKey: '',
        timeKey: '',
        priceFromAed: 72,
        compareAtAed: 90,
        includeKeys: [],
      ),
    );
    expect(find.text('From AED 72.00'), findsOneWidget);
    expect(find.text('AED 200.00'), findsNothing);
    expect(
      tester.widget<Text>(find.text('AED 90.00')).style?.decoration,
      TextDecoration.lineThrough,
    );
    expect(find.text('flow.exclVat'.tr), findsWidgets);
  });

  testWidgets('sticky bar shows actual savings and the quoted total', (
    tester,
  ) async {
    final state = await open(tester, width: 320, scale: 2, discounted: true);
    expect(find.text('Save AED 40.00 before VAT'), findsOneWidget);
    expect(find.text('AED 107.13'), findsOneWidget);
    expect(book.hitTestable(), findsOneWidget);

    state.api.discounted = false;
    state.flow.changeQty('31', 1);
    await tester.pump();
    expect(find.text('Save AED 40.00 before VAT'), findsNothing);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.text('Save AED 40.00 before VAT'), findsNothing);
    expect(state.flow.quotedTotal.value, 107.13);
    expect(tester.takeException(), isNull);
  });

  testWidgets('service options leave the promo code for the payment page', (
    tester,
  ) async {
    VoucherQuote? forwarded;
    var forwardedCount = 0;
    final state = await open(
      tester,
      signedIn: true,
      onVoucher: (quote) {
        forwardedCount++;
        forwarded = quote;
      },
    );
    expect(find.text('voucher.add'.tr), findsNothing);
    await tester.tap(book);
    await tester.pumpAndSettle();
    expect(forwardedCount, 1);
    expect(forwarded, isNull);
    expect(state.api.voucherRequests, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'section links appear after the gallery and scroll within one page',
    (tester) async {
      await open(tester, scale: 1);
      Finder key(String name) => find.byKey(ValueKey('service-content-$name'));
      final scroll = key('scroll');
      final navigation = key('navigation');
      expect(navigation, findsNothing);
      expect(key('section-3'), findsOneWidget);

      await tester.drag(scroll, const Offset(0, -310));
      await tester.pumpAndSettle();
      expect(navigation, findsOneWidget);
      final navigationTop = tester.getTopLeft(navigation).dy;
      void expectSelected(int index) => expect(
        find.ancestor(
          of: key('$index'),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && widget.properties.selected == true,
          ),
        ),
        findsOneWidget,
      );
      expectSelected(0);

      for (final index in [1, 3, 2, 0]) {
        final tab = key('$index');
        await tester.ensureVisible(tab);
        await tester.pumpAndSettle();
        await tester.tap(tab);
        await tester.pumpAndSettle();
        expectSelected(index);
        expect(tester.getTopLeft(navigation).dy, navigationTop);
        expect(
          tester.getTopLeft(key('section-$index')).dy,
          closeTo(tester.getBottomLeft(navigation).dy + 8, 1),
        );
      }

      // Scrolling the document independently updates the selected link.
      final vertical = find
          .descendant(of: scroll, matching: find.byType(Scrollable))
          .first;
      final position = tester.state<ScrollableState>(vertical).position;
      final distance =
          tester.getTopLeft(key('section-2')).dy -
          tester.getTopLeft(key('section-0')).dy;
      position.jumpTo(position.pixels + distance + 12);
      await tester.pumpAndSettle();
      expectSelected(2);
      expect(key('section-0'), findsOneWidget);
      expect(key('section-3'), findsOneWidget);
      expect(find.byKey(const ValueKey('service-open-book')), findsOneWidget);

      await tester.drag(scroll, const Offset(0, 1800));
      await tester.pumpAndSettle();
      expect(navigation, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final language in ['en', 'ar']) {
    testWidgets(
      'priced specs stay in the booking options in $language without repeating them under Included',
      (tester) async {
        final priced = LiveProduct(
          id: _product.id,
          nameI18n: _product.nameI18n,
          summary: _product.summary,
          includes: _product.includes,
          notice: _product.notice,
          images: _product.images,
          specs: [
            const SpecGroup(
              id: '10',
              nameI18n: {'en': 'Supplies', 'ar': 'المواد'},
              priced: true,
              options: [
                SpecOption(
                  id: '11',
                  nameI18n: {'en': 'All materials', 'ar': 'جميع المواد'},
                  price: 12.5,
                ),
              ],
            ),
            _product.specs[1],
          ],
          addons: _product.addons,
          addonGroups: _product.addonGroups,
        );
        await open(
          tester,
          language: language,
          product: priced,
          width: 320,
          scale: 2,
        );
        final selected = find.byType(BookingDetailFixedOption);
        await show(tester, selected);
        expect(
          tester.widget<BookingDetailFixedOption>(selected).label,
          contains('+AED 12.50'),
        );
        final includes = find.byKey(const ValueKey('service-content-1'));
        await tester.scrollUntilVisible(
          includes,
          140,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(includes);
        await tester.pumpAndSettle();
        await tester.tap(includes);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('service-addon-price-list')), findsNothing);
        expect(find.text('detail.pricedAddon'.tr), findsNothing);
        expect(find.text('detail.regularAddon'.tr), findsNothing);
        expect(find.text('AED 20.00 / window'), findsNothing);
        expect(find.text('AED 107.13'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final language in ['en', 'zh', 'ar']) {
    for (final width in [320.0, 390.0]) {
      testWidgets(
        'live service uses server total and fits $language / $width / scale 1.4',
        (tester) async {
          final state = await open(tester, language: language, width: width);
          expect(tester.takeException(), isNull);
          expect(find.text('AED 107.13'), findsOneWidget);
          expect(find.text('${'flow.vat'.tr} AED 7.13'), findsOneWidget);
          expect(find.text('AED 105.00'), findsNothing);
          final back = find.byIcon(Icons.arrow_back_ios_new);
          final headerCart = find.byTooltip('nav.cart'.tr);
          expect(back.hitTestable(), findsOneWidget);
          expect(headerCart.hitTestable(), findsOneWidget);
          final backRect = tester.getRect(back);
          final cartRect = tester.getRect(headerCart);
          if (language == 'ar') {
            expect(cartRect.right, lessThan(backRect.left));
          } else {
            expect(backRect.right, lessThan(cartRect.left));
          }
          final cart = find.widgetWithText(OutlinedButton, 'detail.cart'.tr);
          final book = find.widgetWithText(
            FilledButton,
            'detail.confirmOrder'.tr,
          );
          expect(
            tester.getTopLeft(find.text('AED 107.13')).dy,
            lessThan(tester.getTopLeft(cart).dy),
          );
          expect(
            tester.getTopLeft(cart).dy,
            closeTo(tester.getTopLeft(book).dy, 1),
          );
          expect(options, findsOneWidget);
          expect(removedSheet, findsNothing);
          expect(state.actions, [0, 0]);
          final fixed = find.byType(BookingDetailFixedOption);
          await show(tester, fixed);
          expect(
            tester.widget<BookingDetailFixedOption>(fixed).label,
            _fixedName[language],
          );
          final largeLabel = _product.specs[1].options.last.label;
          await show(tester, find.text(largeLabel));
          await tester.tap(find.text(largeLabel));
          await tester.pump(const Duration(milliseconds: 200));
          await tester.pumpAndSettle();
          expect(state.flow.specChoice['20'], '22');
          expect(
            tester
                .widget<Text>(
                  find.byKey(const ValueKey('service-selected-summary')),
                )
                .data,
            contains(largeLabel),
          );
          await show(tester, addons);
          await tester.tap(addons);
          await tester.pumpAndSettle();
          await show(tester, find.byIcon(Icons.add));
          await tester.tap(find.byIcon(Icons.add));
          await tester.pump(const Duration(milliseconds: 200));
          await tester.pumpAndSettle();
          expect(state.flow.qty['31'], 1);
          expect(state.actions, [0, 0]);
          if (const bool.fromEnvironment('UPDATE_UI_PREVIEWS')) {
            await _savePreview(
              tester,
              'service-booking-$language-${width.toInt()}-scale14',
            );
          }
          await tester.tap(cart);
          await tester.pumpAndSettle();
          expect(state.actions, [1, 0]);
          await tester.tap(book);
          await tester.pumpAndSettle();
          expect(state.actions, [1, 1]);
          expect(removedSheet, findsNothing);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  for (final language in ['en', 'zh', 'ar']) {
    testWidgets(
      'details and options keep actions reachable at 320px / 2x / $language',
      (tester) async {
        final state = await open(
          tester,
          language: language,
          width: 320,
          scale: 2,
        );
        final book = find.byKey(const ValueKey('service-open-book'));
        final cart = find.byKey(const ValueKey('service-open-cart'));
        expect(book.hitTestable(), findsOneWidget);
        expect(cart.hitTestable(), findsOneWidget);
        expect(options, findsOneWidget);
        await show(tester, addons);
        await tester.tap(addons);
        await tester.pumpAndSettle();
        await show(tester, find.byIcon(Icons.add));
        expect(book.hitTestable(), findsOneWidget);
        expect(cart.hitTestable(), findsOneWidget);
        expect(tester.getBottomRight(book).dy, lessThanOrEqualTo(844));
        expect(tester.takeException(), isNull);
        expect(state.actions, [0, 0]);
      },
    );
  }

  for (final addingToCart in [false, true]) {
    testWidgets(
      'a quote arriving after leaving the detail cannot dispatch checkout $addingToCart',
      (tester) async {
        final state = await open(tester, quoted: false, pushedDetail: true);
        state.api.pendingQuote = Completer<dynamic>();
        await tester.tap(addingToCart ? cart : book);
        await tester.pump();
        expect(state.api.paths, ['/client/product/sku']);
        await tester.binding.handlePopRoute();
        await tester.pump(const Duration(milliseconds: 1));
        state.api.pendingQuote!.complete({
          'skuId': 901,
          'totalPrice': 100,
          'totalTaxPrice': 7.13,
          'totalPriceWithTax': 107.13,
        });
        await tester.pumpAndSettle();
        expect(state.actions, [0, 0]);
        expect(find.byType(LiveDetailView), findsNothing);
        expect(find.byKey(const ValueKey('underlying-screen')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('missing options are selected inline before direct checkout', (
    tester,
  ) async {
    final state = await open(tester, quoted: false, fixedSelected: false);
    await tester.tap(book);
    await tester.pumpAndSettle();
    expect(state.actions, [0, 0]);
    expect(state.api.paths, isEmpty);
    expect(find.text('detail.incompleteSelection'.tr), findsOneWidget);
    final label = _fixedName['en']!;
    await show(tester, find.text(label));
    await tester.tap(find.text(label));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(state.flow.hasValidQuote, isTrue);
    await tester.tap(book);
    await tester.pumpAndSettle();
    expect(state.actions, [0, 1]);
    expect(removedSheet, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('selecting an available option can adjust linked specs', (
    tester,
  ) async {
    final product = LiveProduct(
      id: _product.id,
      nameI18n: _product.nameI18n,
      summary: _product.summary,
      includes: [],
      notice: '',
      images: [],
      specs: [
        _product.specs.last,
        const SpecGroup(
          id: '10',
          nameI18n: {'en': 'Materials'},
          options: [
            SpecOption(id: '11', nameI18n: {'en': 'No materials'}),
            SpecOption(id: '12', nameI18n: {'en': 'With materials'}),
            SpecOption(id: '13', nameI18n: {'en': 'Customer materials'}),
          ],
        ),
      ],
      addons: [],
    );
    final state = await open(
      tester,
      product: product,
      offers: {'21,11', '22,12'},
      scale: 1,
    );
    await show(tester, find.text('With materials'));
    final excluded = find.widgetWithText(
      BookingDetailOption,
      'Customer materials',
    );
    expect(tester.widget<BookingDetailOption>(excluded).onTap, isNull);
    await tester.tap(find.text('With materials'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(state.flow.specChoice, {'20': '22', '10': '12'});
    expect(state.api.selections.last['specValueIds'], [22, 12]);
    expect(state.flow.hasValidQuote, isTrue);
    await tester.tap(book);
    await tester.pumpAndSettle();
    expect(state.actions, [0, 1]);
    expect(removedSheet, findsNothing);
  });

  for (final language in ['en', 'ar']) {
    testWidgets(
      'free quote compares the service and the taxed booking separately ($language)',
      (tester) async {
        final state = await open(
          tester,
          quoted: false,
          language: language,
          width: language == 'en' ? 390 : 320,
          scale: language == 'en' ? 1 : 1.4,
        );
        state.api.pendingQuote = Completer<dynamic>()
          ..complete({
            'skuId': 901,
            'price': '0.00',
            'originalPrice': '110',
            'totalOriginalPrice': '130',
            'totalOriginalPriceWithTax': '136.50',
            'totalPrice': '0',
            'totalTaxPrice': 0,
            'totalPriceWithTax': '0.00',
          });
        state.flow.changeQty('31', 1);
        expect(await state.flow.ensureQuote(), isTrue);
        await tester.pumpAndSettle();
        for (final expected in ['AED 110.00', 'AED 136.50']) {
          expect(
            tester.widget<Text>(find.text(expected)).style?.decoration,
            TextDecoration.lineThrough,
          );
        }
        expect(find.text('pay.noPaymentRequired'.tr), findsOneWidget);
        expect(find.text('AED 0.00'), findsWidgets);
        await show(tester, addons);
        await tester.tap(addons);
        await tester.pumpAndSettle();
        await show(tester, find.byIcon(Icons.add));
        final extras = tester.widgetList<Text>(find.text('AED 20.00'));
        expect(extras, hasLength(1));
        for (final extra in extras) {
          expect(extra.style?.decoration, TextDecoration.lineThrough);
        }
        expect(find.text('AED 20.00 / window'), findsNothing);
        expect(book.hitTestable(), findsOneWidget);
        expect(cart.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        if (const bool.fromEnvironment('UPDATE_UI_PREVIEWS')) {
          await _savePreview(tester, 'service-free-$language');
        }
      },
    );
  }

  testWidgets('a free quote for a service without specs books directly', (
    tester,
  ) async {
    const product = LiveProduct(
      id: '700',
      nameI18n: {'en': 'Home visit'},
      summary: '',
      includes: [],
      notice: '',
      images: [],
      specs: [],
      addons: [],
      hasMinPrice: false,
    );
    final state = await open(tester, product: product, free: true);
    expect(options, findsNothing);
    expect(find.text('AED 0.00'), findsOneWidget);
    expect(state.api.selections.single['specValueIds'], isEmpty);
    await tester.tap(book);
    await tester.pumpAndSettle();
    expect(state.actions, [0, 1]);
    expect(removedSheet, findsNothing);
  });

  testWidgets('a failed quote keeps checkout on details and can retry', (
    tester,
  ) async {
    final state = await open(tester, quoted: false, offers: {});
    await tester.tap(book);
    await tester.pumpAndSettle();
    expect(state.actions, [0, 0]);
    expect(find.text('detail.quoteUnavailable'.tr), findsOneWidget);
    state.api.offers = null;
    await tester.tap(book);
    await tester.pumpAndSettle();
    expect(state.actions, [0, 1]);
    expect(removedSheet, findsNothing);
  });

  testWidgets('service route sends the selected specs to checkout as a guest', (
    tester,
  ) async {
    Get.testMode = true;
    registerDependencies(MemoryStore({LocaleController.storageKey: 'en'}));
    final api = _QuoteApi();
    Get.replace<ApiClient>(api);
    Get.replace<CatalogRepository>(_DetailCatalog(api));
    await tester.pumpWidget(
      GetMaterialApp(
        translations: AppTranslations(),
        locale: const Locale('en'),
        theme: AppTheme.light,
        getPages: [
          GetPage(
            name: AppRoutes.service,
            page: ServiceDetailPage.new,
            binding: ServiceDetailBinding(),
          ),
          GetPage(
            name: AppRoutes.confirm,
            page: () => const Scaffold(body: Text('Checkout route')),
          ),
        ],
        home: const Scaffold(body: Text('Service catalogue')),
      ),
    );
    unawaited(Get.toNamed<void>(AppRoutes.service, arguments: _product.id));
    await tester.pumpAndSettle();
    final size = find.descendant(of: options, matching: find.text('4 BHK'));
    await show(tester, size);
    await tester.tap(size);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    await tester.tap(book);
    await tester.pumpAndSettle();
    expect(find.text('Checkout route'), findsOneWidget);
    expect(Get.find<AuthController>().isLoggedIn, isFalse);
    final draft = Get.arguments as CheckoutDraft;
    expect(draft.mode, 'book');
    expect(draft.skuDetail['specValueIds'], [11, 22]);
    expect(draft.total, 107.13);
    expect(removedSheet, findsNothing);
  });

  testWidgets(
    'unquoted starting price and a partial subtotal are never labelled Total',
    (tester) async {
      final state = await open(tester, quoted: false);
      expect(find.text('detail.total'.tr), findsNothing);
      expect(find.text('detail.priceFrom'.tr), findsOneWidget);
      expect(find.text('AED 200.00'), findsOneWidget);
      expect(state.api.paths, isEmpty);
      state.flow.quotedSubtotal.value = 100;
      state.flow.quotedVat.value = 7.13;
      await tester.pump();
      expect(find.text('detail.total'.tr), findsNothing);
      expect(find.text('summary.beforeTax'.tr), findsOneWidget);
      expect(find.text('AED 107.13'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'an unselected single option remains selectable before becoming read only',
    (tester) async {
      final state = await open(tester, quoted: false, fixedSelected: false);
      expect(find.byType(BookingDetailFixedOption), findsNothing);
      final label = _fixedName['en']!;
      await show(tester, find.text(label));
      await tester.tap(find.text(label));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(state.flow.specChoice['10'], '11');
      expect(find.byType(BookingDetailFixedOption), findsOneWidget);
      expect(state.api.paths, ['/client/product/sku']);
      expect(tester.takeException(), isNull);
    },
  );

  if (const bool.fromEnvironment('UPDATE_UI_PREVIEWS')) {
    testWidgets('render normal size service detail and booking options', (
      tester,
    ) async {
      await open(tester, language: 'en', width: 390, scale: 1);
      await tester.pumpAndSettle();
      await _savePreview(tester, 'service-detail-en-390');
      await show(tester, options);
      expect(tester.takeException(), isNull);
      await _savePreview(tester, 'service-options-en-390');
    });
  }
}

Future<void> _savePreview(WidgetTester tester, String name) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('live-service-preview')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final directory = Directory('output/ui-preview');
    await directory.create(recursive: true);
    await File('${directory.path}/$name.png')
        .writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}
