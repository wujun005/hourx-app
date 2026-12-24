import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/packages/package_purchase.dart';
import 'package:hourx_app/features/orders/order_repository.dart';

PackagePurchasePlan _sharedPlan() => PackagePurchasePlan(
  subtotal: 450,
  visits: 3,
  items: [
    for (final (index, name, visits) in [
      (1, 'Deep cleaning', 3),
      (2, 'AC care', 1),
    ])
      PackagePurchaseItem(
        key: '$index',
        spuId: '${100 + index}',
        label: name,
        visits: visits,
        options: [
          for (final (value, name) in [(2, '2 bedrooms'), (3, '3 bedrooms')])
            PackageSku(
              '$index$value',
              'Rooms: $name',
              parts: [
                PackageSpecPart(
                  typeKey: 'type:1',
                  typeLabel: 'Home size',
                  typeId: '1',
                  valueId: '$value',
                  valueKey: 'value:$value',
                  valueLabel: name,
                ),
              ],
            ),
        ],
      ),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => Get.testMode = true);
  tearDown(Get.reset);

  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    String language = 'en',
    double width = 390,
    double scale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      GetMaterialApp(
        translations: AppTranslations(),
        locale: Locale(language),
        supportedLocales: const [Locale('en'), Locale('zh'), Locale('ar')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: RepaintBoundary(
            key: const ValueKey('package-options-redesign-preview'),
            child: child!,
          ),
        ),
        home: page,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'shared cards update all compatible services with the real SKU ids',
    (tester) async {
      final plan = _sharedPlan();
      var selections = plan.initialSelections;
      var writes = 0;
      await pump(
        tester,
        StatefulBuilder(
          builder: (context, update) => Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: PackageOptions(
                plan: plan,
                selections: selections,
                onChanged: (value) => update(() {
                  selections = value;
                  writes++;
                }),
              ),
            ),
          ),
        ),
      );
      expect(selections, {'1': '12', '2': '22'});
      await tester.ensureVisible(find.text('3 bedrooms'));
      await tester.tap(find.text('3 bedrooms'));
      await tester.pumpAndSettle();
      expect(selections, {'1': '13', '2': '23'});
      expect(writes, 1);
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(find.text('pkg.useSeparate'.tr));
      await tester.tap(find.text('pkg.useSeparate'.tr));
      await tester.pumpAndSettle();
      expect(find.text('2 bedrooms'), findsNWidgets(2));
      final firstServiceOption = find.text('2 bedrooms').first;
      await tester.ensureVisible(firstServiceOption);
      await tester.tap(firstServiceOption);
      await tester.pumpAndSettle();
      expect(selections, {'1': '12', '2': '23'});
      expect(writes, 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('disabled package configuration does not mutate selections', (
    tester,
  ) async {
    final plan = _sharedPlan();
    var changes = 0;
    await pump(
      tester,
      Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: PackageOptions(
            plan: plan,
            selections: plan.initialSelections,
            enabled: false,
            onChanged: (_) => changes++,
          ),
        ),
      ),
    );
    await tester.ensureVisible(find.text('3 bedrooms'));
    await tester.tap(find.text('3 bedrooms'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('pkg.useSeparate'.tr));
    await tester.tap(find.text('pkg.useSeparate'.tr));
    await tester.pumpAndSettle();
    expect(changes, 0);
    expect(find.text('3 bedrooms'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final language in ['en', 'zh', 'ar']) {
    testWidgets('shared and separate modes fit 320px at 2x text in $language', (
      tester,
    ) async {
      final plan = _sharedPlan();
      var selections = plan.initialSelections;
      await pump(
        tester,
        StatefulBuilder(
          builder: (context, update) => Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: PackageOptions(
                plan: plan,
                selections: selections,
                onChanged: (value) => update(() => selections = value),
              ),
            ),
          ),
        ),
        language: language,
        width: 320,
        scale: 2,
      );
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('pkg.useSeparate'.tr));
      await tester.tap(find.text('pkg.useSeparate'.tr));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('3 bedrooms').last);
      await tester.tap(find.text('3 bedrooms').last);
      await tester.pumpAndSettle();
      expect(selections, {'1': '12', '2': '23'});
      expect(tester.takeException(), isNull);
      if (language == 'ar') {
        expect(
          Directionality.of(tester.element(find.byType(PackageOptions))),
          TextDirection.rtl,
        );
      }
    });

    testWidgets(
      'review keeps quoted amount and snapshot configuration at 320px in $language',
      (tester) async {
        final plan = _sharedPlan();
        bool? accepted;
        var didComplete = false;
        await pump(
          tester,
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  accepted = await reviewPackagePurchase(
                    context,
                    title: 'Home care package',
                    plan: plan,
                    choice: plan.choiceFor(plan.initialSelections)!,
                    amounts: const BookingAmounts(
                      subtotal: 450,
                      tax: 22.5,
                      total: 472.5,
                    ),
                    selections: const [
                      CheckoutSelection(
                        label: 'Purchased AC care',
                        value: '4 units · 1 visit',
                      ),
                    ],
                  );
                  didComplete = true;
                },
                child: const Text('Review'),
              ),
            ),
          ),
          language: language,
          width: 320,
          scale: 2,
        );
        await tester.tap(find.text('Review'));
        await tester.pumpAndSettle();
        expect(find.text('Purchased AC care'), findsOneWidget);
        expect(find.text('4 units · 1 visit'), findsOneWidget);
        expect(find.text('AED 472.50'), findsOneWidget);
        final head = tester.getRect(find.text('flow.reviewTitle'.tr));
        final action = tester.getRect(find.byType(FilledButton));
        expect(action.left, closeTo(16, .01));
        expect(action.right, closeTo(304, .01));
        expect(
          language == 'ar' ? head.right : head.left,
          language == 'ar' ? action.right : action.left,
        );
        for (final price in ['AED 450.00', 'AED 22.50', 'AED 472.50']) {
          final amount = tester.getRect(find.text(price));
          expect(
            language == 'ar' ? amount.left : 320 - amount.right,
            closeTo(32, .01),
          );
        }
        expect(tester.takeException(), isNull);
        expect(didComplete, isFalse);
        await tester.tap(find.text('account.cancel'.tr));
        await tester.pumpAndSettle();
        expect(didComplete, isTrue);
        expect(accepted, isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  }
  if (const bool.fromEnvironment('UPDATE_UI_PREVIEWS')) {
    testWidgets('render package review redesign preview', (tester) async {
      for (final font in {
        'Inter': 'assets/fonts/InterLatin.ttf',
        'Manrope': 'assets/fonts/Manrope.ttf',
        'Noto Sans Arabic': 'assets/fonts/NotoSansArabic.ttf',
        'MaterialIcons': 'fonts/MaterialIcons-Regular.otf',
      }.entries) {
        await (FontLoader(
          font.key,
        )..addFont(rootBundle.load(font.value))).load();
      }
      final plan = _sharedPlan();
      await pump(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => reviewPackagePurchase(
                context,
                title: 'Complete home care',
                plan: plan,
                choice: plan.choiceFor(plan.initialSelections)!,
                amounts: const BookingAmounts(
                  subtotal: 450,
                  tax: 22.5,
                  total: 472.5,
                ),
              ),
              child: const Text('Review your package'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Review your package'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('package-options-redesign-preview')),
      );
      await tester.runAsync(() async {
        final screenshot = await boundary.toImage(pixelRatio: 2);
        final bytes = await screenshot.toByteData(
          format: ui.ImageByteFormat.png,
        );
        final folder = Directory('output/ui-preview');
        await folder.create(recursive: true);
        await File('${folder.path}/package-review-redesign.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
        screenshot.dispose();
      });
    });
  }
}
