import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/address/address_book.dart';
import 'package:hourx_app/features/booking/booking_store.dart';
import 'package:hourx_app/features/booking/review_page.dart';
import 'package:hourx_app/features/booking/visit_flow.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    Get.testMode = true;
    Get.addTranslations(AppTranslations().keys);
    Get.locale = const Locale('en');
  });
  tearDown(Get.reset);

  testWidgets('legacy review requires policy consent immediately before save', (
    tester,
  ) async {
    final store = MemoryStore();
    final bookings = Get.put(BookingStore(store));
    Get.put(AddressBook(store, eagerSync: false));
    final flow = Get.put(VisitFlow());
    flow.beginPackage(
      const CarePackage(
        id: 'test-package',
        nameKey: 'pkg.monthly.name',
        summaryKey: 'pkg.monthly.summary',
        priceAed: 100,
        compareAtAed: 100,
        visits: 1,
        validDays: 30,
        includeKeys: [],
      ),
    );
    await tester.pumpWidget(
      GetMaterialApp(
        translations: AppTranslations(),
        locale: const Locale('en'),
        home: const ReviewPage(),
        getPages: [
          GetPage(
            name: AppRoutes.confirmed,
            page: () => const Scaffold(body: Text('Booking saved')),
          ),
          GetPage(
            name: AppRoutes.terms,
            page: () => const Scaffold(body: Text('Terms')),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    Future<void> openPolicy() async {
      final submit = find.byType(HourxButton);
      await tester.ensureVisible(submit);
      await tester.pumpAndSettle();
      await tester.tap(submit);
      await tester.pump(const Duration(milliseconds: 400));
    }

    await openPolicy();
    expect(bookings.read(), isEmpty);
    expect(find.byType(CheckboxListTile), findsOneWidget);
    expect(find.text('Before you confirm'), findsOneWidget);
    expect(
      find.text('Within 3 hours before the service starts'),
      findsOneWidget,
    );
    expect(
      find.text('cancellation, rescheduling & refund policy'),
      findsOneWidget,
    );
    final confirm = find.widgetWithText(FilledButton, 'flow.confirm'.tr);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);

    await tester.tapAt(const Offset(20, 8));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(bookings.read(), isEmpty);

    await openPolicy();
    final consent = find.byType(CheckboxListTile);
    await tester.ensureVisible(consent);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(consent);
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
    await tester.ensureVisible(confirm);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(bookings.read(), hasLength(1));
    expect(find.text('Booking saved'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
