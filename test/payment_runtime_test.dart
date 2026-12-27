import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/core/config/app_config.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/commerce/native_payment.dart';
import 'package:hourx_app/features/commerce/payment_page.dart';
import 'package:hourx_app/features/orders/order_repository.dart';

void main() {
  tearDown(Get.reset);

  Future<(_Payment, AuthController, Future<dynamic>)> open(
    WidgetTester tester, {
    bool setup = false,
    String? approvalUrl,
    List<String> orderIds = const [],
    Completer<PaymentPhase>? pendingSheet,
    String? addonPaymentId,
    bool recovered = false,
    String currency = 'aed',
    int amountMinor = 10500,
    bool failAfterAuthorization = false,
  }) async {
    Get.testMode = true;
    if (!Get.isRegistered<OrderRepository>()) {
      Get.put<OrderRepository>(_HostedOrders()..paymentStatus = 1);
    }
    final auth = Get.put(AuthController(MemoryStore()));
    auth.session.value = const Session(token: 'fixture', account: 'fixture');
    final intent = setup ? 'seti_fixture' : 'pi_fixture';
    final payment = _Payment(intent)
      ..presenting = pendingSheet
      ..currency = currency
      ..amountMinor = amountMinor
      ..failAfterAuthorization = failAfterAuthorization;
    Get.put<NativePayment>(payment);
    await tester.pumpWidget(
      GetMaterialApp(
        locale: const Locale('en'),
        translations: AppTranslations(),
        home: const Scaffold(body: Text('Fixture home')),
        getPages: [GetPage(name: '/pay', page: PaymentPage.new)],
      ),
    );
    await tester.pumpAndSettle();
    final result = Get.toNamed(
      '/pay',
      arguments: PaymentLaunch(
        addonPaymentId: addonPaymentId,
        paid: recovered,
        clientSecret: approvalUrl == null && !recovered
            ? '${intent}_secret_fixture'
            : '',
        approvalUrl: approvalUrl,
        amount: approvalUrl == null && !setup ? 105 : null,
        orderId: orderIds.isEmpty ? '42' : null,
        orderIds: orderIds,
        setup: setup,
      ),
    )!;
    if (pendingSheet == null) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }
    return (payment, auth, result);
  }

  testWidgets(
    'saving a card asks for consent and verifies the exact SetupIntent',
    (tester) async {
      final (payment, _, result) = await open(tester, setup: true);
      final button = find.widgetWithText(FilledButton, 'Save card');
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text('Fixture home'), findsOneWidget);
      expect(await result, isTrue);
      expect(payment.savedMethod, 'pm_fixture');
    },
  );

  testWidgets('generic payment redirects cannot bypass a disabled provider', (
    tester,
  ) async {
    final (payment, _, _) = await open(
      tester,
      approvalUrl: 'https://CHECKOUT.tabby.ai./checkout/example',
    );
    expect(
      find.widgetWithText(FilledButton, 'Pay'),
      AppConfig.tabbyEnabled ? findsOneWidget : findsNothing,
    );
    expect(payment.attempts, 0);
  });

  testWidgets('unrelated hosted payments are still available', (tester) async {
    await open(tester, approvalUrl: 'https://example.test/pay');
    expect(find.widgetWithText(FilledButton, 'Pay'), findsOneWidget);
  });

  for (final cart in [false, true]) {
    testWidgets(
      'hosted ${cart ? "cart" : "order"} waits for every payment before success',
      (tester) async {
        const channel = MethodChannel('plugins.flutter.io/url_launcher');
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async => true);
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final orders = _HostedOrders();
        Get.put<OrderRepository>(orders);
        final (_, _, result) = await open(
          tester,
          approvalUrl: 'https://example.test/pay',
          orderIds: cart ? const ['41', '42'] : const [],
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Pay'));
        await tester.pumpAndSettle();
        expect(orders.reads, cart ? ['41', '42'] : ['42']);
        expect(find.text('pay.pending'.tr), findsOneWidget);
        expect(find.widgetWithText(FilledButton, 'Pay'), findsNothing);
        orders.paymentStatus = 'unknown';
        await tester.tap(find.text('Check status'));
        await tester.pumpAndSettle();
        expect(find.text('pay.pending'.tr), findsOneWidget);
        orders.paymentStatus = 1;
        await tester.tap(find.text('Check status'));
        await tester.pumpAndSettle();
        expect(find.text('Fixture home'), findsOneWidget);
        expect(await result, isTrue);
      },
    );
  }

  testWidgets('ongoing or unverified payment never offers a duplicate charge', (
    tester,
  ) async {
    final wait = Completer<PaymentPhase>();
    final (payment, _, result) = await open(tester, pendingSheet: wait);
    final button = find.widgetWithText(FilledButton, 'Pay');
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    expect(payment.attempts, 1);
    wait.complete(PaymentPhase.pending);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    expect(find.byType(PaymentPage), findsOneWidget);
    payment.phase = PaymentPhase.succeeded;
    await tester.tap(find.text('Check status'));
    await tester.pumpAndSettle();
    expect(await result, isTrue);
    expect(payment.attempts, 1);
  });

  testWidgets(
    'native intent amount and currency must match before presenting',
    (tester) async {
      final (payment, _, _) = await open(tester, currency: 'usd');
      expect(payment.attempts, 0);
      expect(find.text('pay.verifyFailed'.tr), findsOneWidget);
      payment.currency = 'aed';
      payment.amountMinor = 10499;
      await tester.tap(find.text('Check status'));
      await tester.pumpAndSettle();
      expect(payment.attempts, 0);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Pay'))
            .onPressed,
        isNull,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'lost sheet response checks captured intent then waits for the ledger, without resubmitting',
    (tester) async {
      final orders = _HostedOrders();
      Get.put<OrderRepository>(orders);
      final (payment, _, result) = await open(
        tester,
        failAfterAuthorization: true,
      );
      expect(orders.reads, ['42']);
      expect(find.text('pay.bookingSyncing'.tr), findsOneWidget);
      orders.paymentStatus = 1;
      orders.amount = 100;
      await tester.tap(find.text('Check status'));
      await tester.pumpAndSettle();
      expect(find.text('pay.bookingSyncing'.tr), findsOneWidget);
      orders.amount = 105;
      await tester.tap(find.text('Check status'));
      await tester.pumpAndSettle();
      expect(await result, isTrue);
      expect(payment.attempts, 1);
    },
  );

  for (final recovered in [true, false]) {
    testWidgets(
      'an extra waits for its own receipt and exact line amounts (recovered=$recovered)',
      (tester) async {
        final orders = _HostedOrders()..paymentStatus = 1;
        Get.put<OrderRepository>(orders);
        final (payment, _, result) = await open(
          tester,
          addonPaymentId: '18',
          recovered: recovered,
        );
        expect(find.text('pay.bookingSyncing'.tr), findsOneWidget);
        orders.lines = [
          {'source': 'INITIAL', 'addonPaymentId': 18, 'amountWithTax': 105},
          {'source': 'ADDON', 'addonPaymentId': 19, 'amountWithTax': 105},
          {'source': 'ADDON', 'addonPaymentId': 18, 'amountWithTax': '100.00'},
        ];
        await tester.tap(find.text('Check status'));
        await tester.pumpAndSettle();
        expect(find.text('pay.bookingSyncing'.tr), findsOneWidget);
        orders.lines.add({
          'source': 'ADDON',
          'addonPaymentId': 18,
          'amountWithTax': '5.00',
        });
        await tester.tap(find.text('Check status'));
        await tester.pumpAndSettle();
        expect(await result, isTrue);
        expect(payment.attempts, recovered ? 0 : 1);
      },
    );
  }

  testWidgets('a previous account cannot finish a payment after switching', (
    tester,
  ) async {
    final wait = Completer<PaymentPhase>();
    final (_, auth, _) = await open(tester, pendingSheet: wait);
    auth.session.value = const Session(
      token: 'different',
      account: 'different',
    );
    wait.complete(PaymentPhase.succeeded);
    await tester.pumpAndSettle();
    expect(find.byType(PaymentPage), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Pay'))
          .onPressed,
      isNull,
    );
  });
}

