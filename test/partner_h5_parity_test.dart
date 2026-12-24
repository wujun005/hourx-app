import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/account/partner_application.dart';
import 'package:hourx_app/features/account/partner_page.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/packages/package_purchase.dart';

const _common = <String, dynamic>{
  'email': 'fixture@example.com',
  'mobile': '+971501234567',
  'whatsapp': '+971501234567',
  'workingHours': '08:00-20:00',
  'saturdayService': 1,
  'sundayService': 1,
  'publicHolidayService': 1,
  'emergencyService': 0,
  'wearUniform': 1,
};
const _person = <String, dynamic>{
  ..._common,
  'supplierType': 2,
  'fullName': 'Fixture Person',
  'dateOfBirth': '1990-01-10',
  'nationality': 'Fixture nationality',
  'residentialCity': 'Dubai',
};

class _OnboardingApi extends ApiClient {
  final writes = <Map<String, dynamic>>[];
  Completer<void>? pending;

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    expect(path, '/client/supplier/onboarding/service-categories');
    return <dynamic>[];
  }

  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    expect(path, '/client/supplier/onboarding/submit');
    writes.add(Map.of(body));
    await pending?.future;
    return <String, dynamic>{};
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    Get.testMode = true;
    Get.addTranslations(AppTranslations().keys);
    Get.locale = const Locale('en');
  });
  tearDown(Get.reset);

  test(
    'individual enrollment needs identity and ignores company-only fields',
    () {
      final now = DateTime(2026, 11, 4);
      expect(partnerApplicationError(_person, now: now), isNull);
      for (final field in ['fullName', 'nationality', 'residentialCity']) {
        expect(
          partnerApplicationError({..._person, field: ''}, now: now),
          'partner.required',
        );
      }
      expect(
        partnerApplicationError({..._person, 'fullName': 'A' * 256}, now: now),
        'partner.required',
      );
      expect(
        partnerApplicationError({
          ..._person,
          'nationality': 'A' * 65,
        }, now: now),
        'partner.required',
      );
      expect(
        partnerApplicationError({
          ..._person,
          'otherCommunityOnboarded': 1,
          'applyRenmark': '',
          'totalAvailableWorkers': -1,
        }, now: now),
        isNull,
      );
      expect(
        partnerApplicationError({..._person, 'yearsInBusiness': -1}, now: now),
        'partner.invalidNumber',
      );
    },
  );

  test(
    'birth dates use real calendar dates and permit today without an age rule',
    () {
      final now = DateTime(2026, 11, 4);
      for (final birth in [
        '2026-11-05',
        '2024-02-30',
        '0000-01-01',
        '',
        '2026-1-1',
      ]) {
        expect(
          partnerApplicationError({..._person, 'dateOfBirth': birth}, now: now),
          'partner.birthInvalid',
        );
      }
      for (final birth in ['2026-11-04', '2024-02-29', '2000-01-01']) {
        expect(
          partnerApplicationError({..._person, 'dateOfBirth': birth}, now: now),
          isNull,
        );
      }
      expect(
        partnerApplicationError({..._person, 'supplierType': 3}, now: now),
        'partner.required',
      );
      expect(
        partnerApplicationError({..._person, 'supplierType': 1}, now: now),
        'partner.required',
      );
    },
  );

  test('package offered flags match H5 numeric zero while keeping legacy missing flags', () {
    for (final flag in [0, 0.0, '0', '0.0', ' 0 ', false, ' ']) {
      expect(packageSkuOffered(flag), isFalse, reason: '$flag');
    }
    for (final flag in [
      null,
      '',
      1,
      '1',
      true,
      'legacy',
      double.nan,
      double.infinity,
    ]) {
      expect(packageSkuOffered(flag), isTrue, reason: '$flag');
    }
    final plan = PackagePurchasePlan.parse({
      'items': [
        {
          'packageItemId': 11,
          'spuId': 101,
          'bindType': 1,
          'redeemTimes': 2,
          'skuOptions': [
            {'skuId': 1001, 'valid': '0.0'},
            {'skuId': 1002, 'valid': false},
            {'skuId': 1003},
          ],
        },
      ],
    });
    expect(plan!.items.single.options.map((option) => option.id), ['1003']);
    expect(plan.initialSelections, {'11': '1003'});
  });

  Future<_OnboardingApi> pump(
    WidgetTester tester, {
    String language = 'en',
    double scale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 844);
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final api = Get.put<ApiClient>(_OnboardingApi()) as _OnboardingApi;
    await tester.pumpWidget(
      GetMaterialApp(
        theme: AppTheme.light,
        translations: AppTranslations(),
        locale: Locale(language),
        supportedLocales: LocaleController.supportedLocales,
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const PartnerPage(),
      ),
    );
    await tester.pumpAndSettle();
    return api;
  }

  Future<void> show(
    WidgetTester tester,
    Finder target, {
    double delta = 220,
  }) async {
    await tester.scrollUntilVisible(
      target,
      delta,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
  }

  Future<void> chooseBit(
    WidgetTester tester,
    String label,
    String choice,
  ) async {
    final parent = find.byKey(ValueKey('partner-choice-$label'));
    await show(tester, parent);
    await tester.tap(
      find.descendant(
        of: parent,
        matching: find.widgetWithText(ChoiceChip, choice),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'public enrollment submits only company identity and prevents duplicate writes',
    (tester) async {
      final api = await pump(tester);
      expect(
        find.byKey(const ValueKey('partner-type-individual')),
        findsNothing,
      );
      Future<void> companyField(String label, String value) async {
        final parent = find.widgetWithText(HourxField, label.tr);
        await show(tester, parent);
        await tester.enterText(
          find.descendant(of: parent, matching: find.byType(TextField)),
          value,
        );
      }

      await companyField('partner.company', 'Fixture Company');
      await companyField('partner.license', 'L-123');
      final expiry = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'partner.expiry'.tr,
      );
      await show(tester, expiry);
      tester.widget<TextField>(expiry).controller!.text = '2030-01-01';
      await companyField('partner.office', 'Fixture office');
      await companyField('partner.contact', 'Fixture contact');
      await companyField('partner.email', 'fixture@example.com');
      final phone = find.byKey(
        ValueKey('partner-phone-${'partner.mobile'.tr}'),
      );
      await show(tester, phone);
      await tester.enterText(phone, '501234567');
      await chooseBit(tester, 'partner.emergency'.tr, 'partner.no'.tr);
      await chooseBit(tester, 'partner.uniform'.tr, 'partner.yes'.tr);
      final submit = find.text('partner.submit'.tr);
      await show(tester, submit);
      api.pending = Completer<void>();
      await tester.tap(submit);
      await tester.pump();
      final button = tester.widget<HourxButton>(find.byType(HourxButton));
      button.onPressed?.call();
      await tester.pump();
      expect(api.writes, hasLength(1));
      api.pending!.complete();
      await tester.pumpAndSettle();
      expect(api.writes.single, {
        ..._common,
        'supplierType': 1,
        'companyName': 'Fixture Company',
        'tradeLicenseNo': 'L-123',
        'licenseExpiry': '2030-01-01',
        'officeAddress': 'Fixture office',
        'contactPerson': 'Fixture contact',
        'emaarOnboarded': 0,
        'nakheelOnboarded': 0,
        'dubaiHoldingsOnboarded': 0,
        'otherCommunityOnboarded': 0,
        'applyRenmark': null,
        'vatTrn': null,
        'vatTrnFile': null,
        'yearsInBusiness': null,
        'totalAvailableWorkers': null,
        'minLeadTimeHours': null,
        'weekendService': 1,
        'expectedServiceCategoryIds': null,
        'expectedServiceRemark': null,
      });
      expect(
        api.writes.single.keys.toSet().intersection({
          'fullName',
          'dateOfBirth',
          'nationality',
          'residentialCity',
        }),
        isEmpty,
      );
      expect(find.text('partner.done'.tr), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final language in ['en', 'zh', 'ar']) {
    testWidgets('company enrollment fits 320px and large text in $language', (
      tester,
    ) async {
      final api = await pump(tester, language: language, scale: 1.4);
      expect(
        find.byKey(const ValueKey('partner-type-individual')),
        findsNothing,
      );
      final company = find.widgetWithText(HourxField, 'partner.company'.tr);
      await show(tester, company);
      expect(company, findsOneWidget);
      expect(tester.takeException(), isNull);
      final submit = find.text('partner.submit'.tr);
      await show(tester, submit);
      expect(tester.takeException(), isNull);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(api.writes, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }
}
