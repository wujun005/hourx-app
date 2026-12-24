import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/orders/order_repository.dart';
import 'package:hourx_app/features/orders/order_review_dialog.dart';

void main() {
  setUp(() => Get.testMode = true);
  tearDown(Get.reset);

  testWidgets(
    'narrow review keeps five stars aligned and actions above the keyboard',
    (tester) async {
      await _pump(tester);
      final stars = [
        for (var i = 1; i <= 5; i++)
          tester.getCenter(find.byKey(ValueKey('review-rating-$i'))),
      ];
      expect(stars.first.dx + stars.last.dx, closeTo(320, 1));
      for (var i = 1; i < stars.length; i++) {
        expect(stars[i].dy, stars.first.dy);
        expect(
          stars[i].dx - stars[i - 1].dx,
          closeTo(stars[1].dx - stars[0].dx, .5),
        );
      }
      await tester.tap(find.byKey(const ValueKey('review-rating-4')));
      await tester.enterText(find.byType(TextField), 'Very helpful');
      tester.view.viewInsets = const FakeViewPadding(bottom: 310);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      final submit = find.widgetWithText(TextButton, 'orders.review'.tr);
      expect(submit.hitTestable(), findsOneWidget);
      expect(tester.getRect(submit).bottom, lessThanOrEqualTo(470));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'review requires a chosen rating and supports tag-only feedback',
    (tester) async {
      final api = await _pump(tester);
      TextButton submit() => tester.widget<TextButton>(
        find.widgetWithText(TextButton, 'orders.review'.tr),
      );
      expect(submit().onPressed, isNull);
      await tester.tap(find.byKey(const ValueKey('review-rating-4')));
      await tester.pump();
      expect(submit().onPressed, isNull);
      await tester.tap(
        find.widgetWithText(FilterChip, 'review.professional'.tr),
      );
      await tester.pump();
      expect(submit().onPressed, isNotNull);
      await tester.tap(find.widgetWithText(TextButton, 'orders.review'.tr));
      await tester.pumpAndSettle();
      expect(api.writes.single, {
        'orderNo': 'N-42',
        'rating': 4,
        'content': 'review.professional'.tr,
      });
      expect(find.byType(OrderReviewDialog), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'failed review keeps its draft and pending submit cannot repeat',
    (tester) async {
      final api = await _pump(tester);
      final pending = Completer<dynamic>();
      api.response = () => pending.future;
      await tester.tap(find.byKey(const ValueKey('review-rating-3')));
      await tester.enterText(find.byType(TextField), 'Careful service');
      await tester.pump();
      await tester.tap(find.widgetWithText(TextButton, 'orders.review'.tr));
      await tester.pump();
      expect(api.writes, hasLength(1));
      expect(
        tester.widget<TextButton>(find.byType(TextButton).last).onPressed,
        isNull,
      );
      pending.completeError(ApiException('Please retry later'));
      await tester.pumpAndSettle();
      expect(find.text('Careful service'), findsOneWidget);
      expect(find.text('Please retry later'), findsOneWidget);
      expect(find.byType(OrderReviewDialog), findsOneWidget);
      api.response = () async => <String, dynamic>{};
      await tester.tap(find.widgetWithText(TextButton, 'orders.review'.tr));
      await tester.pumpAndSettle();
      expect(api.writes, hasLength(2));
      expect(api.writes.last['content'], 'Careful service');
      expect(find.byType(OrderReviewDialog), findsNothing);
    },
  );

  testWidgets('logout dismisses a review and rejects a late response', (
    tester,
  ) async {
    final api = await _pump(tester);
    final pending = Completer<dynamic>();
    api.response = () => pending.future;
    await tester.tap(find.byKey(const ValueKey('review-rating-5')));
    await tester.enterText(find.byType(TextField), 'Private draft');
    await tester.pump();
    await tester.tap(find.widgetWithText(TextButton, 'orders.review'.tr));
    await tester.pump();
    await Get.find<AuthController>().logout();
    await tester.pumpAndSettle();
    expect(find.byType(OrderReviewDialog), findsNothing);
    pending.completeError(ApiException('Old account failure'));
    await tester.pumpAndSettle();
    expect(find.text('Old account failure'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

Future<_ReviewApi> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(320, 780);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final auth = Get.put(AuthController(MemoryStore()));
  await auth.adopt(const Session(token: 'fake', account: 'test@example.com'));
  final api = _ReviewApi();
  Get.put(OrderRepository(api));
  await tester.pumpWidget(
    GetMaterialApp(
      translations: AppTranslations(),
      locale: const Locale('en'),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<bool>(
              context: context,
              barrierDismissible: false,
              builder: (_) => const OrderReviewDialog(orderNo: 'N-42'),
            ),
            child: const Text('Open review'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open review'));
  await tester.pumpAndSettle();
  return api;
}

class _ReviewApi extends ApiClient {
  final writes = <Map<String, dynamic>>[];
  Future<dynamic> Function() response = () async => <String, dynamic>{};

  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) {
    expect(path, '/client/order/review');
    writes.add(Map.of(body));
    return response();
  }
}
