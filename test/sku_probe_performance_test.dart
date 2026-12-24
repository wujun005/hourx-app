import 'dart:async';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/bootstrap.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/booking/visit_flow.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';
import 'package:hourx_app/features/commerce/booking_summary.dart';

class _Api extends ApiClient {
  int probes = 0, quotes = 0, active = 0, peak = 0;
  dynamic valid = 1;
  Future<dynamic> Function(Map<String, dynamic>)? probeReply;
  Future<dynamic> Function(Map<String, dynamic>)? quoteReply;
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async => [];
  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    expect(path, '/client/product/sku');
    if (body.containsKey('attachItems')) {
      quotes++;
      if (quoteReply case final reply?) return reply(body);
      return {
        'valid': valid,
        'skuId': 123,
        'totalPrice': 100,
        'totalTaxPrice': 5,
        'totalPriceWithTax': 105,
      };
    }
    probes++;
    active++;
    if (active > peak) peak = active;
    try {
      await Future<void>.delayed(const Duration(milliseconds: 2));
      if (probeReply case final reply?) return await reply(body);
      return {'valid': 1};
    } finally {
      active--;
    }
  }
}

LiveProduct _product(int options) => LiveProduct(
  id: '1',
  nameI18n: const {},
  summary: '',
  includes: const [],
  notice: '',
  images: const [],
  addons: const [],
  specs: [
    for (var group = 1; group <= 3; group++)
      SpecGroup(
        id: '$group',
        nameI18n: const {},
        options: [
          for (var option = 1; option <= options; option++)
            SpecOption(id: '${group * 100 + option}', nameI18n: const {}),
        ],
      ),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Api api;
  late VisitFlow flow;
  setUp(() {
    Get.testMode = true;
    Get.locale = const Locale('en');
    registerDependencies(MemoryStore());
    api = _Api();
    Get.replace<ApiClient>(api);
    flow = Get.find<VisitFlow>();
    flow.beginService(
      const ServiceOffering(
        id: '1',
        categoryId: 'all',
        nameKey: '',
        summaryKey: '',
        detailKey: '',
        timeKey: '',
        priceFromAed: 100,
        includeKeys: [],
      ),
    );
  });
  tearDown(Get.reset);

  test(
    '1000 combinations trigger zero scan requests and one live selected quote',
    () async {
      flow.useProduct(_product(10));
      expect(flow.skuOffersReady.value, isTrue);
      expect(flow.offeredKeys, isNull);
      expect(await flow.ensureQuote(), isTrue);
      expect(api.probes, 0);
      expect(api.quotes, 1);
      expect(flow.visibleOptions(flow.product!.specs.first), hasLength(10));
      api.valid = '0.0';
      flow.selectSpec('1', '102');
      expect(await flow.ensureQuote(), isFalse);
      expect(flow.hasValidQuote, isFalse);
    },
  );

  test('small matrices keep complete filtering with at most three probes in flight', () async {
    flow.useProduct(_product(2));
    for (var tick = 0; tick < 50 && !flow.skuOffersReady.value; tick++) {
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    expect(flow.skuOffersReady.value, isTrue);
    expect(flow.offeredKeys, hasLength(8));
    expect(api.probes, 8);
    expect(api.peak, lessThanOrEqualTo(3));
    expect(await flow.ensureQuote(), isTrue);
  });

  Future<void> finishProbes() async {
    for (var tick = 0; tick < 50 && !flow.skuOffersReady.value; tick++) {
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    expect(flow.skuOffersReady.value, isTrue);
  }

  test(
    'one failed probe never hides an unknown otherwise selectable combination',
    () async {
      api.probeReply = (body) async {
        final ids = body['specValueIds'] as List;
        if (ids.first == 101 && ids[1] == 201 && ids[2] == 301) {
          throw ApiException('temporary network failure');
        }
        return {'valid': 1};
      };
      flow.useProduct(_product(2));
      await finishProbes();
      expect(flow.offeredKeys, isNull);
      expect(flow.visibleOptions(flow.product!.specs.first), hasLength(2));
      expect(flow.skuPayload(), isNotNull);
      expect(api.probes, lessThanOrEqualTo(8));
      expect(api.peak, lessThanOrEqualTo(3));
      expect(await flow.ensureQuote(), isTrue);
    },
  );

  for (final malformed in [null, <dynamic>[]]) {
    test(
      'non-map probe $malformed falls back to a real selected quote',
      () async {
        api.probeReply = (_) async => malformed;
        flow.useProduct(_product(2));
        await finishProbes();
        expect(flow.offeredKeys, isNull);
        expect(flow.visibleOptions(flow.product!.specs.first), hasLength(2));
        api.valid = 0;
        expect(await flow.ensureQuote(), isFalse);
        expect(flow.hasValidQuote, isFalse);
        api.valid = 1;
        expect(await flow.ensureQuote(), isTrue);
      },
    );
  }

  test('session changes without a product trigger no SKU requests', () async {
    await Get.find<AuthController>().adopt(
      const Session(token: 'account-a', account: 'a'),
    );
    await Get.find<AuthController>().logout();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(api.probes, 0);
    expect(api.quotes, 0);
  });

  test(
    'a cached guest quote is invalidated and re-quoted for the adopted account',
    () async {
      flow.useProduct(_product(10));
      expect(await flow.ensureQuote(), isTrue);
      expect(api.quotes, 1);
      await Get.find<AuthController>().adopt(
        const Session(token: 'account-a', account: 'a'),
      );
      expect(flow.hasValidQuote, isFalse);
      expect(flow.quotedTotal.value, isNull);
      expect(await flow.ensureQuote(), isTrue);
      expect(api.quotes, 2);
      expect(api.probes, 0);
    },
  );

  test(
    'late previous-session quote cannot overwrite a new-session quote',
    () async {
      final old = Completer<dynamic>();
      api.quoteReply = (_) {
        if (api.quotes == 1) return old.future;
        return Future.value({
          'valid': 1,
          'skuId': 456,
          'totalPrice': 200,
          'totalTaxPrice': 10,
          'totalPriceWithTax': 210,
        });
      };
      flow.useProduct(_product(10));
      final guestQuote = flow.ensureQuote();
      await Get.find<AuthController>().adopt(
        const Session(token: 'account-a', account: 'a'),
      );
      expect(await flow.ensureQuote(), isTrue);
      expect(flow.quotedTotal.value, 210);
      old.complete({
        'valid': 1,
        'skuId': 123,
        'totalPrice': 100,
        'totalTaxPrice': 5,
        'totalPriceWithTax': 105,
      });
      expect(await guestQuote, isFalse);
      expect(flow.quotedTotal.value, 210);
      expect(flow.skuId.value, '456');
      expect(flow.hasValidQuote, isTrue);
      expect(api.quotes, 2);
    },
  );

  test(
    'session change discards a pending scan without scanning the new account',
    () async {
      final pending = <Completer<dynamic>>[];
      api.probeReply = (_) {
        final result = Completer<dynamic>();
        pending.add(result);
        return result.future;
      };
      flow.useProduct(_product(2));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(pending.length, 3);
      await Get.find<AuthController>().adopt(
        const Session(token: 'account-a', account: 'a'),
      );
      expect(flow.offeredKeys, isNull);
      expect(flow.skuOffersReady.value, isTrue);
      expect(await flow.ensureQuote(), isTrue);
      for (final result in pending) {
        result.complete({'valid': 0});
      }
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(api.probes, 3);
      expect(flow.offeredKeys, isNull);
      expect(flow.visibleOptions(flow.product!.specs.first), hasLength(2));
      expect(flow.hasValidQuote, isTrue);
    },
  );

  test(
    'leaving detail stops later probes without losing the selected live quote',
    () async {
      final pending = <Completer<dynamic>>[];
      api.probeReply = (_) {
        final result = Completer<dynamic>();
        pending.add(result);
        return result.future;
      };
      flow.useProduct(_product(2));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(pending.length, 3);
      final choice = Map<String, String>.of(flow.specChoice);
      flow.stopSkuPreload();
      expect(flow.skuOffersReady.value, isTrue);
      expect(flow.offeredKeys, isNull);
      expect(flow.specChoice, choice);
      for (final result in pending) {
        result.complete({'valid': 1});
      }
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(api.probes, 3);
      expect(flow.visibleOptions(flow.product!.specs.first), hasLength(2));
      expect(await flow.ensureQuote(), isTrue);
      expect(api.quotes, 1);
      flow.stopSkuPreload();
      expect(flow.hasValidQuote, isTrue);
      expect(flow.specChoice, choice);
    },
  );

  test('final confirmation quote rejects all explicit zero forms', () {
    for (final flag in [0, 0.0, false, '0', '0.0', '   ']) {
      expect(
        parseBookingQuote({
          'valid': flag,
          'totalPrice': 100,
          'totalTaxPrice': 5,
          'totalPriceWithTax': 105,
        }),
        isNull,
      );
    }
    expect(
      parseBookingQuote({
        'valid': '',
        'totalPrice': 100,
        'totalTaxPrice': 5,
        'totalPriceWithTax': 105,
      }),
      isNotNull,
    );
  });
}
