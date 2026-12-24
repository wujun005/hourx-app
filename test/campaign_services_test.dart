import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_pages.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/promotions/popup_promotions.dart';
import 'package:hourx_app/features/promotions/promotion_popup.dart';

const _activeCampaign = {
  'campaignId': 81,
  'open': true,
  'nameI18n': {'en': 'Spring offer', 'ar': 'عرض الربيع'},
  'subtitleI18n': {'en': 'One spring refresh'},
  'badgeI18n': {'en': 'Special prices'},
  'services': [
    {
      'id': '101',
      'nameI18n': {'en': 'Deep cleaning'},
      'minNotIncTaxPrice': '120.50',
      'catalogMinNotIncTaxPrice': 200,
    },
  ],
  'packages': [
    {
      'id': 202,
      'packageName': 'Cleaning bundle',
      'salePrice': '300.00',
      'campaignPrice': 240,
    },
  ],
};

class _CampaignApi extends ApiClient {
  _CampaignApi(this.respond);

  final FutureOr<dynamic> Function(int) respond;
  final ids = <int>[];
  final feeds = <Map<String, dynamic>>[];

  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    if (path == '/client/promotion/home') {
      feeds.add(body);
      return {'popups': []};
    }
    expect(path, '/client/campaign/services');
    expect(body.keys, ['id']);
    final id = body['id'] as int;
    ids.add(id);
    return await respond(id);
  }
}

Future<void> _openCampaign(
  WidgetTester tester,
  _CampaignApi api, {
  Object arguments = '81',
  Locale locale = const Locale('en'),
  double textScale = 1,
}) async {
  Get.testMode = true;
  Get.put<ApiClient>(api);
  await tester.pumpWidget(
    GetMaterialApp(
      translations: AppTranslations(),
      locale: locale,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('en'), Locale('ar')],
      navigatorObservers: [promotionRouteObserver],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: TextButton(
          onPressed: () =>
              Get.toNamed(AppRoutes.campaign, arguments: arguments),
          child: const Text('See campaign'),
        ),
      ),
      getPages: [
        AppPages.pages.singleWhere((page) => page.name == AppRoutes.campaign),
        GetPage(
          name: AppRoutes.service,
          page: () => Scaffold(body: Text('Service ${Get.arguments}')),
        ),
        GetPage(
          name: AppRoutes.package,
          page: () => Scaffold(body: Text('Package ${Get.arguments}')),
        ),
      ],
    ),
  );
  await tester.tap(find.text('See campaign'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

void main() {
  tearDown(Get.reset);

  testWidgets('loads native campaign items and opens their matching routes', (
    tester,
  ) async {
    final response = Completer<Map<String, Object>>();
    final api = _CampaignApi((_) => response.future);
    await _openCampaign(tester, api);

    expect(api.ids, [81]);
    expect(find.text('Searching for services…'), findsOneWidget);
    response.complete(_activeCampaign);
    await tester.pumpAndSettle();

    expect(find.text('Spring offer'), findsOneWidget);
    expect(find.text('One spring refresh'), findsOneWidget);
    expect(find.text('Special prices'), findsOneWidget);
    expect(find.text('From AED 120.50'), findsOneWidget);
    expect(find.text('AED 240.00'), findsOneWidget);
    for (final original in ['From AED 200.00', 'AED 300.00']) {
      final price = tester.widget<Text>(find.text(original));
      expect(price.style?.decoration, TextDecoration.lineThrough);
    }

    await tester.tap(find.text('Deep cleaning'));
    await tester.pumpAndSettle();
    expect(find.text('Service 101'), findsOneWidget);
    Get.back<void>();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Cleaning bundle'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cleaning bundle'));
    await tester.pumpAndSettle();
    expect(find.text('Package 202'), findsOneWidget);
  });

  testWidgets('carries a campaign voucher to the first item selected only', (
    tester,
  ) async {
    final api = _CampaignApi((_) => _activeCampaign);
    final store = MemoryStore();
    Get.put(AuthController(store));
    final promotions = Get.put(PopupPromotions(api, store));
    await _openCampaign(tester, api, arguments: (id: '81', coupon: 'SPRING5'));
    await tester.pumpAndSettle();
    expect(api.feeds, [
      {'device': 'mobile', 'page': 'campaigns/81', 'visitor': 'guest'},
    ]);
    expect(promotions.takeVoucher(), isNull);

    await tester.ensureVisible(find.text('Cleaning bundle'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cleaning bundle'));
    await tester.pumpAndSettle();
    expect(find.text('Package 202'), findsOneWidget);
    expect(promotions.takeVoucher(), 'SPRING5');
    Get.back<void>();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Deep cleaning'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Deep cleaning'));
    await tester.pumpAndSettle();
    expect(find.text('Service 101'), findsOneWidget);
    expect(promotions.takeVoucher(), isNull);
  });

  testWidgets('shows a localized closed campaign without booking cards', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final api = _CampaignApi((_) => {..._activeCampaign, 'open': false});

    await _openCampaign(tester, api, locale: const Locale('ar'), textScale: 2);
    await tester.pumpAndSettle();
    final heading = find.text('عرض الربيع');
    expect(heading, findsOneWidget);
    expect(Directionality.of(tester.element(heading)), TextDirection.rtl);
    expect(find.text('لم يبدأ هذا العرض بعد أو انتهى.'), findsOneWidget);
    expect(find.text('Deep cleaning'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('retries transport errors and distinguishes an empty offer', (
    tester,
  ) async {
    var attempt = 0;
    final api = _CampaignApi((_) {
      if (++attempt == 1) throw ApiException('Network error');
      return {'campaignId': 81, 'open': true, 'services': [], 'packages': []};
    });
    await _openCampaign(tester, api);
    await tester.pumpAndSettle();
    expect(
      find.text('We couldn’t load this offer. Try again.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(
      find.text('Nothing is available in this offer yet.'),
      findsOneWidget,
    );
    expect(api.ids, [81, 81]);
  });

  testWidgets('reports missing campaigns without a retry prompt', (
    tester,
  ) async {
    final api = _CampaignApi((_) {
      throw ApiException('Campaign not found', statusCode: 400);
    });
    await _openCampaign(tester, api);
    await tester.pumpAndSettle();
    expect(find.text('This offer could not be found.'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  });
}
