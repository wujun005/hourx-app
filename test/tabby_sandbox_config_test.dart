import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hourx_app/core/config/app_config.dart';
import 'package:hourx_app/core/network/api_client.dart';

class _RecordingAdapter implements HttpClientAdapter {
  final requests = <String>[];
  String response = '{"available":true}';

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options.path);
    return ResponseBody.fromString(
      response,
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('Tabby sandbox requires an isolated HTTPS API', () {
    for (final unsafe in [
      '',
      'http://qa.example.test/client-api',
      'https://www.hourxhome.com/client-api',
      'https://hourxhome.com./client-api/',
      'https://www.hourxhome.com/tabby-qa/../client-api',
      'https://www.hourxhome.com/ar/client-api',
      'https://tester:secret@qa.example.test/client-api',
      'https://qa.example.test/client-api?redirect=/client-api',
      'https://qa.example.test/client-api#test',
    ]) {
      expect(() => AppConfig.tabbySandboxApiBaseUrl(unsafe), throwsStateError);
    }
    for (final safe in [
      'https://qa.example.test/client-api',
      'https://www.hourxhome.com/tabby-qa/client-api',
    ]) {
      expect(AppConfig.tabbySandboxApiBaseUrl(safe), safe);
    }
  });

  test(
    'legacy refund errors still tell the customer to contact support',
    () async {
      const message = 'Contact support for a refund on this Tabby order.';
      final recorder = _RecordingAdapter()
        ..response = '{"success":false,"message":"$message"}';
      final dio = Dio(BaseOptions(baseUrl: 'https://qa.example.test'))
        ..httpClientAdapter = recorder;
      addTearDown(() => dio.close());
      final client = ApiClient(dio: dio);
      await expectLater(
        client.get('/client/order/refund-amount'),
        throwsA(
          isA<ApiException>().having(
            (error) => error.message,
            'message',
            AppConfig.tabbyEnabled
                ? message
                : 'Contact support for a refund on this order.',
          ),
        ),
      );
    },
  );

  test(
    'sandbox removes the Stripe key and blocks non-Tabby payment writes',
    () async {
      const paths = [
        '/client/payment/create',
        '/client/payment/setup-intent',
        '/client/cart/checkout',
        '/client/order/addon/payment',
      ];
      const tabbyPath = '/client/payment/tabby/session';
      final recorder = _RecordingAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'https://qa.example.test'))
        ..httpClientAdapter = recorder;
      addTearDown(() => dio.close());
      final client = ApiClient(dio: dio);
      if (AppConfig.tabbySandbox) {
        expect(AppConfig.stripePublishableKey, isEmpty);
        for (final path in paths) {
          await expectLater(
            client.post(path, const {}),
            throwsA(
              isA<ApiException>().having(
                (error) => error.code,
                'code',
                'TABBY_SANDBOX_ONLY',
              ),
            ),
          );
        }
        expect(recorder.requests, isEmpty);
      } else {
        for (final path in paths) {
          await client.post(path, const {});
        }
        expect(recorder.requests, paths);
      }
      if (AppConfig.tabbyEnabled) {
        expect(await client.post(tabbyPath, const {}), {'available': true});
        expect(recorder.requests.last, tabbyPath);
      } else {
        final blocked = throwsA(
          isA<ApiException>().having(
            (error) => error.code,
            'code',
            'PAYMENT_METHOD_DISABLED',
          ),
        );
        await expectLater(
          client.get('/client/payment/tabby/availability'),
          blocked,
        );
        await expectLater(client.post(tabbyPath, const {}), blocked);
        expect(
          recorder.requests.where((path) => path.contains('/tabby/')),
          isEmpty,
        );
        const status = '/client/payment/tabby/status';
        await client.post(status, const {});
        expect(recorder.requests.last, status);
      }
    },
  );
}
