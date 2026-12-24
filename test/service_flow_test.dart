import 'dart:async';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/bootstrap.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/booking/visit_flow.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/services/service_detail_page.dart';
import 'package:hourx_app/features/services/services_page.dart';

class _Request {
  _Request(this.path, this.data);
  final String path;
  final Map<String, dynamic> data;
  final response = Completer<dynamic>();
}

/// Captures requests in memory; tests never send product/order/payment writes.
class _Api extends ApiClient {
  final gets = <_Request>[];
  final posts = <_Request>[];

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) {
    final request = _Request(path, query ?? {});
    gets.add(request);
    return request.response.future;
  }

  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) {
    final request = _Request(path, body);
    posts.add(request);
    return request.response.future;
  }
}

ServiceOffering _offering(String id, {num price = 100}) => ServiceOffering(
  id: id,
  categoryId: 'cleaning',
  nameKey: '',
  summaryKey: '',
  detailKey: '',
  timeKey: '',
  priceFromAed: price,
  includeKeys: const [],
  nameI18n: {'en': 'Service $id'},
);

LiveProduct _product(String id) => LiveProduct(
  id: id,
  nameI18n: {'en': 'Service $id'},
  summary: '',
  includes: const [],
  notice: '',
  images: const [],
  specs: const [
    SpecGroup(
      id: '10',
      nameI18n: {},
      options: [
        SpecOption(id: '11', nameI18n: {'en': 'Small'}),
        SpecOption(id: '12', nameI18n: {'en': 'Large'}),
      ],
    ),
  ],
  addons: const [AddonOption(id: '21', nameI18n: {}, price: 10)],
);

Map<String, Object> _quote(num amount) => {
  'totalPrice': amount,
  'totalTaxPrice': amount * .05,
  'totalPriceWithTax': amount * 1.05,
  'skuId': 'sku-$amount',
};

List<Map<String, Object>> _times(int range, {bool available = true}) => [
  {'time': '10:00–12:00', 'timeRange': range, 'avaiable': available},
];

Future<void> _flush() => Future<void>.delayed(Duration.zero);

class _MutableCatalog extends RemoteCatalogRepository {
  _MutableCatalog(super.client);
  List<ServiceOffering> items = [];
  @override
  List<ServiceOffering> get services => items;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Api api;
  late VisitFlow flow;

  setUp(() {
    Get.testMode = true;
    Get.locale = const Locale('en');
    registerDependencies(MemoryStore({LocaleController.storageKey: 'en'}));
    api = _Api();
    Get.replace<ApiClient>(api);
    flow = Get.find<VisitFlow>();
  });
  tearDown(() async {
    if (Get.isRegistered<ServicesController>()) {
      await Get.delete<ServicesController>(force: true);
    }
    Get.reset();
  });

  void begin(String id) {
    flow.beginService(_offering(id));
    flow.useProduct(_product(id));
  }

  List<_Request> quotes() =>
      api.posts.where((post) => post.data.containsKey('attachItems')).toList();

  test(
    'free SKU uses the exact selection and discards stale reference prices',
    () async {
      begin('1');
      final first = flow.ensureQuote();
      quotes().last.response.complete({
        ..._quote(0),
        'price': 0,
        'originalPrice': 80,
        'originalPriceWithTax': 84,
      });
      expect(await first, isTrue);
      expect(flow.quotedOriginalSubtotal.value, 80);
      expect(flow.quotedOriginalTotal.value, 84);

      flow.changeQty('21', 2);
      expect(flow.quotedOriginalTotal.value, isNull);
      final outdated = flow.ensureQuote();
      quotes().last.response.complete({
        ..._quote(0),
        'price': 0,
        'originalPrice': 80,
        'originalPriceWithTax': 84,
      });
      expect(await outdated, isTrue);
      expect(flow.quotedOriginalSubtotal.value, isNull);
      expect(flow.quotedOriginalTotal.value, isNull);

      flow.changeQty('21', 1);
      final complete = flow.ensureQuote();
      quotes().last.response.complete({
        ..._quote(0),
        'price': 0,
        'originalPrice': 80,
        'originalPriceWithTax': 84,
        'totalOriginalPrice': '110',
        'totalOriginalPriceWithTax': '115.50',
      });
      expect(await complete, isTrue);
      expect(flow.total, 0);
      expect(flow.quotedOriginalSubtotal.value, 110);
      expect(flow.quotedOriginalTotal.value, 115.50);
      flow.selectSpec('10', '12');
      expect(flow.quotedOriginalSubtotal.value, isNull);
      expect(flow.quotedOriginalTotal.value, isNull);
      final missing = flow.ensureQuote();
      quotes().last.response.complete({'totalPrice': '0.00'});
      expect(await missing, isFalse);
      expect(flow.hasValidQuote, isFalse);
      expect(flow.quotedTotal.value, isNull);
    },
  );

