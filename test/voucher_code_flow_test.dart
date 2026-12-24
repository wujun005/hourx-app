import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/commerce/voucher_code.dart';

const _quote = VoucherQuote(
  code: 'SAVE10',
  discount: 10,
  subtotal: 90,
  tax: 4.5,
  total: 94.5,
);

void main() {
  tearDown(Get.reset);

  group('voucher verification error', () {
    setUp(() async {
      final auth = Get.put(AuthController(MemoryStore()));
      await auth.adopt(const Session(token: 'fixture-token', account: 'guest'));
    });

    test('prefers the requested Chinese variant over English', () async {
      Get.locale = const Locale('zh');
      final api = _RejectedVoucherApi({
        'messageI18n': {'zh': ' ', 'zh-CN': ' 优惠券已过期 ', 'en': 'Expired'},
        'message': 'Cannot use voucher',
      });
      await expectLater(
        verifyVoucher(api, 'SAVE10', {'spuId': 1}),
        throwsA(
          isA<ApiException>().having(
            (error) => error.message,
            'message',
            '优惠券已过期',
          ),
        ),
      );
    });

    test('falls back to English if the selected language is missing', () async {
      Get.locale = const Locale('ar');
      final api = _RejectedVoucherApi({
        'messageI18n': {'zh': '优惠券已过期', 'en': 'Expired'},
        'message': 'Cannot use voucher',
      });
      await expectLater(
        verifyVoucher(api, 'SAVE10', {'spuId': 1}),
        throwsA(
          isA<ApiException>().having(
            (error) => error.message,
            'message',
            'Expired',
          ),
        ),
      );
    });

    test(
      'keeps the server message when no translated text is available',
      () async {
        Get.locale = const Locale('en');
        final api = _RejectedVoucherApi({
          'messageI18n': {'en': ' '},
          'message': '  This service is excluded  ',
        });
        await expectLater(
          verifyVoucher(api, 'SAVE10', {'spuId': 1}),
          throwsA(
            isA<ApiException>().having(
              (error) => error.message,
              'message',
              'This service is excluded',
            ),
          ),
        );
      },
    );

    test(
      'English shows local voucher error when server sends only Chinese',
      () async {
        Get.locale = const Locale('en');
        final api = _RejectedVoucherApi({
          'messageI18n': {'en': '错误文案', 'zh': '优惠券已过期'},
          'message': '优惠券已过期',
        });
        await expectLater(
          verifyVoucher(api, 'SAVE10', {'spuId': 1}),
          throwsA(
            isA<ApiException>().having(
              (error) => error.message,
              'message',
              'voucher.unavailable'.tr,
            ),
          ),
        );
      },
    );
  });

  testWidgets('a rejected voucher can be retried, applied, and removed', (
    tester,
  ) async {
    final selection = ValueNotifier(1);
    final attempts = <String>[];
    final changes = <VoucherQuote?>[];
    addTearDown(selection.dispose);

    await _showVoucher(tester, selection, changes, (code) async {
      attempts.add(code);
      if (code == 'EXPIRED') throw ApiException('This voucher has expired.');
      return _quote;
    });

    await tester.tap(find.text('voucher.add'.tr));
    await tester.pumpAndSettle();
    final apply = find.widgetWithText(FilledButton, 'voucher.apply'.tr);
    expect(tester.widget<FilledButton>(apply).onPressed, isNull);

    final field = find.byType(TextField);
    await tester.enterText(field, '  EXPIRED ');
    await tester.pump();
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(find.text('This voucher has expired.'), findsOneWidget);
    expect(changes, isEmpty);

    await tester.enterText(field, '  save10 ');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(attempts, ['EXPIRED', 'save10']);
    expect(changes, [_quote]);
    expect(find.text('SAVE10'), findsOneWidget);
    expect(find.text('voucher.applied'.tr), findsOneWidget);

    await tester.tap(find.byTooltip('voucher.remove'.tr));
    await tester.pumpAndSettle();
    expect(changes, [_quote, null]);
    expect(find.text('voucher.add'.tr), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a voucher response cannot apply to a changed selection', (
    tester,
  ) async {
    final selection = ValueNotifier(1);
    final verification = Completer<VoucherQuote>();
    final changes = <VoucherQuote?>[];
    addTearDown(selection.dispose);

    await _showVoucher(tester, selection, changes, (_) => verification.future);
    await tester.tap(find.text('voucher.add'.tr));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'SAVE10');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'voucher.apply'.tr));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    selection.value = 2;
    await tester.pump();
    verification.complete(_quote);
    await tester.pumpAndSettle();
    expect(changes, isEmpty);
    expect(find.text('voucher.add'.tr), findsOneWidget);
    expect(find.text('SAVE10'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

class _RejectedVoucherApi extends ApiClient {
  _RejectedVoucherApi(this.response);

  final Map<String, Object> response;

  @override
  Future<dynamic> postForSession(
    String path,
    Map<String, dynamic> body, {
    required Session session,
    required int revision,
  }) async {
    expect(path, '/client/coupon/verify');
    expect(body, {'spuId': 1, 'couponCode': 'SAVE10'});
    return {'usable': false, ...response};
  }
}

Future<void> _showVoucher(
  WidgetTester tester,
  ValueNotifier<int> selection,
  List<VoucherQuote?> changes,
  Future<VoucherQuote> Function(String) verify,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 640);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  VoucherQuote? quote;
  await tester.pumpWidget(
    GetMaterialApp(
      translations: AppTranslations(),
      locale: const Locale('en'),
      theme: AppTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(1.4)),
        child: child!,
      ),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: ValueListenableBuilder(
            valueListenable: selection,
            builder: (context, value, _) => StatefulBuilder(
              builder: (context, setState) => VoucherCode(
                selectionKey: value,
                quote: quote,
                verify: verify,
                onChanged: (next) {
                  changes.add(next);
                  setState(() => quote = next);
                },
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
