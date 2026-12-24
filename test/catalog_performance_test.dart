import 'dart:async';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/services/services_page.dart';

class _ReadApi extends ApiClient {
  final requests = <({String path, Map<String, dynamic>? query})>[];
  late Future<dynamic> Function(String path, Map<String, dynamic>? query) read;
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) {
    requests.add((path: path, query: query));
    return read(path, query);
  }

  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) =>
      throw StateError('Browsing tests never submit a transaction.');
}

class _TrackingCatalog extends RemoteCatalogRepository {
  _TrackingCatalog(super.client);
  var searchCalls = 0;
  @override
  Future<List<ServiceOffering>> search(String keyword) {
    searchCalls++;
    return super.search(keyword);
  }
}

List<Map<String, dynamic>> _categories([int count = 2]) => [
  for (var id = 1; id <= count; id++)
    {
      'id': id,
      'nameI18n': {'en': 'Service $id', 'ar': 'خدمة $id'},
    },
];

Map<String, dynamic> _product(String name) => {
  'nameI18n': {'en': name},
  'minNotIncTaxPrice': 100,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _ReadApi api;
  var time = DateTime.utc(2026, 11, 4);
  late RemoteCatalogRepository catalog;
  setUp(() {
    Get.testMode = true;
    Get.locale = const Locale('en');
    time = DateTime.utc(2026, 11, 4);
    api = _ReadApi();
    api.read = (path, query) async {
      if (path.endsWith('level1Categories')) return _categories();
      if (path.endsWith('onShelfSpus')) {
        return [
          {'id': query!['categoryId'], 'minNotIncTaxPrice': 100},
        ];
      }
      return _product(path);
    };
    catalog = RemoteCatalogRepository(api, now: () => time);
  });
  tearDown(() {
    catalog.dispose();
    Get.reset();
  });

  test(
    'home navigation makes one request and never fetches category products',
    () async {
      await Future.wait([catalog.loadNavigation(), catalog.loadNavigation()]);
      expect(api.requests.map((request) => request.path), [
        '/client/product/level1Categories',
      ]);
      expect(catalog.categories.length, 2);
      expect(catalog.services, isEmpty);
      await catalog.loadNavigation();
      expect(api.requests.length, 1);
      await catalog.loadNavigation(force: true);
      expect(api.requests.length, 2);
    },
  );

  test(
    'one category is fetched on demand and warm visits make zero requests',
    () async {
      await catalog.loadNavigation();
      await Future.wait([catalog.loadCategory('1'), catalog.loadCategory('1')]);
      expect(api.requests.length, 2);
      expect(api.requests.last.query, {'categoryId': '1'});
      expect(catalog.services.map((item) => item.id), ['1']);
      await catalog.loadCategory('1');
      expect(api.requests.length, 2);
      time = time.add(const Duration(minutes: 2, seconds: 1));
      await catalog.loadCategory('1');
      expect(api.requests.length, 3);
      await catalog.loadCategory('1', force: true);
      expect(api.requests.length, 4);
      expect(
        api.requests.where((request) => request.query?['categoryId'] == '2'),
        isEmpty,
      );
    },
  );

  test('detail flights and warm visits share one request, expiry and reload revalidate', () async {
    final pending = Completer<dynamic>();
    api.read = (_, _) => pending.future;
    final first = catalog.product('7');
    final same = catalog.product('7');
    expect(identical(first, same), isTrue);
    pending.complete(_product('Fresh detail'));
    expect((await first)?.name, 'Fresh detail');
    await same;
    await catalog.product('7');
    expect(api.requests.length, 1);
    api.read = (_, _) async => _product('Updated detail');
    time = time.add(const Duration(seconds: 46));
    expect((await catalog.product('7'))?.name, 'Updated detail');
    expect(api.requests.length, 2);
    await catalog.product('7', force: true);
    expect(api.requests.length, 3);
  });

  test(
    'detail LRU holds 24 entries and does not retain every visited service',
    () async {
      for (var id = 1; id <= 25; id++) {
        await catalog.product('$id');
      }
      expect(api.requests.length, 25);
      await catalog.product('25');
      expect(api.requests.length, 25);
      await catalog.product('1');
      expect(api.requests.length, 26);
    },
  );

  test(
    'search flights are coalesced, short lived, and failures are retryable',
    () async {
      final pending = Completer<dynamic>();
      api.read = (_, query) => pending.future;
      final first = catalog.search(' clean ');
      final second = catalog.search('clean');
      pending.complete([
        {'id': 7, 'minNotIncTaxPrice': 10},
      ]);
      await Future.wait([first, second]);
      await catalog.search('clean');
      expect(api.requests.length, 1);
      expect(api.requests.single.query, {'keyword': 'clean'});
      time = time.add(const Duration(seconds: 21));
      api.read = (_, _) async => throw ApiException('temporary failure');
      await expectLater(catalog.search('clean'), throwsA(isA<ApiException>()));
      api.read = (_, _) async => [
        {'id': 8, 'minNotIncTaxPrice': 11},
      ];
      expect((await catalog.search('clean')).single.id, '8');
      expect(api.requests.length, 3);
    },
  );

  test('all services use at most three reads concurrently and publish incrementally', () async {
    final pending = <String, Completer<dynamic>>{};
    var active = 0;
    var peak = 0;
    api.read = (path, query) async {
      if (path.endsWith('level1Categories')) return _categories(7);
      final id = query!['categoryId'] as String;
      active++;
      if (active > peak) peak = active;
      final next = pending[id] = Completer<dynamic>();
      try {
        return await next.future;
      } finally {
        active--;
      }
    };
    final loading = catalog.load();
    await Future<void>.delayed(Duration.zero);
    expect(pending.keys.toSet(), {'1', '2', '3'});
    pending['1']!.complete([
      {'id': 101, 'minNotIncTaxPrice': 10},
    ]);
    await Future<void>.delayed(Duration.zero);
    expect(catalog.services.single.id, '101');
    expect(pending.keys, contains('4'));
    expect(catalog.loading.value, isTrue);
    for (var id = 2; id <= 7; id++) {
      pending['$id']!.complete([
        {'id': 100 + id, 'minNotIncTaxPrice': 10},
      ]);
      await Future<void>.delayed(Duration.zero);
    }
    await loading;
    expect(peak, 3);
    expect(catalog.services.length, 7);
    expect(catalog.loading.value, isFalse);
    expect(api.requests.length, 8);
  });

  test(
    'a late previous-locale category result cannot replace the new locale',
    () async {
      final old = Completer<dynamic>();
      api.read = (path, query) async {
        if (path.endsWith('level1Categories')) return _categories();
        return old.future;
      };
      final english = catalog.loadCategory('1');
      await Future<void>.delayed(Duration.zero);
      Get.locale = const Locale('ar');
      api.read = (path, query) async {
        if (path.endsWith('level1Categories')) return _categories();
        return [
          {'id': 202, 'minNotIncTaxPrice': 20},
        ];
      };
      await catalog.loadCategory('2');
      old.complete([
        {'id': 101, 'minNotIncTaxPrice': 10},
      ]);
      await english;
      expect(catalog.services.map((item) => item.id), ['202']);
    },
  );

  test('auth identity and revision isolate cached detail and reject an old response', () async {
    catalog.dispose();
    final auth = Get.put(AuthController(MemoryStore()));
    catalog = RemoteCatalogRepository(api, now: () => time);
    final pending = Completer<dynamic>();
    api.read = (_, _) => pending.future;
    final guest = catalog.product('7');
    await auth.adopt(const Session(token: 'test-a', account: 'a'));
    api.read = (_, _) async => _product('Current account');
    expect((await catalog.product('7'))?.name, 'Current account');
    pending.complete(_product('Old guest result'));
    expect(await guest, isNull);
    expect((await catalog.product('7'))?.name, 'Current account');
    expect(api.requests.length, 2);
    await auth.logout();
    await catalog.product('7');
    expect(api.requests.length, 3);
  });

  test(
    'failed forced navigation does not poison retry behind a previous TTL',
    () async {
      await catalog.loadNavigation();
      api.read = (_, _) async => throw ApiException('unavailable');
      await catalog.loadNavigation(force: true);
      expect(catalog.failed.value, isTrue);
      api.read = (path, query) async {
        if (path.endsWith('level1Categories')) return _categories();
        return [
          {'id': 1, 'minNotIncTaxPrice': 10},
        ];
      };
      await catalog.loadCategory('1', force: true);
      expect(catalog.services.single.id, '1');
      expect(catalog.failed.value, isFalse);
      expect(api.requests.length, 4);
    },
  );

  test('locale worker refreshes only navigation instead of eagerly refetching products', () async {
    catalog.dispose();
    final locales = Get.put(LocaleController(MemoryStore()));
    catalog = RemoteCatalogRepository(api, now: () => time);
    await catalog.loadCategory('1');
    expect(api.requests.length, 2);
    await locales.setLocale(const Locale('ar'));
    await Future<void>.delayed(Duration.zero);
    expect(api.requests.length, 3);
    expect(api.requests.last.path, '/client/product/level1Categories');
    expect(catalog.services, isEmpty);
  });

  test('specific-category route never starts an all-category fanout', () async {
    Get.put(LocaleController(MemoryStore()));
    Get.put<CatalogRepository>(catalog);
    Get.routing.args = '1';
    final controller = Get.put(ServicesController());
    await Future<void>.delayed(Duration.zero);
    expect(controller.categoryId.value, '1');
    expect(controller.visible.single.id, '1');
    expect(api.requests.map((request) => request.path), [
      '/client/product/level1Categories',
      '/client/product/onShelfSpus',
    ]);
    expect(api.requests.last.query, {'categoryId': '1'});
    Get.routing.args = null;
  });

  test('catalog ticks do not resubmit an active search', () async {
    catalog.dispose();
    final tracked = _TrackingCatalog(api);
    catalog = tracked;
    Get.put(LocaleController(MemoryStore()));
    Get.put<CatalogRepository>(catalog);
    Get.routing.args = {'query': 'clean'};
    api.read = (_, _) async => [
      {'id': 7, 'minNotIncTaxPrice': 10},
    ];
    final controller = Get.put(ServicesController());
    await Future<void>.delayed(Duration.zero);
    expect(controller.visible.single.id, '7');
    expect(tracked.searchCalls, 1);
    catalog.tick.value++;
    catalog.tick.value++;
    await Future<void>.delayed(Duration.zero);
    expect(tracked.searchCalls, 1);
    expect(api.requests.single.path, '/client/product/search');
    Get.routing.args = null;
  });

  test(
    'all view retains every service beyond the category-history LRU limit',
    () async {
      api.read = (path, query) async {
        if (path.endsWith('level1Categories')) return _categories(27);
        return [
          {'id': query!['categoryId'], 'minNotIncTaxPrice': 10},
        ];
      };
      await catalog.load();
      expect(catalog.services.length, 27);
      expect(catalog.services.first.id, '1');
      expect(catalog.services.last.id, '27');
      final count = api.requests.length;
      await catalog.load();
      expect(api.requests.length, count);
      expect(catalog.services.length, 27);
    },
  );
}
