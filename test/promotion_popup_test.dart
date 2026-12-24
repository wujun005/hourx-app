import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/hourx_app.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/bootstrap.dart';
import 'package:hourx_app/core/config/app_config.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/commerce/cart_repository.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/orders/order_repository.dart';
import 'package:hourx_app/features/promotions/popup_promotions.dart';
import 'package:hourx_app/features/promotions/promotion_popup.dart';
import 'package:hourx_app/features/shell/shell_page.dart';

const _card = {
  'id': 8,
  'eyebrowI18n': {'en': 'Limited-time offer'},
  'titleI18n': {'en': 'A fresher home'},
  'subtitleI18n': {'en': 'Book two services in one visit.'},
  'badgeI18n': {'en': 'Massage + maid'},
  'buttonI18n': {'en': 'Book now'},
  'linkType': 3,
  'spuId': 101,
  'couponCode': 'MINT10',
};

class _PromotionApi extends ApiClient {
  _PromotionApi(this.response, {this.pages});

  final Map<String, Object> response;
  final Set<String>? pages;
  final loads = <Map<String, dynamic>>[];
  final events = <Map<String, dynamic>>[];

  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    if (path == '/client/promotion/home') {
      loads.add(body);
      return {
        'popups': [
          if (pages == null || pages!.contains(body['page'])) response,
        ],
      };
    }
    if (path == '/client/promotion/track') {
      events.add(body);
      return null;
    }
    if (path == '/client/order/page') return {'records': [], 'total': 0};
    throw StateError(path);
  }

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async => [];
}

