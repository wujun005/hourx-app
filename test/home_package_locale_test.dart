import 'dart:async';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';
import 'package:hourx_app/features/home/home_page.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';

class _PackageApi extends ApiClient {
  final requests = <Completer<dynamic>>[];
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) {
    if (path != '/client/package/catalog') {
      throw StateError('Unexpected GET $path');
    }
    final request = Completer<dynamic>();
    requests.add(request);
    return request.future;
  }
}

const _payload = [
  {
    'categoryId': 1,
    'nameI18n': {'en': 'Care plans', 'ar': 'باقات العناية'},
    'packages': [
      {
        'id': 11,
        'displaySalePrice': 100,
        'nameI18n': {'en': 'Home care', 'ar': 'العناية بالمنزل'},
        'descI18n': {'en': 'Three visits', 'ar': 'ثلاث زيارات'},
      },
    ],
  },
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _PackageApi api;
  late LocaleController locale;

  setUp(() async {
    Get.testMode = true;
    Get.locale = const Locale('en');
    final store = MemoryStore();
    locale = Get.put(LocaleController(store));
    api = _PackageApi();
    Get.put<ApiClient>(api);
    Get.put<CatalogRepository>(RemoteCatalogRepository(api));
    final auth = Get.put(AuthController(store));
    await auth.adopt(
      const Session(token: 'fixture', account: 'package-locale-test'),
    );
  });
  tearDown(Get.reset);

  test('English package cards retain English names and skip Chinese copy', () {
    final group = parsePackageGroups([
      {
        'categoryId': 1,
        'categoryName': '清洁套餐',
        'packages': [
          {
            'id': 11,
            'salePrice': 100,
            'nameI18n': {'zh': '定期清洁'},
            'packageName': '定期清洁',
            'packageEnglishName': 'Recurring cleaning',
            'packageDesc': '四次上门清洁',
          },
        ],
      },
    ]).single;
    expect(group.name, 'pkg.homeTitle'.tr);
    expect(group.cards.single.title, 'Recurring cleaning');
    expect(group.cards.single.summary, isEmpty);
  });

  test(
    'package media pairs distinct service galleries and otherwise keeps cover',
    () {
      List<String> artwork(
        List<Map<String, dynamic>> services,
        List<Map<String, dynamic>> items,
      ) => parsePackageGroups([
        {
          'id': 11,
          'salePrice': 100,
          'imageUrls': [' cover '],
          'spus': services,
          'items': items,
        },
      ]).single.cards.single.catalogImages;

      const first = {
        'spuId': 1,
        'imageUrls': ['', ' shared ', 'alternate'],
      };
      const second = {
        'spuId': 2,
        'imageUrls': ['shared'],
      };

      expect(artwork([first], []), ['cover']);
      expect(artwork([first, second], []), ['alternate', 'shared']);
      expect(
        artwork(
          [first, second],
          [
            {
              'spuId': 2,
              'imageUrls': [' different '],
            },
          ],
        ),
        ['shared', 'different'],
      );
    },
  );

  test('guest can browse public package catalog before signing in', () async {
    await Get.find<AuthController>().logout();
    final home = Get.put(HomeController());
    final pending = home.loadPackages();
    expect(api.requests, hasLength(1));
    api.requests.single.complete(_payload);
    await pending;
    expect(home.packageGroups.single.cards.single.id, '11');
  });

  test(
    'previous session package response cannot replace guest catalog',
    () async {
      final home = Get.put(HomeController());
      final signedIn = home.loadPackages();
      await Get.find<AuthController>().logout();
      final guest = home.loadPackages();
      expect(api.requests, hasLength(2));
      api.requests.last.complete(_payload);
      await guest;
      api.requests.first.complete([
        {
          'id': 999,
          'salePrice': 999,
          'nameI18n': {'en': 'Old catalog'},
        },
      ]);
      await signedIn;
      expect(home.packageGroups.single.cards.single.id, '11');
    },
  );

  test(
    'home clears previously parsed package strings and reloads API Arabic',
    () async {
      final home = Get.put(HomeController());
      final first = home.loadPackages();
      api.requests.single.complete(_payload);
      await first;
      expect(home.packageGroups.single.name, 'Care plans');
      expect(home.packageGroups.single.cards.single.title, 'Home care');
      await locale.setLocale(const Locale('ar'));
      expect(home.packageGroups, isEmpty);
      expect(api.requests, hasLength(2));
      final refreshed = home.loadPackages();
      api.requests.last.complete(_payload);
      await refreshed;
      expect(home.packageGroups.single.name, 'باقات العناية');
      expect(home.packageGroups.single.cards.single.title, 'العناية بالمنزل');
      expect(home.packageGroups.single.cards.single.summary, 'ثلاث زيارات');
    },
  );

  test(
    'locale changes use separate flights and reject the old language response',
    () async {
      final home = Get.put(HomeController());
      final old = home.loadPackages();
      await locale.setLocale(const Locale('ar'));
      expect(api.requests, hasLength(2));
      final current = home.loadPackages();
      api.requests.last.complete(_payload);
      await current;
      expect(home.packageGroups.single.cards.single.title, 'العناية بالمنزل');
      api.requests.first.complete([
        {'id': 999, 'salePrice': 999, 'packageName': 'Old language'},
      ]);
      await old;
      expect(home.packageGroups.single.cards.single.id, '11');
    },
  );

  test(
    'closed home disposes locale worker and rejects late package data',
    () async {
      final home = Get.put(HomeController());
      final pending = home.loadPackages();
      Get.delete<HomeController>(force: true);
      await locale.setLocale(const Locale('ar'));
      expect(api.requests, hasLength(1));
      api.requests.single.complete(_payload);
      await pending;
      expect(home.packageGroups, isEmpty);
      await home.loadPackages();
      expect(api.requests, hasLength(1));
    },
  );
}
