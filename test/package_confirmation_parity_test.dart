import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/core/config/app_config.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/address/address_book.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/booking/confirmation_rules.dart';
import 'package:hourx_app/features/booking/order_confirm_page.dart';
import 'package:hourx_app/features/commerce/cart_repository.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/notifications/customer_push.dart';
import 'package:hourx_app/features/notifications/push_navigation.dart';
import 'package:hourx_app/features/orders/booking_detail_page.dart';
import 'package:hourx_app/features/orders/order_repository.dart';
import 'package:hourx_app/features/orders/package_order_visit.dart';
import 'package:hourx_app/features/orders/package_visit_progress.dart';
import 'package:hourx_app/features/shell/shell_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => Get.testMode = true);
  tearDown(Get.reset);

  testWidgets('cart package saves a common first visit before any payment', (
    tester,
  ) async {
    final fixture = await _open(
      tester,
      visit: false,
      savedAddress: true,
      cartPackage: true,
    );
    final cart = Get.find<CartRepository>();
    expect(cart.items.single.needsPackageSchedule, isTrue);
    final save = find.widgetWithText(FilledButton, 'Save first visit');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    expect(fixture.api.cartWrites, isEmpty);

    await _openSlotPicker(tester);
    expect(find.widgetWithText(ListTile, '14:00-15:00'), findsNothing);
    await tester.tap(find.widgetWithText(ListTile, '11:00-12:00'));
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(fixture.api.availabilitySpus.toSet(), {7, 8});
    expect(fixture.api.detailReads, 0);
    expect(fixture.api.cartWrites.map((write) => write.path), [
      '/client/cart/add',
      '/client/cart/delete',
    ]);
    final saved = fixture.api.cartWrites.first.body;
    expect(saved['packageId'], 12);
    expect(saved['packageSelections'], _cartPackage['packageSelections']);
    expect(saved['serviceTime'], _stamp(_day));
    expect(saved['timeRange'], 11);
    expect(saved['addressId'], 9);
    expect(saved['serviceAddress'], 'New address');
    expect(fixture.api.cartWrites.last.body, {'cartItemId': 'cart-package'});
    expect(cart.items.single.id, 'scheduled-package');
    expect(cart.items.single.hasVisitSchedule, isTrue);
    expect(cart.selected, {'scheduled-package'});
    expect(fixture.orders.paymentOrders, isEmpty);
    expect(fixture.api.prohibitedPosts, isEmpty);
  });

  test(
    'combined visit progress groups services and restores cancelled visits',
    () {
      final detail = _detail(visit: true);
      detail['fulfillmentList'] = [
        _visitRow(1, service: 7, completed: true),
        _visitRow(1, service: 8, completed: true),
        _visitRow(2, service: 7, cancelled: true),
      ];
      var plan = _visitPlan(detail);
      expect(plan.total, 3);
      expect(plan.completed, 1);
      expect(plan.scheduled, 0);
      expect(plan.states[2], PackageVisitState.cancelled);
      expect(plan.available, 1);
      expect(plan.nextVisit, 3);

      final quotas = detail['packageItems'] as List;
      quotas[1]['remainingTimes'] = 0;
      (detail['fulfillmentList'] as List).add(_visitRow(2, service: 8));
      plan = _visitPlan(detail);
      expect(plan.states[2], PackageVisitState.partial);
      expect(plan.nextVisit, isNull);

      quotas[0]['remainingTimes'] = 1;
      (detail['fulfillmentList'] as List).add(_visitRow(3, service: 7));
      plan = _visitPlan(detail);
      expect(plan.scheduled, 1);
      expect(plan.nextVisit, isNull);
      expect(plan.states[2], PackageVisitState.scheduled);
      expect(plan.states[3], PackageVisitState.partial);
      expect(plan.numbers.values, [1, 1, 2, 2, 3]);

      detail['canFulfill'] = false;
      plan = _visitPlan(detail);
      expect(plan.available, 0);
      expect(plan.nextVisit, isNull);
    },
  );

  test('a held but unbooked visit does not block the next package booking', () {
    final detail = _detail(
      visit: true,
    )..['fulfillmentList'] = [_visitRow(1, service: 7)..['scheduleStatus'] = 0];
    final plan = _visitPlan(detail);
    expect(plan.states[1], PackageVisitState.pending);
    expect(plan.nextVisit, 2);
  });

  test(
    'reschedule uses seqNo, then the service reference, never row order',
    () {
      final legacy = _visitRow(2, service: 7)..remove('seqNo');
      final visits = OrderFulfillment.listFrom([
        _visitRow(1, service: 8),
        legacy,
        _visitRow(3, service: 7),
        _visitRow(1, service: 8)..remove('seqNo'),
        _visitRow(3, service: 8)..['seqNo'] = 0,
        _visitRow(3, service: 7)..['seqNo'] = 1,
        {'fulfillmentNo': 'opaque'},
      ]);
      expect(visits[1].sequence, 2);
      expect(visits[1].requiresLaterVisitLead, isTrue);
      expect(visits[2].requiresLaterVisitLead, isTrue);
      expect(visits[3].sequence, 1);
      expect(visits[3].requiresLaterVisitLead, isFalse);
      expect(visits[4].sequence, 3);
      expect(visits[4].requiresLaterVisitLead, isTrue);
      expect(visits[5].requiresLaterVisitLead, isFalse);
      expect(visits[6].requiresLaterVisitLead, isFalse);
    },
  );

  testWidgets('package purchase push opens the available first visit action', (
    tester,
  ) async {
    final detail = _detail(visit: true);
    for (final row in detail['packageItems'] as List) {
      if (row['redeemTimes'] != null) {
        row['remainingTimes'] = row['redeemTimes'];
      }
    }
    final fixture = await _open(
      tester,
      detail: detail,
      pushEvent: 'PACKAGE_PURCHASED',
    );
    final firstVisit = find.text('Schedule your first visit');
    expect(firstVisit.hitTestable(), findsOneWidget);
    await tester.tap(firstVisit);
    await tester.pumpAndSettle();
    expect(find.byType(OrderConfirmPage), findsOneWidget);
    expect(find.text('Schedule Visit 1'), findsOneWidget);
    expect(fixture.orders.fulfilled, isEmpty);
    expect(fixture.orders.paymentOrders, isEmpty);
  });

  testWidgets('old purchase push does not offer the first visit twice', (
    tester,
  ) async {
    await _open(tester, pushEvent: 'PACKAGE_PURCHASED');
    expect(find.text('Schedule your first visit'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Schedule Visit 2'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Schedule Visit 2'), findsOneWidget);
  });

  testWidgets('refund push highlights the authenticated provider status', (
    tester,
  ) async {
    final detail = _detail(visit: true)
      ..['orderStatus'] = 5
      ..['refundInfo'] = {
        'status': 'pending',
        'amount': 25.50,
        'currency': 'aed',
        'paymentDestination': 'original_payment_method',
        'estimatedBusinessDaysMin': 5,
        'estimatedBusinessDaysMax': 10,
      };
    await _open(tester, detail: detail, pushEvent: 'REFUND_ISSUED');
    expect(find.text('Refund status'), findsOneWidget);
    expect(find.text('Refund processing'), findsAtLeastNWidgets(1));
    expect(find.text('Your refund is being processed.'), findsOneWidget);
    expect(find.text('Your refund has been issued.'), findsNothing);
    expect(find.text('AED 25.50'), findsOneWidget);
    expect(find.text('Original payment method'), findsOneWidget);
    expect(find.text('5–10 business days'), findsOneWidget);
  });

  testWidgets('booking details show the operations availability decision', (
    tester,
  ) async {
    await _open(
      tester,
      fromDetail: true,
      detail: {
        'orderId': 42,
        'orderNo': 'HX-42',
        'orderType': 1,
        'statusNameI18n': {'en': 'Confirmed', 'zh': '已确认'},
        'paymentStatus': 1,
        'bookingFulfilmentStatus': 'unable_to_fulfil',
        'supplierServiceStatus': 3,
      },
    );
    expect(
      find.text(
        'We are unable to fulfil your booking. Our support team will contact you regarding rescheduling or a refund.',
      ),
      findsOneWidget,
    );
    expect(find.text('Your booking is confirmed.'), findsNothing);
    expect(find.text('receipt.statusDeparted'.tr), findsNothing);
  });

  testWidgets('ordinary summary and progress use the root stage after resume', (
    tester,
  ) async {
    final fixture = await _open(
      tester,
      fromDetail: true,
      detail: {
        'orderId': 42,
        'orderNo': 'HX-42',
        'orderType': 1,
        'orderStatus': 1,
        'paymentStatus': 1,
        'supplierServiceStatus': 3,
        'supplierDepartTime': '2026-10-30T08:00:00Z',
        'fulfillmentList': [_visitRow(1, service: 7)..['serviceStatus'] = 4],
      },
    );
    final departed = 'fulfillment.departed'.tr;
    expect(find.text(departed), findsNWidgets(3));
    expect(find.text('Status: $departed'), findsOneWidget);
    expect(find.text('receipt.statusDeparted'.tr), findsOneWidget);
    expect(find.text('receipt.statusConfirmed'.tr), findsNothing);
    expect(find.textContaining('12:00 PM'), findsNothing);
    expect(find.text('fulfillment.accepted'.tr), findsNothing);

    fixture.api.detail['supplierServiceStatus'] = 1;
    fixture.api.detail['supplierArriveTime'] = '2026-10-30T08:15:00Z';
    final reads = fixture.api.detailReads;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    final arrived = 'fulfillment.arrived'.tr;
    expect(fixture.api.detailReads, greaterThan(reads));
    expect(find.text(arrived), findsNWidgets(3));
    expect(find.text('Status: $arrived'), findsOneWidget);
    expect(find.text('receipt.statusArrived'.tr), findsOneWidget);
    expect(find.text('Status: $departed'), findsNothing);
    expect(find.textContaining('12:15 PM'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('receipt.paymentSummary'.tr),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('receipt.receipt'.tr), findsNothing);
  });

  for (final (state, orderPatch, label) in [
    ('unpaid', {'paymentStatus': 0}, 'orders.status0'),
    (
      'refund',
      {
        'refundInfo': {'status': 'pending'},
      },
      'push.refundPending',
    ),
    ('completed', {'orderStatus': 2}, 'orders.status2'),
  ]) {
    testWidgets('$state status takes priority over supplier departure', (
      tester,
    ) async {
      await _open(
        tester,
        fromDetail: true,
        detail: {
          'orderId': 42,
          'orderNo': 'HX-42',
          'orderType': 1,
          'orderStatus': 1,
          'paymentStatus': 1,
          'supplierServiceStatus': 3,
          ...orderPatch,
        },
      );
      expect(find.text('Status: ${label.tr}'), findsOneWidget);
      expect(find.text('receipt.statusDeparted'.tr), findsNothing);
    });
  }

  testWidgets('acceptance push brings the affected package visit into view', (
    tester,
  ) async {
    final accepted = _visitRow(2, service: 7)..['serviceStatus'] = 4;
    final detail = _detail(visit: true)
      ..['supplierServiceStatus'] = 3
      ..['fulfillmentList'] = [
        _visitRow(1, service: 7, completed: true),
        accepted,
      ];
    await _open(
      tester,
      detail: detail,
      pushEvent: 'PROVIDER_ACCEPTED',
      pushFulfillmentNo: accepted['fulfillmentNo'] as String,
    );
    expect(find.text('Visit 2').hitTestable(), findsOneWidget);
    expect(
      find
          .descendant(
            of: find.byKey(const ValueKey('visit-2-status')),
            matching: find.text('fulfillment.accepted'.tr),
          )
          .hitTestable(),
      findsOneWidget,
    );
    expect(find.text('fulfillment.arrived'.tr), findsNothing);
    expect(find.text('Status: ${'orders.packageActive'.tr}'), findsOneWidget);
    expect(find.text('receipt.statusDeparted'.tr), findsNothing);
    expect(find.text('fulfillment.freeReschedule'.tr), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'package visit shows status and completion time without travel timestamps',
    (tester) async {
      const departure = '2026-12-05T06:58:00Z';
      const arrival = '2026-12-05T07:18:00Z';
      final visit = _visitRow(1, service: 7)
        ..['serviceStatus'] = 3
        ..['departTime'] = departure
        ..['supplierName'] = 'Legacy Visit Team'
        ..['serviceStatusI18n'] = {'en': 'Dispatched by Legacy Visit Team'}
        ..['suppliers'] = [
          {
            'supplierName': 'Home Care Team',
            'serviceStatus': 3,
            'departTime': departure,
          },
          {
            'supplierName': 'Second Team',
            'serviceStatus': 3,
            'departTime': '2026-12-05T07:07:00Z',
          },
          {
            'supplierName': 'Third Team',
            'serviceStatus': 1,
            'arriveTime': '2026-12-05T07:12:00Z',
          },
        ];
      final fixture = await _open(
        tester,
        fromDetail: true,
        detail: _detail(visit: true)..['fulfillmentList'] = [visit],
      );

      final panel = find.byKey(const ValueKey('visit-1-status'));
      final scrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(panel, 250, scrollable: scrollable);
      await tester.pumpAndSettle();
      expect(
        find
            .descendant(of: panel, matching: find.text('On the way'))
            .hitTestable(),
        findsOneWidget,
      );
      expect(find.textContaining('10:58 AM'), findsNothing);
      expect(find.textContaining('Team'), findsNothing);
      expect(find.text('Service provider'), findsNothing);
      expect(find.text(visit['fulfillmentNo'] as String), findsNothing);
      expect(find.textContaining('11:07 AM'), findsNothing);
      expect(find.textContaining('11:12 AM'), findsNothing);

      visit['serviceStatus'] = 1;
      visit['arriveTime'] = arrival;
      final primary = (visit['suppliers'] as List).first as Map;
      primary['serviceStatus'] = 1;
      primary['arriveTime'] = arrival;
      final reads = fixture.api.detailReads;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(fixture.api.detailReads, greaterThan(reads));
      expect(
        find.descendant(of: panel, matching: find.text('On the way')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: panel,
          matching: find.text('fulfillment.arrived'.tr),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('11:18 AM'), findsNothing);
      expect(find.textContaining('10:58 AM'), findsNothing);

      visit['serviceStatus'] = 2;
      visit['completeTime'] = '2026-12-05T08:27:00Z';
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: panel,
          matching: find.text('fulfillment.completed'.tr),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('12:27 PM · Dubai time'), findsOneWidget);
      expect(find.textContaining('11:18 AM'), findsNothing);
      expect(find.textContaining('10:58 AM'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'package departure card fits a narrow RTL screen with larger text',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final visit = _visitRow(1, service: 7)
        ..['serviceStatus'] = 3
        ..['departTime'] = '2026-12-05T06:58:00Z';
      await _open(
        tester,
        fromDetail: true,
        detail: _detail(visit: true)..['fulfillmentList'] = [visit],
        locale: const Locale('ar'),
        screenSize: const Size(320, 740),
      );
      final panel = find.byKey(const ValueKey('visit-1-status'));
      await tester.scrollUntilVisible(
        panel,
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(Directionality.of(tester.element(panel)), TextDirection.rtl);
      expect(
        find
            .descendant(of: panel, matching: find.text('في الطريق'))
            .hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final extraOrderNote in [false, true]) {
    testWidgets(
      'package receipt deduplicates visit notes (extra: $extraOrderNote)',
      (tester) async {
        const shared = 'Ring a bell';
        const visitNotes = '$shared\nUse the side entrance.';
        const orderOnly = 'Leave the key at reception.';
        final visit = _visitRow(1, service: 7, completed: true)
          ..['remark'] = visitNotes;
        final detail = _detail(visit: true)
          ..['additionalNotes'] = extraOrderNote
              ? '$shared  \r\n$orderOnly'
              : shared
          ..['fulfillmentList'] = [visit];
        await _open(tester, fromDetail: true, detail: detail);

        final card = find.byKey(ValueKey(visit['fulfillmentNo'] as String));
        final expand = find.descendant(
          of: card,
          matching: find.byIcon(Icons.expand_more),
        );
        final scrollable = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(expand, 150, scrollable: scrollable);
        await tester.tap(expand);
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: card, matching: find.text(visitNotes)),
          findsOneWidget,
        );

        await tester.scrollUntilVisible(
          find.text('receipt.paymentSummary'.tr),
          120,
          scrollable: scrollable,
        );
        await tester.pumpAndSettle();
        expect(find.text(shared), findsNothing);
        expect(find.text('$shared  \r\n$orderOnly'), findsNothing);
        expect(
          find.text(orderOnly),
          extraOrderNote ? findsOneWidget : findsNothing,
        );
      },
    );
  }

  testWidgets(
    'a closed package without history presents aggregate cancellations',
    (tester) async {
      final detail = _detail(visit: true)
        ..['orderStatus'] = 2
        ..['visitNumber'] = 3
        ..['remainingTimes'] = 0
        ..['cancelledTimes'] = 3
        ..['fulfillmentList'] = [];
      for (final line in detail['packageItems'] as List) {
        line['completedTimes'] = 0;
        line['inProgressTimes'] = 0;
        line['remainingTimes'] = 0;
        line['cancelledTimes'] = 3;
      }
      await _open(tester, fromDetail: true, detail: detail);
      final summary = find.byType(PackageVisitProgress);
      await tester.scrollUntilVisible(
        summary,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      final progress = tester.widget<PackageVisitProgress>(summary);
      expect(progress.showTimeline, isFalse);
      expect(progress.nextVisit, isNull);
      expect(find.text('Visits cancelled · 3'), findsOneWidget);
      expect(find.textContaining('3 cancelled'), findsWidgets);
      expect(find.text('receipt.statusPackageCompleted'.tr), findsNothing);
      expect(find.text('fulfillment.none'.tr), findsNothing);
      expect(
        find.byKey(const ValueKey('package-visit-schedule')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('cancelled package visit shows its date without internal notes', (
    tester,
  ) async {
    final visit = _visitRow(4, service: 7, cancelled: true)
      ..['cancelTime'] = '2026-12-05T06:58:00Z'
      ..['cancelReason'] = 'Vendor example team cancelled this assignment';
    final detail = _detail(visit: true)
      ..['fulfillmentList'] = [
        _visitRow(1, service: 7, cancelled: true),
        _visitRow(2, service: 7, completed: true),
        _visitRow(3, service: 7, completed: true),
        _visitRow(1, service: 8, completed: true),
        _visitRow(2, service: 8, completed: true),
        visit,
      ];
    final quotas = detail['packageItems'] as List;
    quotas[0]['remainingTimes'] = 1;
    quotas[1]['remainingTimes'] = 0;
    for (final row in quotas.take(2)) {
      row['completedTimes'] = 2;
    }
    await _open(tester, fromDetail: true, detail: detail);
    expect(find.text('Schedule Visit 3').hitTestable(), findsOneWidget);

    final card = find.byKey(ValueKey(visit['fulfillmentNo'] as String));
    final toggle = find.descendant(
      of: card,
      matching: find.byIcon(Icons.expand_more),
    );
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(toggle, 250, scrollable: scrollable);
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    expect(find.text('Visit 4'), findsOneWidget);
    expect(
      find.descendant(of: card, matching: find.text('Cleaning')),
      findsOneWidget,
    );
    await tester.tap(toggle.hitTestable());
    await tester.pumpAndSettle();

    expect(
      find.descendant(of: card, matching: find.text('Cancelled')),
      findsWidgets,
    );
    expect(find.textContaining('10:58 AM · Dubai time'), findsOneWidget);
    expect(find.textContaining('Vendor example team'), findsNothing);
  });

  for (final nested in [false, true]) {
    testWidgets(
      'package reschedule is independent for each visit (nested: $nested)',
      (tester) async {
        final used = _visitRow(1, service: 7)
          ..addAll({'rescheduled': true, if (nested) 'rescheduleUsed': true});
        final open = _visitRow(2, service: 7)
          ..addAll({
            'serviceDate': _stamp(_day),
            'timeRange': 12,
            if (nested) ...{
              'rescheduled': true,
              'rescheduleUsed': false,
              'canReschedule': true,
            },
          });
        final visits = [used, open];
        final detail = _detail(visit: true)
          ..['rescheduled'] = true
          ..['canReschedule'] = false
          ..['fulfillmentList'] = visits;
        if (nested) {
          detail['packageView'] = {'fulfillmentList': visits};
          detail['fulfillmentList'] = [];
        }
        final fixture = await _open(tester, fromDetail: true, detail: detail);
        final scrollable = find.byType(Scrollable).first;
        final notice = find.text('fulfillment.rescheduleUsed'.tr);
        final action = find.text('fulfillment.freeReschedule'.tr);
        await tester.scrollUntilVisible(notice, 240, scrollable: scrollable);
        expect(
          find.descendant(
            of: find.byKey(ValueKey(used['fulfillmentNo'] as String)),
            matching: action,
          ),
          findsNothing,
        );
        await tester.scrollUntilVisible(action, 200, scrollable: scrollable);
        expect(
          find.descendant(
            of: find.byKey(ValueKey(open['fulfillmentNo'] as String)),
            matching: action,
          ),
          findsOneWidget,
        );
        expect(find.text('fulfillment.rescheduleRule'.tr), findsOneWidget);
        await tester.tap(action.hitTestable());
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(fixture.api.refundChecks, 0);
        expect(fixture.api.rescheduledVisits, isEmpty);
      },
    );
  }

  testWidgets('current visit shows its own server reason and cutoff', (
    tester,
  ) async {
    final detail = _detail(visit: true)
      ..['fulfillmentList'] = [
        _visitRow(1, service: 7)..addAll({
          'canReschedule': false,
          'cannotRescheduleReason': {'en': 'This visit is locked.'},
        }),
        _visitRow(2, service: 7)
          ..addAll({'serviceDate': '2020-01-01', 'timeRange': 9}),
      ];
    await _open(tester, fromDetail: true, detail: detail);
    final scrollable = find.byType(Scrollable).first;
    for (final reason in [
      'This visit is locked.',
      'fulfillment.rescheduleTooLate'.tr,
    ]) {
      await tester.scrollUntilVisible(
        find.text(reason),
        200,
        scrollable: scrollable,
      );
      expect(find.text('fulfillment.freeReschedule'.tr), findsNothing);
    }
  });

  testWidgets('a stale time after saving does not lock another visit', (
    tester,
  ) async {
    final first = _visitRow(1, service: 7)
      ..addAll({'serviceDate': _stamp(_day), 'timeRange': 12});
    final second = _visitRow(2, service: 7)
      ..addAll({'serviceDate': _stamp(_day), 'timeRange': 13});
    final fixture = await _open(
      tester,
      fromDetail: true,
      failure: 'stale-reschedule',
      detail: _detail(visit: true)..['fulfillmentList'] = [first, second],
    );
    final scrollable = find.byType(Scrollable).first;
    Finder inCard(Map<String, dynamic> visit, String key) => find.descendant(
      of: find.byKey(ValueKey(visit['fulfillmentNo'] as String)),
      matching: find.text(key.tr),
    );
    final edit = inCard(first, 'fulfillment.freeReschedule');
    await tester.scrollUntilVisible(edit, 220, scrollable: scrollable);
    await tester.ensureVisible(edit);
    await tester.pumpAndSettle();
    await tester.tap(edit);
    await tester.pumpAndSettle();
    await tester.tap(find.text('orders.confirmReschedule'.tr));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('reschedule-view-updated')));
    await tester.pumpAndSettle();
    expect(
      fixture.api.rescheduledVisits.single['fulfillmentNo'],
      first['fulfillmentNo'],
    );
    expect(
      find.byKey(const ValueKey('reschedule-detail-retry')),
      findsOneWidget,
    );
    final used = inCard(first, 'fulfillment.rescheduleUsed');
    await tester.scrollUntilVisible(used, 220, scrollable: scrollable);
    expect(used, findsOneWidget);
    expect(edit, findsNothing);
    final changeOther = inCard(second, 'fulfillment.freeReschedule');
    await tester.scrollUntilVisible(changeOther, 220, scrollable: scrollable);
    await tester.ensureVisible(changeOther);
    await tester.pumpAndSettle();
    await tester.tap(changeOther);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(fixture.api.refundChecks, 0);
  });

  testWidgets('each package visit shows its own pace and reschedule limit', (
    tester,
  ) async {
    final waiting = _visitRow(1, service: 7);
    final moving = _visitRow(1, service: 8)
      ..['serviceStatus'] = 4
      ..['serviceStarted'] = true;
    await _open(
      tester,
      fromDetail: true,
      detail: _detail(visit: true)
        ..['supplierServiceStatus'] = 0
        ..['fulfillmentList'] = [_visitRow(4, service: 7, completed: true)]
        ..['packageView'] = {
          'fulfillmentList': [waiting, moving],
        },
    );
    final details = find.byType(ListView).last;
    final scrollable = find
        .descendant(of: details, matching: find.byType(Scrollable))
        .first;
    await tester.scrollUntilVisible(
      find.text('fulfillment.notStarted'.tr),
      300,
      scrollable: scrollable,
    );
    await tester.pumpAndSettle();
    expect(
      find.text('fulfillment.notStarted'.tr).hitTestable(),
      findsOneWidget,
    );
    final reschedule = find.text('fulfillment.freeReschedule'.tr);
    await tester.ensureVisible(reschedule);
    await tester.pumpAndSettle();
    expect(reschedule.hitTestable(), findsOneWidget);
    final movingCard = find.byKey(ValueKey(moving['fulfillmentNo'] as String));
    await tester.scrollUntilVisible(movingCard, 300, scrollable: scrollable);
    await tester.pumpAndSettle();
    final accepted = find.descendant(
      of: movingCard,
      matching: find.text('fulfillment.accepted'.tr),
    );
    expect(accepted, findsWidgets);
    await tester.ensureVisible(accepted.last);
    await tester.pumpAndSettle();
    expect(accepted.hitTestable(), findsWidgets);
    expect(find.descendant(of: movingCard, matching: reschedule), findsNothing);
    expect(find.text('fulfillment.arrived'.tr), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('package visit schedule takes precedence over the order header', (
    tester,
  ) async {
    final detail = _detail(visit: true)
      ..['serviceDateTime'] = '2026-12-17 11:00-12:00'
      ..['serviceAddress'] = 'Original order address'
      ..['additionalNotes'] = 'Order-level note';
    detail['packageView'] = {
      'fulfillmentList': [
        _visitRow(1, service: 7)
          ..['serviceTimeDisplay'] = 'Tuesday, 8 Dec 2026 · 5:00 PM'
          ..['serviceAddress'] = 'Scheduled visit address',
      ],
    };
    await _open(tester, fromDetail: true, detail: detail);

    final scrollable = find.byType(Scrollable).first;
    final visitTime = find.text('Tuesday, 8 Dec 2026 · 5:00 PM · Dubai time');
    await tester.scrollUntilVisible(visitTime, 250, scrollable: scrollable);
    expect(visitTime, findsOneWidget);
    expect(find.text('Scheduled visit address'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Payment Summary'),
      250,
      scrollable: scrollable,
    );
    expect(find.text('Service Schedule'), findsNothing);
    expect(find.textContaining('2026-12-17'), findsNothing);
    expect(find.text('Original order address'), findsNothing);
    expect(find.text('Order-level note'), findsOneWidget);
  });

  testWidgets('a package without visits keeps its saved order schedule', (
    tester,
  ) async {
    final detail = _detail(visit: false)
      ..['serviceDateTime'] = '2026-12-17 11:00-12:00'
      ..['serviceAddress'] = 'Saved booking address';
    await _open(tester, fromDetail: true, detail: detail);

    final schedule = find.text('Service Schedule');
    await tester.scrollUntilVisible(
      schedule,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(schedule, findsOneWidget);
    expect(find.text('Saved booking address'), findsOneWidget);
  });

  testWidgets('later package reschedule shows the full Dubai deadline', (
    tester,
  ) async {
    final lastDay = dubaiToday().add(const Duration(days: 30));
    final date = _stamp(lastDay);
    final detail = _detail(visit: true)
      ..['validUntil'] = '${date}T19:59:59Z'
      ..['fulfillmentList'] = [
        _visitRow(1, service: 7, completed: true),
        _visitRow(2, service: 7)
          ..['serviceDate'] = _stamp(_day)
          ..['timeRange'] = 12,
      ];
    await _open(tester, fromDetail: true, detail: detail);
    final scrollable = find.byType(Scrollable).first;
    final waiting = find.text('orders.finishCurrentVisit'.tr);
    await tester.scrollUntilVisible(waiting, 250, scrollable: scrollable);
    expect(waiting, findsOneWidget);
    final reschedule = find.text('fulfillment.freeReschedule'.tr);
    await tester.scrollUntilVisible(reschedule, 250, scrollable: scrollable);
    await tester.tap(reschedule.hitTestable());
    await tester.pumpAndSettle();

    final sheet = find.byType(BottomSheet);
    expect(
      find.descendant(
        of: sheet,
        matching: find.text('Last day for service: $date (Dubai time)'),
      ),
      findsOneWidget,
    );
    expect(
      find.text('fulfillment.rescheduleLaterVisitLead'.tr),
      findsNothing,
    );
    final calendar = find.byKey(const ValueKey('reschedule-calendar'));
    await tester.ensureVisible(calendar);
    await tester.tap(calendar.hitTestable());
    await tester.pumpAndSettle();
    final picker = tester.widget<DatePickerDialog>(
      find.byType(DatePickerDialog),
    );
    expect(_stamp(picker.lastDate), date);
  });

  testWidgets('package reschedule has a clear state with no eligible dates', (
    tester,
  ) async {
    final yesterday = dubaiToday().subtract(const Duration(days: 1));
    final fixture = await _open(
      tester,
      fromDetail: true,
      detail: _detail(visit: true)
        ..['validUntil'] = _stamp(yesterday)
        ..['fulfillmentList'] = [_visitRow(2, service: 7)],
    );
    final reschedule = find.text('fulfillment.freeReschedule'.tr);
    await tester.scrollUntilVisible(
      reschedule,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(reschedule);
    await tester.pumpAndSettle();
    await tester.tap(reschedule.hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('orders.packageNoRescheduleSlots'.tr), findsOneWidget);
    expect(find.byKey(const ValueKey('reschedule-calendar')), findsNothing);
    expect(fixture.api.availabilitySpus, isEmpty);
  });

  testWidgets('rescheduling an accepted visit refreshes it to not started', (
    tester,
  ) async {
    final visit = _visitRow(1, service: 7)
      ..['serviceStatus'] = 4
      ..['serviceDate'] = _stamp(_day)
      ..['timeRange'] = 12;
    final fixture = await _open(
      tester,
      fromDetail: true,
      detail: _detail(visit: true)..['fulfillmentList'] = [visit],
    );
    final scrollable = find.byType(Scrollable).first;
    final reschedule = find.text('fulfillment.freeReschedule'.tr);
    await tester.scrollUntilVisible(reschedule, 250, scrollable: scrollable);
    await tester.pumpAndSettle();
    expect(find.text('fulfillment.accepted'.tr), findsOneWidget);
    await tester.tap(reschedule.hitTestable());
    await tester.pumpAndSettle();

    final sheet = find.byType(BottomSheet);
    expect(find.text('fulfillment.rescheduleLaterVisitLead'.tr), findsNothing);
    await tester.tap(find.byKey(ValueKey('reschedule-day-${_stamp(_day)}')));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, '12:00-13:00'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, '11:00-12:00'));
    await tester.pumpAndSettle();
    final reads = fixture.api.detailReads;
    final submit = find.descendant(
      of: sheet,
      matching: find.text('orders.confirmReschedule'.tr),
    );
    await tester.tap(submit.hitTestable());
    await tester.pumpAndSettle();

    expect(fixture.api.rescheduledVisits, [
      {
        'fulfillmentNo': visit['fulfillmentNo'],
        'serviceDate': _stamp(_day),
        'timeRange': 11,
      },
    ]);
    expect(fixture.api.detailReads, greaterThan(reads));
    expect(find.byKey(const ValueKey('reschedule-success')), findsOneWidget);
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey('reschedule-success-appointment')),
          )
          .data,
      contains('11:00-12:00'),
    );
    await tester.tap(find.byKey(const ValueKey('reschedule-view-updated')));
    await tester.pumpAndSettle();
    expect(find.byType(BookingDetailPage), findsOneWidget);
    expect(
      find.byKey(const ValueKey('updated-booking-appointment')).hitTestable(),
      findsOneWidget,
    );
    expect(find.text('fulfillment.notStarted'.tr), findsOneWidget);
    expect(find.text('fulfillment.accepted'.tr), findsNothing);
    expect(find.text('fulfillment.freeReschedule'.tr), findsNothing);
    expect(find.text('fulfillment.rescheduleUsed'.tr), findsOneWidget);
    expect(fixture.api.prohibitedPosts, isEmpty);
    await tester.tap(find.text('receipt.backToBookings'.tr));
    await tester.pumpAndSettle();
    expect(find.text('Offline shell fixture'), findsOneWidget);
  });

  for (final shape in ['flat', 'nested']) {
    testWidgets(
      '$shape package detail stops the next visit until this one is finished',
      (tester) async {
        final detail = _detail(visit: true);
        detail['fulfillmentList'] = [
          _visitRow(1, service: 7, completed: true),
          _visitRow(1, service: 8, completed: true),
        ];
        if (shape == 'nested') {
          detail['packageView'] = {
            for (final key in [
              'orderType',
              'packageOrder',
              'packageId',
              'validUntil',
              'packageSnapshot',
              'packageItems',
              'fulfillmentList',
            ])
              key: detail.remove(key),
            'packageNameI18n': {'en': 'Nested home care'},
            'canFulfill': true,
            'redeemTimes': 3,
            'remainingTimes': 2,
          };
          detail['canFulfill'] = false;
        }
        final fixture = await _open(tester, detail: detail, fromDetail: true);
        if (shape == 'nested') {
          final order = RemoteOrder.listFrom([detail]).single;
          expect(order.title, 'Nested home care');
          expect(order.validUntil, isNotNull);
          expect(order.totalTimes, 3);
          expect(order.remainingTimes, 2);
          expect(order.packageServices, hasLength(3));
        }
        final schedule = find.byKey(const ValueKey('package-visit-schedule'));
        expect(schedule.hitTestable(), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('receipt.contact'.tr),
          260,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(schedule.hitTestable(), findsOneWidget);
        await tester.scrollUntilVisible(
          schedule.hitTestable(),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(schedule.hitTestable(), findsOneWidget);
        expect(find.text('Schedule Visit 2'), findsOneWidget);
        await tester.tap(schedule);
        await tester.pumpAndSettle();
        expect(find.byType(OrderConfirmPage), findsOneWidget);
        expect(find.text('Schedule Visit 2'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.byIcon(Icons.access_time),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text(_stamp(_day)), findsOneWidget);
        expect(find.text('11:00-12:00'), findsOneWidget);
        expect(find.text('confirm.findNextDate'.tr), findsNothing);
        expect(find.text('confirm.suggestedTime'.tr), findsNothing);
        expect(fixture.orders.fulfilled, isEmpty);
        await tester.tap(find.text('confirm.bookVisit'.tr));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('booking-policy-continue')),
          findsNothing,
        );
        expect(find.byType(BookingDetailPage), findsOneWidget);
        expect(fixture.orders.fulfilled, hasLength(1));
        expect(find.text('Schedule Visit 3'), findsNothing);
        expect(
          find.text('orders.finishCurrentVisit'.tr, skipOffstage: false),
          findsOneWidget,
        );
        expect(schedule, findsNothing);
        expect(fixture.orders.saved, isEmpty);
        expect(fixture.orders.paymentOrders, isEmpty);
        expect(fixture.api.prohibitedPosts, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('completed package has a receipt and no next-visit button', (
    tester,
  ) async {
    final detail = _detail(visit: true)
      ..['orderStatus'] = 2
      ..['canFulfill'] = false
      ..['fulfillmentList'] = [
        for (final seq in [1, 2]) ...[
          _visitRow(seq, service: 7, completed: true),
          _visitRow(seq, service: 8, completed: true),
        ],
        _visitRow(3, service: 7, completed: true),
      ];
    for (final row in (detail['packageItems'] as List).take(2)) {
      row['remainingTimes'] = 0;
      row['completedTimes'] = row['redeemTimes'];
    }
    await _open(tester, detail: detail, fromDetail: true);
    expect(find.text('Status: Package completed'), findsOneWidget);
    expect(find.byKey(const ValueKey('package-visit-schedule')), findsNothing);
    await tester.scrollUntilVisible(
      find.text('receipt.receipt'.tr),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('receipt.receipt'.tr).hitTestable(), findsOneWidget);
  });

  testWidgets('a package with visits remaining hides the payment receipt', (
    tester,
  ) async {
    final detail = _detail(visit: true)
      ..['orderStatus'] = 2
      ..['fulfillmentList'] = [
        _visitRow(1, service: 7, completed: true),
        _visitRow(1, service: 8, completed: true),
      ];
    await _open(tester, detail: detail, fromDetail: true);
    expect(find.text('Status: Package in progress'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('receipt.paymentSummary'.tr),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('receipt.receipt'.tr), findsNothing);
  });

  testWidgets(
    'two completed visits leave the package active and the third bookable',
    (tester) async {
      final detail = _detail(visit: true)
        ..['redeemTimes'] = 3
        ..['remainingTimes'] = 1
        ..['canFulfill'] = true
        ..['fulfillmentList'] = [
          for (final seq in [1, 2]) ...[
            _visitRow(seq, service: 7, completed: true),
            _visitRow(seq, service: 8, completed: true),
          ],
        ];
      final rows = detail['packageItems'] as List;
      rows[0]['remainingTimes'] = 1;
      rows[1]['remainingTimes'] = 0;
      for (final row in rows.take(2)) {
        row['completedTimes'] = 2;
      }

      await _open(tester, detail: detail, fromDetail: true);

      expect(find.text('Status: Package in progress'), findsOneWidget);
      expect(find.text('Package completed'), findsNothing);
      expect(find.text('Schedule Visit 3').hitTestable(), findsOneWidget);
      final progress = find.byType(PackageVisitProgress);
      await tester.scrollUntilVisible(
        progress,
        220,
        scrollable: find.byType(Scrollable).first,
      );
      final stats = tester.widget<PackageVisitProgress>(progress);
      expect(stats.total, 3);
      expect(stats.states[2], PackageVisitState.completed);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'first package books all purchased services only at their common slot',
    (tester) async {
      final fixture = await _open(tester, visit: false, savedAddress: true);
      await _openSlotPicker(tester);
      expect(find.text('11:00-12:00'), findsWidgets);
      for (final unavailable in ['12:00-13:00', '13:00-14:00', '14:00-15:00']) {
        expect(find.text(unavailable), findsNothing);
      }
      await tester.tap(find.widgetWithText(ListTile, '11:00-12:00'));
      await tester.pumpAndSettle();
      await _confirmPolicy(tester, visit: false);
      expect(fixture.api.availabilitySpus.toSet(), {7, 8});
      expect(fixture.orders.saved, hasLength(1));
      final saved = fixture.orders.saved.single;
      expect(saved['orderId'], 42);
      expect(saved['timeRange'], 11);
      expect(saved['serviceTime'], _stamp(_day));
      expect(saved['serviceAddress'], 'New address');
      expect(saved.containsKey('packageSkuId'), isFalse);
      expect(saved.containsKey('skuId'), isFalse);
      expect(fixture.orders.paymentOrders, ['42']);
      expect(find.text('Offline payment boundary'), findsOneWidget);
      expect(fixture.api.prohibitedPosts, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('first package respects the build payment switch', (
    tester,
  ) async {
    final fixture = await _open(tester, visit: false, savedAddress: true);
    fixture.api.tabbyAvailable = true;
    await _openSlotPicker(tester);
    await tester.tap(find.widgetWithText(ListTile, '11:00-12:00'));
    await tester.pumpAndSettle();
    await _confirmPolicy(tester, visit: false);

    expect(fixture.orders.saved.single['orderId'], 42);
    if (!AppConfig.tabbyEnabled) {
      expect(fixture.api.tabbyChecks, 0);
      expect(fixture.api.tabbyRequests, isEmpty);
      expect(find.textContaining('Tabby'), findsNothing);
      expect(fixture.orders.paymentOrders, ['42']);
      expect(find.text('Offline payment boundary'), findsOneWidget);
      expect(fixture.api.prohibitedPosts, isEmpty);
      return;
    }
    expect(fixture.orders.paymentOrders, isEmpty);
    await tester.tap(find.text('Pay later with Tabby'));
    await tester.pumpAndSettle();
    expect(fixture.api.tabbyRequests, [
      {'orderId': '42', 'surface': 'app'},
    ]);
    expect(fixture.orders.paymentOrders, isEmpty);
    expect(find.text('pay.tabbyRejected'.tr), findsOneWidget);
    expect(fixture.api.prohibitedPosts, isEmpty);
  });

  testWidgets(
    'fully locked follow-up sends only reference and date/time without fetching addresses',
    (tester) async {
      final fixture = await _open(tester);
      expect(fixture.api.addressReads, 0);
      expect(find.text('confirm.contactHeading'.tr), findsNothing);
      expect(find.textContaining('Cleaning Street'), findsOneWidget);
      expect(find.textContaining('AC Street'), findsOneWidget);
      expect(find.textContaining('Old private contact'), findsNothing);
      await _confirmPolicy(tester);
      expect(fixture.orders.fulfilled, [
        {'orderNo': 'PK-42', 'serviceDate': _stamp(_day), 'timeRange': 11},
      ]);
      expect(fixture.api.addressReads, 0);
      expect(fixture.orders.saved, isEmpty);
      expect(fixture.orders.paymentOrders, isEmpty);
      expect(Get.find<ShellController>().index.value, 2);
      expect(fixture.api.prohibitedPosts, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'mixed locks require a new contact without copying locked customer data',
    (tester) async {
      final detail = _detail(visit: true);
      final unlocked = (detail['packageItems'] as List)[1] as Map;
      for (final key in ['serviceAddress', 'building', 'roomNo']) {
        unlocked.remove(key);
      }
      detail['fulfillmentList'] = [
        {
          'skuId': 302,
          'spuId': 8,
          'scheduleStatus': 2,
          'serviceAddress': 'Cancelled address',
          'firstName': 'Old private contact',
          'phone': '000',
        },
      ];
      final fixture = await _open(tester, detail: detail);
      expect(fixture.api.addressReads, 1);
      expect(find.textContaining('Old private contact'), findsNothing);
      expect(find.textContaining('Cancelled address'), findsNothing);
      await tester.tap(find.text('confirm.bookVisit'.tr).first);
      await tester.pumpAndSettle();
      expect(find.text('flow.needAddress'.tr), findsOneWidget);
      expect(fixture.orders.fulfilled, isEmpty);
      await tester.ensureVisible(find.text('confirm.add'.tr));
      await tester.tap(find.text('confirm.add'.tr));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save new independent address'));
      await tester.pumpAndSettle();
      await _confirmPolicy(tester);
      final payload = fixture.orders.fulfilled.single;
      expect(payload['firstName'], 'New');
      expect(payload['lastName'], 'Customer');
      expect(payload['phone'], '+971501234567');
      expect(payload['serviceAddress'], 'New address');
      expect(payload['building'], 'New tower');
      expect(payload.containsKey('skuId'), isFalse);
      expect(payload.containsKey('packageItemId'), isFalse);
      expect(payload.values, isNot(contains('Old private contact')));
      expect(payload.values, isNot(contains('Cleaning Street')));
      expect(fixture.api.prohibitedPosts, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'visit 3 skips blocked dates and preselects the first open time',
    (tester) async {
      final detail = _detail(visit: true)
        ..['fulfillmentList'] = [
          for (final number in [1, 2])
            for (final service in [7, 8])
              _visitRow(number, service: service, completed: true),
        ];
      final items = detail['packageItems'] as List;
      items[0]['remainingTimes'] = 1;
      items[1]['remainingTimes'] = 0;
      final fixture = await _open(tester, fromDetail: true, detail: detail);
      await tester.tap(find.byKey(const ValueKey('package-visit-schedule')));
      await tester.pumpAndSettle();
      expect(find.text('Schedule Visit 3'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byIcon(Icons.access_time),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      final days = fixture.api.availabilityDates;
      expect(days.first, _stamp(firstPackageBookingDay(laterVisit: true)));
      expect(days.last, _stamp(_day));
      expect(find.text(_stamp(_day)), findsOneWidget);
      expect(find.text('11:00-12:00'), findsOneWidget);
      expect(find.text('checkout.noTimes'.tr), findsNothing);
      expect(fixture.orders.fulfilled, isEmpty);
      expect(fixture.api.prohibitedPosts, isEmpty);
    },
  );

  testWidgets('earliest shared package time can be changed before confirming', (
    tester,
  ) async {
    final fixture = await _open(tester, failure: 'unordered');
    expect(find.text('9:30-10:30'), findsOneWidget);
    await _openSlotPicker(tester);
    expect(find.text('08:00-09:00'), findsNothing);
    await tester.tap(find.widgetWithText(ListTile, '15:00-16:00'));
    await tester.pumpAndSettle();
    expect(find.text('15:00-16:00'), findsOneWidget);
    expect(find.text('confirm.suggestedTime'.tr), findsNothing);
    expect(fixture.orders.fulfilled, isEmpty);
    await _confirmPolicy(tester);
    expect(fixture.orders.fulfilled.single['timeRange'], 1);
  });

  testWidgets('automatic search stops at the last day of the package', (
    tester,
  ) async {
    final end = _stamp(DateTime(_day.year, _day.month, _day.day + 1));
    final detail = _detail(visit: true)..['validUntil'] = '${end}T19:59:59Z';
    final fixture = await _open(tester, detail: detail, failure: 'sold-out');
    expect(fixture.api.availabilityDates.toSet(), {_stamp(_day), end});
    expect(
      find.text('confirm.noPackageTimesByDeadline'.trParams({'date': end})),
      findsOneWidget,
    );
    expect(find.text('confirm.findNextDate'.tr), findsNothing);
    expect(fixture.orders.fulfilled, isEmpty);
  });

  for (final failure in ['throw', 'malformed', 'no-common-slot']) {
    testWidgets('package availability $failure blocks every scheduling write', (
      tester,
    ) async {
      final fixture = await _open(tester, failure: failure);
      if (failure != 'no-common-slot') {
        expect(fixture.api.availabilityDates.toSet(), {_stamp(_day)});
      }
      final message = switch (failure) {
        'throw' => 'One included service is unavailable',
        'malformed' => 'confirm.availabilityFailed'.tr,
        _ => 'confirm.noUpcomingTimes'.trParams({
          'date': _stamp(DateTime(_day.year, _day.month, _day.day + 7)),
        }),
      };
      expect(find.text(message), findsOneWidget);
      expect(
        find.text('confirm.refreshTimes'.tr),
        failure == 'no-common-slot' ? findsNothing : findsOneWidget,
      );
      await tester.tap(find.text('confirm.bookVisit'.tr).first);
      await tester.pumpAndSettle();
      expect(fixture.orders.fulfilled, isEmpty);
      expect(fixture.orders.saved, isEmpty);
      expect(fixture.api.prohibitedPosts, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  for (final invalid in ['expired', 'wrong-status', 'wrong-order-number']) {
    testWidgets('package $invalid fails closed before offering a visit slot', (
      tester,
    ) async {
      final detail = _detail(visit: true);
      if (invalid == 'expired') {
        detail['validUntil'] = _stamp(
          dubaiToday().subtract(const Duration(days: 1)),
        );
      }
      if (invalid == 'wrong-status') detail['orderStatus'] = 0;
      if (invalid == 'wrong-order-number') detail['orderNo'] = 'OTHER-42';
      final fixture = await _open(tester, detail: detail);
      expect(fixture.api.availabilitySpus, isEmpty);
      expect(fixture.api.addressReads, 0);
      await tester.tap(find.text('confirm.bookVisit'.tr).first);
      await tester.pumpAndSettle();
      expect(fixture.orders.fulfilled, isEmpty);
      expect(fixture.api.prohibitedPosts, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('checkout allows the last Dubai service day in the paid order', (
    tester,
  ) async {
    final detail = _detail(visit: true)
      ..['validUntil'] = '${_stamp(_day)}T19:59:59Z';
    final fixture = await _open(tester, detail: detail);
    final deadline = find.byKey(const ValueKey('package-last-service-day'));
    expect(
      tester.widget<Text>(deadline).data,
      'confirm.packageExpiry'.trParams({'date': _stamp(_day)}),
    );
    expect(fixture.api.availabilitySpus, [7, 8]);
    await _confirmPolicy(tester);
    expect(fixture.orders.fulfilled.single['serviceDate'], _stamp(_day));
  });

  testWidgets('checkout rejects an appointment after the paid cutoff', (
    tester,
  ) async {
    final lastDay = _day.subtract(const Duration(days: 1));
    final detail = _detail(visit: true)
      ..['validUntil'] = '${_stamp(lastDay)}T19:59:59Z';
    final fixture = await _open(tester, detail: detail);
    expect(find.text('confirm.packageExpired'.tr), findsOneWidget);
    expect(fixture.api.availabilitySpus, isEmpty);
    expect(fixture.orders.fulfilled, isEmpty);
  });

  testWidgets(
    'checkout respects the latest eligibility before checking slots',
    (tester) async {
      final detail = _detail(visit: true)..['canFulfill'] = false;
      final fixture = await _open(tester, detail: detail);
      expect(find.text('confirm.packageBookingUnavailable'.tr), findsOneWidget);
      expect(fixture.api.availabilitySpus, isEmpty);
      expect(fixture.orders.fulfilled, isEmpty);
    },
  );

  testWidgets(
    'a fresh package quota change clears the old slot before any write',
    (tester) async {
      final fixture = await _open(tester);
      (fixture.api.detail['packageItems'] as List).first['remainingTimes'] = 1;
      await _confirmPolicy(tester);
      expect(find.text('confirm.packageChanged'.tr), findsOneWidget);
      expect(fixture.orders.fulfilled, isEmpty);
      await tester.tap(find.text('confirm.bookVisit'.tr).first);
      await tester.pumpAndSettle();
      expect(find.text('flow.needSlot'.tr), findsOneWidget);
      expect(find.byType(CheckboxListTile), findsNothing);
      expect(fixture.orders.fulfilled, isEmpty);
      expect(fixture.api.detailReads, greaterThanOrEqualTo(3));
      expect(fixture.api.prohibitedPosts, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a replacement time waits for customer confirmation', (
    tester,
  ) async {
    final fixture = await _open(tester);
    fixture.api.failure = 'unordered';
    await _confirmPolicy(tester);
    expect(find.text('confirm.slotChanged'.tr), findsOneWidget);
    expect(find.text('9:30-10:30'), findsOneWidget);
    expect(fixture.orders.fulfilled, isEmpty);
    await _confirmPolicy(tester);
    expect(fixture.orders.fulfilled.single['timeRange'], 3);
  });

  testWidgets(
    'a fresh unavailable slot is rejected and requires choosing again',
    (tester) async {
      final fixture = await _open(tester);
      fixture.api.failure = 'no-common-slot';
      await _confirmPolicy(tester);
      expect(find.text('flow.needSlot'.tr), findsOneWidget);
      expect(fixture.orders.fulfilled, isEmpty);
      expect(fixture.orders.saved, isEmpty);
      expect(fixture.api.prohibitedPosts, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}

DateTime get _day => dubaiToday().add(const Duration(days: 2));
String _stamp(DateTime day) =>
    '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

Future<void> _openSlotPicker(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.byIcon(Icons.access_time),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byIcon(Icons.access_time));
  await tester.pumpAndSettle();
}

Future<void> _confirmPolicy(WidgetTester tester, {bool visit = true}) async {
  final label = (visit ? 'confirm.bookVisit' : 'confirm.paySecure').tr;
  await tester.tap(find.text(label).first);
  await tester.pumpAndSettle();
  final consent = find.byType(CheckboxListTile);
  expect(consent, findsOneWidget);
  await tester.ensureVisible(consent);
  await tester.pumpAndSettle();
  await tester.tap(consent);
  await tester.pumpAndSettle();
  final continuePay = find.byKey(const ValueKey('booking-policy-continue'));
  await tester.ensureVisible(continuePay);
  await tester.pumpAndSettle();
  await tester.tap(continuePay);
  await tester.pumpAndSettle();
}

Future<({_PackageApi api, _Orders orders})> _open(
  WidgetTester tester, {
  bool visit = true,
  bool savedAddress = false,
  bool cartPackage = false,
  bool fromDetail = false,
  String? pushEvent,
  String? pushFulfillmentNo,
  Map<String, dynamic>? detail,
  String? failure,
  Locale locale = const Locale('en'),
  Size screenSize = const Size(390, 844),
}) async {
  tester.view.physicalSize = screenSize;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final store = MemoryStore();
  Get.put<KeyValueStore>(store);
  Get.put(LocaleController(store));
  Get.put(AuthController(store)).session.value = const Session(
    token: 'offline',
    account: 'fixture@example.test',
    userId: '1',
  );
  final api = Get.put<ApiClient>(
    _PackageApi(
      detail ?? _detail(visit: visit),
      failure: failure,
      requireFutureDate: fromDetail || pushEvent != null,
    ),
  ) as _PackageApi;
  final book = Get.put<AddressBook>(_Book(store, api));
  final orders = Get.put<OrderRepository>(
    _Orders(api, updateVisits: fromDetail),
  ) as _Orders;
  if (cartPackage) {
    final cart = Get.put(CartRepository(api, eagerLoad: false));
    await cart.load();
  }
  Get.put(ShellController());
  await tester.pumpWidget(
    GetMaterialApp(
      theme: AppTheme.light,
      translations: AppTranslations(),
      locale: locale,
      supportedLocales: const [Locale('en'), Locale('zh'), Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const Scaffold(body: Text('Offline shell fixture')),
      getPages: [
        GetPage(name: AppRoutes.confirm, page: () => const OrderConfirmPage()),
        GetPage(
          name: AppRoutes.bookingDetail,
          page: () => const BookingDetailPage(),
        ),
        GetPage(
          name: AppRoutes.pay,
          page: () => const Scaffold(body: Text('Offline payment boundary')),
        ),
        GetPage(
          name: AppRoutes.addressForm,
          page: () => Scaffold(
            body: FilledButton(
              onPressed: () {
                book.saved.assignAll([_newAddress]);
                book.selectedId.value = _newAddress.id;
                Get.back(result: true);
              },
              child: const Text('Save new independent address'),
            ),
          ),
        ),
      ],
    ),
  );
  await tester.pumpAndSettle();
  if (savedAddress) {
    book.saved.assignAll([_newAddress]);
    book.selectedId.value = _newAddress.id;
  }
  // Ignore account-wide address initialization; this regression measures reads
  // caused by this confirmation and its completion refresh only.
  api.addressReads = 0;
  if (pushEvent != null) {
    await tester.runAsync(() async {
      unawaited(
        openPushOrder(
          PushOrderLink(
            orderNo: 'PK-42',
            isPackage: true,
            event: pushEvent,
            notificationId: '1',
            fulfillmentNo: pushFulfillmentNo,
          ),
        ),
      );
      // The push callback performs authentication and an asynchronous lookup
      // before scheduling the navigator's first frame.
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
    expect(api.detailReads, 1);
    expect(find.byType(BookingDetailPage), findsOneWidget);
    return (api: api, orders: orders);
  }
  if (fromDetail) {
    unawaited(
      Get.toNamed(
        AppRoutes.bookingDetail,
        arguments: RemoteOrder.listFrom([api.detail]).single,
      )!,
    );
    await tester.pumpAndSettle();
    return (api: api, orders: orders);
  }
  unawaited(
    Get.toNamed(
      AppRoutes.confirm,
      arguments: CheckoutDraft(
        mode: cartPackage ? 'cartPackageSchedule' : 'pay',
        title: 'Home care package',
        spuId: '7',
        orderId: cartPackage ? null : '42',
        cartItemId: cartPackage ? 'cart-package' : null,
        subtotal: visit ? null : 100,
        tax: visit ? null : 7,
        total: visit ? null : 107,
        serviceDay: _day,
        timeRange: cartPackage ? null : 11,
        skuDetail: {
          'packageMode': true,
          'packageId': '12',
          if (cartPackage)
            'packageSelections': _cartPackage['packageSelections'],
          if (visit) 'packageVisit': true,
          if (visit) 'orderNo': 'PK-42',
        },
      ),
    )!,
  );
  await tester.pumpAndSettle();
  return (api: api, orders: orders);
}

const _newAddress = SavedAddress(
  id: '9',
  label: 'home',
  title: 'New community',
  line: 'New address',
  building: 'New tower',
  unit: '999',
  firstName: 'New',
  lastName: 'Customer',
  phone: '501234567',
  access: 'New access note',
  placeId: 'new-place',
);

const _cartPackage = {
  'cartItemId': 'cart-package',
  'packageId': 12,
  'orderType': 2,
  'productName': 'Home care package',
  'amountWithoutTax': 100,
  'amountWithTax': 107,
  'packageSelections': [
    {'packageItemId': 1, 'spuId': 7, 'skuId': 201},
  ],
};

Map<String, dynamic> _detail({required bool visit}) => {
  'orderId': 42,
  'orderNo': 'PK-42',
  'packageOrder': true,
  'orderType': 2,
  'statusName': visit ? 'Confirmed' : 'Unpaid',
  'statusNameI18n': visit
      ? {'en': 'Confirmed', 'zh': '已确认'}
      : {'en': 'Unpaid', 'zh': '未支付'},
  'packageId': 12,
  'validUntil': '2099-12-31',
  'packageSnapshot': {
    'packageId': 12,
    'items': [
      {
        'packageItemId': 1,
        'bindType': 1,
        'spuId': 7,
        'chosenSkuId': 201,
        'redeemTimes': 3,
        'spuNameI18n': {'en': 'Cleaning'},
        'specs': [
          {
            'specTypeNameI18n': {'en': 'Home size'},
            'specValueNameI18n': {'en': '2 bedrooms'},
          },
        ],
      },
      {
        'packageItemId': 2,
        'bindType': 2,
        'spuId': 8,
        'skuId': 302,
        'redeemTimes': 2,
        'spuNameI18n': {'en': 'AC service'},
      },
    ],
  },
  'packageItems': [
    {
      'bindType': 1,
      'spuId': 7,
      'skuId': null,
      'redeemTimes': 3,
      'remainingTimes': 2,
      'spuNameI18n': {'en': 'Cleaning'},
      'serviceAddress': 'Cleaning Street',
      'building': 'Villa 1',
      'roomNo': 'A',
      'firstName': 'Old private contact',
      'phone': '000',
    },
    {
      'bindType': 2,
      'spuId': 8,
      'skuId': 302,
      'redeemTimes': 2,
      'remainingTimes': 1,
      'spuNameI18n': {'en': 'AC service'},
      'serviceAddress': 'AC Street',
      'building': 'Tower 2',
      'roomNo': 'B',
    },
    {'bindType': 2, 'spuId': 9, 'skuId': 303, 'remainingTimes': 0},
  ],
};

class _Book extends AddressBook {
  _Book(super.store, this.api);
  final _PackageApi api;
  @override
  Future<void> syncRemote() async {
    await api.get('/client/address/list');
  }
}

PackageVisitPlan _visitPlan(Map<String, dynamic> detail) => PackageVisitPlan(
  OrderReceipt.fromMap(detail, RemoteOrder.listFrom([detail]).single),
  detail,
);

Map<String, dynamic> _visitRow(
  int seq, {
  required int service,
  bool completed = false,
  bool cancelled = false,
}) => {
  'seqNo': seq,
  'spuId': service,
  'skuId': service == 7 ? 201 : 302,
  'fulfillmentNo': 'PK-42-${service == 7 ? 'SPU7' : 'SKU302'}-N$seq',
  'scheduleStatus': cancelled ? 2 : 1,
  'serviceStatus': completed ? 2 : 0,
  'spuNameI18n': {'en': service == 7 ? 'Cleaning' : 'AC service'},
};

class _Orders extends OrderRepository {
  _Orders(this.api, {required this.updateVisits}) : super(api);
  final _PackageApi api;
  final bool updateVisits;
  final saved = <Map<String, dynamic>>[];
  final fulfilled = <Map<String, dynamic>>[];
  final paymentOrders = <String>[];
  @override
  Future<void> saveVisit(Map<String, dynamic> payload) async {
    saved.add(Map.of(payload));
  }

  @override
  Future<void> fulfillPackage(Map<String, dynamic> payload) async {
    fulfilled.add(Map.of(payload));
    if (!updateVisits) return;
    final detail = withPackageOrderView(api.detail);
    final history = detail['fulfillmentList'] as List;
    for (final row in detail['packageItems'] as List) {
      if (row['remainingTimes'] <= 0) continue;
      row['remainingTimes']--;
      history.add(_visitRow(fulfilled.length + 1, service: row['spuId']));
    }
  }

  @override
  Future<PaymentLaunch> startPay(
    String orderId, {
    bool zeroPrice = false,
  }) async {
    paymentOrders.add(orderId);
    return PaymentLaunch(
      clientSecret: 'offline_secret',
      orderId: orderId,
      amount: 107,
    );
  }
}

class _PackageApi extends ApiClient {
  _PackageApi(this.detail, {this.failure, this.requireFutureDate = false});
  final bool requireFutureDate;
  Map<String, dynamic> detail;
  String? failure;
  int addressReads = 0;
  int detailReads = 0;
  int refundChecks = 0;
  final availabilitySpus = <int>[];
  final availabilityDates = <String>[];
  final prohibitedPosts = <String>[];
  final tabbyRequests = <Map<String, dynamic>>[];
  final rescheduledVisits = <Map<String, dynamic>>[];
  final cartWrites = <({String path, Map<String, dynamic> body})>[];
  bool tabbyAvailable = false;
  int tabbyChecks = 0;

  @override
  Future<dynamic> getForSession(
    String path, {
    Map<String, dynamic>? query,
    required Session session,
    required int revision,
  }) async {
    expect(session.userId, '1');
    if (path == '/client/payment/tabby/availability') {
      tabbyChecks++;
      expect(query, {'orderId': '42'});
      return {'available': tabbyAvailable, 'active': false};
    }
    return get(path, query: query);
  }

  @override
  Future<dynamic> postForSession(
    String path,
    Map<String, dynamic> body, {
    required Session session,
    required int revision,
  }) async {
    if (path == '/client/payment/tabby/session') {
      expect(session.userId, '1');
      tabbyRequests.add(body);
      return {'status': 'rejected'};
    }
    return post(path, body);
  }

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    if (path == '/client/cart/list') return [_cartPackage];
    if (path == '/client/package/detail/12') {
      return {
        'id': 12,
        'items': [
          {
            'packageItemId': 1,
            'bindType': 1,
            'spuId': 7,
            'redeemTimes': 3,
            'skuOptions': [
              {'skuId': 201},
              {'skuId': 202},
            ],
          },
          {
            'packageItemId': 2,
            'bindType': 2,
            'spuId': 8,
            'redeemTimes': 2,
            'skuId': 302,
          },
        ],
      };
    }
    if (path == '/client/address/list') {
      addressReads++;
      return [];
    }
    if (path == '/client/order/refund-check') {
      refundChecks++;
      return {'canReschedule': false};
    }
    if (path == '/client/order/detail') {
      detailReads++;
      expect(
        query,
        anyOf({'orderId': 42}, {'orderNo': 'PK-42'}, {'orderNo': 'HX-42'}),
      );
      return jsonDecode(jsonEncode(detail));
    }
    if (path == '/client/product/availableSelectTime') {
      final spu = query!['spuId'] as int;
      availabilitySpus.add(spu);
      availabilityDates.add(query['serviceTime'] as String);
      if (failure == 'sold-out') return [];
      if ((requireFutureDate || failure == 'no-common-slot') &&
          query['serviceTime'] != _stamp(_day)) {
        return [];
      }
      if (failure == 'unordered') {
        return [
          {'time': '15:00-16:00', 'timeRange': 1, 'available': true},
          {'time': '08:00-09:00', 'timeRange': 2, 'available': spu == 7},
          {'time': '9:30-10:30', 'timeRange': 3, 'available': true},
        ];
      }
      expect(query['serviceTime'], _stamp(_day));
      if (spu == 8 && failure == 'throw') {
        throw ApiException('One included service is unavailable');
      }
      if (spu == 8 && failure == 'malformed') return {'unexpected': []};
      if (spu == 8 && failure == 'no-common-slot') {
        return [
          {'time': '14:00-15:00', 'timeRange': 14, 'available': true},
        ];
      }
      return spu == 7
          ? [
              {'time': '11:00-12:00', 'timeRange': 11, 'avaiable': 1},
              {'time': '12:00-13:00', 'timeRange': 12, 'available': true},
              {'time': '13:00-14:00', 'timeRange': 13, 'available': true},
            ]
          : [
              {'time': '11:00–12:00', 'timeRange': 11, 'available': true},
              {'time': '12:00-13:00', 'timeRange': 12, 'available': false},
              {'time': '14:00-15:00', 'timeRange': 14, 'available': true},
            ];
    }
    throw StateError('Unexpected offline GET $path');
  }

  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    if (path == '/client/cart/add' || path == '/client/cart/delete') {
      cartWrites.add((path: path, body: Map.of(body)));
      if (path.endsWith('/delete')) return true;
      return {..._cartPackage, ...body, 'cartItemId': 'scheduled-package'};
    }
    if (path == '/client/order/package/fulfillment/reschedule') {
      rescheduledVisits.add(Map.of(body));
      if (failure == 'stale-reschedule') return true;
      final visits = detail['fulfillmentList'] as List;
      final visit = visits.singleWhere(
        (row) => row['fulfillmentNo'] == body['fulfillmentNo'],
      );
      visit['serviceStatus'] = 0;
      visit['serviceDate'] = body['serviceDate'];
      visit['timeRange'] = body['timeRange'];
      visit['serviceDateTime'] = '${body['serviceDate']} 11:00-12:00';
      return true;
    }
    prohibitedPosts.add(path);
    throw StateError('Production writes are prohibited in this test: $path');
  }
}
