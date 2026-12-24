import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';
import 'package:hourx_app/features/home/home_page.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/packages/package_presentation.dart';
import 'package:hourx_app/features/packages/packages_page.dart';
import 'package:hourx_app/features/packages/package_purchase.dart'
    show PackageOptions;

// All catalog/quote/image content below is an offline design fixture. This
// suite cannot place an order, bind a card or reach the live payment service.
const _names = {
  'family': {
    'en': 'Complete home care',
    'zh': '全屋安心护理',
    'ar': 'عناية متكاملة بالمنزل',
  },
  'cooling': {
    'en': 'Cool & comfortable',
    'zh': '清凉舒适套餐',
    'ar': 'منزل بارد ومريح',
  },
  'cleaning': {'en': 'Home cleaning', 'zh': '家居清洁', 'ar': 'تنظيف المنزل'},
  'ac': {'en': 'AC care', 'zh': '空调养护', 'ar': 'العناية بالتكييف'},
  'rooms': {'en': 'Home size', 'zh': '房屋户型', 'ar': 'حجم المنزل'},
  'two': {'en': '2 bedrooms', 'zh': '两居室', 'ar': 'غرفتا نوم'},
  'three': {'en': '3 bedrooms', 'zh': '三居室', 'ar': 'ثلاث غرف نوم'},
};

String _name(String key) => _names[key]![Get.locale?.languageCode ?? 'en']!;

List<Map<String, dynamic>> _items() => [
  for (final (index, name) in ['cleaning', 'ac'].indexed)
    {
      'packageItemId': 11 + index,
      'spuId': 101 + index,
      'bindType': 1,
      'redeemTimes': index == 0 ? 4 : 2,
      'spuNameI18n': _names[name],
      'imageUrls': ['https://fixtures.hourx.invalid/$name.webp'],
      'skuOptions': [
        for (final (option, size) in ['two', 'three'].indexed)
          {
            'skuId': (index + 1) * 1000 + option + 1,
            'specI18n': [
              {
                'specTypeId': 1,
                'specValueId': 11 + option,
                'specTypeNameI18n': _names['rooms'],
                'specValueNameI18n': _names[size],
              },
            ],
          },
      ],
    },
];

Map<String, dynamic> _detail() => {
  'id': 5,
  'nameI18n': _names['family'],
  'displaySalePrice': 399,
  'displayTotalPrice': 499,
  'validDays': 90,
  'imageUrls': ['https://fixtures.hourx.invalid/living-room.jpg'],
  'descI18n': {
    'en': '<p>A considered combination of cleaning and AC care, with your home’s specifications kept together.</p>',
    'zh': '<p>将家居清洁与空调养护组合在一起，按您的房屋规格配置服务。</p>',
    'ar': '<p>مجموعة مدروسة من خدمات التنظيف والعناية بالتكييف، مع خيارات تناسب منزلك.</p>',
  },
  'serviceContentTextI18n': {
    'en': '<p>Review the selected service options before checkout.</p>',
    'zh': '<p>结算前请核对已选服务规格。</p>',
    'ar': '<p>راجع خيارات الخدمات المختارة قبل إتمام الطلب.</p>',
  },
  'bookingNoticeI18n': {
    'en': '<p>Available dates and times are confirmed at booking.</p>',
    'zh': '<p>预约时确认可用日期与时段。</p>',
    'ar': '<p>يتم تأكيد التواريخ والأوقات المتاحة عند الحجز.</p>',
  },
  'items': _items(),
};

List<Map<String, dynamic>> _catalog() => [
  {
    'categoryId': 1,
    'nameI18n': {'en': 'Home care', 'zh': '家居护理', 'ar': 'العناية بالمنزل'},
    'packages': [_detail()],
  },
  {
    'categoryId': 2,
    'nameI18n': {'en': 'Cooling', 'zh': '清凉养护', 'ar': 'العناية بالتبريد'},
    'packages': [
      {
        ..._detail(),
        'id': 6,
        'nameI18n': _names['cooling'],
        'displaySalePrice': 250,
        'displayTotalPrice': 250,
        'validDays': 60,
        'items': [_items().last],
      },
    ],
  },
];

