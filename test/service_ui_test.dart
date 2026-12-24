import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/bootstrap.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/booking/booking_page.dart';
import 'package:hourx_app/features/booking/visit_flow.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/services/live_detail_view.dart';
import 'package:hourx_app/features/services/services_page.dart';
import 'package:hourx_app/features/services/service_detail_page.dart';

const _addon = AddonOption(
  id: 'window',
  nameI18n: {'en': 'Window cleaning', 'zh': '窗户清洁'},
  price: 20,
  unit: 'window',
);

class _BrowseApi extends ApiClient {
  final requests = <Completer<dynamic>>[];

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) {
    final response = Completer<dynamic>();
    requests.add(response);
    return response.future;
  }
}

class _LiveQuoteApi extends ApiClient {
  final quotes = <Map<String, dynamic>>[];

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async => [];

  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    if (path != '/client/product/sku') {
      throw StateError('Unexpected write: $path');
    }
    quotes.add(body);
    return {
      'skuId': 901,
      'totalPrice': 100,
      'totalTaxPrice': 7.13,
      'totalPriceWithTax': 107.13,
    };
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(Get.reset);
  setUpAll(() async {
    final manrope = FontLoader('Manrope')
      ..addFont(rootBundle.load('assets/fonts/Manrope.ttf'));
    await manrope.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });

  Future<void> showPage(
    WidgetTester tester,
    Widget page,
    String lang,
    double width, {
    double scale = 1.4,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      GetMaterialApp(
        translations: AppTranslations(),
        locale: Locale(lang),
        fallbackLocale: const Locale('en'),
        theme: AppTheme.light,
        home: page,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: RepaintBoundary(
            key: const ValueKey('service-preview'),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets(
    'remote browse distinguishes loading, failure and genuine results',
    (tester) async {
      Get.testMode = true;
      registerDependencies(MemoryStore({LocaleController.storageKey: 'en'}));
      final api = _BrowseApi();
      final catalog = RemoteCatalogRepository(api);
      Get.replace<CatalogRepository>(catalog);
      final controller = Get.put(ServicesController());
      final initial = catalog.load();
      await showPage(tester, const Scaffold(body: ServicesPage()), 'en', 320);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('search.empty'.tr), findsNothing);
      expect(controller.chips.map((chip) => chip.id), [CatalogCategory.all]);
      api.requests.single.completeError(StateError('fixture offline'));
      await initial;
      await tester.pump();
      expect(find.text('services.loadFailed'.tr), findsOneWidget);
      await tester.tap(find.text('common.retry'.tr));
      await tester.pump();
      api.requests.last.complete([
        {
          'id': 1,
          'nameI18n': {'en': 'Cleaning'},
        },
      ]);
      await tester.pump();
      api.requests.last.complete([
        {
          'id': 10,
          'nameI18n': {'en': 'Home service'},
          'minNotIncTaxPrice': 0,
        },
      ]);
      await tester.pumpAndSettle();
      expect(find.text('Home service'), findsOneWidget);
      expect(find.text('search.empty'.tr), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final lang in ['en', 'zh']) {
    for (final width in [320.0, 390.0]) {
      testWidgets(
        'service list fits $width / $lang / scale 1.4 and filters categories',
        (tester) async {
          Get.testMode = true;
          registerDependencies(
            MemoryStore({LocaleController.storageKey: lang}),
          );
          final browse = Get.put(ServicesController());
          await showPage(
            tester,
            const Scaffold(body: ServicesPage()),
            lang,
            width,
          );
          expect(tester.takeException(), isNull);
          expect(find.textContaining('{price}'), findsNothing);
          final label = browse.chips
              .firstWhere((item) => item.id == CatalogCategory.ac)
              .label;
          browse.selectCategory(CatalogCategory.ac);
          await tester.pump();
          expect(browse.categoryId.value, CatalogCategory.ac);
          expect(find.text(label), findsWidgets);
          expect(
            browse.visible.every(
              (item) => item.categoryId == CatalogCategory.ac,
            ),
            isTrue,
          );
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'local detail fits $width / $lang / scale 1.4 and opens options',
        (tester) async {
          Get.testMode = true;
          registerDependencies(
            MemoryStore({LocaleController.storageKey: lang}),
          );
          final detail = Get.put(ServiceDetailController());
          detail.offering = Get.find<CatalogRepository>().services.first;
          await showPage(tester, const ServiceDetailPage(), lang, width);
          expect(tester.takeException(), isNull);
          await tester.tap(find.text('flow.choose'.tr));
          await tester.pumpAndSettle();
          expect(find.text('detail.options'.tr), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'live detail fits $width / $lang / scale 1.4 and retains SKU choices',
        (tester) async {
          Get.testMode = true;
          registerDependencies(
            MemoryStore({LocaleController.storageKey: lang}),
          );
          final flow = Get.find<VisitFlow>();
          var cart = 0;
          var book = 0;
          const product = LiveProduct(
            id: 'layout-fixture',
            nameI18n: {
              'en': 'Sofa, carpet and mattress cleaning',
              'zh': '沙发、地毯和床垫清洁',
            },
            summary: 'Service details and appointment options',
            descriptionHtml: '<p>Professional cleaning for your home.</p>',
            contentHtml: '<p>Cleaning service with your selected options.</p>',
            noticeHtml: '<p>Please prepare access to the property.</p>',
            includes: [],
            notice: '',
            images: [],
            minPrice: 200,
            specs: [
              SpecGroup(
                id: 'type',
                nameI18n: {'en': 'Service type', 'zh': '服务类型'},
                options: [
                  SpecOption(
                    id: 'sofa',
                    nameI18n: {'en': 'Sofa cleaning', 'zh': '沙发清洁'},
                  ),
                  SpecOption(
                    id: 'carpet',
                    nameI18n: {'en': 'Carpet cleaning', 'zh': '地毯清洁'},
                    remark: 'AED 180',
                  ),
                ],
              ),
            ],
            addons: [_addon],
            addonGroups: [
              AddonGroup(
                id: 'extras',
                nameI18n: {'en': 'Extras', 'zh': '附加服务'},
                options: [_addon],
              ),
            ],
            reviews: [
              ReviewNote(
                'Verified customer',
                'Thank you for the service.',
                rating: 5,
                time: '2026-10-24T14:35:00+04:00',
              ),
            ],
          );
          final quoteApi = _LiveQuoteApi();
          Get.replace<ApiClient>(quoteApi);
          flow.beginService(
            const ServiceOffering(
              id: 'layout-fixture',
              categoryId: 'cleaning',
              nameKey: '',
              summaryKey: '',
              detailKey: '',
              timeKey: '',
              priceFromAed: 200,
              includeKeys: [],
            ),
          );
          flow.useProduct(product);
          expect(await flow.ensureQuote(), isTrue);
          await showPage(
            tester,
            LiveDetailView(
              product: product,
              flow: flow,
              onCart: () async {
                cart++;
              },
              onBook: (_) async {
                book++;
              },
            ),
            lang,
            width,
          );
          expect(tester.takeException(), isNull);
          expect(find.text('AED 107.13'), findsOneWidget);
          expect(find.byIcon(Icons.add), findsNothing);
          final inline = find.byKey(const ValueKey('service-inline-options'));
          final detailScroll = find
              .descendant(
                of: find.byKey(const ValueKey('service-content-scroll')),
                matching: find.byType(Scrollable),
              )
              .first;
          expect(inline, findsOneWidget);
          expect(cart, 0);
          expect(book, 0);
          final carpet = lang == 'zh' ? '地毯清洁' : 'Carpet cleaning';
          await tester.scrollUntilVisible(
            find.text(carpet),
            240,
            scrollable: detailScroll,
          );
          await tester.pumpAndSettle();
          await Scrollable.ensureVisible(
            tester.element(find.text(carpet)),
            alignment: 0.3,
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text(carpet));
          await tester.pump(const Duration(milliseconds: 200));
          expect(flow.specChoice['type'], 'carpet');
          expect(tester.takeException(), isNull);
          final toggle = find.byKey(const ValueKey('service-inline-addons'));
          await Scrollable.ensureVisible(tester.element(toggle), alignment: .3);
          await tester.pumpAndSettle();
          await tester.tap(toggle);
          await tester.pumpAndSettle();
          final addonLabel = lang == 'zh' ? '窗户清洁' : 'Window cleaning';
          await tester.scrollUntilVisible(
            find.text(addonLabel),
            200,
            scrollable: detailScroll,
          );
          await tester.pumpAndSettle();
          await Scrollable.ensureVisible(
            tester.element(find.text(addonLabel)),
            alignment: 0.3,
          );
          await tester.pumpAndSettle();
          expect(find.textContaining('{price}'), findsNothing);
          expect(find.textContaining('{unit}'), findsNothing);
          await tester.tap(find.byIcon(Icons.add));
          await tester.pump(const Duration(milliseconds: 200));
          await tester.pumpAndSettle();
          expect(flow.qty['window'], 1);
          expect(tester.takeException(), isNull);
          expect(quoteApi.quotes.last['specValueIds'], ['carpet']);
          expect(quoteApi.quotes.last['attachItems'], [
            {'attachValueId': 'window', 'quantity': 1},
          ]);
          expect(find.text('AED 107.13'), findsOneWidget);
          await tester.tap(find.byKey(const ValueKey('service-open-book')));
          await tester.pumpAndSettle();
          expect(book, 1);
          expect(cart, 0);
          await tester.tap(find.byKey(const ValueKey('service-open-cart')));
          await tester.pumpAndSettle();
          expect(flow.specChoice['type'], 'carpet');
          expect(flow.qty['window'], 1);
          expect(cart, 1);
          expect(book, 1);
          expect(find.text('AED 107.13'), findsOneWidget);
          await tester.scrollUntilVisible(
            find.byKey(const ValueKey('service-content-3')),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          final reviewTab = find.byKey(const ValueKey('service-content-3'));
          await Scrollable.ensureVisible(tester.element(reviewTab));
          await tester.pumpAndSettle();
          await tester.tap(reviewTab);
          await tester.pumpAndSettle();
          expect(
            find.text('Thank you for the service.').hitTestable(),
            findsOneWidget,
          );
          final overview = find.text('Professional cleaning for your home.');
          expect(overview, findsOneWidget);
          expect(overview.hitTestable(), findsNothing);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'booking fits $width / $lang / scale 1.4 and retains time slots',
        (tester) async {
          Get.testMode = true;
          registerDependencies(
            MemoryStore({LocaleController.storageKey: lang}),
          );
          final flow = Get.find<VisitFlow>();
          flow.beginService(Get.find<CatalogRepository>().services.first);
          await showPage(tester, const BookingPage(), lang, width);
          expect(tester.takeException(), isNull);
          expect(find.text('book.sat'.tr), findsOneWidget);
          expect(find.text('book.sun'.tr), findsOneWidget);
          await tester.ensureVisible(find.text('book.sat'.tr));
          await tester.pumpAndSettle();
          await tester.tap(find.text('book.sat'.tr));
          await tester.pump();
          expect(flow.day.value.weekday, DateTime.saturday);
          await tester.scrollUntilVisible(find.text('08:00–10:00'), 160);
          await tester.tap(find.text('08:00–10:00'));
          await tester.pump();
          expect(flow.slot.value, '08:00–10:00');
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  if (const bool.fromEnvironment('UPDATE_UI_PREVIEWS')) {
    testWidgets('render service previews', (tester) async {
      Get.testMode = true;
      registerDependencies(MemoryStore({LocaleController.storageKey: 'en'}));
      Get.put(ServicesController());
      await showPage(
        tester,
        const Scaffold(body: ServicesPage()),
        'en',
        390,
        scale: 1,
      );
      await tester.pumpAndSettle();
      await _savePreview(tester, 'services');
      final detail = Get.put(ServiceDetailController());
      detail.offering = Get.find<CatalogRepository>().services.first;
      Get.to<void>(() => const ServiceDetailPage());
      await tester.pumpAndSettle();
      await _savePreview(tester, 'service-detail');
    });
  }
}

Future<void> _savePreview(WidgetTester tester, String name) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('service-preview')),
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