  test(
    'spec change invalidates an in-flight quote before debounce fires',
    () async {
      begin('1');
      final first = flow.ensureQuote();
      final firstRequest = quotes().single;
      flow.selectSpec('10', '12');
      firstRequest.response.complete(_quote(100));
      expect(await first, isFalse);
      expect(flow.quotedTotal.value, isNull);
      expect(flow.skuId.value, isNull);
      expect(flow.quoteLoading.value, isTrue);

      final second = flow.ensureQuote();
      expect(quotes().last.data['specValueIds'], [12]);
      quotes().last.response.complete(_quote(200));
      expect(await second, isTrue);
      expect(flow.quotedTotal.value, 210);
      expect(flow.hasValidQuote, isTrue);
    },
  );

  test(
    'switching services rejects old quote and availability responses',
    () async {
      begin('1');
      final oldQuote = flow.ensureQuote();
      final oldTimes = api.gets.single;
      begin('2');
      final newTimes = api.gets.last;
      oldTimes.response.complete(_times(1));
      quotes().single.response.complete(_quote(100));
      await oldQuote;
      await _flush();
      expect(flow.service!.id, '2');
      expect(flow.quotedTotal.value, isNull);
      expect(flow.slots, isEmpty);
      expect(flow.timeRange.value, isNull);
      expect(flow.slotsLoading.value, isTrue);
      newTimes.response.complete(_times(2));
      await _flush();
      expect(flow.timeRange.value, 2);
      expect(flow.hasAvailableSlot, isTrue);
    },
  );

  test(
    'refreshing same slot label updates its range and rejects old selections',
    () async {
      begin('1');
      api.gets.single.response.complete(_times(1));
      await _flush();
      final oldSlot = flow.slots.single;
      final refresh = flow.loadTimes();
      expect(flow.hasAvailableSlot, isFalse);
      expect(flow.slot.value, isNull);
      api.gets.last.response.complete(_times(2));
      await refresh;
      expect(flow.slot.value, '10:00–12:00');
      expect(flow.timeRange.value, 2);
      flow.selectSlot(oldSlot);
      expect(flow.timeRange.value, 2);
      final unavailable = flow.loadTimes();
      api.gets.last.response.complete(_times(2, available: false));
      await unavailable;
      expect(flow.hasAvailableSlot, isFalse);
      expect(flow.timeRange.value, isNull);
    },
  );

  test(
    'invalid spec keys and nonfinite prices cannot become checkout quotes',
    () async {
      begin('1');
      flow.specChoice.assignAll({'wrong-group': '11'});
      expect(flow.skuPayload, returnsNormally);
      expect(flow.skuPayload(), isNull);
      expect(await flow.ensureQuote(), isFalse);
      flow.specChoice.assignAll({'10': '12'});
      flow.scheduleQuote();
      final invalid = flow.ensureQuote();
      quotes().single.response.complete(_quote(double.nan));
      expect(await invalid, isFalse);
      expect(flow.hasValidQuote, isFalse);
      final retry = flow.ensureQuote();
      expect(quotes(), hasLength(2));
      quotes().last.response.complete(_quote(200));
      expect(await retry, isTrue);
      flow.qty['invalid-addon'] = 1;
      expect(flow.hasValidQuote, isFalse);
      expect(flow.skuPayload(), isNull);
    },
  );

  test(
    'refreshing a product updates data and preserves only valid choices',
    () {
      begin('1');
      flow.selectSpec('10', '12');
      flow.changeQty('21', 2);
      final refreshed = _product('1');
      flow.useProduct(refreshed);
      expect(identical(flow.product, refreshed), isTrue);
      expect(flow.specChoice['10'], '12');
      expect(flow.qty['21'], 2);
      flow.selectSpec('10', 'unknown');
      flow.changeQty('unknown', 1);
      expect(flow.specChoice['10'], '12');
      expect(flow.qty.containsKey('unknown'), isFalse);
    },
  );