class _DesignApi extends ApiClient {
  bool failCatalog = false;
  dynamic catalogPayload;
  Map<String, dynamic>? detailPayload;
  Map<String, dynamic>? quotePayload;
  int catalogReads = 0;
  final quotes = <Map<String, dynamic>>[];
  final forbiddenWrites = <String>[];

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    if (path == '/client/package/catalog') {
      catalogReads++;
      if (failCatalog) throw ApiException('Offline catalog failure');
      return catalogPayload ?? _catalog();
    }
    if (path == '/client/package/detail/5') return detailPayload ?? _detail();
    throw StateError('Unexpected offline GET $path');
  }

  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    if (path == '/client/package/price') {
      quotes.add(body);
      if (quotePayload case final payload?) return payload;
      final three = (body['selections'] as List).any(
        (item) => item['skuId'] == 1002 || item['skuId'] == 2002,
      );
      return {
        'salePrice': three ? 499 : 399,
        'totalPrice': three ? 599 : 499,
        'taxPrice': three ? 24.95 : 19.95,
        'totalPriceWithTax': three ? 523.95 : 418.95,
      };
    }
    forbiddenWrites.add(path);
    throw StateError('Design tests prohibit writes: $path');
  }

  @override
  Future<dynamic> put(String path, Map<String, dynamic> body) async {
    forbiddenWrites.add(path);
    throw StateError('Design tests prohibit writes: $path');
  }

  @override
  Future<dynamic> delete(String path) async {
    forbiddenWrites.add(path);
    throw StateError('Design tests prohibit writes: $path');
  }
}

