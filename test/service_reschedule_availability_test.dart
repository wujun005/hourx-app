import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/orders/order_repository.dart';
import 'package:hourx_app/features/orders/orders_page.dart';

class _ServiceApi extends ApiClient {
  _ServiceApi(this.slots);
  final Object Function(String date) slots;
  final dates = <String>[];
  final writes = <Map<String, dynamic>>[];

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    expect(path, '/client/product/availableSelectTime');
    expect(query!['spuId'], 7);
    expect(query, isNot(contains('fulfillmentNo')));
    final day = query['serviceTime'] as String;
    dates.add(day);
    return slots(day);
  }

  @override
  Future<dynamic> postForSession(
    String path,
    Map<String, dynamic> body, {
    required Session session,
    required int revision,
  }) async {
    expect(path, '/client/order/reschedule');
    writes.add(body);
    return true;
  }
}

Future<void> _open(
  WidgetTester tester,
  _ServiceApi api, {
  DateTime Function()? now,
}) async {
  Get.put(AuthController(MemoryStore())).session.value = const Session(
    token: 'offline',
    account: 'test@example.test',
    userId: '1',
  );
  Get.put<ApiClient>(api);
  Get.put(OrderRepository(api));
  await tester.pumpWidget(
    GetMaterialApp(
      translations: AppTranslations(),
      locale: const Locale('en'),
      home: const Scaffold(body: Text('detail')),
    ),
  );
  unawaited(
    rescheduleOrder(
      tester.element(find.text('detail')),
      const RemoteOrder(
        id: 'ORDER-1',
        spuId: '7',
        title: 'Test',
        status: '',
        statusCode: 1,
        amount: '',
        when: '09:00',
        scheduledDay: '2026-12-18',
        scheduledRange: 9,
      ),
      now: now ?? () => DateTime.utc(2026, 12, 17, 18, 27), // Dubai 22:27
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => Get.testMode = true);
  tearDown(Get.reset);
  final confirm = find.widgetWithText(HourxButton, 'Confirm reschedule');
  const early = {'time': '09:00', 'timeRange': 9, 'avaiable': 1};
  const late = {'time': '16:00', 'timeRange': 3, 'available': true};

  testWidgets('skip cutoff and original-only days, suggest but never submit', (
    tester,
  ) async {
    final api = _ServiceApi(
      (day) => switch (day) {
        '2026-12-17' => [
          {'time': '23:30', 'timeRange': 30, 'available': true},
        ],
        '2026-12-18' => [
          early,
          {'time': '09:00-10:00', 'timeRange': 8, 'available': true},
          {'time': '11:30', 'timeRange': 12, 'available': false, 'avaiable': 1},
        ],
        _ => {
          'rows': [late, early, early],
        },
      },
    );
    await _open(tester, api);
    expect(api.dates, ['2026-12-17', '2026-12-18', '2026-12-19']);
    final selectedDay = find.byKey(const ValueKey('reschedule-day-2026-12-19'));
    expect(tester.widget<ChoiceChip>(selectedDay).selected, isTrue);
    final first = find.widgetWithText(ChoiceChip, '09:00');
    expect(tester.widget<ChoiceChip>(first).selected, isTrue);
    expect(api.writes, isEmpty);
    final alternative = find.widgetWithText(ChoiceChip, '16:00');
    await tester.ensureVisible(alternative);
    await tester.pumpAndSettle();
    await tester.tap(alternative);
    await tester.pumpAndSettle();
    expect(api.writes, isEmpty);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(api.writes.single, {
      'orderNo': 'ORDER-1',
      'serviceTime': '2026-12-19',
      'timeRange': 3,
    });
  });

  testWidgets('a bookable day waits for a choice and rechecks the cutoff', (
    tester,
  ) async {
    var now = DateTime.utc(2026, 12, 17, 3); // Dubai 07:00
    final api = _ServiceApi((_) => [early, late]);
    await _open(tester, api, now: () => now);
    expect(api.dates, ['2026-12-17']);
    expect(tester.widget<HourxButton>(confirm).onPressed, isNull);
    final slot = find.widgetWithText(ChoiceChip, '09:00');
    await tester.tap(slot);
    now = now.add(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(slot, findsNothing);
    expect(find.widgetWithText(ChoiceChip, '16:00'), findsOneWidget);
    expect(tester.widget<HourxButton>(confirm).onPressed, isNull);
    expect(api.writes, isEmpty);
  });

  testWidgets('a failed lookup stops the search and retry can find tomorrow', (
    tester,
  ) async {
    var failed = true;
    final api = _ServiceApi((day) {
      if (day == '2026-12-17') return [];
      if (failed) throw ApiException('unavailable');
      return [
        {'time': '00:15', 'timeRange': 1, 'available': true},
      ];
    });
    await _open(tester, api);
    expect(api.dates, ['2026-12-17', '2026-12-18']);
    expect(find.text('orders.slotsFailed'.tr), findsOneWidget);
    failed = false;
    await tester.tap(find.text('common.retry'.tr));
    await tester.pumpAndSettle();
    final slot = find.widgetWithText(ChoiceChip, '00:15');
    expect(tester.widget<ChoiceChip>(slot).selected, isTrue);
    expect(api.writes, isEmpty);
  });

  testWidgets(
    'empty days stop at the search limit and keep the calendar usable',
    (tester) async {
      final api = _ServiceApi((day) => day == '2026-12-25' ? [late] : []);
      await _open(tester, api);
      expect(api.dates, hasLength(8));
      expect(api.dates.last, '2026-12-24');
      expect(tester.widget<HourxButton>(confirm).onPressed, isNull);
      await tester.tap(find.byKey(const ValueKey('reschedule-day-2026-12-19')));
      await tester.pumpAndSettle();
      expect(api.dates.last, '2026-12-25');
      final slot = find.widgetWithText(ChoiceChip, '16:00');
      expect(tester.widget<ChoiceChip>(slot).selected, isTrue);
      expect(api.writes, isEmpty);
    },
  );
}
