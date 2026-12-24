import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/hourx_app.dart';
import 'package:hourx_app/bootstrap.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/address/address_book.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/booking/booking_store.dart';
import 'package:hourx_app/features/commerce/cart_repository.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/orders/order_repository.dart';
import 'package:hourx_app/features/orders/orders_page.dart';
import 'package:hourx_app/features/shell/shell_controller.dart';

class _Read {
  _Read(this.path, this.account, this.language, this.query);
  final String path;
  final String? account;
  final String language;
  final Map<String, dynamic>? query;
}

class _Api extends ApiClient {
  final reads = <_Read>[];
  final writes = <String>[];
  Future<dynamic> Function(String, Map<String, dynamic>?)? reply;
  int calls(String path) => reads.where((item) => item.path == path).length;

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    final account = Get.find<AuthController>().session.value?.account;
    reads.add(_Read(path, account, Get.locale?.languageCode ?? 'en', query));
    if (reply != null) return reply!(path, query);
    return switch (path) {
      '/client/product/level1Categories' => [
        for (var index = 1; index <= 7; index++)
          {
            'id': index,
            'nameI18n': {'en': 'Service group $index'},
            'status': 1,
          },
      ],
      '/client/cart/list' => [_cartLine(account ?? 'guest')],
      '/client/address/list' => [_address(account ?? 'guest')],
      '/client/order/list' => [
        {'orderNo': 'order-$account', 'spuName': account, 'orderStatus': 1},
      ],
      _ => [],
    };
  }

  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    writes.add(path);
    return null;
  }

  @override
  Future<dynamic> postForSession(
    String path,
    Map<String, dynamic> body, {
    required Session session,
    required int revision,
  }) {
    final auth = Get.find<AuthController>();
    expect(session, same(auth.session.value));
    expect(revision, auth.revision);
    return post(path, body);
  }
}

Map<String, dynamic> _cartLine(String owner) => {
  'cartItemId': owner,
  'spuId': '101',
  'spuName': 'Service $owner',
  'amountWithTax': 105,
  'amountWithoutTax': 100,
  'taxAmount': 5,
};