void main() {
  tearDown(Get.reset);

  test(
    'English promotions skip Chinese copy while retaining English fallback',
    () {
      final card = PopupPromotion({
        'title': '本周特惠',
        'titleI18n': {'zh': '本周特惠', 'en': '错误英文文案'},
      });
      expect(card.copy('title', 'en', 'Weekly offer'), 'Weekly offer');
      expect(card.copy('title', 'en', card.title), isEmpty);
      expect(card.copy('title', 'zh', card.title), '本周特惠');
    },
  );

  test(
    'artwork resolves relative upload URLs and uses the mobile language',
    () {
      final card = PopupPromotion({
        'mobileImageUrlZh': '/uploads/promotion-zh.jpg',
        'mobileImageUrl': 'https://example.com/promotion-en.jpg',
        'pcImageUrl': 'https://example.com/promotion-pc.jpg',
      });
      expect(
        card.imageUrl('zh'),
        Uri.parse(AppConfig.apiBaseUrl)
            .resolve('/uploads/promotion-zh.jpg')
            .toString(),
      );
      expect(card.imageUrl('en'), 'https://example.com/promotion-en.jpg');
    },
  );

  test('popup frequencies follow Dubai midnight and persist', () async {
    var now = DateTime.utc(2026, 11, 26, 19, 59);
    final store = MemoryStore();
    final api = _PromotionApi(_card);
    final promotions = PopupPromotions(api, store, now: () => now);
    final once = PopupPromotion(_card);
    final daily = PopupPromotion({'id': 9, 'popupFrequency': 3});
    final everyVisit = PopupPromotion({'id': 10, 'popupFrequency': 2});

    expect(promotions.canShow(once), isTrue);
    await promotions.seen(once);
    await promotions.seen(daily);
    await promotions.seen(everyVisit);
    expect(promotions.canShow(daily), isFalse);
    expect(promotions.canShow(everyVisit), isTrue);

    now = now.add(const Duration(minutes: 1));
    expect(promotions.canShow(daily), isTrue);
    expect(PopupPromotions(api, store).canShow(once), isFalse);
    await promotions.load('category:24', signedIn: true);
    expect(api.loads.single, {'device': 'mobile', 'page': 'category:24'});
  });

  testWidgets('a route change cancels a delayed popup from the previous page', (
    tester,
  ) async {
    final api = _PromotionApi({
      ..._card,
      'popupTrigger': 2,
      'popupDelaySeconds': 2,
    });
    await _mountHost(tester, api);
    expect(api.loads.single, {
      'device': 'mobile',
      'page': 'home',
      'visitor': 'guest',
    });
    await tester.tap(find.text('Continue checkout'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Checkout screen'), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    expect(api.events, isEmpty);
  });

  testWidgets('storefront tabs request their web page keys for promotions', (
    tester,
  ) async {
    final api = _PromotionApi(
      {..._card, 'popupFrequency': 2},
      pages: {'cart', 'orders', 'profile'},
    );
    await _mountShell(tester, api);
    expect(find.byType(Dialog), findsNothing);

    for (final (destination, page) in [
      (find.bySemanticsLabel('nav.cart'.tr), 'cart'),
      (find.bySemanticsLabel('nav.account'.tr), 'profile'),
      (
        find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.label == 'nav.packages'.tr &&
              widget.properties.selected != null,
        ),
        'orders',
      ),
    ]) {
      await tester.tap(destination);
      await tester.pumpAndSettle();
      expect(api.loads.last, {'device': 'mobile', 'page': page});
      expect(find.text('A fresher home'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
    }

    expect(api.loads.map((load) => load['page']), [
      'home',
      'cart',
      'profile',
      'orders',
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a delayed cart popup leaves an open checkout sheet in front', (
    tester,
  ) async {
    final api = _PromotionApi(
      {..._card, 'popupTrigger': 2, 'popupDelaySeconds': 2},
      pages: {'cart'},
    );
    await _mountShell(tester, api);
    await tester.tap(find.bySemanticsLabel('nav.cart'.tr));
    await tester.pumpAndSettle();
    final shell = tester.element(find.byType(ShellPage));
    unawaited(
      showModalBottomSheet<void>(
        context: shell,
        builder: (_) => const SizedBox(height: 100, child: Text('Checkout')),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Checkout'), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    expect(api.events, isEmpty);
    Navigator.of(shell).pop();
    await tester.pumpAndSettle();
  });

  testWidgets(
    'an action-only popup keeps both targets independently tappable',
    (tester) async {
      final api = _PromotionApi({
        'id': 9,
        'buttonI18n': {'en': 'Book now'},
        'linkType': 3,
        'spuId': 101,
      });
      await _mountHost(tester, api);
      final close = find.byTooltip('Close');
      final cta = find.widgetWithText(FilledButton, 'Book now');
      expect(tester.getRect(close).overlaps(tester.getRect(cta)), isFalse);
      await tester.tap(cta);
      await tester.pumpAndSettle();
      expect(find.text('Service 101'), findsOneWidget);
    },
  );

  testWidgets(
    'clicking follows the native destination and pre-fills one voucher',
    (tester) async {
      final api = _PromotionApi(_card);
      final promotions = await _mountHost(tester, api);
      await tester.pumpAndSettle();
      expect(find.text('A fresher home'), findsOneWidget);
      expect(api.events, [
        {'id': 8, 'eventType': 1},
      ]);
      await tester.tap(find.text('Book now'));
      await tester.pumpAndSettle();
      expect(find.text('Service 101'), findsOneWidget);
      expect(api.events, [
        {'id': 8, 'eventType': 1},
        {'id': 8, 'eventType': 2},
      ]);
      expect(promotions.takeVoucher(), 'MINT10');
      expect(promotions.takeVoucher(), isNull);
      Get.back<void>();
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
    },
  );

  testWidgets('a short viewport keeps the close control and action visible', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 480);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final longCopy = List.filled(30, 'Promotion details').join(' ');
    final image = FileImage(File('assets/branding/hourx-app-icon-source.png'));
    late BuildContext page;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.4)),
          child: child!,
        ),
        home: Builder(
          builder: (context) {
            page = context;
            return const Scaffold();
          },
        ),
      ),
    );
    await tester.runAsync(() => precacheImage(image, page));
    unawaited(
      showPromotionPopup(
        page,
        PopupPromotion({
          ..._card,
          'subtitleI18n': {'en': longCopy},
        }),
        imageProvider: image,
      ),
    );
    await tester.pumpAndSettle();

    final dialog = find.byType(Dialog);
    final close = find.byTooltip('Close');
    final cta = find.widgetWithText(FilledButton, 'Book now');
    final artwork = find.byType(Image);
    final imageSize = tester.getSize(artwork);
    expect(imageSize.width, greaterThan(200));
    expect(imageSize.height, greaterThan(240));
    expect(tester.widget<Image>(artwork).fit, BoxFit.cover);
    expect(find.text('Massage + maid'), findsOneWidget);
    expect(find.text('LIMITED-TIME OFFER'), findsOneWidget);
    expect(tester.getSize(close), const Size(44, 44));
    expect(
      (tester.getCenter(cta).dx - tester.getCenter(dialog).dx).abs(),
      lessThan(2),
    );
    expect(tester.getCenter(cta).dy, lessThan(480));
    expect(tester.getRect(dialog).left, greaterThanOrEqualTo(0));
    expect(tester.getRect(dialog).right, lessThanOrEqualTo(320));
    final viewport = tester.getRect(find.byType(SingleChildScrollView));
    expect(viewport.top, greaterThanOrEqualTo(tester.getBottomLeft(close).dy));
    expect(viewport.bottom, lessThanOrEqualTo(tester.getTopLeft(cta).dy));
    expect(
      tester.getCenter(find.text('Book now')).dx,
      closeTo(tester.getCenter(cta).dx, .01),
    );
    expect(
      tester.getCenter(find.text('Massage + maid')).dy,
      closeTo(tester.getCenter(close).dy, .01),
    );
    final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
    expect(scrollable.position.maxScrollExtent, greaterThan(0));
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _mountShell(WidgetTester tester, _PromotionApi api) async {
  Get.testMode = true;
  final store = MemoryStore({LocaleController.storageKey: 'en'});
  registerDependencies(store);
  Get.find<AuthController>().session.value = const Session(
    token: 'test-only',
    account: 'alex@example.com',
  );
  Get.replace<ApiClient>(api);
  Get.replace<CartRepository>(CartRepository(api, eagerLoad: false));
  Get.replace<OrderRepository>(OrderRepository(api));
  Get.put(PopupPromotions(api, store));
  await tester.pumpWidget(const HourxApp());
  await tester.pumpAndSettle();
}

Future<PopupPromotions> _mountHost(
  WidgetTester tester,
  _PromotionApi api,
) async {
  Get.testMode = true;
  final store = MemoryStore();
  registerDependencies(store);
  final promotions = Get.put(PopupPromotions(api, store));
  await tester.pumpWidget(
    GetMaterialApp(
      translations: AppTranslations(),
      locale: const Locale('en'),
      navigatorObservers: [promotionRouteObserver],
      getPages: [
        GetPage(
          name: AppRoutes.service,
          page: () =>
              Scaffold(body: Center(child: Text('Service ${Get.arguments}'))),
        ),
      ],
      home: PromotionPopupHost(
        page: 'home',
        child: Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => Get.to<void>(
                () => const Scaffold(
                  body: Center(child: Text('Checkout screen')),
                ),
              ),
              child: const Text('Continue checkout'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return promotions;
}
