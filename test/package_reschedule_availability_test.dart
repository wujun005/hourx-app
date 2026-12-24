import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/booking/confirmation_rules.dart';
import 'package:hourx_app/features/orders/order_repository.dart';
import 'package:hourx_app/features/orders/orders_page.dart';

String _day(DateTime date) => date.toIso8601String().split('T').first;

class _Slots extends ApiClient {
  _Slots(this.fetch, {this.reference = 'VISIT-3'});

  final String reference;
  final Future<List> Function(String day) fetch;
  final dates = <String>[];
  final writes = <Map<String, dynamic>>[];
  ApiException? rejection;

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    expect(path, '/client/product/availableSelectTime');
    expect(query!['spuId'], 7);
    expect(query['fulfillmentNo'], reference);
    final day = query['serviceTime'] as String;
    dates.add(day);
    return fetch(day);
  }

  @override
  Future<dynamic> postForSession(
    String path,
    Map<String, dynamic> body, {
    required Session session,
    required int revision,
  }) async {
    expect(path, '/client/order/package/fulfillment/reschedule');
    writes.add(body);
    if (rejection case final error?) throw error;
    return true;
  }
}

Future<void> _open(
  WidgetTester tester,
  _Slots api,
  DateTime last,
  String original, {
  OrderFulfillment? parsedVisit,
  DateTime Function() now = DateTime.now,
  TargetPlatform platform = TargetPlatform.android,
}) async {
  Get.put(AuthController(MemoryStore())).session.value = const Session(
    token: 'offline',
    account: 'test@example.test',
    userId: '1',
  );
  Get.put<ApiClient>(api);
  Get.put(OrderRepository(api));
  final order = RemoteOrder(
    id: 'PK',
    title: 'Test',
    status: '',
    amount: '',
    when: '',
    isPackage: true,
    validUntil: DateTime.utc(last.year, last.month, last.day, 19, 59),
  );
  final visit =
      parsedVisit ??
      OrderFulfillment(
        sequence: 3,
        reference: 'VISIT-3',
        service: 'Cleaning',
        status: '',
        when: '$original 09:00',
        address: '',
        contact: '',
        spuId: '7',
        scheduledDay: original,
        scheduledRange: 9,
        state: VisitStatus.scheduled,
      );
  await tester.pumpWidget(
    GetMaterialApp(
      theme: ThemeData(platform: platform),
      translations: AppTranslations(),
      locale: const Locale('en'),
      home: const Scaffold(body: Text('detail')),
    ),
  );
  unawaited(
    rescheduleOrder(
      tester.element(find.text('detail')),
      order,
      visit: visit,
      now: now,
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
}

void main() {
  setUp(() => Get.testMode = true);
  tearDown(Get.reset);
  final confirm = find.widgetWithText(HourxButton, 'Confirm reschedule');
  const original = {'time': '09:00-10:00', 'timeRange': 9, 'available': true};
  const early = {'time': '11:00-12:00', 'timeRange': 11, 'avaiable': 1};
  const late = {'time': '13:00-14:00', 'timeRange': 13, 'available': true};

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    for (final hasSequence in [true, false]) {
      testWidgets(
        '$platform visit 3 only offers valid Dubai alternatives (seqNo: $hasSequence)',
        (tester) async {
          final now = DateTime.utc(2026, 12, 15, 11, 56); // Dubai 15:56
          final visit = OrderFulfillment.listFrom([
            {
              if (hasSequence) 'seqNo': 3,
              'fulfillmentNo': 'PK-42-SPU7-N3',
              'spuId': 7,
              'scheduleStatus': 1,
              'serviceStatus': 4,
              'serviceDate': '2026-12-16',
              'serviceTimeDisplay': '16:00',
              'timeRange': 21,
            },
          ]).single;
          final api = _Slots(
            (day) async => [
              if (day == '2026-12-15')
                {'time': '20:00', 'timeRange': 29, 'available': true},
              {'time': '12:30', 'timeRange': 14, 'available': true},
              {'time': '13:00', 'timeRange': 15, 'avaiable': true},
              {
                'time': '13:30',
                'timeRange': 16,
                'available': false,
                'avaiable': true,
              },
              {'time': '16:00', 'timeRange': 21, 'available': true},
              {'time': '17:00', 'timeRange': 23, 'available': true},
            ],
            reference: visit.reference,
          );
          await _open(
            tester,
            api,
            DateTime(2026, 12, 18),
            '2026-12-16',
            parsedVisit: visit,
            now: () => now,
            platform: platform,
          );
          await tester.pumpAndSettle();
          expect(api.dates, ['2026-12-16']);
          expect(
            find.byKey(const ValueKey('reschedule-day-2026-12-15')),
            findsNothing,
          );
          for (final label in ['20:00', '12:30', '13:30', '16:00']) {
            expect(find.widgetWithText(ChoiceChip, label), findsNothing);
          }
          final earliest = find.widgetWithText(ChoiceChip, '13:00');
          expect(tester.widget<ChoiceChip>(earliest).selected, isTrue);
          expect(find.widgetWithText(ChoiceChip, '17:00'), findsOneWidget);
          expect(api.writes, isEmpty);
          await tester.tap(confirm);
          await tester.pumpAndSettle();
          expect(api.writes.single, {
            'fulfillmentNo': visit.reference,
            'serviceDate': '2026-12-16',
            'timeRange': 15,
          });
        },
      );
    }
  }

  testWidgets(
    'a server cutoff race refreshes options without retrying the write',
    (tester) async {
      final api = _Slots((day) async => [early, late])
        ..rejection = ApiException(
          'From visit 2 onward, a new booking or reschedule must be at least 21 hours after the request',
        );
      await _open(
        tester,
        api,
        DateTime(2026, 12, 17),
        '2026-12-16',
        now: () => DateTime.utc(2026, 12, 15, 9, 59, 59),
      );
      await tester.pumpAndSettle();
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(api.writes.single['timeRange'], 11);
      expect(api.dates, ['2026-12-16', '2026-12-16']);
      expect(
        find.byKey(const ValueKey('reschedule-submit-error')),
        findsNothing,
      );
      expect(find.widgetWithText(ChoiceChip, '11:00-12:00'), findsNothing);
      expect(find.widgetWithText(ChoiceChip, '13:00-14:00'), findsOneWidget);
      expect(tester.widget<HourxButton>(confirm).onPressed, isNull);
    },
  );

  test('older visits can use a formatted Dubai slot without a range code', () {
    final visit = OrderFulfillment.listFrom([
      {
        'scheduleStatus': 1,
        'fulfillmentNo': 'PK-1-SPU7-N1',
        'serviceDate': '2026-12-16',
        'serviceTimeDisplay': '4:30 PM',
      },
    ]).single;
    final deadline = DateTime.utc(2026, 12, 16, 10, 30);
    expect(visit.rescheduleDeadline, deadline);
    expect(visit.rescheduleBlockReason(now: deadline), isNull);
    expect(
      visit.rescheduleBlockReason(
        now: deadline.add(const Duration(seconds: 1)),
      ),
      'fulfillment.rescheduleTooLate'.tr,
    );
  });

  testWidgets(
    'original visit cutoff allows equality and blocks a late submit',
    (tester) async {
      var now = DateTime.utc(2026, 12, 15, 4); // 08:00 in Dubai
      final api = _Slots((day) async => [early, late]);
      await _open(
        tester,
        api,
        DateTime(2026, 12, 17),
        '2026-12-15', // timeRange 9 starts at 10:00 in Dubai
        now: () => now,
      );
      await tester.pumpAndSettle();
      expect(tester.widget<HourxButton>(confirm).onPressed, isNotNull);
      now = now.add(const Duration(seconds: 1));
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(find.text('fulfillment.rescheduleTooLate'.tr), findsOneWidget);
      expect(api.writes, isEmpty);
    },
  );

  testWidgets('confirmation rechecks the current time before writing', (
    tester,
  ) async {
    var now = DateTime.utc(2026, 12, 15, 9);
    final api = _Slots((day) async => [early, late]);
    await _open(
      tester,
      api,
      DateTime(2026, 12, 17),
      '2026-12-16',
      now: () => now,
    );
    await tester.pumpAndSettle();
    now = DateTime.utc(2026, 12, 15, 10, 0, 1);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(api.writes, isEmpty);
    expect(find.widgetWithText(ChoiceChip, '11:00-12:00'), findsNothing);
    expect(find.byKey(const ValueKey('reschedule-submit-error')), findsNothing);
    expect(tester.widget<HourxButton>(confirm).onPressed, isNull);
  });

  testWidgets(
    'elapsed cutoff removes only expired slots without another submission',
    (tester) async {
      var now = DateTime.utc(2026, 12, 15, 9, 59, 59); // Dubai 13:59:59
      final api = _Slots((day) async => [early, late]);
      await _open(
        tester,
        api,
        DateTime(2026, 12, 17),
        '2026-12-16',
        now: () => now,
      );
      final first = find.widgetWithText(ChoiceChip, '11:00-12:00');
      expect(tester.widget<ChoiceChip>(first).selected, isTrue);
      now = now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 400));
      expect(first, findsOneWidget);
      now = now.add(const Duration(milliseconds: 10));
      await tester.pump(const Duration(milliseconds: 10));
      await tester.pumpAndSettle();
      expect(first, findsNothing);
      expect(find.widgetWithText(ChoiceChip, '13:00-14:00'), findsOneWidget);
      expect(tester.widget<HourxButton>(confirm).onPressed, isNull);
      expect(
        find.byKey(const ValueKey('reschedule-submit-error')),
        findsNothing,
      );
      expect(api.writes, isEmpty);
      expect(api.dates, ['2026-12-16']);
    },
  );

  testWidgets(
    'resume skips a day that aged out without confirming another slot',
    (tester) async {
      var now = DateTime.utc(2026, 12, 15, 10);
      final api = _Slots((day) async => [late]);
      await _open(
        tester,
        api,
        DateTime(2026, 12, 17),
        '2026-12-16',
        now: () => now,
      );
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      now = now.add(const Duration(days: 1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(api.dates, ['2026-12-16', '2026-12-17']);
      expect(
        find.byKey(const ValueKey('reschedule-day-2026-12-16')),
        findsNothing,
      );
      expect(tester.widget<HourxButton>(confirm).onPressed, isNull);
      expect(api.writes, isEmpty);
    },
  );

  testWidgets(
    'package change suggests the earliest eligible alternative and waits for confirmation',
    (tester) async {
      final start = firstPackageBookingDay(laterVisit: true);
      final last = DateTime(start.year, start.month, start.day + 1);
      final api = _Slots(
        (day) async => day == _day(start)
            ? [
                {'time': '00:00-01:00', 'timeRange': 1, 'available': true},
              ]
            : [
                late,
                original,
                {'time': '10:00', 'timeRange': 10, 'available': false},
                early,
              ],
      );
      await _open(tester, api, last, _day(last));
      await tester.pumpAndSettle();
      expect(api.dates, [_day(start), _day(last)]);
      expect(api.writes, isEmpty);
      final chip = find.byKey(ValueKey('reschedule-day-${_day(last)}'));
      expect(tester.widget<ChoiceChip>(chip).selected, isTrue);
      expect(find.widgetWithText(ChoiceChip, '09:00-10:00'), findsNothing);
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '11:00-12:00'))
            .selected,
        isTrue,
      );
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(api.writes, [
        {
          'fulfillmentNo': 'VISIT-3',
          'serviceDate': _day(last),
          'timeRange': 11,
        },
      ]);
    },
  );

  testWidgets(
    'the original appointment alone never counts as a free alternative past expiry',
    (tester) async {
      final start = firstPackageBookingDay(laterVisit: true);
      final last = DateTime(start.year, start.month, start.day + 1);
      final api = _Slots((day) async => day == _day(last) ? [original] : []);
      await _open(tester, api, last, _day(last));
      await tester.pumpAndSettle();
      expect(api.dates, [_day(start), _day(last)]);
      expect(find.text('orders.packageNoRescheduleSlots'.tr), findsOneWidget);
      expect(tester.widget<HourxButton>(confirm).onPressed, isNull);
      expect(api.writes, isEmpty);
    },
  );

  testWidgets(
    'package date selection supersedes an outstanding automatic search',
    (tester) async {
      final start = firstPackageBookingDay(laterVisit: true);
      final last = DateTime(start.year, start.month, start.day + 4);
      final picked = _day(DateTime(start.year, start.month, start.day + 2));
      final pending = Completer<List>();
      final api = _Slots(
        (day) async => day == picked ? [late] : pending.future,
      );
      await _open(tester, api, last, _day(last));
      await tester.tap(find.byKey(ValueKey('reschedule-day-$picked')));
      await tester.pumpAndSettle();
      pending.complete([]);
      await tester.pumpAndSettle();
      expect(api.dates, [_day(start), picked]);
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '13:00-14:00'))
            .selected,
        isTrue,
      );
      expect(api.writes, isEmpty);
    },
  );
}
