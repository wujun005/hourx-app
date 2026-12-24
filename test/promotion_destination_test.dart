import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/promotions/popup_promotions.dart';
import 'package:hourx_app/features/shell/shell_controller.dart';

void main() {
  tearDown(Get.reset);

  testWidgets('campaign actions stay native and carry the voucher to an item', (
    tester,
  ) async {
    final promotions = await _mount(tester);

    promotions.open(
      PopupPromotion({
        'linkType': 7,
        'campaignId': 42,
        'couponCode': 'CAMPAIGN20',
      }),
    );
    await tester.pumpAndSettle();
    expect(find.text('Campaign 42'), findsOneWidget);
    expect(promotions.takeVoucher(), isNull);

    await tester.tap(find.text('Choose package'));
    await tester.pumpAndSettle();
    expect(find.text('Package 86'), findsOneWidget);
    expect(promotions.takeVoucher(), 'CAMPAIGN20');
    expect(promotions.takeVoucher(), isNull);
  });

  testWidgets('a same-site H5 campaign link leaves no voucher when abandoned', (
    tester,
  ) async {
    final promotions = await _mount(tester);

    promotions.open(
      PopupPromotion({
        'linkType': 6,
        'externalUrl': 'https://www.hourxhome.com/h5/#/campaigns/17',
        'couponCode': 'OFFER17',
      }),
    );
    await tester.pumpAndSettle();
    expect(find.text('Campaign 17'), findsOneWidget);
    expect(Get.arguments, (id: '17', coupon: 'OFFER17'));

    Get.back<void>();
    await tester.pumpAndSettle();
    expect(find.text('Native tab 0'), findsOneWidget);
    expect(promotions.takeVoucher(), isNull);
  });

  testWidgets('cart links use the native tab and respect sign-in', (
    tester,
  ) async {
    final promotions = await _mount(tester);
    final cart = PopupPromotion({
      'linkType': 2,
      'pageCode': '/cart',
      'couponCode': 'CART8',
    });
    promotions.open(cart);
    await tester.pumpAndSettle();
    expect(find.text('Native sign in'), findsOneWidget);

    Get.back<void>();
    await tester.pumpAndSettle();
    expect(find.text('Native tab 0'), findsOneWidget);
    expect(promotions.takeVoucher(), isNull);

    Get.find<AuthController>().session.value = const Session(
      token: 'fixture-token',
      account: 'shopper',
    );
    promotions.open(cart);
    await tester.pumpAndSettle();
    expect(find.text('Native tab 1'), findsOneWidget);
    expect(promotions.takeVoucher(), 'CART8');

    promotions.open(PopupPromotion({'linkType': 2, 'pageCode': '/orders'}));
    await tester.pumpAndSettle();
    expect(find.text('Native tab 2'), findsOneWidget);
    promotions.open(PopupPromotion({'linkType': 2, 'pageCode': '/profile'}));
    await tester.pumpAndSettle();
    expect(find.text('Native tab 3'), findsOneWidget);
  });

  testWidgets('a same-site terms link opens the native terms route', (
    tester,
  ) async {
    final promotions = await _mount(tester);
    promotions.open(
      PopupPromotion({
        'linkType': 6,
        'externalUrl': 'https://www.hourxhome.com/terms',
      }),
    );
    await tester.pumpAndSettle();
    expect(Get.currentRoute, AppRoutes.terms);
    expect(find.text('Native terms'), findsOneWidget);
  });
}

Future<PopupPromotions> _mount(WidgetTester tester) async {
  Get.testMode = true;
  final store = MemoryStore();
  Get.put(AuthController(store));
  final shell = Get.put(ShellController());
  final promotions = PopupPromotions(ApiClient(), store);
  await tester.pumpWidget(
    GetMaterialApp(
      home: Scaffold(body: Obx(() => Text('Native tab ${shell.index.value}'))),
      getPages: [
        GetPage(
          name: AppRoutes.campaign,
          page: () {
            final target = Get.arguments as CampaignPromotionTarget;
            return Scaffold(
              body: Column(
                children: [
                  Text('Campaign ${target.id}'),
                  TextButton(
                    onPressed: () => promotions.openCampaignItem(
                      '86',
                      isPackage: true,
                      coupon: target.coupon,
                    ),
                    child: const Text('Choose package'),
                  ),
                ],
              ),
            );
          },
        ),
        GetPage(
          name: AppRoutes.package,
          page: () => Scaffold(body: Text('Package ${Get.arguments}')),
        ),
        GetPage(
          name: AppRoutes.login,
          page: () => const Scaffold(body: Text('Native sign in')),
        ),
        GetPage(
          name: AppRoutes.terms,
          page: () => const Scaffold(body: Text('Native terms')),
        ),
      ],
    ),
  );
  await tester.pumpAndSettle();
  return promotions;
}
