import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/hourx_app.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/bootstrap.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/core/ui/catalog_glyph.dart';
import 'package:hourx_app/features/address/address_book.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/booking/booking_store.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';
import 'package:hourx_app/features/home/home_hero.dart';
import 'package:hourx_app/features/home/festival_banner.dart';
import 'package:hourx_app/features/home/home_widgets.dart';
import 'package:hourx_app/features/home/home_page.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/orders/order_repository.dart';
import 'package:hourx_app/features/orders/orders_page.dart';
import 'package:hourx_app/features/promotions/popup_promotions.dart';
import 'package:hourx_app/features/services/services_page.dart';
import 'package:hourx_app/features/shell/shell_controller.dart';

class _HomeApi extends ApiClient {
  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) async =>
      throw ApiException('Home test does not send POST requests.');

  @override
  Future<dynamic> put(String path, Map<String, dynamic> body) async =>
      throw ApiException('Home test does not send PUT requests.');

  @override
  Future<dynamic> delete(String path) async =>
      throw ApiException('Home test does not send DELETE requests.');

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async => [];
}

class _FestivalHomeApi extends _HomeApi {
  Object? festival;
  bool failFestival = false;
  int festivalReads = 0;

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    if (path == '/client/festival-theme') {
      festivalReads++;
      if (failFestival) throw ApiException('Theme unavailable');
      return festival;
    }
    return super.get(path, query: query);
  }
}

class _DelayedFestivalHomeApi extends _HomeApi {
  final response = Completer<Object?>();

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) {
    if (path == '/client/festival-theme') return response.future;
    return super.get(path, query: query);
  }
}

class _FestivalEnvelopeAdapter implements HttpClientAdapter {
  final festivalRequests = <RequestOptions>[];
  Map<String, Object?> envelope = {
    'success': true,
    'code': null,
    'data': {'enabled': true, 'theme': 'christmas'},
    'errorCode': null,
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final festival = options.path == '/client/festival-theme';
    if (festival) festivalRequests.add(options);
    return ResponseBody.fromString(
      jsonEncode(festival ? envelope : {'success': true, 'data': []}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _SavedHomeAddressApi extends _HomeApi {
  int addressReads = 0;

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    if (path == '/client/address/list') {
      addressReads++;
      return [
        {
          'id': 501,
          'address': 'Bay Avenue',
          'building': 'Business Bay apartment',
        },
      ];
    }
    return super.get(path, query: query);
  }
}

class _CampaignBannerApi extends _HomeApi {
  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    if (path == '/client/promotion/home') {
      return {
        'banners': [
          {
            'id': 4,
            'titleI18n': {'en': 'A Cleaner Home'},
            'buttonI18n': {'en': 'Book Home Cleaning'},
            'linkType': 7,
            'campaignId': 1,
          },
        ],
      };
    }
    if (path == '/client/campaign/services' && body['id'] == 1) {
      return {
        'campaignId': 1,
        'open': true,
        'nameI18n': {'en': 'Home Cleaning 20% Off'},
        'services': [
          {
            'id': 44,
            'nameI18n': {'en': 'Basic Home Cleaning'},
          },
        ],
      };
    }
    return super.post(path, body);
  }
}

class _SearchBannerApi extends _HomeApi {
  final searchKeywords = <String>[];

  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    if (path == '/client/promotion/home') {
      return {
        'banners': [
          {
            'id': 21,
            'titleI18n': {'en': 'Find a cleaner'},
            'buttonI18n': {'en': 'Find Deep Cleaning'},
            'linkType': 6,
            'externalUrl': 'https://www.hourxhome.com/h5/#/services/search?keyword=deep%20cleaning',
          },
        ],
      };
    }
    return super.post(path, body);
  }

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    if (path == '/client/product/search') {
      searchKeywords.add(query!['keyword'] as String);
      return [
        {
          'id': 43,
          'nameI18n': {'en': 'Apartment Deep Cleaning'},
          'minNotIncTaxPrice': 264,
        },
      ];
    }
    return super.get(path, query: query);
  }
}

class _LimitedDealApi extends _HomeApi {
  _LimitedDealApi({
    this.configured = const [],
    this.banners = const [],
    this.popups = const [],
  });

  final List<Map<String, Object>> configured;
  final List<Map<String, Object>> banners;
  final List<Map<String, Object>> popups;
  int homeReads = 0;

  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    if (path == '/client/promotion/home') {
      homeReads++;
      return {
        'banners': banners,
        'popups': popups,
        'limitedServiceCards': configured,
        'limitedTimeDeals': [
          for (final (id, name, price) in [
            (1, 'At-home massage deal', 240),
            (2, 'Home cleaning deal', 72),
            (3, 'Upholstery cleaning deal', 330),
          ])
            {
              'campaignId': id,
              'spuId': 100 + id,
              'name': name,
              if (id != 2) 'badgeI18n': {'en': 'At home'},
              'subtitleI18n': {'en': 'Book professional home service.'},
              'coverImage': 'https://example.com/deal-$id.jpg',
              'campaignPrice': price,
              if (id != 2) 'originalPrice': price + 50,
              if (id != 2) 'remainingQuota': id,
            },
        ],
      };
    }
    return super.post(path, body);
  }
}

class _NamedDealApi extends _HomeApi {
  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    if (path != '/client/promotion/home') return super.post(path, body);
    return {
      'limitedTimeDeals': [
        {
          'campaignId': 2,
          'name': 'At-Home Massage Deal',
          'nameI18n': {
            'zh': 'At-Home Massage Deal',
            'en': 'At-Home Massage Deal',
          },
          'subtitleI18n': {
            'zh': '居家疗愈优惠套餐',
            'en': 'Relaxation massage at home',
          },
        },
        {
          'campaignId': 3,
          'nameI18n': {'en': 'Massage + Maid service', 'zh-CN': '按摩加女佣'},
          'subtitleI18n': {'zh-CN': '节省 80%', 'en': 'Save 80% Off'},
        },
      ],
    };
  }
}

class _HomeOrders extends OrderRepository {
  _HomeOrders(super.client);
  List<RemoteOrder> items = [];
  List<Map<String, dynamic>>? payload;

  @override
  Future<List<RemoteOrder>> fetch() async =>
      payload == null ? items : RemoteOrder.listFrom(payload);
}

class _LongNameCatalog extends CatalogRepository {
  const _LongNameCatalog({this.categoryCount = 9});

  final int categoryCount;
  static const extraCategory = 'Garden Care';
  static const extraService = 'Garden Maintenance';
  static const otherService = 'Kitchen Cleaning';

  static const labels = [
    'Home Cleaning',
    'AC Services',
    'Home Disinfection & Pest Control',
    'Home Maintenance & Repairs',
    'Sofa, Carpet & Mattress Cleaning',
    'Painting Services',
    'Home Spa & Wellness',
    'Electrical Services',
  ];

  @override
  List<ServiceOffering> get services => [
    for (final (id, category, name) in [
      ('extra-service', 'server-category-8', extraService),
      ('other-service', 'server-category-0', otherService),
    ])
      ServiceOffering(
        id: id,
        categoryId: category,
        nameKey: name,
        summaryKey: '',
        detailKey: '',
        timeKey: '',
        priceFromAed: 99,
        includeKeys: const [],
      ),
  ];
  @override
  List<CarePackage> get packages => const [];
  @override
  List<BrowseCategory> get categories => [
    for (final (index, label) in labels.take(categoryCount).indexed)
      BrowseCategory(id: 'server-category-$index', nameI18n: {'en': label}),
    if (categoryCount > labels.length)
      const BrowseCategory(
        id: 'server-category-8',
        nameI18n: {'en': extraCategory},
      ),
  ];
}