class _FixtureImageClient implements HttpClient {
  _FixtureImageClient(this.images, this.fallback);
  final Map<String, Uint8List> images;
  final Uint8List fallback;
  @override
  Future<HttpClientRequest> getUrl(Uri url) async =>
      _FixtureImageRequest(images[url.path] ?? fallback);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FixtureImageRequest implements HttpClientRequest {
  _FixtureImageRequest(this.bytes);
  final Uint8List bytes;
  @override
  Future<HttpClientResponse> close() async => _FixtureImageResponse(bytes);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FixtureImageResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _FixtureImageResponse(this.bytes);
  final Uint8List bytes;
  @override
  int get statusCode => HttpStatus.ok;
  @override
  int get contentLength => bytes.length;
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.value(bytes).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _DesignApi api;
  late Uint8List fixtureImage;
  late Map<String, Uint8List> serviceImages;
  late GlobalKey preview;
  setUpAll(() async {
    for (final (family, asset) in [
      ('Inter', 'assets/fonts/InterLatin.ttf'),
      ('Manrope', 'assets/fonts/Manrope.ttf'),
      ('Noto Sans Arabic', 'assets/fonts/NotoSansArabic.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    }
    // Font fallbacks are not discovered automatically by the headless test
    // engine. Load the host's installed CJK face for local preview captures;
    // no system font file is copied or included in the app bundle.
    if (Platform.isMacOS) {
      final installedFonts = Directory(
        '/System/Library/AssetsV2/com_apple_MobileAsset_Font8',
      );
      if (await installedFonts.exists()) {
        await for (final candidate in installedFonts.list(recursive: true)) {
          if (candidate is File && candidate.path.endsWith('/PingFang.ttc')) {
            final bytes = await candidate.readAsBytes();
            await (FontLoader(
              'PingFang SC',
            )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
            break;
          }
        }
      }
    }
    fixtureImage = (await rootBundle.load('assets/images/living-room.jpg'))
        .buffer
        .asUint8List();
    serviceImages = {
      '/cleaning.webp': (await rootBundle.load(
        'assets/images/home/home-hero-cleaning.webp',
      )).buffer.asUint8List(),
      '/ac.webp': (await rootBundle.load(
        'assets/images/home/home-hero-ac.webp',
      )).buffer.asUint8List(),
    };
  });
  tearDownAll(() => debugNetworkImageHttpClientProvider = null);
  setUp(() {
    Get.testMode = true;
    api = _DesignApi();
    preview = GlobalKey();
    debugNetworkImageHttpClientProvider = () =>
        _FixtureImageClient(serviceImages, fixtureImage);
  });
  tearDown(() async {
    expect(api.forbiddenWrites, isEmpty);
    Get.reset();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  });

  void designTest(String description, WidgetTesterCallback callback) {
    testWidgets(description, (tester) async {
      try {
        await callback(tester);
      } finally {
        debugNetworkImageHttpClientProvider = null;
      }
    });
  }

  Future<void> pumpPage(
    WidgetTester tester, {
    String language = 'en',
    double width = 390,
    double height = 844,
    double scale = 1,
    bool detail = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, height);
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    Get.locale = Locale(language);
    final store = MemoryStore({LocaleController.storageKey: language});
    Get.put(LocaleController(store));
    Get.put(AuthController(store));
    Get.put<ApiClient>(api);
    Get.put<CatalogRepository>(RemoteCatalogRepository(api));
    Get.put(HomeController());
    await tester.pumpWidget(
      GetMaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        translations: AppTranslations(),
        locale: Locale(language),
        supportedLocales: LocaleController.supportedLocales,
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (_, child) => RepaintBoundary(key: preview, child: child),
        home: detail
            ? const PackagePurchasePage(packageId: '5')
            : const PackagesPage(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 30));
    });
    await tester.pumpAndSettle();
  }

  Future<void> capture(WidgetTester tester, String name) async {
    final boundary =
        preview.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('output/ui-preview/$name.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  designTest(
    'catalog presents real metadata and switches between category carousels',
    (tester) async {
      await pumpPage(tester);
      expect(find.text(_name('family')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('package-split-media-5')),
        findsOneWidget,
      );
      expect(
        find.textContaining('pkg.catalogVisits'.trParams({'count': '4'})),
        findsWidgets,
      );
      expect(
        find.textContaining('pkg.validDays'.trParams({'days': '90'})),
        findsWidgets,
      );
      await tester.scrollUntilVisible(
        find.text('AED 399.00'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('AED 499.00'), findsOneWidget);
      expect(
        find.text('pkg.savePercent'.trParams({'percent': '20'})),
        findsNothing,
      );
      final filter = find.widgetWithText(TextButton, 'Cooling');
      await tester.scrollUntilVisible(
        filter,
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(filter);
      await tester.pumpAndSettle();
      expect(find.text(_name('family')), findsNothing);
      expect(find.text(_name('cooling')), findsOneWidget);
      expect(find.byKey(const ValueKey('package-split-media-6')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('package-category-1')));
      await tester.pumpAndSettle();
      expect(find.text(_name('family')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final language in ['en', 'zh', 'ar']) {
    designTest('catalog arrow advances one full card in $language', (
      tester,
    ) async {
      api.catalogPayload = [
        {
          ..._catalog().first,
          'packages': [
            for (final id in [5, 6, 7]) {..._detail(), 'id': id},
          ],
        },
      ];
      await pumpPage(tester, language: language, width: 430);
      final rail = tester.getRect(
        find.byKey(const ValueKey('package-card-rail-1')),
      );
      expect(rail.left, 16);
      expect(rail.right, 414);
      for (final (label, id) in [
        ('pkg.catalogNext', 6),
        ('pkg.catalogNext', 7),
        ('pkg.catalogPrevious', 6),
      ]) {
        await tester.tap(find.byTooltip(label.tr));
        await tester.pumpAndSettle();
        final card = tester.getRect(
          find.byKey(ValueKey('package-catalog-card-$id')),
        );
        expect(card.left, closeTo(rail.left, .01));
        expect(card.right, closeTo(rail.right, .01));
      }
      expect(tester.takeException(), isNull);
    });

    designTest('package counts and trailing prices align in $language', (
      tester,
    ) async {
      await pumpPage(tester, language: language, detail: true);
      final facts = find.byType(PackageFacts);
      Rect fact(String text) =>
          tester.getRect(find.descendant(of: facts, matching: find.text(text)));
      for (final (n, key) in [
        ('4', 'pkg.factVisits'),
        ('90', 'pkg.factDays'),
        ('2', 'pkg.factServices'),
      ]) {
        expect(fact(n).center.dx, closeTo(fact(key.tr).center.dx, .01));
        expect(fact(n).top, closeTo(fact('4').top, .01));
        expect(fact(key.tr).top, closeTo(fact('pkg.factVisits'.tr).top, .01));
      }
      final rows = find.byType(HourxAmountRow);
      for (final price in ['AED 399', 'AED 19.95', 'AED 418.95']) {
        final amount = tester.getRect(
          find.descendant(of: rows, matching: find.text(price)),
        );
        expect(
          language == 'ar' ? amount.left : 390 - amount.right,
          closeTo(32, .01),
        );
      }
      expect(tester.takeException(), isNull);
    });
  }

  designTest('empty catalog remains refreshable', (tester) async {
    api.catalogPayload = <dynamic>[];
    await pumpPage(tester);
    expect(find.text('pkg.empty'.tr), findsOneWidget);
    final before = api.catalogReads;
    api.catalogPayload = _catalog();
    await tester.drag(find.byType(ListView).first, const Offset(0, 450));
    await tester.pumpAndSettle();
    expect(api.catalogReads, greaterThan(before));
    expect(find.text(_name('family')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  designTest('catalog error exposes retry which loads actual entries', (
    tester,
  ) async {
    api.failCatalog = true;
    await pumpPage(tester);
    expect(find.text('pkg.unavailable'.tr), findsOneWidget);
    api.failCatalog = false;
    await tester.tap(find.text('common.retry'.tr));
    await tester.pumpAndSettle();
    expect(find.text(_name('family')), findsOneWidget);
    expect(api.catalogReads, 2);
    expect(tester.takeException(), isNull);
  });

  for (final language in ['en', 'zh', 'ar']) {
    designTest('package usage rules are visible before buying in $language', (
      tester,
    ) async {
      await pumpPage(
        tester,
        language: language,
        width: 320,
        scale: 2,
        detail: true,
      );
      final ruleLink = find.byKey(const ValueKey('package-usage-rules-button'));
      expect(ruleLink.hitTestable(), findsOneWidget);
      expect(
        find.byKey(const ValueKey('package-open-book')).hitTestable(),
        findsOneWidget,
      );
      final days = MaterialLocalizations.of(tester.element(ruleLink))
          .formatDecimal(90);
      final validity = 'pkg.howValidDays'.trParams({'days': days});
      expect(
        find.descendant(of: ruleLink, matching: find.text('pkg.howItWorks'.tr)),
        findsOneWidget,
      );
      await tester.tap(ruleLink);
      await tester.pumpAndSettle();

      final sheet = find.byType(BottomSheet);
      Finder inSheet(String text) =>
          find.descendant(of: sheet, matching: find.text(text));
      expect(inSheet('pkg.howItWorks'.tr), findsOneWidget);
      expect(inSheet('pkg.howPayOnce'.tr), findsOneWidget);
      expect(inSheet('pkg.howRescheduleOnce'.tr), findsOneWidget);
      expect(inSheet(validity), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    for (final scale in [1.4, 2.0]) {
      designTest(
        'detail and persistent quote bar fit 320px scale $scale in $language',
        (tester) async {
          await pumpPage(
            tester,
            language: language,
            width: 320,
            scale: scale,
            detail: true,
          );
          expect(find.text(_name('family')), findsOneWidget);
          expect(find.text('AED 418.95'), findsWidgets);
          expect(find.text('pkg.book'.tr), findsOneWidget);
          expect(
            find.text('detail.packagesTitle'.tr).hitTestable(),
            findsOneWidget,
          );
          expect(
            tester.widget<AppBar>(find.byType(AppBar)).centerTitle,
            isTrue,
          );
          expect(find.byTooltip('nav.cart'.tr).hitTestable(), findsOneWidget);
          expect(
            Directionality.of(tester.element(find.byType(PackagePurchasePage))),
            language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
          );
          expect(tester.takeException(), isNull);
          for (var i = 0; i < 13; i++) {
            await tester.drag(
              find.byType(Scrollable).first,
              const Offset(0, -300),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            expect(find.text('pkg.book'.tr), findsOneWidget);
          }
          expect(api.quotes, hasLength(1));
          expect(find.byType(PackageOptions), findsOneWidget);
          expect(find.byType(BottomSheet), findsNothing);
          final options = find.byKey(const ValueKey('package-inline-options'));
          await Scrollable.ensureVisible(
            tester.element(options),
            alignment: .15,
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const ValueKey('package-open-book')).hitTestable(),
            findsOneWidget,
          );
        },
      );
    }
  }

  designTest('same-day single visit omits later-visit rules', (tester) async {
    api.detailPayload = {
      ..._detail(),
      'validDays': 1,
      'items': [
        {..._items().first, 'redeemTimes': 1},
      ],
    };
    await pumpPage(tester, detail: true);
    final ruleLink = find.byKey(const ValueKey('package-usage-rules-button'));
    expect(
      find.descendant(
        of: ruleLink,
        matching: find.text('pkg.howItWorks'.tr),
      ),
      findsOneWidget,
    );
    await tester.tap(ruleLink);
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    expect(sheet, findsOneWidget);
    expect(
      find.descendant(of: sheet, matching: find.text('pkg.howValidOneDay'.tr)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.text('pkg.howRescheduleOnce'.tr)),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  for (final campaignMatchesQuote in [true, false]) {
    designTest(
      'package detail labels only the applied activity ($campaignMatchesQuote)',
      (tester) async {
        api.detailPayload = {
          ..._detail(),
          'displaySalePrice': 3.60,
          'displayTotalPrice': 9.00,
          'items': [
            {..._items().first, 'redeemTimes': 3},
          ],
        };
        api.quotePayload = {
          'originalPrice': '9.00',
          'salePrice': '0.72',
          'savedPrice': '8.28',
          'taxPrice': '0.04',
          'totalPriceWithTax': '0.76',
          'discount': '0.40',
          'campaign': {
            'id': 6,
            'nameI18n': {'en': 'Winter package offer', 'zh-CN': '冬季套餐限时礼'},
            'basePackagePrice': '3.60',
            'savings': campaignMatchesQuote ? '2.88' : '8.28',
          },
        };
        await pumpPage(
          tester,
          language: 'zh',
          width: 320,
          scale: 1.4,
          detail: true,
        );

        expect(find.text('AED 0.72'), findsWidgets);
        expect(find.text('AED 0.76'), findsWidgets);
        if (campaignMatchesQuote) {
          expect(find.text('限时活动价'), findsOneWidget);
          expect(find.text('冬季套餐限时礼'), findsOneWidget);
          expect(find.text('活动再省 AED 2.88'), findsOneWidget);
          expect(find.text('合计节省 AED 8.28'), findsOneWidget);
          expect(find.text('活动前套餐价'), findsOneWidget);
          expect(find.text('AED 3.60'), findsOneWidget);
          expect(find.text('限时活动优惠'), findsOneWidget);
          expect(find.text('AED -2.88'), findsOneWidget);
          expect(find.text('AED 0.04'), findsOneWidget);
        } else {
          expect(find.text('套餐价格'), findsOneWidget);
          expect(find.text('限时活动价'), findsNothing);
          expect(find.text('冬季套餐限时礼'), findsNothing);
          expect(find.text('活动前套餐价'), findsNothing);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final (width, scale) in [(390.0, 1.0), (320.0, 1.4)]) {
    designTest(
      'package summary sections fit a long title and price at $width',
      (tester) async {
        const title = 'Home Cleaning Packages - 8 Visits';
        api.detailPayload = {
          ..._detail(),
          'nameI18n': {'en': title},
          'validDays': 60,
          'items': [
            {
              ..._items().first,
              'redeemTimes': 8,
              'spuNameI18n': {'en': 'Basic Home Cleaning - 8 Visits'},
            },
          ],
        };
        api.quotePayload = {
          'salePrice': 1175.72,
          'originalPrice': 1360,
          'savedPrice': 184.28,
          'taxPrice': 58.79,
          'totalPriceWithTax': 1234.51,
        };
        await pumpPage(tester, width: width, scale: scale, detail: true);
        final titleRect = tester.getRect(find.text(title));
        final price = find.text('AED 1175.72').first;
        final priceRect = tester.getRect(price);
        final captionRect = tester.getRect(find.text('pkg.priceLabel'.tr));
        expect(priceRect.top, greaterThan(titleRect.bottom));
        expect(captionRect.top, greaterThan(titleRect.bottom));
        expect(priceRect.top, greaterThan(captionRect.top));
        expect(find.text('pkg.detailsTitle'.tr), findsOneWidget);
        expect(find.text('detail.tabIncluded'.tr), findsWidgets);
        expect(find.text('pkg.orderSummary'.tr), findsOneWidget);
        expect(tester.widget<Text>(price).data, 'AED 1175.72');
        expect(find.text('Save AED 184.28'), findsOneWidget);
        expect(find.text('Original price AED 1360'), findsOneWidget);
        expect(find.text('pkg.book'.tr).hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  designTest(
    'package anchors scroll to included services and reviews in the detail page',
    (tester) async {
      api.detailPayload = {..._detail()}..remove('serviceContentTextI18n');
      await pumpPage(tester, detail: true);
      final scroll = find.byKey(const ValueKey('package-content-scroll'));
      final tabs = find.byKey(const ValueKey('package-content-navigation'));
      expect(tabs, findsNothing);
      await tester.drag(scroll, const Offset(0, -320));
      await tester.pumpAndSettle();
      expect(tabs, findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('package-content-1')));
      await tester.pumpAndSettle();
      final included = find.byKey(const ValueKey('package-content-section-1'));
      expect(
        tester.getTopLeft(included).dy - tester.getBottomLeft(tabs).dy,
        closeTo(8, 2),
      );
      expect(find.text(_name('cleaning')).hitTestable(), findsOneWidget);
      expect(find.text(_name('ac')).hitTestable(), findsOneWidget);

      final reviewsTab = find.byKey(const ValueKey('package-content-3'));
      await tester.ensureVisible(reviewsTab);
      await tester.pumpAndSettle();
      await tester.tap(reviewsTab.hitTestable());
      await tester.pumpAndSettle();
      final reviews = find.byKey(const ValueKey('package-content-section-3'));
      expect(
        tester.getTopLeft(reviews).dy - tester.getBottomLeft(tabs).dy,
        closeTo(8, 2),
      );
      expect(find.text('detail.emptyReviews'.tr).hitTestable(), findsOneWidget);
      expect(find.text('pkg.book'.tr).hitTestable(), findsOneWidget);
      expect(api.quotes, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  designTest('long package sections have independent 180 px previews', (
    tester,
  ) async {
    String paragraphs(String prefix) =>
        List.generate(16, (index) => '<p>$prefix ${index + 1}</p>').join();
    api.detailPayload = {
      ..._detail(),
      'serviceContentTextI18n': {'en': paragraphs('Included detail')},
      'bookingNoticeI18n': {'en': paragraphs('Booking requirement')},
    };
    await pumpPage(tester, detail: true, width: 320);
    final included = find.byKey(const ValueKey('package-included-preview'));
    final terms = find.byKey(const ValueKey('package-terms-preview'));
    double height(Finder parent) => tester
        .getSize(find.descendant(of: parent, matching: find.byType(ClipRect)))
        .height;
    Future<void> tapToggle(Finder parent, String key) async {
      final label = find.descendant(of: parent, matching: find.text(key.tr));
      await Scrollable.ensureVisible(tester.element(label), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(label.hitTestable());
      await tester.pumpAndSettle();
    }

    expect(height(included), 180);
    expect(height(terms), 180);
    await tapToggle(included, 'pkg.expandSection');
    expect(height(included), greaterThan(180));
    expect(height(terms), 180);
    await tapToggle(terms, 'pkg.expandSection');
    expect(height(terms), greaterThan(180));
    await tapToggle(included, 'pkg.collapseSection');
    expect(height(included), 180);
    expect(height(terms), greaterThan(180));
    await tapToggle(terms, 'pkg.collapseSection');
    expect(height(terms), 180);
    expect(tester.takeException(), isNull);
  });

  designTest(
    'short package sections show their full contents without toggles',
    (tester) async {
      await pumpPage(tester, detail: true);
      expect(
        find.byKey(const ValueKey('package-included-preview')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('package-terms-preview')),
        findsOneWidget,
      );
      expect(find.text('pkg.expandSection'.tr), findsNothing);
      expect(find.text('pkg.collapseSection'.tr), findsNothing);
    },
  );

  designTest(
    'shared and separate visual choices retain exact SKU quote contract',
    (tester) async {
      await pumpPage(tester, detail: true);
      expect(api.quotes.single, {
        'packageId': 5,
        'selections': [
          {'packageItemId': 11, 'spuId': 101, 'skuId': 1001},
          {'packageItemId': 12, 'spuId': 102, 'skuId': 2001},
        ],
      });
      expect(find.byType(PackageOptions), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      final three = find.text(_name('three'));
      await Scrollable.ensureVisible(tester.element(three), alignment: .4);
      await tester.pumpAndSettle();
      await tester.tap(three);
      await tester.pumpAndSettle();
      expect(api.quotes.last['selections'], [
        {'packageItemId': 11, 'spuId': 101, 'skuId': 1002},
        {'packageItemId': 12, 'spuId': 102, 'skuId': 2002},
      ]);
      final mode = find.text('pkg.useSeparate'.tr);
      await Scrollable.ensureVisible(tester.element(mode), alignment: .4);
      await tester.pumpAndSettle();
      await tester.tap(mode);
      await tester.pumpAndSettle();
      final two = find.text(_name('two')).first;
      await Scrollable.ensureVisible(tester.element(two), alignment: .4);
      await tester.pumpAndSettle();
      await tester.tap(two);
      await tester.pumpAndSettle();
      expect(api.quotes.last['selections'], [
        {'packageItemId': 11, 'spuId': 101, 'skuId': 1001},
        {'packageItemId': 12, 'spuId': 102, 'skuId': 2002},
      ]);
      expect(tester.takeException(), isNull);
    },
  );

  designTest(
    'package choices and separate mode survive scrolling through the details',
    (tester) async {
      await pumpPage(tester, detail: true);
      expect(find.byType(PackageOptions), findsOneWidget);
      Future<void> tapInline(Finder finder) async {
        await Scrollable.ensureVisible(tester.element(finder), alignment: .4);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tapInline(find.text(_name('three')));
      await tapInline(find.text('pkg.useSeparate'.tr));
      await tapInline(find.text(_name('two')).first);
      final selections = Map<String, String>.of(
        tester.widget<PackageOptions>(find.byType(PackageOptions)).selections,
      );
      final calls = api.quotes.length;
      final descriptions = find.byKey(
        const ValueKey('package-content-section-0'),
      );
      await Scrollable.ensureVisible(
        tester.element(descriptions),
        alignment: .4,
      );
      await tester.pumpAndSettle();
      final mode = find.text('pkg.useShared'.tr);
      await Scrollable.ensureVisible(tester.element(mode), alignment: .4);
      await tester.pumpAndSettle();
      expect(mode.hitTestable(), findsOneWidget);
      final options = tester.widget<PackageOptions>(
        find.byType(PackageOptions),
      );
      expect(options.selections, selections);
      expect(options.initialSeparate, true);
      expect(api.quotes.length, calls);
      expect(api.forbiddenWrites, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  if (const bool.fromEnvironment('UPDATE_UI_PREVIEWS')) {
    for (final shot in [
      ('en', false, 'packages-v4', false, 1.0),
      ('ar', false, 'packages-v4-ar', false, 1.0),
      ('en', true, 'package-detail-v4', false, 1.0),
      ('en', true, 'package-options-v4', true, 1.0),
      ('zh', true, 'package-options-v4-zh', true, 1.0),
      ('ar', true, 'package-options-v4-ar', true, 1.0),
      ('en', true, 'package-options-v4-2x', true, 2.0),
      ('zh', true, 'package-detail-v4-zh', false, 1.0),
      ('ar', true, 'package-detail-v4-ar', false, 1.0),
    ]) {
      designTest('render ${shot.$3} offline design preview', (tester) async {
        await pumpPage(
          tester,
          language: shot.$1,
          height: 1050,
          detail: shot.$2,
          scale: shot.$5,
        );
        if (shot.$4) {
          await Scrollable.ensureVisible(
            tester.element(
              find.byKey(const ValueKey('package-inline-options')),
            ),
            alignment: .15,
          );
          await tester.pumpAndSettle();
          await tester.runAsync(() async {
            await Future<void>.delayed(const Duration(milliseconds: 30));
          });
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
        await capture(tester, shot.$3);
      });
    }
  }
}
