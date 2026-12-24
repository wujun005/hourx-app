import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/core/config/app_config.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/commerce/tabby_checkout.dart';
import 'package:hourx_app/features/commerce/tabby_checkout_page.dart';

const _browserUrl = 'https://checkout.tabby.ai/checkout/test-payment';
const _owner = Session(
  token: 'owner-session',
  account: 'one@test.net',
  userId: '1',
);
const _other = Session(
  token: 'other-session',
  account: 'two@test.net',
  userId: '2',
);

class _PaymentApi extends ApiClient {
  final calls = <String>[];
  Map<String, Object?> started = {
    'status': 'pending',
    'checkoutUrl': _browserUrl,
    'amount': '105.00',
    'currency': 'AED',
  };
  Map<String, Object?> status = {'status': 'pending'};
  Completer<dynamic>? delayedStatus;

  @override
  Future<dynamic> getForSession(
    String path, {
    Map<String, dynamic>? query,
    required Session session,
    required int revision,
  }) async {
    calls.add(path);
    return {'available': true, 'active': true};
  }

  @override
  Future<dynamic> postForSession(
    String path,
    Map<String, dynamic> body, {
    required Session session,
    required int revision,
  }) async {
    expect(identical(session, _owner), isTrue);
    expect(body['orderId'], '123');
    calls.add(path);
    if (path.endsWith('/session')) {
      expect(body['surface'], 'app');
      return started;
    }
    expect(path, '/client/payment/tabby/status');
    expect(body, {'orderId': '123'});
    return delayedStatus?.future ?? status;
  }
}

void main() {
  late MemoryStore store;
  late AuthController auth;
  late _PaymentApi api;
  late List<Uri> launches;
  TabbyChoice? result;

  setUp(() {
    Get.testMode = true;
    store = MemoryStore();
    auth = Get.put(AuthController(store));
    auth.session.value = _owner;
    api = _PaymentApi();
    launches = [];
    result = null;
  });

  tearDown(() => Get.reset());

  Future<void> open(
    WidgetTester tester, {
    bool restore = false,
    num? reviewed = 105,
  }) async {
    final checkout = TabbyCheckout(api, auth, store, '123');
    if (restore) await checkout.remember();
    await tester.pumpWidget(
      GetMaterialApp(
        translations: AppTranslations(),
        locale: const Locale('en'),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await Navigator.of(context).push<TabbyChoice>(
                  MaterialPageRoute(
                    builder: (_) => TabbyCheckoutPage(
                      checkout: checkout,
                      offerTabby: true,
                      hasActivePayment: restore,
                      recovered: restore,
                      reviewedAmount: reviewed,
                      openBrowser: (url) async {
                        expect(TabbyCheckout.pendingOrder(store, auth), '123');
                        launches.add(url);
                        return true;
                      },
                    ),
                  ),
                );
              },
              child: const Text('Open checkout'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open checkout'));
    if (api.delayedStatus != null) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    } else {
      await tester.pumpAndSettle();
    }
  }

  test(
    'only approved HTTPS checkout hosts and AED payment data are accepted',
    () {
      expect(tabbyHostedCheckoutUri(_browserUrl)?.host, 'checkout.tabby.ai');
      for (final url in [
        'http://checkout.tabby.ai/checkout',
        'https://checkout.tabby.ai.evil.net/checkout',
        'https://checkout.tabby.ai@evil.net/checkout',
        'https://evil.net@checkout.tabby.ai/checkout',
        'https://checkout.tabby.ai:8443/checkout',
      ]) {
        expect(tabbyHostedCheckoutUri(url), isNull, reason: url);
      }
      expect(
        () => TabbyPayment.fromResponse({'status': 'paid', 'currency': 'USD'}),
        throwsFormatException,
      );
      expect(
        TabbyPayment.fromResponse({
          'status': 'paid',
          'checkoutUrl': _browserUrl,
        }).checkoutUrl,
        isNull,
      );
    },
  );

  if (!AppConfig.tabbyEnabled) {
    test('a cached payment cannot re-enable checkout or preflight', () async {
      Get.put<ApiClient>(api);
      Get.put<KeyValueStore>(store);
      final checkout = TabbyCheckout(api, auth, store, '123');
      await checkout.remember();
      expect(TabbyCheckout.pendingOrder(store, auth), '123');
      expect(TabbyCheckout.forOrder('123'), isNull);
      final availability = await checkout.availability();
      expect(availability.available, isFalse);
      expect(availability.active, isFalse);
      expect((await checkout.start()).status, TabbyStatus.notStarted);
      expect(api.calls, isEmpty);
      api.status = {'status': 'paid'};
      expect((await checkout.verify()).status, TabbyStatus.paid);
      expect(api.calls, ['/client/payment/tabby/status']);
    });

    for (final restore in [false, true]) {
      testWidgets(
        'no checkout or browser from a stale route (restore=$restore)',
        (tester) async {
          await open(tester, restore: restore);
          expect(find.textContaining('Tabby'), findsNothing);
          expect(find.text('Check status'), findsNothing);
          expect(api.calls, isEmpty);
          expect(launches, isEmpty);
        },
      );
    }
    return;
  }

  testWidgets('return verifies pending until the backend marks it paid', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Pay later with Tabby'));
    await tester.pumpAndSettle();
    expect(launches, [Uri.parse(_browserUrl)]);
    expect(result, isNull);
    expect(find.text('Card or mobile wallet'), findsNothing);

    final binding = tester.binding;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(api.calls, [
      '/client/payment/tabby/session',
      '/client/payment/tabby/status',
    ]);
    expect(result, isNull);
    expect(
      find.textContaining('Confirming your Tabby payment'),
      findsOneWidget,
    );

    api.status = {'status': 'paid', 'amount': '105.00', 'currency': 'AED'};
    await tester.tap(find.text('Check status'));
    await tester.pumpAndSettle();
    expect(result, (paid: true, amount: 105));
    expect(TabbyCheckout.pendingOrder(store, auth), isNull);
  });

  testWidgets('a changed total is reviewed before opening the hosted page', (
    tester,
  ) async {
    api.started['amount'] = '120.00';
    await open(tester);
    await tester.tap(find.text('Pay later with Tabby'));
    await tester.pumpAndSettle();
    expect(launches, isEmpty);
    expect(find.text('AED 120'), findsOneWidget);
    expect(find.text('summary.priceUpdated'.tr), findsOneWidget);

    api.status = api.started;
    await tester.tap(find.text('Continue with Tabby'));
    await tester.pumpAndSettle();
    expect(launches, [Uri.parse(_browserUrl)]);
    expect(api.calls, [
      '/client/payment/tabby/session',
      '/client/payment/tabby/status',
    ]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an account switch ignores a late receipt for the old owner', (
    tester,
  ) async {
    api.delayedStatus = Completer<dynamic>();
    await open(tester, restore: true);
    expect(TabbyCheckout.pendingOrder(store, auth), '123');
    expect(api.calls, ['/client/payment/tabby/status']);

    await tester.runAsync(() => auth.adopt(_other));
    api.delayedStatus!.complete({'status': 'paid', 'amount': '105.00'});
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(launches, isEmpty);
    expect(find.text('AED 105'), findsNothing);
    expect(find.text('auth.sessionChanged'.tr), findsOneWidget);
    expect(TabbyCheckout.pendingOrder(store, auth), isNull);

    await tester.runAsync(() => auth.adopt(_owner));
    expect(TabbyCheckout.pendingOrder(store, auth), '123');
  });
}
