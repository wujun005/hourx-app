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

class _Api extends ApiClient {
  final paths = <String>[];
  late Future<dynamic> Function(String, Map<String, dynamic>?) read;

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) {
    paths.add(path);
    return read(path, query);
  }

  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) async => {
    'totalPrice': 100,
    'totalTaxPrice': 5,
    'totalPriceWithTax': 105,
    'skuId': 1,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Api api;
  setUp(() {
    Get.testMode = true;
    Get.locale = const Locale('en');
    api = _Api();
  });
  tearDown(Get.reset);

  test(
    'detail reads finite priced spec amounts only from enabled priced groups',
    () async {
      api.read = (_, _) async => {
        'nameI18n': {'en': 'Cleaning'},
        'specBindings': [
          {
            'specTypeId': 1,
            'specValueIds': [11, 12, 13, 14],
          },
          {
            'specTypeId': 2,
            'specValueIds': [21],
          },
        ],
        'specTypePriced': {'1': '1', '2': 0},
        'specValueNameI18n': {
          '11': {'en': 'With supplies', 'price': '12.50'},
          '12': {'en': 'Own supplies', 'price': 0},
          '13': {'en': 'Unknown', 'price': 'NaN'},
          '14': {'en': 'Invalid', 'price': 'Infinity'},
          '21': {'en': 'Two rooms', 'price': 999},
        },
      };
      final product = (await RemoteCatalogRepository(api).product('7'))!;
      expect(product.specs.first.priced, isTrue);
      expect(product.specs.first.options.map((option) => option.price), [
        12.5,
        0,
        null,
        null,
      ]);
      expect(product.specs.last.priced, isFalse);
      expect(product.specs.last.options.single.price, isNull);
    },
  );

  test(
    'nested enabled category records keep all consumer service categories',
    () async {
      final products = Completer<dynamic>();
      api.read = (path, query) async {
        if (path.endsWith('level1Categories')) {
          return [
            {
              'category': {
                'categoryId': 1,
                'categoryName': 'Cleaning',
                'status': 1,
              },
            },
            {
              'category': {'categoryId': 2, 'status': '1'},
              'nameI18n': {'en': 'Home packages'},
            },
            {
              'category': {'categoryId': 3, 'status': 0},
            },
          ];
        }
        if (query?['categoryId'] == '1') return products.future;
        return [
          {'id': 20, 'minNotIncTaxPrice': 20},
        ];
      };
      final catalog = RemoteCatalogRepository(api);
      final pending = catalog.load();
      await Future<void>.delayed(Duration.zero);
      expect(catalog.categories.map((item) => item.id), ['1', '2']);
      expect(catalog.categories.first.label, 'Cleaning');
      expect(catalog.packageCategoryId, '2');
      expect(catalog.loading.value, isTrue);
      products.complete([
        {'id': 10, 'minNotIncTaxPrice': 0},
      ]);
      await pending;
      expect(catalog.services.map((item) => item.id), ['10', '20']);
      expect(
        api.paths.where((path) => path.endsWith('exclusiveSpus')),
        isEmpty,
      );
    },
  );

  test('search distinguishes missing list price from an actual zero and keeps API tags', () async {
    api.read = (_, query) async {
      expect(query, {'keyword': 'clean'});
      return [
        {'id': 1, 'minPrice': 120, 'catalogMinNotIncTaxPrice': 180},
        {
          'id': 2,
          'minNotIncTaxPrice': 0,
          'tags': [
            {
              'nameI18n': {'en': 'Materials included', 'ar': 'تشمل المواد'},
            },
          ],
        },
        {'id': 3, 'minNotIncTaxPrice': 85, 'catalogMinNotIncTaxPrice': 'NaN'},
        {
          'id': 4,
          'minNotIncTaxPrice': 85,
          'catalogMinNotIncTaxPrice': '100.50',
        },
        {'id': 5, 'minNotIncTaxPrice': 'NaN'},
      ];
    };
    final results = await RemoteCatalogRepository(api).search('clean');
    expect(results[0].hasPrice, isFalse);
    expect(results[1].hasPrice, isTrue);
    expect(results[1].priceFromAed, 0);
    expect(results[4].hasPrice, isFalse);
    expect(results.map((item) => item.compareAtAed), [
      null,
      null,
      null,
      100.5,
      null,
    ]);
    Get.locale = const Locale('ar');
    expect(results[1].tags.single.label, 'تشمل المواد');
  });

  test('detail resolves C addon fallback fields and nested spec remarks without inventing prices', () async {
    api.read = (_, _) async => {
      'nameI18n': {'en': 'Cleaning'},
      'specBindings': [
        {
          'specTypeId': 1,
          'specValueIds': [11],
        },
      ],
      'specValueNameI18n': {
        '11': {
          'en': 'Two rooms',
          'remarkI18n': {'ar': 'غرفتان'},
        },
      },
      'attachBindings': [
        {
          'attachTypeId': 2,
          'attachValueIds': [21, 22, 23, 24, 25],
          'options': [
            {'valueId': 23, 'attachAmount': 30},
          ],
        },
      ],
      'attachValuePriceMap': {'21': 12, '22': 0},
      'attachAmountMap': {'21': 99, '22': 25},
      'attachOptions': [
        {'attachValueId': 24, 'amount': 0},
      ],
      'reviewList': [
        {
          'firstName': 'Ada',
          'lastName': 'Lovelace',
          'content': 'Helpful team',
          'rating': 9,
          'avatarUrl': 'https://example.com/avatar.png',
        },
      ],
    };
    Get.locale = const Locale('ar');
    final product = (await RemoteCatalogRepository(api).product('7'))!;
    expect(product.hasMinPrice, isFalse);
    expect(product.specs.single.options.single.remark, 'غرفتان');
    expect(product.addons.map((item) => item.price), [12, 25, 30, 0, 0]);
    expect(product.addons.map((item) => item.hasPrice), [
      true,
      true,
      true,
      true,
      false,
    ]);
    expect(product.reviews.single.title, 'Ada Lovelace');
    expect(product.reviews.single.rating, 5);
    expect(product.reviews.single.avatarUrl, 'https://example.com/avatar.png');
  });

  test('addon quantities above nine are quoted intact while unknown IDs remain invalid', () async {
    registerDependencies(MemoryStore());
    Get.replace<ApiClient>(api);
    api.read = (_, _) async => [];
    final flow = Get.find<VisitFlow>();
    flow.beginService(Get.find<CatalogRepository>().services.first);
    flow.useProduct(
      LiveProduct(
        id: flow.service!.id,
        nameI18n: const {},
        summary: '',
        includes: const [],
        notice: '',
        images: const [],
        specs: const [],
        addons: const [AddonOption(id: '21', nameI18n: {}, price: 10)],
      ),
    );
    flow.changeQty('21', 12);
    expect(flow.qty['21'], 12);
    expect(flow.skuPayload()!['attachItems'], [
      {'attachValueId': 21, 'quantity': 12},
    ]);
    expect(await flow.ensureQuote(), isTrue);
    flow.qty['unknown'] = 1;
    expect(flow.skuPayload(), isNull);
    flow.qty.remove('unknown');
    flow.qty['21'] = -1;
    expect(flow.skuPayload(), isNull);
  });
}
