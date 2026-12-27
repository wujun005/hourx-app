import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/commerce/payment_issue.dart';
import 'package:hourx_app/features/orders/order_repository.dart';

class _Server extends ApiClient {
  final requests = <Map<String, dynamic>>[];
  final diagnostics = <Map<String, dynamic>>[];
  dynamic reply;
  bool offline = false;
  @override
  Future<dynamic> postForSession(
    String path,
    Map<String, dynamic> body, {
    required Session session,
    required int revision,
  }) async {
    expect(session, same(Get.find<AuthController>().session.value));
    if (path == '/client/payment/issue') {
      diagnostics.add(body);
      return null;
    }
    requests.add(body);
    if (offline) throw ApiException('offline', statusCode: 502);
    return reply;
  }
}

class _OfflineAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      jsonEncode({
        'message': 'DioException: RequestOptions.validateStatus 502',
        'code': 502,
      }),
      502,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Server api;
  late OrderRepository repo;
  late AuthController auth;
  setUp(() {
    Get.testMode = true;
    final store = Get.put<KeyValueStore>(MemoryStore());
    auth = Get.put(AuthController(store));
    auth.session.value = const Session(
      token: 'local',
      account: 'alice',
      userId: '7',
    );
    api = _Server();
    Get.put<ApiClient>(api);
    repo = OrderRepository(api);
  });
  tearDown(Get.reset);

  for (final package in [false, true]) {
    test(
      'lost ${package ? "package" : "ordinary"} placement response reuses only that checkout key',
      () async {
        Future<String> submit() => package
            ? repo.placePackage('42')
            : repo.place({
                'spuId': 42,
                'specValueIds': [1],
              });
        api.offline = true;
        await expectLater(submit(), throwsA(isA<ApiException>()));
        repo = OrderRepository(api);
        api.offline = false;
        api.reply = {'orderId': 91};
        expect(await submit(), '91');
        expect(await submit(), '91');
        final ids = api.requests.map((r) => r['checkoutRequestId']).toList();
        expect(ids[0], matches(RegExp('^[a-f0-9-]{36}\$')));
        expect(ids[0], ids[1]);
        expect(ids[1], isNot(ids[2]));
        expect(api.diagnostics, [
          {'stage': 'place', 'paymentChannel': 'stripe'},
        ]);
      },
    );
  }

  test('an unresolved add-on survives restart and account change without storing a client secret', () async {
    api.reply = {
      'orderId': 42,
      'addonPaymentId': 18,
      'clientSecret': 'pi_fixture_secret_local',
      'amount': '2.00',
      'currency': 'aed',
    };
    final original = await repo.startAddonPay('42', {'10': 1, '8': 2});
    expect(original.addonPaymentId, '18');
    final alice = auth.session.value;
    auth.session.value = const Session(
      token: 'other',
      account: 'bob',
      userId: '8',
    );
    final other = await repo.startAddonPay('42', {'10': 1, '8': 2});
    expect(original.request!.id, isNot(other.request!.id));
    auth.session.value = alice;
    repo = OrderRepository(api);
    api.reply = {
      'orderId': 42,
      'addonPaymentId': 18,
      'paid': true,
      'amount': '2.00',
      'currency': 'AED',
    };
    final replay = await repo.startAddonPay('42', {'8': 2, '10': 1});
    expect(replay.request!.id, original.request!.id);
    expect(replay.clientSecret, isEmpty);
    expect(replay.paid, isTrue);
    await replay.request!.complete();
    final next = await repo.startAddonPay('42', {'8': 2, '10': 1});
    expect(next.request!.id, isNot(original.request!.id));
  });

  test('stripe responses reject wrong orders, currency, intent or non-chargeable amounts', () async {
    for (final mismatch in [
      {'orderId': 43},
      {'currency': 'USD'},
      {'paymentIntentId': 'pi_unrelated'},
      {'amount': '1.99'},
      {'amount': '2.001'},
      {'amount': 'NaN'},
      {'amount': 'Infinity'},
    ]) {
      api.reply = {
        'orderId': 42,
        'clientSecret': 'pi_test_secret_mock',
        'currency': 'AED',
        'amount': '2.00',
        ...mismatch,
      };
      await expectLater(repo.startPay('42'), throwsA(isA<ApiException>()));
    }
    api.reply = {
      'orderId': 42,
      'clientSecret': 'pi_test_secret_mock',
      'amount': '2.00',
      'currency': 'AED',
    };
    expect((await repo.startPay('42')).amount, 2);
    api.reply = {
      'orderId': 42,
      'addonPaymentId': 17,
      'clientSecret': 'pi_test_secret_mock',
      'amount': '1.99',
      'currency': 'AED',
    };
    await expectLater(
      repo.startAddonPay('42', {'1': 1}),
      throwsA(isA<ApiException>()),
    );
    expect(aedFils(94.5), 9450);
    expect(aedFils(89.81), 8981);
  });

  test(
    'payment issue telemetry contains only a fixed stage and channel',
    () async {
      PaymentIssue.verify.report();
      PaymentIssue.reconcile.report(hosted: true);
      expect(api.diagnostics, [
        {'stage': 'verify', 'paymentChannel': 'stripe'},
        {'stage': 'reconcile', 'paymentChannel': 'other'},
      ]);
    },
  );

  test(
    '502 hides technical details and keeps the booking outcome unknown',
    () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://offline.invalid'))
        ..httpClientAdapter = _OfflineAdapter();
      final client = ApiClient(dio: dio);
      for (final entry in {
        '/client/order/place': 'pay.bookingUncertain',
        '/client/order/addon/payment': 'pay.verifyFailed',
        '/client/payment/create': 'pay.verifyFailed',
        '/client/cart/checkout': 'pay.verifyFailed',
        '/client/order/detail': 'common.connectionError',
      }.entries) {
        await expectLater(
          client.post(entry.key, {}),
          throwsA(
            isA<ApiException>()
                .having((e) => e.statusCode, 'status', 502)
                .having((e) => e.message, 'message', entry.value.tr),
          ),
        );
      }
    },
  );
}