RemoteOrder _order(
  String id, {
  int code = 1,
  DateTime? scheduledAt,
  String spuId = 'home-cleaning',
}) => RemoteOrder(
  id: id,
  title: 'Actual service $id',
  status: code == 1 ? 'Confirmed' : 'Completed',
  amount: 'AED 100',
  when: '2026-10-25',
  statusCode: code,
  spuId: spuId,
  scheduledAt: scheduledAt,
  address: 'Business Bay, Tower 1',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _HomeOrders remoteOrders;

  setUpAll(() async {
    await (FontLoader(
      'Inter',
    )..addFont(rootBundle.load('assets/fonts/InterLatin.ttf'))).load();
    await (FontLoader(
      'Manrope',
    )..addFont(rootBundle.load('assets/fonts/Manrope.ttf'))).load();
    await (FontLoader(
      'Noto Sans Arabic',
    )..addFont(rootBundle.load('assets/fonts/NotoSansArabic.ttf'))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  setUp(() {
    Get.testMode = true;
    registerDependencies(MemoryStore({LocaleController.storageKey: 'en'}));
    final api = _HomeApi();
    Get.replace<ApiClient>(api);
    remoteOrders = _HomeOrders(api);
    Get.replace<OrderRepository>(remoteOrders);
  });
  tearDown(Get.reset);

  Future<void> showHome(
    WidgetTester tester, {
    double width = 390,
    double height = 844,
    String language = 'en',
    double scale = 1,
    bool settle = true,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, height);
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await Get.find<LocaleController>().setLocale(Locale(language));
    await tester.pumpWidget(const HourxApp());
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> pumpChristmas(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 220));
  }

  test(
    'festival configuration accepts only enabled themes with local art',
    () async {
      expect(FestivalTheme.values.map((theme) => theme.key), [
        'christmas',
        'new-year',
        'ramadan',
        'eid-al-fitr',
        'eid-al-adha',
        'uae-national-day',
        'diwali',
        'lunar-new-year',
      ]);
      for (final theme in FestivalTheme.values) {
        expect(
          FestivalTheme.fromPayload({'enabled': true, 'theme': theme.key}),
          theme,
        );
        expect(
          FestivalTheme.fromPayload({'enabled': false, 'theme': theme.key}),
          isNull,
        );
        final artwork = await rootBundle.load(theme.ornamentAsset);
        expect(artwork.lengthInBytes, greaterThan(0));
      }
      for (final name in ['intro', 'wide', 'hat', 'pine', 'deer', 'burst']) {
        final artwork = await rootBundle.load(
          'assets/images/festivals/christmas/$name.webp',
        );
        expect(artwork.lengthInBytes, greaterThan(0));
      }
      for (final payload in [
        null,
        {},
        {'enabled': 'true', 'theme': 'christmas'},
        {'enabled': true, 'theme': '../home'},
        {'enabled': true, 'theme': 'unknown'},
      ]) {
        expect(FestivalTheme.fromPayload(payload), isNull);
      }
    },
  );

  testWidgets('festival uses the production success envelope with null code', (
    tester,
  ) async {
    final adapter = _FestivalEnvelopeAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://unit-test.invalid'))
      ..httpClientAdapter = adapter;
    Get.replace<ApiClient>(ApiClient(dio: dio));
    await showHome(tester, settle: false);
    await tester.pump(const Duration(milliseconds: 1400));
    final controller = Get.find<HomeController>();
    final skin = find.byKey(const ValueKey('home-festival-skin'));
    final ornament = find.byKey(const ValueKey('home-festival-ornament'));
    final christmas = find.byKey(const ValueKey('home-christmas-hat'));

    expect(adapter.festivalRequests, hasLength(1));
    expect(adapter.festivalRequests.single.method, 'GET');
    expect(controller.festivalTheme.value, FestivalTheme.christmas);
    expect(skin, findsNothing);
    expect(ornament, findsNothing);
    expect(christmas, findsOneWidget);

    adapter.envelope['data'] = {'enabled': false, 'theme': 'christmas'};
    await tester.runAsync(controller.loadFestivalTheme);
    await tester.pumpAndSettle();
    expect(controller.festivalTheme.value, isNull);
    expect(skin, findsNothing);
    expect(ornament, findsNothing);
    expect(christmas, findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final (language, theme, rtl) in [
    ('en', FestivalTheme.uaeNationalDay, false),
    ('zh', FestivalTheme.eidAlFitr, false),
    ('ar', FestivalTheme.lunarNewYear, true),
  ]) {
    testWidgets(
      'festival skin decorates the existing home at 320px in $language',
      (tester) async {
        final api = _FestivalHomeApi()
          ..festival = {'enabled': true, 'theme': theme.key};
        Get.replace<ApiClient>(api);
        await showHome(
          tester,
          language: language,
          width: 320,
          scale: 2,
          settle: false,
        );
        expect(api.festivalReads, 1);
        final intro = find.byKey(const ValueKey('home-festival-intro'));
        final skin = find.byKey(const ValueKey('home-festival-skin'));
        final artwork = find.byKey(const ValueKey('home-festival-ornament'));
        final particles = find.byKey(const ValueKey('home-festival-particles'));
        expect(intro, findsOneWidget);
        expect(particles, findsOneWidget);
        expect(skin, findsOneWidget);
        expect(artwork, findsOneWidget);
        expect(artwork.hitTestable(), findsNothing);
        final gradient =
            tester.widget<DecoratedBox>(skin).decoration as BoxDecoration;
        expect((gradient.gradient as LinearGradient).colors, [
          theme.headerStart,
          theme.headerMiddle,
          theme.headerEnd,
        ]);
        final hero = find.byType(HomeHero);
        expect(hero, findsOneWidget);
        final heroRect = tester.getRect(hero);
        final cardRect = tester.getRect(
          find.byKey(const ValueKey('home-hero-card')),
        );
        final search = find.byKey(const ValueKey('home-header-search'));
        final address = find.byKey(const ValueKey('home-address'));
        final book = find.descendant(
          of: hero,
          matching: find.byType(FilledButton),
        );
        expect(search.hitTestable(), findsOneWidget);
        expect(address.hitTestable(), findsOneWidget);
        expect(book.hitTestable(), findsOneWidget);
        expect(particles.hitTestable(), findsNothing);
        expect(
          tester.getRect(particles).overlaps(tester.getRect(book)),
          isFalse,
        );
        final provider = tester.widget<Image>(artwork).image;
        final asset =
            (provider is ResizeImage ? provider.imageProvider : provider)
                as AssetImage;
        expect(asset.assetName, theme.ornamentAsset);
        await tester.pumpAndSettle();
        expect(intro, findsNothing);
        expect(particles, findsNothing);
        expect(skin, findsOneWidget);
        expect(artwork, findsOneWidget);
        expect(artwork.hitTestable(), findsNothing);
        final ornamentRect = tester.getRect(artwork);
        expect(ornamentRect.width, inInclusiveRange(64, 90));
        expect(cardRect.contains(ornamentRect.topLeft), isTrue);
        expect(cardRect.contains(ornamentRect.bottomRight), isTrue);
        expect(ornamentRect.overlaps(tester.getRect(book)), isFalse);
        expect(
          rtl
              ? ornamentRect.center.dx < heroRect.center.dx
              : ornamentRect.center.dx > heroRect.center.dx,
          isTrue,
        );
        expect(tester.getRect(hero), heroRect);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('festival refresh and resume follow admin enable and disable', (
    tester,
  ) async {
    final api = _FestivalHomeApi()
      ..festival = {'enabled': false, 'theme': 'new-year'};
    Get.replace<ApiClient>(api);
    await showHome(tester);
    final controller = Get.find<HomeController>();
    final skin = find.byKey(const ValueKey('home-festival-skin'));
    final intro = find.byKey(const ValueKey('home-festival-intro'));
    final ornament = find.byKey(const ValueKey('home-festival-ornament'));
    final hero = find.byType(HomeHero);
    final heroRect = tester.getRect(hero);
    final address = find.byKey(const ValueKey('home-address'));
    final search = find.byKey(const ValueKey('home-header-search'));
    final addressRect = tester.getRect(address);
    final searchRect = tester.getRect(search);
    expect(skin, findsNothing);
    expect(intro, findsNothing);
    expect(ornament, findsNothing);

    api.festival = {'enabled': true, 'theme': 'new-year'};
    await controller.refreshHome();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(intro, findsOneWidget);
    expect(skin, findsOneWidget);
    expect(ornament, findsOneWidget);
    expect(tester.getRect(hero), heroRect);
    expect(tester.getRect(address), addressRect);
    expect(tester.getRect(search), searchRect);
    await tester.pumpAndSettle();
    expect(intro, findsNothing);

    await controller.refreshHome();
    await tester.pump();
    final beforeResume = api.festivalReads;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(api.festivalReads, greaterThan(beforeResume));
    expect(intro, findsNothing);
    expect(skin, findsOneWidget);
    expect(tester.getRect(hero), heroRect);

    api.festival = {'enabled': true, 'theme': 'ramadan'};
    await controller.loadFestivalTheme();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(intro, findsOneWidget);
    final ramadan = tester.widget<Image>(ornament).image as ResizeImage;
    expect(
      (ramadan.imageProvider as AssetImage).assetName,
      FestivalTheme.ramadan.ornamentAsset,
    );

    api.failFestival = true;
    await controller.loadFestivalTheme();
    await tester.pumpAndSettle();
    expect(intro, findsNothing);
    expect(skin, findsNothing);
    expect(ornament, findsNothing);
    expect(hero, findsOneWidget);

    api.failFestival = false;
    await controller.loadFestivalTheme();
    await tester.pump();
    expect(intro, findsNothing);
    expect(skin, findsOneWidget);

    api.festival = {'enabled': true, 'theme': 'new-year'};
    await controller.loadFestivalTheme();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(intro, findsNothing);
    expect(skin, findsOneWidget);
    expect(tester.getRect(hero), heroRect);
    expect(tester.takeException(), isNull);
  });

  testWidgets('festival intro waits until the home tab is visible', (
    tester,
  ) async {
    final api = _FestivalHomeApi()
      ..festival = {'enabled': false, 'theme': 'diwali'};
    Get.replace<ApiClient>(api);
    await showHome(tester);
    final controller = Get.find<HomeController>();
    final shell = Get.find<ShellController>();
    final intro = find.byKey(const ValueKey('home-festival-intro'));

    shell.go(3);
    await tester.pumpAndSettle();
    api.festival = {'enabled': true, 'theme': 'diwali'};
    await controller.loadFestivalTheme();
    await tester.pumpAndSettle();
    expect(intro, findsNothing);

    shell.go(0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(intro, findsOneWidget);
    await tester.pumpAndSettle();
    expect(intro, findsNothing);

    Get.toNamed(AppRoutes.browse);
    await tester.pumpAndSettle();
    api.festival = {'enabled': true, 'theme': 'ramadan'};
    await controller.loadFestivalTheme();
    await tester.pumpAndSettle();
    expect(intro, findsNothing);

    Get.back();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(intro, findsOneWidget);
    await tester.pumpAndSettle();
    expect(intro, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('festival reduced motion keeps the skin and skips the intro', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final api = _FestivalHomeApi()
      ..festival = {'enabled': true, 'theme': 'new-year'};
    Get.replace<ApiClient>(api);
    await showHome(tester, settle: false);
    expect(find.byKey(const ValueKey('home-festival-skin')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('home-festival-ornament')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('home-festival-intro')), findsNothing);
    expect(find.byKey(const ValueKey('home-festival-particles')), findsNothing);
    expect(find.byType(HomeHero), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('festival ornament respects image-only marketing banners', (
    tester,
  ) async {
    final api = _FestivalHomeApi()
      ..festival = {'enabled': false, 'theme': 'new-year'};
    Get.replace<ApiClient>(api);
    final promos = _LimitedDealApi(
      banners: [
        {
          'id': 13,
          'cardStyle': 2,
          'altI18n': {'en': 'Coupon artwork'},
          'mobileImageUrl': 'https://example.com/coupon.jpg',
        },
        {
          'id': 14,
          'eyebrowI18n': {'en': 'Regular service'},
          'titleI18n': {'en': 'Book any cleaning service'},
        },
      ],
    );
    Get.put(PopupPromotions(promos, Get.find<KeyValueStore>()));
    await showHome(tester);
    final controller = Get.find<HomeController>();
    final intro = find.byKey(const ValueKey('home-festival-intro'));
    final skin = find.byKey(const ValueKey('home-festival-skin'));
    final ornament = find.byKey(const ValueKey('home-festival-ornament'));
    final banner = find.byKey(const ValueKey('home-hero-card'));
    expect(
      find.descendant(of: banner, matching: find.byType(FilledButton)),
      findsNothing,
    );

    api.festival = {'enabled': true, 'theme': 'new-year'};
    await controller.loadFestivalTheme();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(skin, findsOneWidget);
    expect(ornament, findsNothing);
    expect(intro, findsNothing);

    Finder indicator(String label) => find.byWidgetPredicate(
      (widget) =>
          widget is Semantics &&
          widget.properties.selected != null &&
          widget.properties.label == label,
    );
    await tester.tap(indicator('Regular service'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(ornament, findsOneWidget);
    expect(intro, findsOneWidget);
    await tester.pumpAndSettle();
    expect(intro, findsNothing);

    await tester.tap(indicator('Coupon artwork'));
    await tester.pumpAndSettle();
    expect(ornament, findsNothing);
    expect(skin, findsOneWidget);
    await tester.tap(indicator('Regular service'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(ornament, findsOneWidget);
    expect(intro, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Christmas changes only the approved decorative surfaces', (
    tester,
  ) async {
    final api = _FestivalHomeApi()
      ..festival = {'enabled': false, 'theme': 'christmas'};
    Get.replace<ApiClient>(api);
    await showHome(tester);
    final controller = Get.find<HomeController>();
    controller.packageGroups.assignAll(const [
      PackageGroup(
        id: 'preview',
        name: 'Party Plans',
        cards: [
          PackageCard(
            id: '201',
            title: 'Party Ready & Reset',
            price: 228,
            originalPrice: 250,
            visits: 2,
            validDays: 10,
            serviceCount: 2,
            serviceNames: ['Cleaning', 'Party Plans'],
          ),
        ],
      ),
    ]);
    await tester.pumpAndSettle();
    final intro = find.byKey(const ValueKey('home-christmas-intro'));
    final weather = find.byKey(const ValueKey('home-christmas-weather'));
    final search = find.byKey(const ValueKey('home-header-search'));
    final hero = find.byKey(const ValueKey('home-hero-card'));
    final book = find.descendant(of: hero, matching: find.byType(FilledButton));
    final servicesTitle = find.text('home.frequent'.tr);
    final packagesTitle = find.text('pkg.homeTitle'.tr);
    final viewAll = find.byKey(const ValueKey('home-package-view-all'));
    final originalRects = [
      search,
      hero,
      book,
      servicesTitle,
      viewAll,
    ].map(tester.getRect).toList();
    final originalPackagesTitle = tester.getRect(packagesTitle);

    api.festival = {'enabled': true, 'theme': 'christmas'};
    await controller.loadFestivalTheme();
    await pumpChristmas(tester);
    expect(intro, findsOneWidget);
    expect(tester.getRect(intro), const Rect.fromLTWH(0, 0, 390, 844));
    final artwork = tester.widget<Image>(
      find.byKey(const ValueKey('home-christmas-intro-art')),
    );
    expect(
      (artwork.image as AssetImage).assetName,
      'assets/images/festivals/christmas/intro.webp',
    );
    expect(artwork.fit, BoxFit.cover);
    final snow = tester.widget<CustomPaint>(
      find.byKey(const ValueKey('home-christmas-intro-weather')),
    );
    final canvas = TestRecordingCanvas();
    snow.painter!.paint(canvas, tester.getSize(intro));
    final draws = canvas.invocations.map(
      (record) => record.invocation.memberName,
    );
    expect(draws.where((method) => method == #translate), hasLength(14));
    expect(draws.where((method) => method == #drawCircle), hasLength(32));
    final crystalDiameters = canvas.invocations
        .map((record) => record.invocation)
        .where((call) => call.memberName == #scale)
        .map((call) => (call.positionalArguments.first as double) * 16);
    expect(crystalDiameters, everyElement(inInclusiveRange(18, 20)));
    expect(intro.hitTestable(), findsNothing);
    expect(find.byKey(const ValueKey('home-festival-skin')), findsNothing);
    expect(find.byKey(const ValueKey('home-festival-ornament')), findsNothing);
    for (final name in ['hat', 'pine', 'deer', 'burst']) {
      final decor = find.byKey(ValueKey('home-christmas-$name'));
      expect(decor, findsOneWidget);
      expect(decor.hitTestable(), findsNothing);
    }
    expect(weather, findsOneWidget);
    expect(weather.hitTestable(), findsNothing);
    expect(tester.widget<Material>(hero).color, const Color(0xff091a30));
    expect(
      [search, hero, book, servicesTitle, viewAll].map(tester.getRect).toList(),
      originalRects,
    );
    expect(
      tester.getRect(packagesTitle).topLeft,
      originalPackagesTitle.topLeft,
    );
    expect(tester.getRect(packagesTitle).height, originalPackagesTitle.height);
    expect(search.hitTestable(), findsOneWidget);
    expect(book.hitTestable(), findsOneWidget);

    await tester.tap(search);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(Get.currentRoute, AppRoutes.browse);
    expect(intro, findsNothing);
    Get.back();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(intro, findsNothing);

    api.festival = {'enabled': true, 'theme': 'ramadan'};
    await controller.loadFestivalTheme();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-festival-skin')), findsOneWidget);
    expect(weather, findsNothing);
    expect(find.byKey(const ValueKey('home-christmas-hat')), findsNothing);
    api.festival = {'enabled': true, 'theme': 'christmas'};
    await controller.loadFestivalTheme();
    await pumpChristmas(tester);
    expect(intro, findsNothing);
    expect(weather, findsOneWidget);
    api.failFestival = true;
    await controller.loadFestivalTheme();
    await tester.pumpAndSettle();
    expect(weather, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Christmas welcome finishes before an immediate promotion', (
    tester,
  ) async {
    final api = _FestivalHomeApi()
      ..festival = {'enabled': true, 'theme': 'christmas'};
    Get.replace<ApiClient>(api);
    Get.put(
      PopupPromotions(
        _LimitedDealApi(
          popups: [
            {
              'id': 31,
              'titleI18n': {'en': 'Special festive offer'},
              'popupFrequency': 2,
            },
          ],
        ),
        Get.find<KeyValueStore>(),
      ),
    );
    await showHome(tester, settle: false);
    await pumpChristmas(tester);
    final intro = find.byKey(const ValueKey('home-christmas-intro'));
    expect(intro, findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    await tester.pump(const Duration(milliseconds: 1300));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(intro, findsNothing);
    expect(find.text('Special festive offer'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final releaseOnTouch in [false, true]) {
    testWidgets(
      'Christmas initial promotion gate releases on ${releaseOnTouch ? 'touch' : 'timeout'} and ignores late welcome',
      (tester) async {
        final api = _DelayedFestivalHomeApi();
        Get.replace<ApiClient>(api);
        Get.put(
          PopupPromotions(
            _LimitedDealApi(
              popups: [
                {
                  'id': 32,
                  'titleI18n': {'en': 'Delayed configuration offer'},
                  'popupFrequency': 2,
                },
              ],
            ),
            Get.find<KeyValueStore>(),
          ),
        );
        await showHome(tester, settle: false);
        expect(find.byType(Dialog), findsNothing);
        if (releaseOnTouch) {
          await tester.tapAt(const Offset(4, 100));
        } else {
          await tester.pump(const Duration(milliseconds: 1000));
          expect(find.byType(Dialog), findsNothing);
          await tester.pump(const Duration(milliseconds: 300));
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Delayed configuration offer'), findsOneWidget);

        api.response.complete({'enabled': true, 'theme': 'christmas'});
        await tester.pump();
        await tester.tap(find.byTooltip('Close'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await pumpChristmas(tester);
        expect(
          Get.find<HomeController>().festivalTheme.value,
          FestivalTheme.christmas,
        );
        expect(
          find.byKey(const ValueKey('home-christmas-intro')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('home-christmas-hat')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final (width, height, landscape, fit) in [
    (320.0, 844.0, false, BoxFit.contain),
    (640.0, 844.0, false, BoxFit.contain),
    (760.0, 500.0, true, BoxFit.cover),
    (940.0, 390.0, true, BoxFit.contain),
  ]) {
    testWidgets('Christmas keeps the full welcome artwork at $width × $height', (
      tester,
    ) async {
      final api = _FestivalHomeApi()
        ..festival = {'enabled': true, 'theme': 'christmas'};
      Get.replace<ApiClient>(api);
      await showHome(tester, width: width, height: height, settle: false);
      await pumpChristmas(tester);
      final intro = find.byKey(const ValueKey('home-christmas-intro'));
      final artwork = find.byKey(const ValueKey('home-christmas-intro-art'));
      final letterbox = find.byKey(
        const ValueKey('home-christmas-intro-letterbox'),
      );
      expect(tester.getRect(intro), Rect.fromLTWH(0, 0, width, height));
      final image = tester.widget<Image>(artwork);
      expect(image.fit, fit);
      expect(
        (image.image as AssetImage).assetName,
        'assets/images/festivals/christmas/${landscape ? 'wide' : 'intro'}.webp',
      );
      expect(letterbox, fit == BoxFit.contain ? findsOneWidget : findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Christmas overlay waits for home and dismisses on background', (
    tester,
  ) async {
    final api = _FestivalHomeApi()
      ..festival = {'enabled': false, 'theme': 'christmas'};
    Get.replace<ApiClient>(api);
    await showHome(tester);
    final controller = Get.find<HomeController>();
    final shell = Get.find<ShellController>();
    final intro = find.byKey(const ValueKey('home-christmas-intro'));
    shell.go(3);
    await tester.pumpAndSettle();
    api.festival = {'enabled': true, 'theme': 'christmas'};
    await controller.loadFestivalTheme();
    await pumpChristmas(tester);
    expect(intro, findsNothing);
    shell.go(0);
    await pumpChristmas(tester);
    expect(intro, findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(intro, findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await pumpChristmas(tester);
    expect(intro, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Christmas reduced motion and RTL preserve a narrow home', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final api = _FestivalHomeApi()
      ..festival = {'enabled': true, 'theme': 'christmas'};
    Get.replace<ApiClient>(api);
    await showHome(tester, language: 'ar', width: 320, scale: 2, settle: false);
    await pumpChristmas(tester);
    expect(find.byKey(const ValueKey('home-christmas-intro')), findsNothing);
    expect(find.byKey(const ValueKey('home-christmas-hat')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-christmas-pine')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('home-header-search')).hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Christmas never covers an image-only campaign and scroll dismisses the welcome',
    (tester) async {
      final api = _FestivalHomeApi()
        ..festival = {'enabled': true, 'theme': 'christmas'};
      Get.replace<ApiClient>(api);
      Get.put(
        PopupPromotions(
          _LimitedDealApi(
            banners: [
              {
                'id': 61,
                'cardStyle': 2,
                'altI18n': {'en': 'Coupon artwork'},
                'mobileImageUrl': 'https://example.com/coupon.jpg',
              },
              {
                'id': 62,
                'eyebrowI18n': {'en': 'Regular service'},
                'titleI18n': {'en': 'Book cleaning'},
              },
            ],
          ),
          Get.find<KeyValueStore>(),
        ),
      );
      await showHome(tester, settle: false);
      await pumpChristmas(tester);
      final intro = find.byKey(const ValueKey('home-christmas-intro'));
      final weather = find.byKey(const ValueKey('home-christmas-weather'));
      final hero = find.byKey(const ValueKey('home-hero-card'));
      expect(intro, findsOneWidget);
      expect(weather, findsNothing);
      expect(
        find.descendant(of: hero, matching: find.byType(FilledButton)),
        findsNothing,
      );
      await tester.drag(find.byType(ListView).first, const Offset(0, -130));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final controller = Get.find<HomeController>();
      expect(controller.scrollController.offset, greaterThan(0));
      expect(intro, findsNothing);
      controller.scrollController.jumpTo(0);
      await tester.pump();
      Finder indicator(String title) => find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.selected != null &&
            widget.properties.label == title,
      );
      await tester.tap(indicator('Regular service'));
      await tester.pump();
      expect(weather, findsOneWidget);
      expect(intro, findsNothing);
      await tester.tap(indicator('Coupon artwork'));
      await tester.pump();
      expect(weather, findsNothing);
      expect(intro, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Christmas enabled after an interaction applies only the static skin',
    (tester) async {
      final api = _FestivalHomeApi()
        ..festival = {'enabled': false, 'theme': 'christmas'};
      Get.replace<ApiClient>(api);
      await showHome(tester);
      await tester.drag(find.byType(ListView).first, const Offset(0, -130));
      await tester.pumpAndSettle();
      final controller = Get.find<HomeController>();
      api.festival = {'enabled': true, 'theme': 'christmas'};
      await controller.loadFestivalTheme();
      await pumpChristmas(tester);
      expect(find.byKey(const ValueKey('home-christmas-intro')), findsNothing);
      expect(find.byKey(const ValueKey('home-christmas-hat')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final (language, width, scale, headings, steps, reasons) in [
    (
      'en',
      390.0,
      1.0,
      ['How to book', 'Why HourX'],
      ['Choose a service', 'Confirm booking', 'Pay securely'],
      ['Dubai-based', 'Easy booking', 'Manage visits'],
    ),
    (
      'zh',
      320.0,
      2.0,
      ['如何预约', '为什么选择 HourX'],
      ['选择服务', '确认预约', '安全支付'],
      ['迪拜上门', '轻松预约', '管理预约'],
    ),
    (
      'ar',
      320.0,
      2.0,
      ['طريقة الحجز', 'لماذا HourX'],
      ['اختر خدمة', 'أكّد الحجز', 'ادفع بأمان'],
      ['خدمات في دبي', 'حجز سهل', 'إدارة الزيارات'],
    ),
  ]) {
    testWidgets('native home has two compact three-column cards in $language', (
      tester,
    ) async {
      await showHome(tester, language: language, width: width, scale: scale);

      final stepsCard = find.byKey(const ValueKey('home-booking-steps'));
      final reasonsCard = find.byKey(const ValueKey('home-why-hourx'));
      await tester.scrollUntilVisible(
        stepsCard,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      for (final (card, title, labels) in [
        (stepsCard, headings.first, steps),
        (reasonsCard, headings.last, reasons),
      ]) {
        expect(
          find.descendant(of: card, matching: find.text(title)),
          findsOneWidget,
        );
        final labelRects = labels.map((label) {
          final finder = find.descendant(of: card, matching: find.text(label));
          expect(finder, findsOneWidget);
          return tester.getRect(finder);
        }).toList();
        expect(labelRects.map((rect) => rect.top).toSet(), hasLength(1));
        for (var index = 1; index < labelRects.length; index++) {
          final previous = labelRects[index - 1].center.dx;
          expect(
            labelRects[index].center.dx,
            language == 'ar' ? lessThan(previous) : greaterThan(previous),
          );
        }
      }

      final stepsRect = tester.getRect(stepsCard);
      final reasonsRect = tester.getRect(reasonsCard);
      expect(reasonsRect.top - stepsRect.bottom, 12);
      if (scale == 1) expect(reasonsRect.bottom - stepsRect.top, lessThan(290));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('home banner button opens its configured campaign', (
    tester,
  ) async {
    final api = _CampaignBannerApi();
    Get.replace<ApiClient>(api);
    Get.put(PopupPromotions(api, Get.find<KeyValueStore>()));
    await showHome(tester);

    final button = find.widgetWithText(FilledButton, 'Book Home Cleaning');
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    expect(button.hitTestable(), findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(Get.currentRoute, AppRoutes.campaign);
    expect(find.text('Home Cleaning 20% Off'), findsOneWidget);
    expect(find.text('Basic Home Cleaning'), findsOneWidget);
  });

  testWidgets('home banner preserves its configured H5 search keyword', (
    tester,
  ) async {
    final api = _SearchBannerApi();
    Get.replace<ApiClient>(api);
    Get.replace<CatalogRepository>(RemoteCatalogRepository(api));
    Get.put(PopupPromotions(api, Get.find<KeyValueStore>()));
    await showHome(tester);

    final button = find.widgetWithText(FilledButton, 'Find Deep Cleaning');
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    expect(button.hitTestable(), findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(Get.currentRoute, AppRoutes.browse);
    expect(api.searchKeywords, ['deep cleaning']);
    expect(Get.find<ServicesController>().query.value, 'deep cleaning');
    expect(find.text('Apartment Deep Cleaning'), findsOneWidget);
  });

  for (final width in [320.0, 390.0]) {
    testWidgets(
      'address, banner, services and deals follow the homepage order at $width',
      (tester) async {
        final api = _LimitedDealApi(
          banners: [
            {
              'id': 12,
              'eyebrowI18n': {'en': 'AC Services'},
              'titleI18n': {'en': '20% off your'},
              'titleLine2I18n': {'en': 'first booking'},
              'subtitleI18n': {'en': 'Cleaning & repair'},
              'badgeI18n': {'en': 'Code WELCOME20'},
              'buttonI18n': {'en': 'Book AC Service'},
              'linkType': 3,
              'spuId': 101,
            },
          ],
        );
        Get.put(PopupPromotions(api, Get.find<KeyValueStore>()));
        await showHome(tester, width: width);

        final banner = find.byKey(const ValueKey('home-hero-card'));
        final copy = find.text('20% off your');
        final photo = find.descendant(of: banner, matching: find.byType(Image));
        final address = find.byKey(const ValueKey('home-address'));
        final services = find.text('home.frequent'.tr);
        final deals = find.text('home.limitedTimeDeals'.tr);
        for (final section in [address, banner, services, deals]) {
          expect(tester.getTopLeft(section).dx, closeTo(16, .01));
        }
        expect(tester.getTopRight(banner).dx, closeTo(width - 16, .01));
        expect(tester.getSize(banner).height, lessThan(190));
        expect(
          tester.getTopLeft(copy).dx,
          lessThan(tester.getTopLeft(photo).dx),
        );
        expect(find.text('first booking'), findsOneWidget);
        expect(find.text('Cleaning & repair'), findsOneWidget);
        expect(find.text('Code WELCOME20'), findsOneWidget);
        final headerSearch = find.byKey(const ValueKey('home-header-search'));
        expect(
          find.descendant(
            of: headerSearch,
            matching: find.text(width < 360 ? 'Search' : 'Search services'),
          ),
          findsOneWidget,
        );
        expect(
          find.widgetWithText(FilledButton, 'Book AC Service').hitTestable(),
          findsOneWidget,
        );
        expect(
          tester.getBottomLeft(headerSearch).dy,
          lessThan(tester.getTopLeft(address).dy),
        );
        expect(
          tester.getBottomLeft(address).dy,
          lessThan(tester.getTopLeft(banner).dy),
        );
        expect(
          tester.getTopLeft(services).dy,
          lessThan(tester.getTopLeft(deals).dy),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('an image-only hero stays compact and follows its image link', (
    tester,
  ) async {
    final api = _LimitedDealApi(
      banners: [
        {
          'id': 13,
          'cardStyle': 2,
          'altI18n': {'en': 'Home cleaning artwork'},
          'mobileImageUrl': 'https://example.com/coupon.jpg',
          'imageLink': 'https://www.hourxhome.com/h5/#/services/search?keyword=home%20cleaning',
        },
      ],
    );
    Get.put(PopupPromotions(api, Get.find<KeyValueStore>()));
    await showHome(tester, width: 320);

    final banner = find.byKey(const ValueKey('home-hero-card'));
    final artwork = find.descendant(
      of: banner,
      matching: find.byWidgetPredicate(
        (widget) => widget is Image && widget.image is NetworkImage,
      ),
    );
    expect(tester.getSize(banner).height, 140);
    expect(tester.widget<Image>(artwork).fit, BoxFit.contain);
    expect(
      find.descendant(of: banner, matching: find.byType(FilledButton)),
      findsNothing,
    );
    await tester.tap(banner);
    await tester.pumpAndSettle();
    expect(Get.currentRoute, AppRoutes.browse);
    expect(Get.find<ServicesController>().query.value, 'home cleaning');
    expect(tester.takeException(), isNull);
  });

  test(
    'a configured image-only deal keeps its localized label and image',
    () async {
      final deals = await PopupPromotions(
        _LimitedDealApi(
          configured: [
            {
              'id': 4,
              'cardStyle': 2,
              'mobileImageUrl': 'https://example.com/coupon.jpg',
              'altI18n': {'en': 'Cleaning coupon', 'zh': '清洁优惠券'},
              'linkType': 3,
              'spuId': 101,
            },
          ],
        ),
        Get.find<KeyValueStore>(),
      ).loadLimitedTimeDeals(signedIn: false, locale: 'zh');

      expect(deals.first.title, '清洁优惠券');
      expect(deals.first.image, 'https://example.com/coupon.jpg');
      expect(deals.first.price, isNull);
      expect(deals.first.promotion?.linkType, 3);
      expect(deals.first.id, 'promotion-4');
      expect(deals.first.containArtwork, isTrue);
      expect(deals[1].containArtwork, isFalse);
    },
  );

  test(
    'chinese deals use zh-CN copy and a chinese subtitle as the title',
    () async {
      final deals = await PopupPromotions(
        _NamedDealApi(),
        Get.find<KeyValueStore>(),
      ).loadLimitedTimeDeals(signedIn: false, locale: 'zh');

      expect(deals, hasLength(2));
      expect(deals[0].title, '居家疗愈优惠套餐');
      expect(deals[0].subtitle, isEmpty);
      expect(deals[1].title, '按摩加女佣');
      expect(deals[1].subtitle, '节省 80%');
    },
  );

  for (final (language, scale, dx) in [('en', 1.4, -1.0), ('ar', 2.0, 1.0)]) {
    testWidgets('limited-time deals fit, swipe and open service in $language', (
      tester,
    ) async {
      final api = _LimitedDealApi();
      Get.put(PopupPromotions(api, Get.find<KeyValueStore>()));
      await showHome(tester, width: 320, language: language, scale: scale);
      expect(api.homeReads, 1);

      final rail = find.byKey(const ValueKey('limited-time-deals-rail'));
      await tester.scrollUntilVisible(
        rail,
        260,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      final first = find.byKey(const ValueKey('limited-time-campaign-1'));
      final second = find.byKey(const ValueKey('limited-time-campaign-2'));
      final last = find.byKey(const ValueKey('limited-time-campaign-3'));
      final viewport = tester.getRect(rail);
      bool fits(Rect card) =>
          card.left >= viewport.left && card.right <= viewport.right;
      final visible = [tester.getRect(first), tester.getRect(second)];
      expect(visible.every(fits), isTrue);
      expect(find.text('AED 240.00'), findsOneWidget);
      expect(find.text('290.00'), findsOneWidget);
      // The second card has no badge, quota, or crossed-out original price.
      expect(
        tester.getTopLeft(find.text('At-home massage deal')).dy,
        closeTo(tester.getTopLeft(find.text('Home cleaning deal')).dy, .01),
      );
      expect(
        tester.getTopLeft(find.text('AED 240.00')).dy,
        closeTo(tester.getTopLeft(find.text('AED 72.00')).dy, .01),
      );
      expect(tester.takeException(), isNull);

      await tester.drag(rail, Offset(220 * dx, 0));
      await tester.pumpAndSettle();
      expect(fits(tester.getRect(last)), isTrue);
      expect(tester.takeException(), isNull);
      await tester.tap(last);
      await tester.pumpAndSettle();
      expect(Get.currentRoute, AppRoutes.service);
      expect(Get.arguments, '103');
    });
  }

  for (final width in [320.0, 390.0]) {
    for (final language in ['en', 'zh', 'ar']) {
      testWidgets('booking-first home fits $width in $language at large text', (
        tester,
      ) async {
        await showHome(tester, width: width, language: language, scale: 1.4);
        expect(
          find.byKey(const ValueKey('home-header-search')),
          findsOneWidget,
        );
        expect(find.byType(HomeHero), findsOneWidget);
        expect(find.text('home.title'.tr), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('nav.cart'.tr).last);
        await tester.pumpAndSettle();
        expect(Get.currentRoute, AppRoutes.login);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(Get.currentRoute, AppRoutes.shell);
        expect(Get.find<ShellController>().index.value, 0);
        expect(
          find.byKey(const ValueKey('home-header-search')),
          findsOneWidget,
        );
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -500));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final count in [7, 8]) {
    testWidgets('home hides See all with $count categories', (tester) async {
      Get.replace<CatalogRepository>(_LongNameCatalog(categoryCount: count));
      await showHome(tester);
      await tester.scrollUntilVisible(
        find.text(_LongNameCatalog.labels[count - 1]),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('home.seeAll'.tr), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (width, scale) in [(390.0, 1.0), (320.0, 1.0), (390.0, 2.0)]) {
    testWidgets(
      'home shortcuts and all categories open the right services at $width / $scale',
      (tester) async {
        Get.replace<CatalogRepository>(_LongNameCatalog());
        await showHome(tester, width: width, scale: scale);
        expect(tester.takeException(), isNull);
        final first = find.text(_LongNameCatalog.labels.first);
        await tester.scrollUntilVisible(
          first,
          120,
          scrollable: find.byType(Scrollable).first,
        );
        await Scrollable.ensureVisible(tester.element(first), alignment: 0.25);
        await tester.pumpAndSettle();
        final glyphs = <Offset>[];
        for (final label in _LongNameCatalog.labels) {
          final text = find.text(label);
          expect(text.hitTestable(), findsOneWidget);
          expect(tester.widget<Text>(text).textAlign, TextAlign.center);
          expect(tester.widget<Text>(text).maxLines, isNull);
          final tile = find.ancestor(of: text, matching: find.byType(InkWell));
          final glyph = find.descendant(
            of: tile,
            matching: find.byType(CatalogGlyph),
          );
          final center = tester.getCenter(glyph);
          expect(tester.getCenter(text).dx, closeTo(center.dx, 0.01));
          expect(tester.getTopLeft(text).dy, greaterThan(center.dy));
          glyphs.add(center);
        }
        for (var i = 0; i < glyphs.length; i++) {
          expect(glyphs[i].dy, closeTo(glyphs[i < 4 ? 0 : 4].dy, 0.01));
          expect(glyphs[i].dx, closeTo(glyphs[i % 4].dx, 0.01));
        }
        expect(glyphs[4].dy, greaterThan(glyphs[0].dy));
        expect(glyphs[3].dx, greaterThan(glyphs[2].dx));
        expect(find.text(_LongNameCatalog.extraCategory), findsNothing);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text(_LongNameCatalog.labels.last));
        await tester.pumpAndSettle();
        expect(Get.currentRoute, AppRoutes.browse);
        expect(Get.arguments, 'server-category-7');
        Get.back<void>();
        await tester.pumpAndSettle();

        final seeAll = find.text('home.seeAll'.tr);
        await Scrollable.ensureVisible(tester.element(seeAll), alignment: 0.25);
        await tester.tap(seeAll);
        await tester.pumpAndSettle();
        expect(Get.currentRoute, AppRoutes.serviceCategories);
        expect(find.text('categories.title'.tr), findsOneWidget);
        expect(find.text(_LongNameCatalog.extraService), findsNothing);
        expect(find.text(_LongNameCatalog.otherService), findsNothing);

        final extraCategory = find.text(_LongNameCatalog.extraCategory);
        await tester.scrollUntilVisible(extraCategory, 120);
        await tester.tap(extraCategory);
        await tester.pumpAndSettle();
        expect(Get.currentRoute, AppRoutes.browse);
        expect(Get.arguments, 'server-category-8');
        expect(find.text(_LongNameCatalog.extraService), findsOneWidget);
        expect(find.text(_LongNameCatalog.otherService), findsNothing);
        expect(tester.takeException(), isNull);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(Get.currentRoute, AppRoutes.serviceCategories);
      },
    );
  }

  for (final language in ['en', 'zh', 'ar']) {
    testWidgets(
      'package discovery preserves catalog facts and opens real package in $language',
      (tester) async {
        await showHome(tester, width: 320, language: language, scale: 1.4);
        Get.find<HomeController>().packageGroups.assignAll([
          const PackageGroup(
            id: 'fixture-group',
            name: 'Home care',
            cards: [
              PackageCard(
                id: '11',
                title: 'Family home care',
                price: 399,
                originalPrice: 499,
                visits: 4,
                validDays: 30,
                serviceNames: ['Cleaning', 'AC care'],
              ),
            ],
          ),
        ]);
        await tester.pumpAndSettle();
        final card = find.byKey(const ValueKey('home-package-11'));
        await tester.scrollUntilVisible(
          card,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: card, matching: find.text('Family home care')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: card, matching: find.text('AED 399.00')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: card, matching: find.text('AED 499.00')),
          findsNothing,
        );
        expect(
          find.descendant(
            of: card,
            matching: find.text(
              'pkg.perVisit'.trParams({'price': 'AED 99.75'}),
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: card,
            matching: find.textContaining(
              'pkg.catalogVisits'.trParams({'count': '4'}),
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: card,
            matching: find.textContaining(
              'pkg.validDays'.trParams({'days': '30'}),
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: card,
            matching: find.text('pkg.savePercent'.trParams({'percent': '20'})),
          ),
          findsNothing,
        );
        expect(
          find.descendant(of: card, matching: find.text('Cleaning')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
        await tester.tap(card);
        await tester.pumpAndSettle();
        expect(Get.currentRoute, AppRoutes.packages);
        expect(Get.arguments, '11');
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'commerce home shelf keeps real facts and navigation at scale $scale',
      (tester) async {
        Get.replace<CatalogRepository>(_LongNameCatalog());
        await showHome(tester, width: 390, scale: scale);
        Get.find<HomeController>().packageGroups.assignAll([
          const PackageGroup(
            id: 'actual-category',
            name: 'Home care',
            cards: [
              PackageCard(
                id: '201',
                title: 'Deep cleaning bundle',
                price: 399,
                originalPrice: 499,
                visits: 4,
                validDays: 30,
                serviceCount: 2,
                serviceNames: ['Cleaning', 'AC care'],
              ),
              PackageCard(
                id: '202',
                title: 'Air conditioning care',
                price: 249,
                visits: 2,
                validDays: 60,
                serviceCount: 1,
                serviceNames: ['AC care'],
              ),
            ],
          ),
        ]);
        await tester.pumpAndSettle();
        final first = find.byKey(const ValueKey('home-package-201'));
        final second = find.byKey(const ValueKey('home-package-202'));
        await tester.scrollUntilVisible(
          first,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.byTooltip('pkg.catalogPrevious'.tr), findsNothing);
        expect(find.byTooltip('pkg.catalogNext'.tr), findsNothing);
        if (scale == 1) {
          expect(
            tester.getTopLeft(first).dy,
            closeTo(tester.getTopLeft(second).dy, 1),
          );
          expect(
            tester.getTopLeft(first).dx,
            lessThan(tester.getTopLeft(second).dx),
          );
        }
        expect(
          find.descendant(
            of: first,
            matching: find.textContaining(
              'pkg.catalogVisits'.trParams({'count': '4'}),
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: first,
            matching: find.textContaining(
              'pkg.validDays'.trParams({'days': '30'}),
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: first,
            matching: find.text('pkg.savePercent'.trParams({'percent': '20'})),
          ),
          findsNothing,
        );
        expect(
          find.descendant(of: second, matching: find.textContaining('Save')),
          findsNothing,
        );
        expect(
          find.descendant(
            of: second,
            matching: find.textContaining('1 service'),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: second,
            matching: find.textContaining(
              'pkg.perVisit'.trParams({'price': 'AED 124.50'}),
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: second, matching: find.text('AED 249.00')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        final firstCard = tester.getTopLeft(first);
        await tester.dragFrom(
          firstCard + const Offset(30, 60),
          const Offset(-260, 0),
        );
        await tester.pumpAndSettle();
        expect(second.hitTestable(), findsOneWidget);
        await tester.tap(second);
        await tester.pumpAndSettle();
        expect(Get.currentRoute, AppRoutes.packages);
        expect(Get.arguments, '202');
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final (language, longTitle) in [
    (
      'en',
      'Apartment painting and deep cleaning for multiple rooms and flexible appointments',
    ),
    ('zh', '全屋墙面粉刷和深度清洁服务套餐，适合需要分次预约多个房间的家庭'),
    (
      'ar',
      'باقة طلاء الشقة والتنظيف العميق لعدة غرف مع مواعيد مرنة وزيارات متعددة',
    ),
  ]) {
    testWidgets('home package rows and card edges align in $language', (
      tester,
    ) async {
      await showHome(tester, width: 320, scale: 2, language: language);
      const id = 'aligned';
      Get.find<HomeController>().packageGroups.assignAll([
        PackageGroup(
          id: id,
          name: 'Painting',
          cards: [
            PackageCard(
              id: 'long',
              title: longTitle,
              price: 399,
              originalPrice: 499,
              visits: 4,
              validDays: 30,
              serviceCount: 2,
            ),
            const PackageCard(id: 'short', title: 'AC', price: 249),
            const PackageCard(
              id: 'medium',
              title: 'Home care',
              price: 149,
              visits: 1,
              validDays: 60,
            ),
          ],
        ),
        const PackageGroup(
          id: 'different',
          name: 'Other',
          cards: [PackageCard(id: 'other', title: 'Other', price: 349)],
        ),
      ]);
      await tester.pumpAndSettle();

      final rail = find.byKey(const ValueKey('package-card-rail-$id'));
      await tester.scrollUntilVisible(
        rail,
        230,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      final first = find.byKey(const ValueKey('home-package-long'));
      final second = find.byKey(const ValueKey('home-package-short'));
      final third = find.byKey(const ValueKey('home-package-medium'));
      final direction = language == 'ar' ? 1.0 : -1.0;
      double leading(Rect rect) => language == 'ar' ? rect.right : rect.left;
      double baseline(Finder finder) {
        final text = tester.renderObject<RenderParagraph>(finder);
        return text.localToGlobal(Offset.zero).dy +
            text.getDryBaseline(text.constraints, TextBaseline.alphabetic)!;
      }

      final firstRect = tester.getRect(first);
      final railRect = tester.getRect(rail);
      expect(leading(firstRect), closeTo(leading(railRect), 1));
      final peek = tester.getRect(second).intersect(railRect).width;
      expect(peek, greaterThan(0));
      expect(peek, lessThan(tester.getSize(second).width));
      for (final sibling in [second, third]) {
        expect(tester.getRect(sibling).top, closeTo(firstRect.top, .01));
        expect(tester.getRect(sibling).bottom, closeTo(firstRect.bottom, .01));
      }
      final long = find.text(longTitle);
      expect(tester.widget<Text>(long).maxLines, 2);
      expect(
        tester.getTopLeft(long).dy,
        closeTo(tester.getTopLeft(find.text('AC')).dy, .01),
      );
      final firstDetails = find.textContaining(
        'pkg.validDays'.trParams({'days': '30'}),
      );
      final thirdDetails = find.textContaining(
        'pkg.validDays'.trParams({'days': '60'}),
      );
      expect(
        tester.getTopLeft(firstDetails).dy,
        closeTo(tester.getTopLeft(thirdDetails).dy, .01),
      );
      final firstPrice = baseline(find.text('AED 399.00'));
      expect(baseline(find.text('AED 249.00')), closeTo(firstPrice, .01));
      expect(baseline(find.text('AED 149.00')), closeTo(firstPrice, .01));
      expect(
        find.text('pkg.perVisit'.trParams({'price': 'AED 99.75'})),
        findsOneWidget,
      );

      await tester.drag(rail, Offset(direction * 650, 0));
      await tester.pumpAndSettle();
      expect(
        leading(tester.getRect(third)),
        closeTo(leading(tester.getRect(rail)), 1),
      );
      for (final group in ['different', id]) {
        final chip = find.byKey(ValueKey('package-category-$group'));
        await Scrollable.ensureVisible(tester.element(chip), alignment: .25);
        await tester.pumpAndSettle();
        await tester.tap(chip);
        await tester.pumpAndSettle();
      }
      expect(
        leading(tester.getRect(first)),
        closeTo(leading(tester.getRect(rail)), 1),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('home Packages section keeps category filters and View all', (
    tester,
  ) async {
    await showHome(tester, width: 390);
    Get.find<HomeController>().packageGroups.assignAll([
      const PackageGroup(
        id: 'home-care',
        name: 'Home care',
        cards: [PackageCard(id: '11', title: 'Family home care', price: 399)],
      ),
      const PackageGroup(
        id: 'cooling',
        name: 'Cooling',
        cards: [PackageCard(id: '12', title: 'Cooling care', price: 249)],
      ),
    ]);
    await tester.pumpAndSettle();
    final all = find.byKey(const ValueKey('home-package-view-all'));
    final cooling = find.byKey(const ValueKey('package-category-cooling'));
    await tester.scrollUntilVisible(
      cooling,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Packages'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-package-11')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-package-12')), findsNothing);
    await tester.tap(cooling);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-package-11')), findsNothing);
    expect(find.byKey(const ValueKey('home-package-12')), findsOneWidget);
    await tester.ensureVisible(all);
    await tester.pumpAndSettle();
    expect(all.hitTestable(), findsOneWidget);
    await tester.tap(all);
    await tester.pumpAndSettle();
    expect(Get.currentRoute, AppRoutes.packages);
    expect(Get.arguments, isNull);
  });

  testWidgets('header search opens focused browse and submits its query', (
    tester,
  ) async {
    await showHome(tester);
    final search = find.byKey(const ValueKey('home-header-search'));
    final language = find.byKey(const ValueKey('home-language'));
    expect(search.hitTestable(), findsOneWidget);
    expect(
      tester.getCenter(search).dy,
      closeTo(tester.getCenter(language).dy, 1),
    );
    expect(find.byType(TextField), findsNothing);

    await tester.tap(search);
    await tester.pumpAndSettle();
    final input = find.byKey(const ValueKey('h5-browse-search'));
    expect(Get.currentRoute, AppRoutes.browse);
    expect(tester.widget<TextField>(input).focusNode?.hasFocus, isTrue);

    await tester.enterText(input, '  AC  ');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    final services = Get.find<ServicesController>();
    expect(services.query.value.trim(), 'AC');
    expect(services.visible.map((item) => item.id), ['ac-service']);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'home address keeps guest data hidden and resumes after sign-in',
    (tester) async {
      final api = _SavedHomeAddressApi();
      Get.replace<ApiClient>(api);
      await showHome(tester);
      final address = find.byKey(const ValueKey('home-address'));
      expect(address.hitTestable(), findsOneWidget);
      expect(find.text('home.chooseAddress'.tr), findsOneWidget);
      expect(find.text('Dubai Marina'), findsNothing);
      final book = Get.find<AddressBook>();
      await book.add(
        const SavedAddress(
          id: 'local-1',
          label: 'home',
          title: 'Cached guest address',
          line: 'Guest street',
          building: 'Guest tower',
          unit: '1204',
          firstName: 'Guest',
          lastName: '',
          phone: '501234567',
          access: '',
          placeId: '',
          community: 'Business Bay',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Cached guest address'), findsNothing);
      expect(find.textContaining('Guest tower'), findsNothing);
      await tester.tap(address);
      await tester.pumpAndSettle();
      expect(Get.currentRoute, AppRoutes.login);
      expect(api.addressReads, 0);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(Get.currentRoute, AppRoutes.shell);
      expect(address.hitTestable(), findsOneWidget);
      await tester.tap(address);
      await tester.pumpAndSettle();
      expect(Get.currentRoute, AppRoutes.login);
      await tester.runAsync(
        () => Get.find<AuthController>().adopt(
          const Session(token: 'test', account: 'home-test@example.com'),
        ),
      );
      Get.back(result: true);
      await tester.pumpAndSettle();
      expect(Get.currentRoute, AppRoutes.addresses);
      expect(find.text('addr.yours'.tr), findsOneWidget);
      expect(find.text('Business Bay apartment'), findsOneWidget);
      expect(api.addressReads, 1);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Business Bay apartment'), findsOneWidget);
      await tester.tap(address);
      await tester.pumpAndSettle();
      expect(Get.currentRoute, AppRoutes.addresses);
      expect(api.addressReads, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'home shows actual upcoming and rebooking data without promoting local drafts',
    (tester) async {
      final future = DateTime.now().toUtc().add(const Duration(days: 1));
      final upcoming = _order('future', scheduledAt: future);
      remoteOrders.items = [
        _order('created-without-visit'),
        _order('later', scheduledAt: future.add(const Duration(days: 2))),
        upcoming,
        _order('past', scheduledAt: future.subtract(const Duration(days: 3))),
        _order('history', code: 2, spuId: 'sofa-cleaning'),
      ];
      await tester.runAsync(
        () => Get.find<AuthController>().adopt(
          const Session(token: 'test', account: 'home-test@example.com'),
        ),
      );
      await Get.find<BookingStore>().add(
        BookingDraft(
          id: 'draft-only',
          title: 'Local draft must stay out',
          priceAed: 99,
          day: future,
          slot: '10:00',
          address: '',
          contact: '',
          note: '',
        ),
      );
      // The home screen no longer creates a full order-list request. Model a
      // prior explicit Orders visit, then verify its existing data is reused.
      final orders = Get.put(OrdersController());
      await orders.reload();
      await showHome(tester);
      final upcomingCard = find.byKey(const ValueKey('home-upcoming-future'));
      await tester.scrollUntilVisible(
        upcomingCard,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(upcomingCard, findsOneWidget);
      expect(
        find.byKey(const ValueKey('home-upcoming-created-without-visit')),
        findsNothing,
      );
      expect(find.text('Local draft must stay out'), findsNothing);
      await tester.tap(upcomingCard);
      await tester.pumpAndSettle();
      expect(Get.currentRoute, AppRoutes.bookingDetail);
      expect(identical(Get.arguments, upcoming), isTrue);
      Get.back<void>();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-rebook-history')), findsNothing);
      expect(find.text('再次预约'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Home and About end without a website footer', (tester) async {
    await showHome(tester);
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('home.finalTitle'.tr),
      400,
      scrollable: scrollable,
    );
    await tester.drag(scrollable, const Offset(0, -1000));
    await tester.pumpAndSettle();
    expect(find.text('home.browse'.tr).hitTestable(), findsOneWidget);
    expect(find.text('Quick Links'), findsNothing);
    expect(find.text('Facebook'), findsNothing);
    for (final tab in ['nav.home', 'nav.cart', 'nav.account']) {
      expect(find.bySemanticsLabel(tab.tr).hitTestable(), findsOneWidget);
    }

    await tester.tap(find.bySemanticsLabel('nav.account'.tr));
    await tester.pumpAndSettle();
    final about = find.text('account.about'.tr);
    await tester.scrollUntilVisible(about, 250, scrollable: scrollable);
    await tester.tap(about);
    await tester.pumpAndSettle();
    expect(Get.currentRoute, AppRoutes.about);
    expect(find.text('home.title'.tr), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('home.finalTitle'.tr),
      450,
      scrollable: scrollable,
    );
    await tester.drag(scrollable, const Offset(0, -1000));
    await tester.pumpAndSettle();
    expect(find.text('home.browse'.tr).hitTestable(), findsOneWidget);
    expect(find.text('Quick Links'), findsNothing);
    expect(find.text('Facebook'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'changing language refreshes the order cards while Orders is offscreen',
    (tester) async {
      remoteOrders.payload = [
        {
          'orderNo': 'upcoming-visit',
          'spuNameI18n': {'en': 'Moxibustion Therapy', 'zh': '艾灸疗法'},
          'statusNameI18n': {'zh': '已确认'},
          'serviceDateTime': DateTime.now()
              .toUtc()
              .add(const Duration(days: 1))
              .toIso8601String(),
        },
        {
          'orderNo': 'past-visit',
          'spuId': 123,
          'spuNameI18n': {'en': 'Basic Home Cleaning', 'zh': '基本家庭清洁'},
          'statusName': '已完成',
        },
      ];
      await tester.runAsync(
        () => Get.find<AuthController>().adopt(
          const Session(token: 'test', account: 'home-test@example.com'),
        ),
      );
      await showHome(tester, language: 'zh');
      final orders = Get.find<OrdersController>();
      await orders.setActive(true);
      await orders.setActive(false);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('home-upcoming-upcoming-visit')),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('艾灸疗法'), findsOneWidget);
      expect(find.text('正在安排服务'), findsOneWidget);
      expect(find.text('基本家庭清洁'), findsNothing);

      await Get.find<LocaleController>().setLocale(const Locale('en'));
      await tester.pumpAndSettle();
      expect(find.text('Moxibustion Therapy'), findsOneWidget);
      expect(find.text('Arranging service'), findsOneWidget);
      expect(find.text('Basic Home Cleaning'), findsNothing);
      expect(find.text('Completed'), findsNothing);
      expect(find.text('艾灸疗法'), findsNothing);
      expect(find.text('已确认'), findsNothing);
      expect(find.text('基本家庭清洁'), findsNothing);
    },
  );

  for (final refresh in ['home tab', 'foreground', 'while viewing home']) {
    testWidgets('home shows a completed booking after refresh from $refresh', (
      tester,
    ) async {
      final row = <String, dynamic>{
        'orderNo': 'finishing-visit',
        'spuId': 63,
        'spuNameI18n': {'en': 'Moxibustion Therapy', 'zh': '艾灸疗法'},
        'statusNameI18n': {'en': 'Confirmed', 'zh': '已确认'},
        'serviceDateTime': DateTime.now()
            .toUtc()
            .add(const Duration(days: 1))
            .toIso8601String(),
      };
      remoteOrders.payload = [row];
      await tester.runAsync(
        () => Get.find<AuthController>().adopt(
          const Session(token: 'test', account: 'home-test@example.com'),
        ),
      );
      await showHome(tester);
      final shell = Get.find<ShellController>();
      shell.go(2);
      await tester.pumpAndSettle();
      shell.go(0);
      await tester.pumpAndSettle();
      final upcoming = find.byKey(
        const ValueKey('home-upcoming-finishing-visit'),
      );
      await tester.scrollUntilVisible(
        upcoming,
        220,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.descendant(of: upcoming, matching: find.text('Arranging service')),
        findsOneWidget,
      );
      if (refresh == 'home tab') {
        shell.go(3);
        await tester.pumpAndSettle();
      } else if (refresh == 'foreground') {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
      }
      row['statusNameI18n'] = {'en': 'Completed', 'zh': '已完成'};
      if (refresh == 'home tab') {
        shell.go(0);
      } else if (refresh == 'foreground') {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
      } else {
        await tester.pump(const Duration(seconds: 30));
      }
      await tester.pumpAndSettle();
      expect(upcoming, findsNothing);
      expect(
        find.byKey(const ValueKey('home-rebook-finishing-visit')),
        findsNothing,
      );
      expect(find.text('Completed'), findsNothing);
      expect(find.text('已完成'), findsNothing);
    });
  }

  testWidgets(
    'home language button opens explicit English Chinese Arabic choices',
    (tester) async {
      await showHome(tester);
      await tester.tap(find.byKey(const ValueKey('home-language')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('locale-en')), findsOneWidget);
      expect(find.byKey(const ValueKey('locale-zh')), findsOneWidget);
      expect(find.byKey(const ValueKey('locale-ar')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('locale-zh')));
      await tester.pumpAndSettle();
      expect(find.text('家里干净，生活更舒心'), findsOneWidget);
      expect(Get.find<LocaleController>().locale.value.languageCode, 'zh');
    },
  );

  test('home order selection uses the next scheduled visit', () {
    final now = DateTime.utc(2026, 10, 25, 8);
    final first = _order(
      'first',
      scheduledAt: now.add(const Duration(hours: 3)),
    );
    final last = _order('last', scheduledAt: now.add(const Duration(hours: 6)));
    expect(
      upcomingHomeOrder([
        _order('created'),
        _order('done', code: 2, scheduledAt: now.add(const Duration(hours: 1))),
        last,
        first,
      ], now: now),
      same(first),
    );
  });

  if (const bool.fromEnvironment('UPDATE_UI_PREVIEWS')) {
    setUpAll(() async {
      await (FontLoader(
        'HourxIcons',
      )..addFont(rootBundle.load('assets/fonts/HourxIcons.ttf'))).load();
    });
    for (final preview in [
      ('en', 390.0, 'home'),
      ('ar', 320.0, 'home-ar'),
      ('en', 390.0, 'home-commerce'),
      ('en', 390.0, 'home-booking-guide'),
      ('en', 390.0, 'home-festival-christmas'),
      ('en', 390.0, 'home-festival-ramadan'),
      ('ar', 320.0, 'home-festival-lunar-new-year'),
    ]) {
      testWidgets('render ${preview.$3} preview', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(preview.$2, 844);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await Get.find<LocaleController>().setLocale(Locale(preview.$1));
        final festival = FestivalTheme.values
            .where((theme) => preview.$3 == 'home-festival-${theme.key}')
            .firstOrNull;
        if (festival != null) {
          final api = _FestivalHomeApi()
            ..festival = {'enabled': true, 'theme': festival.key};
          Get.replace<ApiClient>(api);
        }
        final key = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(key: key, child: const HourxApp()),
        );
        if (festival != null) {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 250));
          if (festival == FestivalTheme.christmas) await pumpChristmas(tester);
          final artwork = festival == FestivalTheme.christmas
              ? find.byKey(const ValueKey('home-christmas-intro-art'))
              : find.descendant(
                  of: find.byKey(const ValueKey('home-festival-intro')),
                  matching: find.byType(Image),
                );
          final imageContext = tester.element(artwork);
          await tester.runAsync(
            () => precacheImage(
              tester.widget<Image>(artwork).image,
              imageContext,
            ),
          );
          await tester.pump();
        } else {
          await tester.pumpAndSettle();
        }
        if (preview.$3 == 'home-booking-guide') {
          final steps = find.byKey(const ValueKey('home-booking-steps'));
          await tester.scrollUntilVisible(
            steps,
            250,
            scrollable: find.byType(Scrollable).first,
          );
          await Scrollable.ensureVisible(
            tester.element(steps),
            alignment: 0.05,
          );
          await tester.pumpAndSettle();
        }
        if (preview.$3 == 'home-commerce' ||
            festival == FestivalTheme.christmas) {
          // Offline layout fixtures only; never added to the application catalog.
          Get.find<HomeController>().packageGroups.assignAll([
            const PackageGroup(
              id: 'preview',
              name: 'Home care',
              cards: [
                PackageCard(
                  id: '201',
                  title: 'Home cleaning plan',
                  price: 399,
                  originalPrice: 499,
                  visits: 4,
                  validDays: 30,
                  serviceCount: 2,
                  serviceNames: ['Cleaning', 'AC care'],
                ),
                PackageCard(
                  id: '202',
                  title: 'Air conditioning care',
                  price: 249,
                  visits: 2,
                  validDays: 60,
                  serviceCount: 1,
                  serviceNames: ['AC care'],
                ),
              ],
            ),
          ]);
          if (festival == FestivalTheme.christmas) {
            await tester.pump();
          } else {
            await tester.pumpAndSettle();
          }
        }
        await _captureHome(tester, key, preview.$3);
        if (festival != null) {
          if (festival == FestivalTheme.christmas) {
            await tester.pump(const Duration(milliseconds: 1400));
            await tester.pump();
            for (final name in ['hat', 'pine', 'deer', 'burst']) {
              final decor = find.byKey(ValueKey('home-christmas-$name'));
              if (decor.evaluate().isEmpty) continue;
              await tester.runAsync(
                () => precacheImage(
                  AssetImage('assets/images/festivals/christmas/$name.webp'),
                  tester.element(decor),
                ),
              );
            }
            await tester.pump();
          } else {
            await tester.pumpAndSettle();
          }
          await _captureHome(tester, key, '${preview.$3}-settled');
        }
        if (festival == FestivalTheme.christmas) {
          await Scrollable.ensureVisible(
            tester.element(find.text('pkg.homeTitle'.tr)),
            alignment: 0.06,
          );
          await tester.pump(const Duration(milliseconds: 350));
          await _captureHome(tester, key, '${preview.$3}-packages');
        }
        if (preview.$3 == 'home-commerce') {
          await tester.scrollUntilVisible(
            find.byKey(const ValueKey('home-package-201')),
            250,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          await _captureHome(tester, key, 'home-commerce-shelf');
        }
      });
    }
  }
}

Future<void> _captureHome(
  WidgetTester tester,
  GlobalKey key,
  String name,
) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('output/ui-preview/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}
