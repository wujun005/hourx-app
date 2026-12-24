import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/network/catalog_read_cache.dart';

void main() {
  test(
    'warm reads and concurrent reads use one fetch; TTL and force refresh',
    () async {
      var now = DateTime.utc(2026, 11, 4);
      final cache = CatalogReadCache(now: () => now);
      var calls = 0;
      final pending = Completer<dynamic>();
      Future<dynamic> read({bool force = false}) => cache.read(
        'catalog',
        scope: 'en:a',
        currentScope: () => 'en:a',
        ttl: const Duration(seconds: 10),
        force: force,
        fetch: () {
          calls++;
          return calls == 1 ? pending.future : Future.value({'call': calls});
        },
      );
      final first = read();
      final joined = read();
      expect(calls, 1);
      pending.complete({'call': 1});
      await Future.wait([first, joined]);
      await read();
      expect(calls, 1);
      now = now.add(const Duration(seconds: 10));
      await read();
      expect(calls, 2);
      await read(force: true);
      expect(calls, 3);
    },
  );

  test('LRU is bounded and cached display maps cannot be mutated', () async {
    final cache = CatalogReadCache(maxEntries: 2, maxEstimatedBytes: 1024);
    var calls = 0;
    Future<dynamic> read(String key) => cache.read(
      key,
      scope: 'en',
      currentScope: () => 'en',
      ttl: const Duration(minutes: 1),
      fetch: () async {
        calls++;
        return {
          'key': key,
          'items': [1],
        };
      },
    );
    final value = await read('a');
    expect(() => value['key'] = 'bad', throwsUnsupportedError);
    expect(() => (value['items'] as List).add(2), throwsUnsupportedError);
    await read('b');
    await read('a');
    await read('c');
    expect(cache.entryCount, 2);
    expect(cache.estimatedBytes, lessThanOrEqualTo(1024));
    await read('b');
    expect(calls, 4);
  });

  test(
    'old account completion cannot populate or remove new scope entries',
    () async {
      final cache = CatalogReadCache();
      var scope = 'account-a';
      final old = Completer<dynamic>();
      final pending = cache.read(
        'same',
        scope: scope,
        currentScope: () => scope,
        ttl: const Duration(minutes: 1),
        fetch: () => old.future,
      );
      scope = 'account-b';
      var freshCalls = 0;
      Future<dynamic> read() => cache.read(
        'same',
        scope: scope,
        currentScope: () => scope,
        ttl: const Duration(minutes: 1),
        fetch: () async {
          freshCalls++;
          return 'new';
        },
      );
      expect(await read(), 'new');
      old.complete('old');
      await expectLater(pending, throwsA(isA<CatalogReadScopeChanged>()));
      expect(await read(), 'new');
      expect(freshCalls, 1);
      scope = 'ar-account-b';
      expect(await read(), 'new');
      expect(freshCalls, 2);
    },
  );

  test('failed or oversized reads do not poison future requests', () async {
    final cache = CatalogReadCache(maxEstimatedBytes: 150);
    var calls = 0;
    Future<dynamic> read() => cache.read(
      'a',
      scope: 'en',
      currentScope: () => 'en',
      ttl: const Duration(minutes: 1),
      fetch: () async {
        calls++;
        if (calls == 1) throw StateError('offline');
        return 'x' * 200;
      },
    );
    await expectLater(read(), throwsStateError);
    await read();
    await read();
    expect(calls, 3);
    expect(cache.entryCount, 0);
  });

  test('package display cache rejects private and transaction endpoints', () {
    final api = ApiClient();
    for (final path in [
      '/client/order/detail',
      '/client/product/sku',
      '/client/package/price',
      '/client/cart/list',
    ]) {
      expect(() => api.readPackageDisplay(path), throwsArgumentError);
    }
  });
}
