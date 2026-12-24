import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/account/support_content_page.dart';
import 'package:hourx_app/features/address/address_book.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/booking/booking_store.dart';
import 'package:hourx_app/features/commerce/cart_repository.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/notifications/customer_push.dart';
import 'package:hourx_app/features/orders/order_repository.dart';
import 'package:hourx_app/features/orders/booking_detail_page.dart';
import 'package:hourx_app/features/orders/orders_page.dart';
import 'package:hourx_app/features/shell/shell_controller.dart';
import 'package:hourx_app/features/shell/shell_page.dart';

const _captureKey = ValueKey('account-ui-preview');
const _fullCaptureKey = ValueKey('account-ui-full-preview');
const _writePreviews = bool.fromEnvironment('UPDATE_UI_PREVIEWS');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await (FontLoader(
      'Manrope',
    )..addFont(rootBundle.load('assets/fonts/Manrope.ttf'))).load();
    if (_writePreviews) {
      await (FontLoader(
        'Inter',
      )..addFont(rootBundle.load('assets/fonts/InterLatin.ttf'))).load();
    }
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  setUp(() => Get.testMode = true);
  tearDown(Get.reset);

  for (final page in [(1, 'cart'), (2, 'orders'), (3, 'profile')]) {
    for (final language in ['en', 'zh', 'ar']) {
      for (final width in [320.0, 390.0]) {
        testWidgets('${page.$2} fits $width px in $language', (tester) async {
          await _pumpPage(
            tester,
            index: page.$1,
            language: language,
            width: width,
          );
          expect(tester.takeException(), isNull);
          if (_writePreviews && width == 390 && language == 'en') {
            await _savePreview(tester, page.$2);
          }
          // Check the lower menus/summary as well as the first screen.
          final scrollable = find.byType(Scrollable).first;
          await tester.drag(scrollable, const Offset(0, -480));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          if (_writePreviews &&
              width == 390 &&
              language == 'en' &&
              page.$2 == 'cart') {
            await _savePreview(tester, 'cart-summary');
          }
        });
      }
    }
  }

  testWidgets('cart selection and removal update the checkout total', (
    tester,
  ) async {
    await _pumpPage(tester, index: 1);
    final cart = Get.find<CartRepository>();
    expect(cart.selected, {'sofa', 'ac'});
    expect(find.text('AED 540.00'), findsWidgets);
    final cartScroll = find.byType(Scrollable).first;
    expect(find.text('2 service(s) selected'), findsOneWidget);

    final sofaTitle = find.text('Sofa, carpet and mattress cleaning');
    await tester.scrollUntilVisible(sofaTitle, -200, scrollable: cartScroll);
    final sofaCard = find
        .ancestor(of: sofaTitle, matching: find.byType(Material))
        .first;
    final sofaCheck = find.descendant(
      of: sofaCard,
      matching: find.byIcon(Icons.check),
    );
    await tester.ensureVisible(sofaCheck);
    await tester.pumpAndSettle();
    await tester.tap(sofaCheck);
    await tester.pumpAndSettle();
    expect(cart.selected, {'ac'});
    expect(find.text('AED 540.00'), findsNothing);
    expect(find.text('AED 340.00'), findsWidgets);

    final selectAll = find.byIcon(Icons.remove).last;
    await tester.ensureVisible(selectAll);
    await tester.pumpAndSettle();
    await tester.tap(selectAll);
    await tester.pumpAndSettle();
    expect(cart.selected, {'sofa', 'ac'});
    final removeSofa = find.descendant(
      of: sofaCard,
      matching: find.byTooltip('cart.remove'.tr),
    );
    await tester.ensureVisible(removeSofa);
    await tester.pumpAndSettle();
    await tester.tap(removeSofa);
    await tester.pumpAndSettle();
    expect(cart.items, hasLength(2));
    await tester.tap(find.widgetWithText(FilledButton, 'cart.remove'.tr));
    await tester.pumpAndSettle();
    expect(cart.items.single.id, 'ac');
    expect(cart.selected, {'ac'});

    final checkout = find.text('cart.checkout'.tr);
    await tester.ensureVisible(checkout);
    await tester.pumpAndSettle();
    await tester.tap(checkout);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Within 3 hours before the service starts',
        skipOffstage: false,
      ),
      findsOneWidget,
    );
    expect(find.text('cart.confirm'.tr), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'cart keeps checkout and long service names usable with large text',
    (tester) async {
      await _pumpPage(tester, index: 1, width: 320, textScale: 2);
      expect(tester.takeException(), isNull);
      expect(find.text('cart.checkout'.tr), findsOneWidget);
      final checkoutRect = tester.getRect(find.text('cart.checkout'.tr));
      expect(checkoutRect.bottom, lessThanOrEqualTo(844));
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(Get.find<CartRepository>().selected, {'sofa', 'ac'});
    },
  );

  testWidgets(
    'active and history cards hide the address but pass it to details',
    (tester) async {
      await _pumpPage(tester, index: 2);
      const address = 'Dubai Marina, Apartment 1204';
      expect(find.text('Sofa, carpet and mattress cleaning'), findsOneWidget);
      expect(find.text('Deep cleaning'), findsNothing);
      expect(find.textContaining(address), findsNothing);
      expect(find.byIcon(Icons.location_on_outlined), findsNothing);
      await tester.tap(find.text('orders.history'.tr));
      await tester.pumpAndSettle();
      expect(find.text('Deep cleaning'), findsOneWidget);
      expect(find.textContaining(address), findsNothing);
      expect(find.byIcon(Icons.location_on_outlined), findsNothing);
      expect(find.text('orders.rebook'.tr), findsWidgets);
      await tester.tap(find.text('bookings.view'.tr).first);
      await tester.pumpAndSettle();
      expect(find.text('Booking destination'), findsOneWidget);
      expect((Get.arguments as RemoteOrder).id, 'HX20240418002');
      expect((Get.arguments as RemoteOrder).address, address);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'history search keeps localized matches and hides cancellations',
    (tester) async {
      await _pumpPage(tester, index: 2);
      await tester.tap(find.text('orders.history'.tr));
      await tester.pumpAndSettle();
      expect(find.text('Deep cleaning'), findsOneWidget);
      expect(find.text('AC annual maintenance plan'), findsNothing);

      await tester.enterText(find.byType(TextField), '深度清洁');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(find.text('Deep cleaning'), findsOneWidget);
      expect(find.text('AC annual maintenance plan'), findsNothing);

      await tester.enterText(find.byType(TextField), 'HX20240415003');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.text('AC annual maintenance plan'), findsNothing);
      expect(find.text('orders.none'.tr), findsOneWidget);
    },
  );

  testWidgets(
    'profile preserves personal, address, payment and notification panels',
    (tester) async {
      await _pumpPage(tester, index: 3);
      expect(find.text('Alex Morgan'), findsOneWidget);
      await tester.tap(find.text('account.personal'.tr));
      await tester.pumpAndSettle();
      expect(find.text('account.editProfile'.tr), findsOneWidget);
      await tester.tap(find.text('account.personal'.tr));
      await tester.pumpAndSettle();
      await tester.tap(find.text('account.addresses'.tr));
      await tester.pumpAndSettle();
      expect(find.text('account.manageAddresses'.tr), findsOneWidget);
      await tester.tap(find.text('account.addresses'.tr));
      await tester.pumpAndSettle();
      await tester.tap(find.text('account.payment'.tr));
      await tester.pumpAndSettle();
      expect(find.text('Visa ···· 4242'), findsOneWidget);
      await tester.tap(find.text('account.payment'.tr));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('account.updatesTitle'.tr));
      await tester.tap(find.text('account.updatesTitle'.tr));
      await tester.pumpAndSettle();
      expect(find.text('push.unavailable'.tr), findsOneWidget);
      expect(find.byType(SwitchListTile), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('unpaid orders remain visible with the continue action', (
    tester,
  ) async {
    await _pumpPage(tester, index: 2);
    Get.find<OrdersController>().remote.assignAll(const [
      RemoteOrder(
        id: 'UNPAID1',
        title: 'Unpaid booking',
        status: 'Unpaid',
        statusCode: 0,
        amount: 'AED 200',
        when: '',
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Unpaid booking'), findsOneWidget);
    expect(find.text('orders.continue'.tr), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'phone sign-in keeps the profile phone out of the email and name',
    (tester) async {
      const phone = '+971501239876';
      await _pumpPage(
        tester,
        index: 3,
        apiClient: _PhoneProfileApi(),
        session: const Session(
          token: 'phone-login',
          account: phone,
          username: phone,
        ),
      );
      await tester.tap(find.text('account.personal'.tr));
      await tester.pumpAndSettle();
      expect(find.text('account.bannerName'.tr), findsOneWidget);
      expect(find.text('+971****9876'), findsNWidgets(2));
      expect(find.text('account.notProvided'.tr), findsNWidgets(2));
      expect(find.text(phone), findsNothing);

      await tester.tap(find.text('account.editProfile'.tr));
      await tester.pumpAndSettle();
      final fields = tester.widgetList<EditableText>(find.byType(EditableText));
      expect(fields.map((field) => field.controller.text), ['', phone, '']);
    },
  );

  testWidgets('old profile response cannot replace a new signed-in account', (
    tester,
  ) async {
    final api = _DelayedProfileApi();
    await _pumpPage(tester, index: 3, apiClient: api);
    final auth = Get.find<AuthController>();
    await auth.adopt(
      const Session(token: 'bob', account: 'bob@example.com', username: 'Bob'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bob'), findsOneWidget);
    api.first.complete({
      'name': 'Previous account private name',
      'email': 'alice-private@example.com',
    });
    await tester.pumpAndSettle();
    expect(find.text('Previous account private name'), findsNothing);
    expect(find.text('Bob'), findsOneWidget);
    await auth.logout();
    await tester.pumpAndSettle();
    expect(find.text('Bob'), findsNothing);
    expect(find.text('account.guest'.tr), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'reschedule loads first date and rejects a late previous-date response',
    (tester) async {
      final api = _SlotsApi();
      await _pumpPage(
        tester,
        index: 2,
        apiClient: api,
        realBookingDetail: true,
        width: 320,
        textScale: 1.4,
      );
      await _openRescheduleSheet(tester);
      expect(api.slotCalls, 1);
      final date = find.byKey(const ValueKey('reschedule-date'));
      final time = find.byKey(const ValueKey('reschedule-time'));
      final submit = find.widgetWithText(
        HourxButton,
        'orders.confirmReschedule'.tr,
      );
      expect(tester.widget<HourxButton>(submit).onPressed, isNull);
      expect(tester.widget<ListView>(date).scrollDirection, Axis.horizontal);
      expect(tester.getSize(date).height, greaterThanOrEqualTo(44));
      final tomorrow = DateTime.parse(api.firstDay!)
          .add(const Duration(days: 1));
      final tomorrowStamp = tomorrow.toIso8601String().split('T').first;
      final dateChip = find.descendant(
        of: date,
        matching: find.byKey(ValueKey('reschedule-day-$tomorrowStamp')),
      );
      await tester.tap(dateChip);
      await tester.pump(const Duration(milliseconds: 100));
      expect(api.slotCalls, 2);
      api.second.complete([
        {'time': '14:00-16:00', 'timeRange': 2, 'available': true},
      ]);
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        tester.getRect(time).top,
        greaterThan(tester.getRect(date).bottom),
      );
      final slot = find.descendant(
        of: time,
        matching: find.widgetWithText(ChoiceChip, '14:00-16:00'),
      );
      expect(slot, findsOneWidget);
      api.first.complete([
        {'time': '09:00-11:00', 'timeRange': 1, 'available': true},
      ]);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('09:00-11:00'), findsNothing);
      await tester.tap(slot);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.widget<ChoiceChip>(slot).selected, isTrue);
      if (_writePreviews) {
        await _savePreview(tester, 'reschedule', fullApp: true);
      }
      await tester.tap(submit);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(api.rescheduled, {
        'orderNo': 'HX20240421001',
        'serviceTime': tomorrowStamp,
        'timeRange': 2,
      });
      final message = find.byKey(const ValueKey('reschedule-success'));
      expect(message, findsOneWidget);
      expect(find.byKey(const ValueKey('reschedule-footer')), findsNothing);
      final updated = find.byKey(
        const ValueKey('reschedule-success-appointment'),
      );
      expect(tester.widget<Text>(updated).data, contains('14:00–16:00'));
      expect(tester.widget<Text>(updated).data, contains('flow.dubaiTime'.tr));
      expect(
        tester.widget<Text>(updated).data,
        contains(
          MaterialLocalizations.of(tester.element(updated))
              .formatFullDate(tomorrow),
        ),
      );
      // The source card may be removed by an order list refresh while the result is open.
      Get.find<OrdersController>().remote.clear();
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('reschedule-view-updated')));
      await tester.pumpAndSettle();
      expect(find.byType(BookingDetailPage), findsOneWidget);
      expect(
        find.byKey(const ValueKey('updated-booking-appointment')),
        findsOneWidget,
      );
      expect(api.mutationCalls, 1);
      await tester.tap(find.text('receipt.backToBookings'.tr));
      await tester.pumpAndSettle();
      expect(find.byType(BookingDetailPage), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a failed reschedule stays editable and only confirmed success refreshes',
    (tester) async {
      final api = _SlotsApi()..mutation = Completer<void>();
      await _pumpPage(
        tester,
        index: 2,
        apiClient: api,
        realBookingDetail: true,
      );
      await _openRescheduleSheet(tester);
      api.first.complete([]);
      await tester.pump();
      api.second.complete([
        {'time': '14:00-16:00', 'timeRange': 2, 'available': true},
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final slot = find.widgetWithText(ChoiceChip, '14:00-16:00');
      await tester.tap(slot);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final submit = find.widgetWithText(
        HourxButton,
        'orders.confirmReschedule'.tr,
      );
      await tester.tap(submit);
      await tester.pump(const Duration(milliseconds: 100));
      expect(api.mutationCalls, 1);
      expect(find.byKey(const ValueKey('reschedule-footer')), findsOneWidget);
      expect(find.byKey(const ValueKey('reschedule-success')), findsNothing);
      api.mutation!.completeError(
        ApiException('This time is no longer available'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('This time is no longer available'), findsOneWidget);
      expect(slot.hitTestable(), findsOneWidget);
      expect(find.byKey(const ValueKey('reschedule-success')), findsNothing);

      api.mutation = null;
      api.detailFails = true;
      await tester.tap(submit);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byKey(const ValueKey('reschedule-view-updated')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.text('orders.rescheduleSavedRefreshFailed'.tr),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('updated-booking-appointment')),
        findsOneWidget,
      );
      expect(api.mutationCalls, 2);
      api.detailFails = false;
      api.staleDetails = 1;
      final retry = find.byKey(const ValueKey('reschedule-detail-retry'));
      await tester.tap(retry);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.text('orders.rescheduleSavedRefreshFailed'.tr),
        findsOneWidget,
      );
      expect(find.textContaining('25 Oct 2026'), findsNothing);
      await tester.tap(retry);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('orders.rescheduleSavedRefreshFailed'.tr), findsNothing);
      expect(api.mutationCalls, 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('reschedule calendar and pinned submit work with many slots', (
    tester,
  ) async {
    final api = _SlotsApi();
    await _pumpPage(
      tester,
      index: 2,
      apiClient: api,
      width: 320,
      textScale: 1.4,
    );
    await _openRescheduleSheet(tester);
    expect(api.slotCalls, 1);
    api.first.complete([]);
    await tester.pump(const Duration(milliseconds: 100));
    expect(api.slotCalls, 2);
    expect(find.text('orders.noSlots'.tr), findsNothing);

    final firstDay = DateTime.parse(api.firstDay!);
    final laterDay = firstDay.add(const Duration(days: 12));
    final laterStamp = laterDay.toIso8601String().split('T').first;
    await tester.tap(find.byKey(const ValueKey('reschedule-calendar')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final picker = find.byType(DatePickerDialog);
    final localizations = MaterialLocalizations.of(tester.element(picker));
    if (laterDay.month != firstDay.month) {
      await tester.tap(find.byTooltip(localizations.nextMonthTooltip));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }
    await tester.tap(
      find.descendant(of: picker, matching: find.text('${laterDay.day}')),
    );
    await tester.pump();
    await tester.tap(find.text(localizations.okButtonLabel));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(api.slotCalls, 3);
    final selectedDay = find.byKey(ValueKey('reschedule-day-$laterStamp'));
    expect(selectedDay.hitTestable(), findsOneWidget);
    expect(tester.widget<ChoiceChip>(selectedDay).selected, isTrue);

    api.second.complete([
      for (var hour = 8; hour <= 21; hour++)
        for (final minute in ['00', '30'])
          {
            'time': '${hour.toString().padLeft(2, '0')}:$minute',
            'timeRange': hour * 100 + int.parse(minute),
            'available': true,
          },
    ]);
    await tester.pump(const Duration(milliseconds: 100));
    final footer = find.byKey(const ValueKey('reschedule-footer'));
    final submit = find.widgetWithText(
      HourxButton,
      'orders.confirmReschedule'.tr,
    );
    expect(submit.hitTestable(), findsOneWidget);
    expect(tester.widget<HourxButton>(submit).onPressed, isNull);
    final footerBottom = tester.getRect(footer).bottom;
    if (_writePreviews) {
      await tester.tap(find.widgetWithText(ChoiceChip, '08:00'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await _savePreview(tester, 'reschedule-slots', fullApp: true);
    }
    final lastSlot = find.widgetWithText(ChoiceChip, '21:30');
    expect(lastSlot.hitTestable(), findsNothing);
    final scrollable = find
        .descendant(
          of: find.byKey(const ValueKey('reschedule-content')),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(lastSlot, 160, scrollable: scrollable);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getRect(footer).bottom, footerBottom);
    expect(submit.hitTestable(), findsOneWidget);
    await tester.tap(lastSlot);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.widget<ChoiceChip>(lastSlot).selected, isTrue);
    expect(
      find.descendant(of: footer, matching: find.textContaining('21:30')),
      findsOneWidget,
    );
    await tester.tap(submit);
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    expect(api.rescheduled?['serviceTime'], laterStamp);
    expect(api.rescheduled?['timeRange'], 2130);
    expect(tester.takeException(), isNull);
  });

  testWidgets('package visit summary and action are readable at 320 px', (
    tester,
  ) async {
    await _pumpPage(
      tester,
      index: 2,
      realBookingDetail: true,
      apiClient: _PackageLayoutApi(),
      width: 320,
      textScale: 1.6,
    );
    unawaited(
      Get.toNamed<void>(
        AppRoutes.bookingDetail,
        arguments: const RemoteOrder(
          id: 'PK202611270001',
          title: 'Massage + Maid Service',
          status: 'Confirmed',
          statusCode: 1,
          amount: 'AED 470.00',
          when: '',
          isPackage: true,
          orderId: '321',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('receipt.backToBookings'.tr), findsOneWidget);
    expect(find.text('HOURX HOME SERVICES'), findsOneWidget);
    final summary = find.text('Your package includes 3 visits.');
    final action = find.byKey(const ValueKey('package-visit-schedule'));
    final details = find.byType(ListView).last;
    final scrollable = find
        .descendant(of: details, matching: find.byType(Scrollable))
        .first;
    final count = find.text('3 total · 2 left');
    await tester.scrollUntilVisible(count, 100, scrollable: scrollable);
    expect(count, findsOneWidget);
    await tester.scrollUntilVisible(action, 100, scrollable: scrollable);
    await tester.pumpAndSettle();
    expect(find.text('Schedule Visit 2'), findsOneWidget);
    expect(find.text('fulfillment.eachVisitIncludes'.tr), findsOneWidget);
    expect(
      tester.getRect(action).top,
      greaterThan(tester.getRect(summary).bottom),
    );
    expect(tester.getSize(action).height, greaterThanOrEqualTo(44));
    final visitStatus = find.byKey(const ValueKey('visit-1-status'));
    final visitToggle = find.byKey(const ValueKey('visit-1-toggle'));
    await tester.scrollUntilVisible(visitToggle, 150, scrollable: scrollable);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: visitStatus,
        matching: find.text('fulfillment.completed'.tr),
      ),
      findsOneWidget,
    );
    await tester.tap(visitToggle);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.textContaining('Test Center Long Service Location'),
      150,
      scrollable: scrollable,
    );
    expect(tester.takeException(), isNull);
    if (_writePreviews) {
      await tester.scrollUntilVisible(action, -150, scrollable: scrollable);
      await tester.pumpAndSettle();
      await _savePreview(tester, 'package-visit-layout', fullApp: true);
    }
  });

  testWidgets('open booking detail hides previous account data after logout', (
    tester,
  ) async {
    await _pumpPage(tester, index: 2, realBookingDetail: true);
    await tester.scrollUntilVisible(
      find.text('bookings.view'.tr),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('bookings.view'.tr));
    await tester.pumpAndSettle();
    expect(find.text('Sofa, carpet and mattress cleaning'), findsOneWidget);
    await Get.find<AuthController>().logout();
    await tester.pumpAndSettle();
    expect(find.text('Sofa, carpet and mattress cleaning'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'remote receipt shows customer booking facts and amounts without provider identity',
    (tester) async {
      await _pumpPage(tester, index: 2, realBookingDetail: true);
      await tester.scrollUntilVisible(
        find.text('bookings.view'.tr),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('bookings.view'.tr));
      await tester.pumpAndSettle();
      expect(find.text('HX20240421001'), findsOneWidget);
      expect(find.text('Fabric: 3-seat sofa'), findsOneWidget);
      expect(find.text('Cushions × 2'), findsOneWidget);
      if (_writePreviews) {
        await _savePreview(tester, 'order-detail', fullApp: true);
      }
      await tester.scrollUntilVisible(
        find.text('Dubai Marina, Apartment 1204'),
        140,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Marina Home Services'), findsNothing);
      expect(find.text('Service provider'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Visa ···· 4242'),
        140,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('AED 190.48'), findsOneWidget);
      expect(find.text('AED 9.52'), findsOneWidget);
      expect(find.text('Visa ···· 4242'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('receipt ignores a late response after logout', (tester) async {
    final api = _DelayedDetailApi();
    await _pumpPage(tester, index: 2, realBookingDetail: true, apiClient: api);
    await tester.scrollUntilVisible(
      find.text('bookings.view'.tr),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('bookings.view'.tr));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await Get.find<AuthController>().logout();
    await tester.pumpAndSettle();
    api.detail.complete(_receiptData('HX20240421001'));
    await tester.pumpAndSettle();
    expect(find.text('Marina Home Services'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ordinary booking shows the verified service stage on refresh', (
    tester,
  ) async {
    final api = _ServiceProgressApi();
    await _pumpPage(
      tester,
      index: 2,
      width: 320,
      realBookingDetail: true,
      apiClient: api,
    );
    final push = Get.put<CustomerPush>(
      _ForegroundCustomerPush(),
    ) as _ForegroundCustomerPush;
    await tester.scrollUntilVisible(
      find.text('bookings.view'.tr),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('bookings.view'.tr));
    await tester.pumpAndSettle();
    final accepted = find.text('fulfillment.accepted'.tr);
    expect(accepted.hitTestable(), findsOneWidget);
    expect(find.text('fulfillment.departed'.tr), findsNothing);
    expect(find.text('fulfillment.arrived'.tr), findsNothing);

    final refresh = tester.widget<RefreshIndicator>(
      find.byType(RefreshIndicator),
    );
    api.stage = 3;
    await refresh.onRefresh();
    await tester.pumpAndSettle();
    expect(
      find.text('Status: ${'fulfillment.departed'.tr}').hitTestable(),
      findsOneWidget,
    );
    expect(find.textContaining('11:15 AM'), findsNothing);
    expect(find.text('fulfillment.arrived'.tr), findsNothing);

    api.stage = 1;
    push.add('unrelated-order');
    await tester.pumpAndSettle();
    expect(find.text('fulfillment.arrived'.tr), findsNothing);

    push.add('HX20240421001');
    await tester.pumpAndSettle();
    expect(
      find.text('Status: ${'fulfillment.arrived'.tr}').hitTestable(),
      findsOneWidget,
    );
    expect(find.textContaining('11:45 AM'), findsNothing);
    expect(find.textContaining('11:15 AM'), findsNothing);
    expect(find.text('fulfillment.departed'.tr), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('not started stays visible and a departed visit cannot move', (
    tester,
  ) async {
    final api = _ServiceProgressApi()..stage = 0;
    await _pumpPage(
      tester,
      index: 2,
      width: 320,
      realBookingDetail: true,
      apiClient: api,
    );
    await tester.scrollUntilVisible(
      find.text('bookings.view'.tr),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('bookings.view'.tr));
    await tester.pumpAndSettle();
    expect(
      find.text('fulfillment.notStarted'.tr).hitTestable(),
      findsOneWidget,
    );

    final manage = find.text('orders.manage'.tr).hitTestable();
    await tester.scrollUntilVisible(
      manage,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(manage);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('bookings.reschedule'.tr).hitTestable(), findsOneWidget);
    expect(find.text('orders.cancelBooking'.tr).hitTestable(), findsOneWidget);
    Get.back();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    api.stage = 3;
    final refresh = tester.widget<RefreshIndicator>(
      find.byType(RefreshIndicator).last,
    );
    await refresh.onRefresh();
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, 1200));
    await tester.pumpAndSettle();
    expect(
      find.text('Status: ${'fulfillment.departed'.tr}').hitTestable(),
      findsOneWidget,
    );
    expect(find.text('fulfillment.notStarted'.tr), findsNothing);
    // For a one-time service, departure blocks cancellation and rescheduling.
    // Scroll to the actions area so a lazily built button cannot be missed.
    await tester.scrollUntilVisible(
      find.text('receipt.contact'.tr),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('orders.manage'.tr), findsNothing);
    expect(find.text('bookings.reschedule'.tr), findsNothing);
    expect(find.text('orders.cancelBooking'.tr), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final language in ['en', 'zh', 'ar']) {
    for (final width in [320.0, 390.0]) {
      testWidgets('receipt fits $width px in $language', (tester) async {
        await _pumpPage(
          tester,
          index: 2,
          realBookingDetail: true,
          width: width,
          language: language,
        );
        await tester.scrollUntilVisible(
          find.text('bookings.view'.tr),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('bookings.view'.tr));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(
          find.text('orders.manage'.tr),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.bySemanticsLabel('orders.manage'.tr), findsOneWidget);
      });
    }
  }

  testWidgets(
    'continue unpaid booking passes the server total and named selections',
    (tester) async {
      await _pumpPage(tester, index: 2, apiClient: _UnpaidReceiptApi());
      Get.find<OrdersController>().remote.assignAll(const [
        RemoteOrder(
          id: 'HX20240421001',
          title: 'Unpaid booking',
          status: 'Unpaid',
          statusCode: 0,
          spuId: 'sofa-cleaning',
          amount: 'AED 200',
          when: '',
        ),
      ]);
      await tester.pumpAndSettle();
      await tester.tap(find.text('orders.continue'.tr));
      await tester.pumpAndSettle();
      expect(find.text('Confirmation destination'), findsOneWidget);
      final draft = Get.arguments as CheckoutDraft;
      expect(draft.total, 200);
      expect(draft.subtotal, 190.48);
      expect(draft.tax, closeTo(9.52, 0.00001));
      expect(
        draft.selections.map((item) => item.value),
        contains('Fabric: 3-seat sofa'),
      );
      expect(draft.orderId, '72');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('orders tab opens service orders, not packages', (tester) async {
    await _pumpPage(tester, index: 3);
    await tester.tap(find.text('nav.packages'.tr).last);
    await tester.pumpAndSettle();
    expect(Get.find<ShellController>().index.value, 2);
    expect(Get.find<OrdersController>().orderType.value, isNull);
    expect(find.text('orders.myOrders'.tr), findsWidgets);
    expect(find.text('orders.packagesTitle'.tr), findsNothing);
    expect(find.text('orders.bookingsSubtitle'.tr), findsOneWidget);
    expect(find.text('Sofa, carpet and mattress cleaning'), findsOneWidget);
  });

  testWidgets('profile order row opens the existing orders tab', (
    tester,
  ) async {
    await _pumpPage(tester, index: 3);
    await tester.tap(find.text('orders.myOrders'.tr).first);
    await tester.pumpAndSettle();
    expect(Get.find<ShellController>().index.value, 2);
    expect(find.text('Sofa, carpet and mattress cleaning'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final guest in [true, false]) {
    testWidgets('profile legal and deletion links work with guest=$guest', (
      tester,
    ) async {
      const launcher = MethodChannel('plugins.flutter.io/url_launcher');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final launched = <String>[];
      messenger.setMockMethodCallHandler(launcher, (call) async {
        expect(call.method, 'launch');
        expect(call.arguments['useWebView'], false);
        expect(call.arguments['useSafariVC'], false);
        launched.add(call.arguments['url'] as String);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));

      await _pumpPage(tester, index: 3, width: 320, guest: guest);
      for (final (label, route, heading) in [
        ('account.terms', AppRoutes.terms, 'HourX Terms & Conditions'),
        ('account.privacy', AppRoutes.privacy, 'Privacy Policy'),
        guest
            ? (
                'home.deletion',
                AppRoutes.dataDeletion,
                'Account and Data Deletion Request',
              )
            : (
                'deletion.title',
                AppRoutes.accountDeletion,
                'Account deletion destination',
              ),
      ]) {
        final entry = find.text(label.tr);
        await tester.scrollUntilVisible(
          entry,
          140,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(entry);
        await tester.pumpAndSettle();
        await tester.tap(entry);
        await tester.pumpAndSettle();
        expect(Get.currentRoute, route);
        expect(find.text(heading), findsOneWidget);
        Get.back<void>();
        await tester.pumpAndSettle();
      }

      expect(launched, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('guest profile, order routes and cart open sign in directly', (
    tester,
  ) async {
    await _pumpPage(tester, index: 3, guest: true);
    final shell = Get.find<ShellController>();
    for (final label in [
      'account.guest',
      'orders.myOrders',
      'account.addresses',
      'account.payment',
      'account.personal',
      'account.signInCta',
      'nav.cart',
    ]) {
      final entry = find.text(label.tr).first;
      if (!label.startsWith('nav.')) {
        await tester.scrollUntilVisible(
          entry,
          140,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(entry);
        await tester.pumpAndSettle();
      }
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(find.text('Sign-in destination'), findsOneWidget, reason: label);
      await tester.tap(find.text('Cancel sign-in'));
      await tester.pumpAndSettle();
      expect(shell.index.value, 3);
    }

    await tester.scrollUntilVisible(
      find.text('orders.myOrders'.tr).first,
      -140,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('orders.myOrders'.tr).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('orders.myOrders'.tr).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finish sign-in'));
    await tester.pumpAndSettle();
    expect(shell.index.value, 2);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _pumpPage(
  WidgetTester tester, {
  required int index,
  String language = 'en',
  double width = 390,
  double textScale = 1,
  ApiClient? apiClient,
  bool realBookingDetail = false,
  bool guest = false,
  Session? session,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final store = MemoryStore({LocaleController.storageKey: language});
  final api = apiClient ?? _ProfileApi();
  Get.put<KeyValueStore>(store);
  Get.put(LocaleController(store));
  final auth = Get.put(AuthController(store));
  Get.put<ApiClient>(api);
  Get.put(BookingStore(store));
  Get.put(AddressBook(store));
  // Adopting a test session directly keeps fixture rendering offline.
  if (!guest) {
    auth.session.value =
        session ??
        const Session(
          token: 'test-only',
          account: 'alex@example.com',
          username: 'Alex Morgan',
        );
  }
  Get.put<CartRepository>(_FixtureCart(api));
  Get.put<OrderRepository>(_FixtureOrders(api));
  Get.put(OrdersController());
  final shell = Get.put(ShellController());
  shell.visited
    ..clear()
    ..add(index);
  shell.index.value = index;

  await tester.pumpWidget(
    RepaintBoundary(
      key: _fullCaptureKey,
      child: GetMaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        locale: Locale(language),
        fallbackLocale: const Locale('en'),
        translations: AppTranslations(),
        supportedLocales: LocaleController.supportedLocales,
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const RepaintBoundary(key: _captureKey, child: ShellPage()),
        getPages: [
          GetPage(
            name: AppRoutes.login,
            page: () => Scaffold(
              body: Column(
                children: [
                  const Text('Sign-in destination'),
                  TextButton(
                    onPressed: Get.back,
                    child: const Text('Cancel sign-in'),
                  ),
                  TextButton(
                    onPressed: () async {
                      await auth.adopt(
                        const Session(
                          token: 'test-only',
                          account: 'alex@example.com',
                        ),
                      );
                      Get.back(result: true);
                    },
                    child: const Text('Finish sign-in'),
                  ),
                ],
              ),
            ),
          ),
          GetPage(
            name: AppRoutes.confirm,
            page: () => const Scaffold(
              body: Center(child: Text('Confirmation destination')),
            ),
          ),
          GetPage(
            name: AppRoutes.accountDeletion,
            page: () => const Scaffold(
              body: Center(child: Text('Account deletion destination')),
            ),
          ),
          GetPage(
            name: AppRoutes.terms,
            page: () => const SupportContentPage(SupportContent.terms),
          ),
          GetPage(
            name: AppRoutes.privacy,
            page: () => const SupportContentPage(SupportContent.privacy),
          ),
          GetPage(
            name: AppRoutes.dataDeletion,
            page: () => const SupportContentPage(SupportContent.deletion),
          ),
          GetPage(
            name: AppRoutes.bookingDetail,
            page: () => realBookingDetail
                ? const BookingDetailPage()
                : const Scaffold(
                    body: Center(child: Text('Booking destination')),
                  ),
          ),
        ],
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _savePreview(
  WidgetTester tester,
  String page, {
  bool fullApp = false,
}) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(fullApp ? _fullCaptureKey : _captureKey),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('output/ui-preview/$page.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
  });
}

class _ProfileApi extends ApiClient {
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    return switch (path) {
      '/client/user/profile' => {
        'name': 'Alex Morgan',
        'phone': '+971 50 123 4567',
        'email': 'alex@example.com',
      },
      '/client/order/detail' => _receiptData(
        query?['orderNo']?.toString() ?? 'HX20240421001',
      ),
      '/client/payment/methods' => [
        {'brand': 'Visa', 'last4': '4242', 'paymentMethodId': 'test-card'},
      ],
      _ => [],
    };
  }
}

class _PhoneProfileApi extends _ProfileApi {
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    if (path == '/client/user/profile') return {'phone': '+971501239876'};
    return super.get(path, query: query);
  }
}

class _FixtureCart extends CartRepository {
  _FixtureCart(super.client);

  @override
  Future<void> load() async {
    final visitDay = DateTime.now().toUtc().add(const Duration(days: 2));
    items.assignAll([
      CartLine(
        id: 'sofa',
        title: 'Sofa, carpet and mattress cleaning',
        when: '21 Apr · 11:00',
        address: 'Dubai Marina, Apartment 1204',
        amount: 200,
        subtotal: 190.48,
        tax: 9.52,
        hasConfirmedTotal: true,
        options: const ['Fabric: 3-seat sofa'],
        addOns: const ['Cushions × 2'],
        spuId: 'sofa-cleaning',
        skuDetail: const {},
        serviceDay: visitDay,
        timeRange: 11,
      ),
      CartLine(
        id: 'ac',
        title: 'AC annual maintenance plan',
        when: '25 Apr · 10:00',
        address: 'Dubai Marina, Apartment 1204',
        amount: 340,
        subtotal: 323.81,
        tax: 16.19,
        hasConfirmedTotal: true,
        options: const ['Plan: Annual maintenance'],
        spuId: 'ac-maintenance',
        skuDetail: const {},
        serviceDay: visitDay,
        timeRange: 9,
      ),
    ]);
    selected.addAll(items.map((item) => item.id));
  }

  @override
  Future<void> remove(String id) async {
    items.removeWhere((item) => item.id == id);
    selected.remove(id);
  }
}

class _FixtureOrders extends OrderRepository {
  _FixtureOrders(super.client);

  @override
  Future<OrderPage> fetchFiltered({
    required String tab,
    required int pageNum,
    String? keyWord,
    int? orderType,
    int pageSize = OrderRepository.pageSize,
  }) async {
    final keyword = keyWord?.trim().toLowerCase() ?? '';
    final orders = (await fetch()).where((order) {
      final storedName = order.id == 'HX20240418002'
          ? '深度清洁'
          : order.title.toLowerCase();
      return order.isUpcoming == (tab == 'ACTIVE') &&
          (orderType == null || order.isPackage == (orderType == 2)) &&
          (storedName.contains(keyword) ||
              order.id.toLowerCase().contains(keyword));
    }).toList();
    return OrderPage(orders: orders, total: orders.length, pageNum: pageNum);
  }

  @override
  Future<List<RemoteOrder>> fetch() async => const [
    RemoteOrder(
      id: 'HX20240421001',
      title: 'Sofa, carpet and mattress cleaning',
      status: 'In progress',
      statusCode: 1,
      amount: 'AED 200',
      when: '21 Apr · 11:00',
      address: 'Dubai Marina, Apartment 1204',
      spuId: 'sofa-cleaning',
    ),
    RemoteOrder(
      id: 'HX20240418002',
      title: 'Deep cleaning',
      status: 'Completed',
      statusCode: 2,
      reviewed: true,
      amount: 'AED 280',
      when: '18 Apr · 14:00',
      address: 'Dubai Marina, Apartment 1204',
      spuId: 'deep-cleaning',
    ),
    RemoteOrder(
      id: 'HX20240415003',
      title: 'AC annual maintenance plan',
      status: 'Cancelled',
      statusCode: 3,
      amount: 'AED 340',
      when: '15 Apr · 10:00',
      spuId: 'ac-maintenance',
    ),
  ];
}

class _DelayedProfileApi extends _ProfileApi {
  final first = Completer<dynamic>();
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) {
    if (path == '/client/user/profile') {
      return Get.find<AuthController>().session.value?.account ==
              'alex@example.com'
          ? first.future
          : Future.value({'name': 'Bob', 'email': 'bob@example.com'});
    }
    return super.get(path, query: query);
  }
}

Future<void> _openRescheduleSheet(WidgetTester tester) async {
  final manage = find.text('orders.manage'.tr);
  await tester.scrollUntilVisible(
    manage,
    150,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(manage);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.tap(find.text('bookings.reschedule'.tr));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

class _SlotsApi extends _ProfileApi {
  final first = Completer<dynamic>();
  final second = Completer<dynamic>();
  var slotCalls = 0;
  String? firstDay;
  Map<String, dynamic>? rescheduled;
  Completer<void>? mutation;
  var mutationCalls = 0;
  var detailFails = false;
  var staleDetails = 0;
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) {
    if (path == '/client/product/availableSelectTime') {
      slotCalls++;
      firstDay ??= query?['serviceTime']?.toString();
      return slotCalls == 1 ? first.future : second.future;
    }
    if (path == '/client/order/detail' && rescheduled != null) {
      if (detailFails) {
        return Future.error(ApiException('Temporary reload failure'));
      }
      if (staleDetails > 0) {
        staleDetails--;
        return super.get(path, query: query);
      }
      return Future.value({
        ..._receiptData(rescheduled!['orderNo'].toString()),
        'serviceDateTime': '${rescheduled!['serviceTime']} 14:00–16:00',
      });
    }
    return super.get(path, query: query);
  }

  @override
  Future<dynamic> postForSession(
    String path,
    Map<String, dynamic> body, {
    required Session session,
    required int revision,
  }) async {
    if (path != '/client/order/reschedule') fail('Unexpected post to $path');
    mutationCalls++;
    await mutation?.future;
    rescheduled = Map.of(body);
    return {
      'orderNo': body['orderNo'],
      'serviceTime': body['serviceTime'],
      'timeRangeLabel': body['timeRange'] == 2 ? '14:00–16:00' : '21:30',
    };
  }
}

class _PackageLayoutApi extends _ProfileApi {
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    if (path == '/client/order/detail') {
      return {
        'orderNo': 'PK202611270001',
        'orderId': 321,
        'packageId': 7,
        'orderType': 2,
        'orderStatus': 1,
        'spuName': 'Massage + Maid Service',
        'packageItems': [
          {
            'spuName': 'Massage + Maid Service',
            'spuNameI18n': {'en': 'Massage + Maid Service'},
            'redeemTimes': 3,
            'remainingTimes': 2,
          },
        ],
        'fulfillmentList': [
          {
            'seqNo': 1,
            'scheduleStatus': 1,
            'serviceStatus': 2,
            'fulfillmentNo': 'PK202611271339023814-SPU194-N1',
            'spuNameI18n': {'en': 'Massage + Maid Service'},
            'serviceTimeDisplay': '27 Nov 2026 · 4:00 PM',
            'serviceAddress':
                'Test Center Long Service Location, Second Entrance, Dubai',
            'supplierName': 'Example Local Service Team',
            'remark': 'Example booking note',
          },
        ],
      };
    }
    return super.get(path, query: query);
  }
}

Map<String, dynamic> _receiptData(String orderNo) => {
  'orderNo': orderNo,
  'orderStatus': 1,
  'spuName': 'Sofa, carpet and mattress cleaning',
  'serviceTimeDisplay': '25 Oct 2099 · 11:00–13:00',
  'serviceDateTime': '2099-10-25T11:00:00',
  'serviceAddress': 'Dubai Marina, Apartment 1204',
  'supplierName': 'Marina Home Services',
  'specSelections': [
    {'specTypeName': 'Fabric', 'specValueName': '3-seat sofa'},
  ],
  'attachSelections': [
    {'attachValueName': 'Cushions', 'quantity': 2},
  ],
  'amountWithoutTax': 190.48,
  'amountWithTax': 200,
  'paymentMethodDetail': 'Visa ···· 4242',
  'receiptUrl': 'https://example.com/test-receipt',
};

class _DelayedDetailApi extends _ProfileApi {
  final detail = Completer<dynamic>();
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) =>
      path == '/client/order/detail'
      ? detail.future
      : super.get(path, query: query);
}

class _ServiceProgressApi extends _ProfileApi {
  int stage = 4;

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    if (path != '/client/order/detail') return super.get(path, query: query);
    return {
      ..._receiptData(query?['orderNo']?.toString() ?? ''),
      'supplierServiceStatus': stage,
      if (stage != 4) 'supplierDepartTime': '2026-10-25T07:15:00Z',
      if (stage == 1) 'supplierArriveTime': '2026-10-25T07:45:00Z',
    };
  }
}

class _ForegroundCustomerPush extends GetxController implements CustomerPush {
  final _received = StreamController<PushOrderLink>.broadcast();

  @override
  Stream<PushOrderLink> get foregroundOrders => _received.stream;

  void add(String orderNo) => _received.add(
    PushOrderLink(
      orderNo: orderNo,
      isPackage: false,
      event: 'PROVIDER_ARRIVED',
      notificationId: orderNo,
    ),
  );

  @override
  void onClose() {
    unawaited(_received.close());
    super.onClose();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _UnpaidReceiptApi extends _ProfileApi {
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async =>
      path == '/client/order/detail'
      ? {
          ..._receiptData(query?['orderNo']?.toString() ?? ''),
          'orderId': 72,
          'orderStatus': 0,
          'spuId': 'sofa-cleaning',
        }
      : super.get(path, query: query);
}