Map<String, dynamic> _address(String owner) => {
  'id': owner,
  'building': 'Home $owner',
  'address': 'Street $owner',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MemoryStore store;
  late AuthController auth;
  late _Api api;
  late DateTime clock;

  setUp(() {
    Get.testMode = true;
    Get.locale = const Locale('en');
    store = MemoryStore();
    Get.put(LocaleController(store));
    auth = Get.put(AuthController(store));
    auth.session.value = const Session(token: 'alice-token', account: 'alice');
    api = _Api();
    Get.put<ApiClient>(api);
    Get.put(BookingStore(store));
    Get.put<OrderRepository>(OrderRepository(api));
    clock = DateTime.utc(2026, 11, 4);
  });
  tearDown(Get.reset);

  test(
    'cold private repositories perform zero requests until explicitly visited',
    () async {
      final cart = Get.put(CartRepository(api, eagerLoad: false));
      final book = Get.put(AddressBook(store, eagerSync: false));
      final orders = Get.put(OrdersController(eagerLoad: false));
      await Future<void>.delayed(Duration.zero);
      expect(api.reads, isEmpty);
      await cart.ensureFresh();
      await book.ensureFresh();
      await orders.ensureFresh();
      expect(api.calls('/client/cart/list'), 1);
      expect(api.calls('/client/address/list'), 1);
      expect(api.calls('/client/order/list'), 2);
    },
  );

  test(
    'cart navigation coalesces, skips warm reads and expires in 20 seconds',
    () async {
      final pending = Completer<dynamic>();
      api.reply = (_, _) => pending.future;
      final cart = Get.put(
        CartRepository(api, eagerLoad: false, now: () => clock),
      );
      final first = cart.ensureFresh();
      final second = cart.ensureFresh();
      expect(api.calls('/client/cart/list'), 1);
      pending.complete([_cartLine('alice')]);
      await Future.wait([first, second]);
      cart.selected.clear();
      await cart.ensureFresh();
      expect(api.calls('/client/cart/list'), 1);
      expect(cart.selected, isEmpty);
      api.reply = (_, _) async => [_cartLine('alice')];
      await cart.load();
      expect(api.calls('/client/cart/list'), 2);
      expect(cart.selected, isEmpty);
      clock = clock.add(const Duration(seconds: 21));
      await cart.ensureFresh();
      expect(api.calls('/client/cart/list'), 3);
    },
  );

  test(
    'cart mutations invalidate navigation cache and failures are retryable',
    () async {
      final cart = Get.put(
        CartRepository(api, eagerLoad: false, now: () => clock),
      );
      await cart.ensureFresh();
      await cart.add({'spuId': 101});
      await cart.ensureFresh();
      expect(api.calls('/client/cart/list'), 2);
      await cart.remove('alice');
      await cart.ensureFresh();
      expect(api.calls('/client/cart/list'), 3);
      api.reply = (_, _) async => throw ApiException('offline');
      await cart.load();
      expect(cart.items.single.id, 'alice');
      api.reply = (_, _) async => [_cartLine('alice')];
      await cart.ensureFresh();
      expect(api.calls('/client/cart/list'), 5);
      expect(cart.error.value, isNull);
    },
  );

  test(
    'cart navigation never restores an old account or language response',
    () async {
      final old = Completer<dynamic>();
      api.reply = (_, _) => old.future;
      final cart = Get.put(
        CartRepository(api, eagerLoad: false, now: () => clock),
      );
      final initial = cart.ensureFresh();
      await auth.adopt(const Session(token: 'bob-token', account: 'bob'));
      expect(api.calls('/client/cart/list'), 1);
      expect(cart.items, isEmpty);
      api.reply = (_, _) async => [_cartLine('bob')];
      await cart.ensureFresh();
      old.complete([_cartLine('alice')]);
      await initial;
      expect(cart.items.single.id, 'bob');
      final english = Completer<dynamic>();
      api.reply = (_, _) => english.future;
      final languageRead = cart.load();
      await Get.find<LocaleController>().setLocale(const Locale('zh'));
      api.reply = (_, _) async => [_cartLine('bob-zh')];
      await cart.ensureFresh();
      english.complete([_cartLine('bob-en')]);
      await languageRead;
      expect(cart.items.single.id, 'bob-zh');
      expect(api.reads.last.language, 'zh');
      await auth.logout();
      expect(cart.items, isEmpty);
      expect(cart.selected, isEmpty);
    },
  );

  test('orders navigation reuses warm pages while explicit reload stays authoritative', () async {
    final controller = Get.put(
      OrdersController(eagerLoad: false, now: () => clock),
    );
    await Future.wait([controller.ensureFresh(), controller.ensureFresh()]);
    expect(api.calls('/client/order/list'), 2);
    await controller.ensureFresh();
    expect(api.calls('/client/order/list'), 2);
    await controller.reload();
    expect(api.calls('/client/order/list'), 4);
    clock = clock.add(const Duration(seconds: 21));
    await controller.ensureFresh();
    expect(api.calls('/client/order/list'), 6);
    await auth.adopt(const Session(token: 'bob-token', account: 'bob'));
    expect(controller.remote, isEmpty);
    expect(api.calls('/client/order/list'), 6);
    await controller.ensureFresh();
    expect(api.calls('/client/order/list'), 8);
    expect(controller.remote.single.id, 'order-bob');
  });

  test('orders locale and filters invalidate warm navigation without duplicate timer reads', () async {
    final controller = Get.put(
      OrdersController(eagerLoad: false, now: () => clock),
    );
    await controller.ensureFresh();
    await Get.find<LocaleController>().setLocale(const Locale('ar'));
    await controller.ensureFresh();
    expect(api.calls('/client/order/list'), 4);
    expect(api.reads.last.language, 'ar');
    controller.query.value = 'Deep cleaning';
    await controller.ensureFresh();
    await Future<void>.delayed(const Duration(milliseconds: 350));
    expect(api.calls('/client/order/list'), 6);
    expect(api.reads.last.query?['keyWord'], 'Deep cleaning');
  });

  test('address navigation is short-lived but booking sync always reads the server', () async {
    final book = Get.put(
      AddressBook(store, eagerSync: false, now: () => clock),
    );
    await Future.wait([book.ensureFresh(), book.ensureFresh()]);
    expect(api.calls('/client/address/list'), 1);
    await book.ensureFresh();
    expect(api.calls('/client/address/list'), 1);
    await book.syncRemote();
    expect(api.calls('/client/address/list'), 2);
    clock = clock.add(const Duration(seconds: 21));
    await book.ensureFresh();
    expect(api.calls('/client/address/list'), 3);
    await book.remove('alice');
    await book.ensureFresh();
    expect(api.calls('/client/address/list'), 4);
    await auth.adopt(const Session(token: 'bob-token', account: 'bob'));
    expect(api.calls('/client/address/list'), 4);
    expect(book.saved, isEmpty);
    await book.ensureFresh();
    expect(book.saved.single.id, 'bob');
  });

  test('address mutation prevents old sync from clearing a newer in-flight refresh', () async {
    final book = Get.put(
      AddressBook(store, eagerSync: false, now: () => clock),
    );
    await book.ensureFresh();
    final old = Completer<dynamic>();
    api.reply = (_, _) => old.future;
    final oldRead = book.syncRemote();
    await book.remove('alice');
    final newer = Completer<dynamic>();
    api.reply = (_, _) => newer.future;
    final newRead = book.ensureFresh();
    old.complete([_address('alice')]);
    await oldRead;
    expect(book.loading.value, isTrue);
    final shared = book.ensureFresh();
    expect(identical(shared, newRead), isTrue);
    newer.complete([]);
    await newRead;
    expect(book.saved, isEmpty);
    expect(book.loading.value, isFalse);
  });

  test(
    'a first-page order refresh rejects an older pagination result',
    () async {
      final laterPage = Completer<dynamic>();
      var initialId = 'old-page-one';
      api.reply = (path, query) async {
        if (path != '/client/order/list') return [];
        if (query?['pageNum'] == 2) return laterPage.future;
        return {
          'records': [
            {'orderNo': initialId, 'orderStatus': 1},
          ],
          'total': 3,
        };
      };
      final controller = Get.put(OrdersController(eagerLoad: false));
      await controller.ensureFresh();
      final pagination = controller.loadMore();
      expect(controller.loadingMore.value, isTrue);
      initialId = 'refreshed-page-one';
      await controller.reload();
      laterPage.complete({
        'records': [
          {'orderNo': 'outdated-page-two', 'orderStatus': 1},
        ],
        'total': 3,
      });
      await pagination;
      expect(controller.remote.single.id, 'refreshed-page-one');
      expect(controller.activePage, 1);
      expect(controller.loadingMore.value, isFalse);
    },
  );

  testWidgets(
    'production shell does not prefetch private lists and programmatic tabs deduplicate',
    (tester) async {
      Get.reset();
      Get.testMode = true;
      final appStore = MemoryStore();
      registerDependencies(appStore);
      final recorder = _Api();
      Get.replace<ApiClient>(recorder);
      Get.replace<CartRepository>(CartRepository(recorder, eagerLoad: false));
      Get.replace<AddressBook>(AddressBook(appStore, eagerSync: false));
      Get.replace<OrderRepository>(OrderRepository(recorder));
      await Get.find<AuthController>().adopt(
        const Session(token: 'alice-token', account: 'alice'),
      );
      Get.delete<CatalogRepository>(force: true);
      final catalog = RemoteCatalogRepository(recorder);
      Get.put<CatalogRepository>(catalog, permanent: true);
      addTearDown(catalog.dispose);
      // Match main(): public navigation starts only after the first frame.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(catalog.loadNavigation());
      });
      await tester.pumpWidget(const HourxApp());
      await tester.pumpAndSettle();
      expect(recorder.reads.map((read) => read.path).toSet(), {
        '/client/product/level1Categories',
        '/client/package/catalog',
        '/client/festival-theme',
      });
      expect(recorder.reads, hasLength(3));
      expect(catalog.categories, hasLength(7));
      expect(recorder.calls('/client/product/onShelfSpus'), 0);
      expect(recorder.calls('/client/cart/list'), 0);
      expect(recorder.calls('/client/address/list'), 0);
      expect(recorder.calls('/client/order/list'), 0);
      expect(Get.isPrepared<OrdersController>(), isTrue);
      final shell = Get.find<ShellController>();
      shell.go(1);
      await tester.pumpAndSettle();
      expect(recorder.calls('/client/cart/list'), 1);
      shell.go(0);
      await tester.pumpAndSettle();
      shell.go(1);
      await tester.pumpAndSettle();
      expect(recorder.calls('/client/cart/list'), 1);
      shell.go(2);
      await tester.pumpAndSettle();
      expect(recorder.calls('/client/order/list'), 2);
      shell.go(0);
      await tester.pumpAndSettle();
      shell.go(2);
      await tester.pumpAndSettle();
      expect(recorder.calls('/client/order/list'), 2);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(shell.index.value, 0);
      expect(tester.takeException(), isNull);
    },
  );
}
