import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/account/account_page.dart';
import 'package:hourx_app/features/address/address_book.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(Get.reset);

  testWidgets(
    'default and explicit reuse consent use independent backend actions',
    (tester) async {
      final api = await _pump(tester);
      await tester.ensureVisible(find.text('account.payment'.tr));
      await tester.tap(find.text('account.payment'.tr));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('cards.makeDefault'.tr));
      await tester.tap(find.text('cards.makeDefault'.tr));
      await tester.pumpAndSettle();
      expect(api.writes, ['/client/payment/methods/pm_test/default']);
      expect(api.card['allowRedisplay'], 'limited');

      final reuse = find.text('cards.enableReuse'.tr);
      await tester.ensureVisible(reuse);
      await tester.pumpAndSettle();
      await tester.tap(reuse);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'account.cancel'.tr));
      await tester.pumpAndSettle();
      expect(api.writes, hasLength(1));
      await tester.ensureVisible(reuse);
      await tester.pumpAndSettle();
      await tester.tap(reuse);
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, 'cards.enableReuse'.tr),
      );
      await tester.pumpAndSettle();
      expect(
        api.writes.last,
        '/client/payment/methods/pm_test/redisplay-consent',
      );
      expect(api.bodies.last, {'consent': true});
      expect(find.text('cards.ready'.tr), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('card removal requires confirmation and reloads actual list', (
    tester,
  ) async {
    final api = await _pump(tester);
    await tester.ensureVisible(find.text('account.payment'.tr));
    await tester.tap(find.text('account.payment'.tr));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('cart.remove'.tr));
    await tester.tap(find.byTooltip('cart.remove'.tr));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'account.cancel'.tr));
    await tester.pumpAndSettle();
    expect(api.deletes, isEmpty);
    await tester.tap(find.byTooltip('cart.remove'.tr));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'cart.remove'.tr));
    await tester.pumpAndSettle();
    expect(api.deletes, ['/client/payment/methods/pm_test']);
    expect(find.text('account.noCards'.tr), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Future<_CardsApi> _pump(WidgetTester tester) async {
  Get.testMode = true;
  final store = MemoryStore({LocaleController.storageKey: 'en'});
  final auth = Get.put(AuthController(store));
  auth.session.value = const Session(
    token: 'test-only',
    account: 'test@example.com',
  );
  final api = Get.put<ApiClient>(_CardsApi()) as _CardsApi;
  Get.put(LocaleController(store));
  Get.put(AddressBook(store));
  await tester.pumpWidget(
    GetMaterialApp(
      theme: AppTheme.light,
      locale: const Locale('en'),
      translations: AppTranslations(),
      home: const Scaffold(body: AccountPage()),
    ),
  );
  await tester.pumpAndSettle();
  return api;
}

class _CardsApi extends ApiClient {
  final card = <String, dynamic>{
    'paymentMethodId': 'pm_test',
    'brand': 'Visa',
    'last4': '4242',
    'expMonth': 12,
    'expYear': 2030,
    'isDefault': false,
    'allowRedisplay': 'limited',
  };
  final writes = <String>[];
  final bodies = <Map<String, dynamic>>[];
  final deletes = <String>[];
  var removed = false;
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    if (path.endsWith('/profile')) return {'name': 'Test User'};
    if (path.endsWith('/methods')) {
      return removed
          ? []
          : [
              {...card},
            ];
    }
    return [];
  }

  @override
  Future<dynamic> put(String path, Map<String, dynamic> body) async {
    writes.add(path);
    bodies.add(body);
    if (path.endsWith('/default')) card['isDefault'] = true;
    if (path.endsWith('/redisplay-consent')) card['allowRedisplay'] = 'always';
    return {};
  }

  @override
  Future<dynamic> delete(String path) async {
    deletes.add(path);
    removed = true;
    return {};
  }
}
