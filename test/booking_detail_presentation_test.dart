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
import 'package:hourx_app/core/widgets/booking_detail_widgets.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/packages/package_purchase.dart';

const _plan = PackagePurchasePlan(
  subtotal: 200,
  items: [
    PackagePurchaseItem(
      key: 'painting',
      spuId: '101',
      label: 'Apartment Painting',
      visits: 1,
      options: [
        PackageSku('1011', '2 BHK'),
        PackageSku('1012', '3 BHK'),
        PackageSku('1013', '4 BHK'),
      ],
    ),
    PackagePurchaseItem(
      key: 'cleaning',
      spuId: '102',
      label: 'Deep Cleaning',
      visits: 1,
      options: [PackageSku('1021', 'Cleaning materials included')],
    ),
  ],
);

PackagePurchasePlan _cleaningPlan({String lastSize = '4 BHK'}) =>
    PackagePurchasePlan(
      subtotal: 1175.72,
      items: [
        PackagePurchaseItem(
          key: 'cleaning',
          spuId: '101',
          label: 'Basic Home Cleaning - 8 Visits',
          visits: 8,
          options: [
            for (final (materialIndex, material) in [
              'With Materials',
              'Without Materials',
            ].indexed)
              for (final (sizeIndex, size) in [
                'Studio',
                '1 BHK',
                '2 BHK',
                '3 BHK',
                lastSize,
              ].indexed)
                PackageSku(
                  '${100 + materialIndex * 10 + sizeIndex}',
                  '$material · $size',
                  parts: [
                    PackageSpecPart(
                      typeKey: 'materials',
                      typeLabel: 'Material Supply',
                      valueKey: '$materialIndex',
                      valueLabel: material,
                    ),
                    PackageSpecPart(
                      typeKey: 'size',
                      typeLabel: 'Choose Property Size',
                      valueKey: '$sizeIndex',
                      valueLabel: size,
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
  setUpAll(() async {
    for (final font in {
      'Inter': 'assets/fonts/InterLatin.ttf',
      'Manrope': 'assets/fonts/Manrope.ttf',
      'Noto Sans Arabic': 'assets/fonts/NotoSansArabic.ttf',
      'MaterialIcons': 'fonts/MaterialIcons-Regular.otf',
    }.entries) {
      await (FontLoader(font.key)..addFont(rootBundle.load(font.value))).load();
    }
  });

  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    required double width,
    String language = 'en',
    double scale = 1.4,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      GetMaterialApp(
        debugShowCheckedModeBanner: false,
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
            key: const ValueKey('booking-detail-preview'),
            child: child!,
          ),
        ),
        home: page,
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final language in ['en', 'ar']) {
    testWidgets('receipt amounts align to the trailing edge in $language', (
      tester,
    ) async {
      final label = language == 'ar' ? 'الإجمالي' : 'Total';
      await pump(
        tester,
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Column(
              children: [
                HourxAmountRow(label: label, amount: 'AED 3'),
                const HourxAmountRow(
                  label: 'Total including VAT',
                  amount: 'AED 12,345.67',
                ),
              ],
            ),
          ),
        ),
        language: language,
        width: 320,
        scale: 2,
      );
      final short = tester.getRect(find.text('AED 3'));
      final long = tester.getRect(find.text('AED 12,345.67'));
      final caption = tester.getRect(find.text(label));
      expect(short.top, lessThan(caption.bottom));
      expect(
        long.top,
        greaterThan(tester.getRect(find.text('Total including VAT')).bottom),
      );
      for (final rect in [short, long]) {
        expect(
          language == 'ar' ? rect.left : rect.right,
          language == 'ar' ? 32 : 288,
        );
      }
      expect(long.height, closeTo(short.height, 1));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('booking options center selected and unselected labels', (
    tester,
  ) async {
    await pump(
      tester,
      const Scaffold(
        body: Wrap(
          spacing: 8,
          children: [
            BookingDetailOption(label: '2 Hours', selected: true),
            BookingDetailOption(label: '3 Hours', selected: false),
          ],
        ),
      ),
      width: 390,
      scale: 1,
    );

    for (final label in ['2 Hours', '3 Hours']) {
      final text = find.text(label);
      final option = find.ancestor(
        of: text,
        matching: find.byType(BookingDetailOption),
      );
      final bounds = tester.getRect(option);
      expect(bounds.height, 44);
      expect(tester.getCenter(text).dy, closeTo(bounds.center.dy, 0.1));
    }
  });

  for (final width in [320.0, 390.0]) {
    testWidgets('booking footer keeps both action buttons aligned at $width', (
      tester,
    ) async {
      const cart = ValueKey('footer-cart');
      const book = ValueKey('footer-book');
      await pump(
        tester,
        Scaffold(
          bottomNavigationBar: BookingDetailFooter(
            summary: const Text('AED 12345.00'),
            cartLabel: 'Add to Cart',
            bookLabel: 'Confirm Booking',
            onCart: () {},
            onBook: () {},
            cartKey: cart,
            bookKey: book,
          ),
        ),
        width: width,
        scale: 1,
      );

      final price = tester.getRect(find.text('AED 12345.00'));
      final cartButton = tester.getRect(find.byKey(cart));
      final bookButton = tester.getRect(find.byKey(book));
      expect(cartButton.top, bookButton.top);
      expect(cartButton.height, bookButton.height);
      expect(cartButton.height, greaterThanOrEqualTo(48));
      expect(cartButton.right, lessThan(bookButton.left));
      expect(price.right, lessThanOrEqualTo(cartButton.left));
      expect(tester.takeException(), isNull);
    });
  }

  for (final language in ['en', 'zh', 'ar']) {
    for (final width in [320.0, 390.0]) {
      testWidgets('booking controls fit $width / $language / 1.4', (
        tester,
      ) async {
        var taps = 0;
        await pump(
          tester,
          Scaffold(
            body: SingleChildScrollView(
              child: BookingDetailCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const BookingDetailPrice(
                      label: 'Subtotal before VAT',
                      amount: 2347.80,
                      original: 2580,
                      saving: 232.20,
                      perVisit: 'AED 469.56 per visit',
                    ),
                    const SizedBox(height: 12),
                    BookingDetailOption(
                      label: language == 'ar' ? 'تنظيف المنزل' : '4 BHK',
                      remark:
                          'With materials · 3 hours · 3 cleaners · 4 AC units',
                      selected: true,
                      onTap: () => taps++,
                    ),
                    const BookingDetailFixedOption(
                      label:
                          'Basic AC cleaning is included on the first visit.',
                    ),
                  ],
                ),
              ),
            ),
          ),
          width: width,
          language: language,
        );
        expect(tester.takeException(), isNull);
        expect(find.text('AED 2347.80'), findsOneWidget);
        expect(find.textContaining('4 AC units'), findsOneWidget);
        expect(
          tester.getSize(find.byType(BookingDetailOption)).height,
          greaterThanOrEqualTo(44),
        );
        await tester.tap(find.byType(BookingDetailOption));
        expect(taps, 1);
        expect(
          find.descendant(
            of: find.byType(BookingDetailFixedOption),
            matching: find.byType(InkWell),
          ),
          findsNothing,
        );
      });

      testWidgets(
        'package selector preserves exclusive SKU at $width / $language / 1.4',
        (tester) async {
          PackagePurchaseChoice? result;
          await pump(
            tester,
            Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    result = await selectPackagePurchase(context, _plan);
                  },
                  child: const Text('Open package options'),
                ),
              ),
            ),
            width: width,
            language: language,
          );
          await tester.tap(find.text('Open package options'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('4 BHK'), findsOneWidget);
          expect(find.byType(BookingDetailFixedOption), findsOneWidget);
          await tester.ensureVisible(find.text('4 BHK'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('4 BHK'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Cleaning materials included'), findsOneWidget);
          // No accidental order/choice submission while changing an option.
          expect(result, isNull);
          if (language == 'ar') {
            expect(
              Directionality.of(tester.element(find.text('4 BHK'))),
              TextDirection.rtl,
            );
          }
        },
      );
    }
  }

  for (final (width, scale) in [(320.0, 2.0), (390.0, 1.0), (430.0, 1.0)]) {
    testWidgets(
      'package options align grid tiles and preserve SKU choices at $width / $scale',
      (tester) async {
        PackagePurchaseChoice? result;
        await pump(
          tester,
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await selectPackagePurchase(
                    context,
                    _cleaningPlan(),
                  );
                },
                child: const Text('Open package options'),
              ),
            ),
          ),
          width: width,
          scale: scale,
        );
        await tester.tap(find.text('Open package options'));
        await tester.pumpAndSettle();

        final title = tester.getRect(
          find.text('Basic Home Cleaning - 8 Visits'),
        );
        final visits = tester.getRect(
          find.text('meta.visits'.trParams({'count': '8'})),
        );
        expect(title.right, lessThan(visits.left));
        expect(title.top, visits.top);

        Rect option(String name) => tester.getRect(
          find
              .ancestor(of: find.text(name), matching: find.byType(InkWell))
              .first,
        );

        for (final label in [
          'With Materials',
          'Without Materials',
          'Studio',
          '4 BHK',
        ]) {
          final control = option(label);
          final text = tester.getRect(find.text(label));
          expect(control.height, greaterThanOrEqualTo(44));
          expect(control.left, greaterThanOrEqualTo(0));
          expect(control.right, lessThanOrEqualTo(width));
          expect(text.center.dx, closeTo(control.center.dx, .1));
          expect(text.center.dy, closeTo(control.center.dy, .1));
        }
        final withMaterials = option('With Materials');
        final withoutMaterials = option('Without Materials');
        expect(withMaterials.width, closeTo(withoutMaterials.width, .1));
        if (scale == 1) {
          expect(withMaterials.top, withoutMaterials.top);
          expect(withMaterials.height, withoutMaterials.height);
          final studio = option('Studio');
          expect(studio.top, option('2 BHK').top);
          expect(studio.width, closeTo(option('4 BHK').width, .1));
          expect(studio.left, closeTo(option('3 BHK').left, .1));
        }

        final materialsChoice = find.text('Without Materials');
        final sizeChoice = find.text('4 BHK');
        await tester.ensureVisible(materialsChoice);
        await tester.tap(materialsChoice);
        await tester.pumpAndSettle();
        await tester.ensureVisible(sizeChoice);
        await tester.tap(sizeChoice);
        await tester.pumpAndSettle();
        expect(result, isNull);
        await tester.tap(find.text('flow.review'.tr));
        await tester.pumpAndSettle();
        expect(result?.chosenSkuIds, {'cleaning': '114'});
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final (width, scale, language) in [
    (390.0, 1.0, 'en'),
    (320.0, 2.0, 'ar'),
  ]) {
    testWidgets(
      'long package option can expand without selecting at $width / $language',
      (tester) async {
        const longName =
            '4 BHK with four bedrooms, a study, and two separate living areas';
        final plan = _cleaningPlan(lastSize: longName);
        var selections = plan.initialSelections;
        await pump(
          tester,
          Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: StatefulBuilder(
                builder: (context, update) => PackageOptions(
                  plan: plan,
                  selections: selections,
                  onChanged: (value) => update(() => selections = value),
                ),
              ),
            ),
          ),
          width: width,
          scale: scale,
          language: language,
        );

        final label = find.text(longName);
        final tile = find
            .ancestor(of: label, matching: find.byType(InkWell))
            .first;
        final expand = find.byTooltip('pkg.expandOption'.tr);
        final collapse = find.byTooltip('pkg.collapseOption'.tr);
        await tester.ensureVisible(expand);
        await tester.pumpAndSettle();
        final collapsedHeight = tester.getSize(tile).height;
        expect(tester.widget<Text>(label).maxLines, 1);
        expect(
          tester.renderObject<RenderParagraph>(label).didExceedMaxLines,
          isTrue,
        );

        await tester.tap(expand);
        await tester.pumpAndSettle();
        expect(selections, plan.initialSelections);
        expect(tester.widget<Text>(label).maxLines, isNull);
        expect(
          tester.renderObject<RenderParagraph>(label).didExceedMaxLines,
          isFalse,
        );
        expect(tester.getSize(tile).height, greaterThan(collapsedHeight));

        await tester.ensureVisible(label);
        await tester.tap(label);
        await tester.pumpAndSettle();
        expect(selections['cleaning'], '104');

        await tester.ensureVisible(collapse);
        await tester.tap(collapse);
        await tester.pumpAndSettle();
        expect(tester.widget<Text>(label).maxLines, 1);
        expect(tester.getSize(tile).height, collapsedHeight);
        expect(selections['cleaning'], '104');
        expect(tester.takeException(), isNull);
      },
    );
  }

  if (const bool.fromEnvironment('UPDATE_UI_PREVIEWS')) {
    testWidgets('render package booking options preview', (tester) async {
      await pump(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => selectPackagePurchase(context, _cleaningPlan()),
              child: const Text('Open package options'),
            ),
          ),
        ),
        width: 390,
        scale: 1,
      );
      await tester.tap(find.text('Open package options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('4 BHK'));
      await tester.pumpAndSettle();
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('booking-detail-preview')),
      );
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final folder = Directory('output/ui-preview');
        await folder.create(recursive: true);
        await File('${folder.path}/package-options-aligned.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    });
  }
}
