import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/hourx_app.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/bootstrap.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/booking/booking_store.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/orders/order_repository.dart';

class _DisabledFestivalApi extends ApiClient {
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    if (path == '/client/festival-theme') return {'enabled': false};
    return super.get(path, query: query);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    Get.testMode = true;
    registerDependencies(MemoryStore({LocaleController.storageKey: 'en'}));
    Get.replace<ApiClient>(_DisabledFestivalApi());
  });

  tearDown(Get.reset);

  test('translations use the same keys', () {
    final keys = AppTranslations().keys;
    expect(keys['en']!.keys.toSet(), keys['zh']!.keys.toSet());
    expect(keys['en']!.keys.toSet(), keys['ar']!.keys.toSet());
  });

  test('English UI strings reserve Chinese text for the language name', () {
    final english = AppTranslations().keys['en']!;
    final han = RegExp(r'\p{Script=Han}', unicode: true);
    expect(
      english.entries
          .where((row) => han.hasMatch(row.value))
          .map((row) => row.key),
      unorderedEquals(['account.zh', 'auth.langZh']),
    );
  });

  test('catalog filter matches the current language', () {
    const catalog = LocalCatalogRepository();
    String translate(String key) => key == 'svc.ac.name' ? 'AC service' : key;
    final result = filterOfferings(
      catalog.services,
      categoryId: CatalogCategory.ac,
      query: 'ac service',
      translate: translate,
    );
    expect(result.map((item) => item.id), ['ac-service']);
  });

  test('booking drafts round-trip and ignore bad data', () async {
    final memory = MemoryStore();
    final store = BookingStore(memory);
    expect(store.read(), isEmpty);

    await store.add(
      BookingDraft(
        id: '1',
        title: 'Daily cleaning',
        priceAed: 99,
        day: DateTime(2026, 10, 21),
        slot: '08:00–10:00',
        address: 'Dubai Marina',
        contact: '0500000000',
        note: '',
      ),
    );
    expect(store.read(), hasLength(1));
    expect(store.read().single.day, DateTime(2026, 10, 21));

    await memory.writeString(BookingStore.storageKey, '{');
    expect(store.read(), isEmpty);
  });

  test('money and order payload parsing', () {
    expect(formatAed(100), 'AED 100');
    expect(formatAed(10.5), 'AED 10.50');
    final orders = RemoteOrder.listFrom({
      'records': [
        {
          'orderNo': 'HX1',
          'spuNameI18n': {'en': 'Daily cleaning', 'zh': '日常清洁'},
          'statusName': 'Paid',
          'orderAmount': 99,
          'createTime': '2026-10-21T08:00:00',
        },
      ],
    });
    expect(orders.single.id, 'HX1');
    expect(orders.single.title, 'Daily cleaning');
    expect(orders.single.amount, 'AED 99');
    expect(orders.single.when, isEmpty);
  });

  testWidgets('home shows the HourX shell', (tester) async {
    await tester.pumpWidget(const HourxApp());
    await tester.pump();
    expect(find.bySemanticsLabel('HourX'), findsOneWidget);
    final search = find.byKey(const ValueKey('home-header-search'));
    final headline = find.text('A Cleaner Home.');
    expect(search.hitTestable(), findsOneWidget);
    expect(headline.hitTestable(), findsOneWidget);
    expect(
      tester.widget<Text>(headline).style?.fontSize,
      lessThanOrEqualTo(22),
    );
    expect(
      tester.widget<Text>(find.text('A Better Deal.')).style?.fontSize,
      lessThanOrEqualTo(20),
    );
    expect(
      tester.getBottomLeft(search).dy,
      lessThan(tester.getTopLeft(headline).dy),
    );
    expect(find.text('Cart'), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget);
    expect(find.text('Orders'), findsNothing);
  });

  testWidgets('language chip switches the home copy', (tester) async {
    await tester.pumpWidget(const HourxApp());
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('home-language')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('locale-zh')));
    await tester.pumpAndSettle();
    expect(find.text('家里干净，生活更舒心'), findsOneWidget);
    expect(find.text('首页'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('home-language')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('locale-en')));
    await tester.pumpAndSettle();
    expect(find.text('A Cleaner Home.'), findsOneWidget);
    expect(find.text('家里干净，生活更舒心'), findsNothing);
    expect(find.text('首页'), findsNothing);
  });
}