class _HostedOrders extends Fake implements OrderRepository {
  final reads = <String>[];
  Object paymentStatus = 0;
  num amount = 105;
  List<Map<String, dynamic>> lines = [];

  @override
  Future<Map<String, dynamic>> detailById(String orderId) async {
    reads.add(orderId);
    return {
      'orderId': orderId,
      'orderAmount': amount,
      'attachSelections': lines,
      'orderStatus': 1,
      // Older responses for the other cart item omit paymentStatus.
      if (orderId == '42') 'paymentStatus': paymentStatus,
    };
  }
}

class _Payment implements NativePayment {
  _Payment(this.intent);
  final String intent;
  PaymentPhase phase = PaymentPhase.ready;
  Completer<PaymentPhase>? presenting;
  String? savedMethod;
  String currency = 'aed';
  int amountMinor = 10500;
  bool failAfterAuthorization = false;
  var attempts = 0;

  @override
  Future<PaymentStatus> status(PaymentLaunch launch) async => PaymentStatus(
    intent,
    phase,
    paymentMethodId: 'pm_fixture',
    amountMinor: amountMinor,
    currency: currency,
  );

  @override
  Future<bool> present(
    PaymentLaunch launch,
    Session session,
    int revision,
  ) async {
    attempts++;
    phase = presenting == null
        ? PaymentPhase.succeeded
        : await presenting!.future;
    if (failAfterAuthorization) throw StateError('authorization response lost');
    return true;
  }

  @override
  Future<bool> authenticate(
    PaymentLaunch launch,
    Session session,
    int revision,
  ) async => true;

  @override
  Future<void> allowCardReuse(
    String paymentMethodId,
    Session session,
    int revision,
  ) async {
    savedMethod = paymentMethodId;
  }
}