  test(
    'search discards results for a query changed inside debounce interval',
    () async {
      final catalog = RemoteCatalogRepository(api);
      Get.replace<CatalogRepository>(catalog);
      final controller = Get.put(ServicesController());
      controller.queryController.text = 'old';
      final old = controller.applyFilter();
      final oldRequest = api.gets.singleWhere(
        (request) => request.path.endsWith('/search'),
      );
      // Opening All starts its navigation read; keep that independent of the
      // search race under test and let its cancelled view request settle.
      for (final request in api.gets.where(
        (request) => request.path.endsWith('level1Categories'),
      )) {
        request.response.complete([]);
      }
      expect(
        api.gets.where((request) => request.path.endsWith('/search')),
        hasLength(1),
      );
      controller.queryController.text = 'new';
      oldRequest.response.complete([
        {
          'id': 1,
          'nameI18n': {'en': 'Old'},
          'minPrice': 100,
        },
      ]);
      await old;
      expect(controller.visible, isEmpty);
      expect(controller.searching.value, isTrue);
      final current = controller.applyFilter();
      api.gets.last.response.complete([
        {
          'id': 2,
          'nameI18n': {'en': 'New'},
          'minPrice': 200,
        },
      ]);
      await current;
      expect(controller.visible.single.id, '2');
    },
  );

  test(
    'catalog refresh updates price and metadata even when IDs are unchanged',
    () {
      final catalog = _MutableCatalog(api)
        ..items = [_offering('1', price: 100)];
      Get.replace<CatalogRepository>(catalog);
      final controller = Get.put(ServicesController());
      catalog.items = [_offering('1', price: 250)];
      catalog.tick.value++;
      expect(controller.visible.single.priceFromAed, 250);
    },
  );

  test(
    'detail GETs coalesce by locale, warm reads reuse and force refreshes',
    () async {
      final catalog = RemoteCatalogRepository(api);
      final english = catalog.product('1');
      final shared = catalog.product('1');
      expect(api.gets, hasLength(1));
      Get.locale = const Locale('zh');
      final chinese = catalog.product('1');
      expect(api.gets, hasLength(2));
      api.gets.first.response.complete({
        'nameI18n': {'en': 'Service'},
      });
      api.gets.last.response.complete({
        'nameI18n': {'zh': '服务'},
      });
      expect(identical(await english, await shared), isTrue);
      final current = await chinese;
      expect(identical(await catalog.product('1'), current), isTrue);
      expect(api.gets, hasLength(2));
      final refresh = catalog.product('1', force: true);
      expect(api.gets, hasLength(3));
      api.gets.last.response.complete({
        'nameI18n': {'zh': '新服务'},
      });
      expect((await refresh)!.name, '新服务');
    },
  );

  test('all-services load publishes categories early without requesting the retired offer rail', () async {
    final catalog = RemoteCatalogRepository(api);
    final load = catalog.load();
    final shared = catalog.load();
    expect(api.gets, hasLength(1));
    final categories = api.gets.singleWhere(
      (request) => request.path.endsWith('level1Categories'),
    );
    categories.response.complete([
      {
        'id': 1,
        'nameI18n': {'en': 'Cleaning'},
      },
    ]);
    await _flush();
    expect(catalog.categories.single.id, '1');
    expect(catalog.loading.value, isTrue);
    expect(catalog.services, isEmpty);
    final products = api.gets.singleWhere(
      (request) => request.path.endsWith('onShelfSpus'),
    );
    products.response.complete([
      {'id': 10, 'minPrice': 100},
    ]);
    await Future.wait([load, shared]);
    expect(catalog.services.single.id, '10');
    expect(catalog.loading.value, isFalse);
    expect(api.gets, hasLength(2));
    expect(catalog.offers, isEmpty);
  });

  test(
    'closed detail controller cannot mutate current booking from late response',
    () async {
      Get.replace<CatalogRepository>(RemoteCatalogRepository(api));
      final controller = Get.put(ServiceDetailController(serviceId: '1'));
      expect(api.gets.single.path, '/client/product/detail/1');
      Get.delete<ServiceDetailController>(force: true);
      api.gets.single.response.complete({
        'nameI18n': {'en': 'Old service'},
      });
      await _flush();
      expect(controller.product.value, isNull);
      expect(flow.service, isNull);
    },
  );

  test(
    'locale refresh ignores older detail response and keeps latest product',
    () async {
      Get.replace<CatalogRepository>(RemoteCatalogRepository(api));
      final controller = Get.put(ServiceDetailController(serviceId: '1'));
      await Get.find<LocaleController>().setLocale(const Locale('zh'));
      expect(api.gets, hasLength(2));
      api.gets[1].response.complete({
        'nameI18n': {'en': 'Latest', 'zh': '最新服务'},
      });
      await _flush();
      api.gets[0].response.complete({
        'nameI18n': {'en': 'Old', 'zh': '旧服务'},
      });
      await _flush();
      expect(controller.product.value!.name, '最新服务');
      expect(flow.product!.name, '最新服务');
      expect(flow.title, '最新服务');
      expect(controller.loading.value, isFalse);
    },
  );
}
