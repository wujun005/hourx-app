import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/features/booking/confirmation_rules.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/commerce/native_payment.dart';
import 'package:hourx_app/features/home/home_page.dart';
import 'package:hourx_app/features/packages/package_purchase.dart';

void main() {
  setUp(() {
    Get.testMode = true;
    Get.addTranslations(AppTranslations().keys);
    Get.locale = const Locale('en');
  });
  tearDown(Get.reset);

  test('Dubai calendar and minimum lead do not follow the device timezone', () {
    final utc = DateTime.utc(2026, 10, 24, 22, 30);
    expect(dubaiToday(utc), DateTime(2026, 10, 25));
    final day = DateTime(2026, 10, 25);
    expect(meetsBookingLeadTime(day, '03:30', now: utc), isFalse);
    expect(meetsBookingLeadTime(day, '04:29', now: utc), isFalse);
    expect(meetsBookingLeadTime(day, '04:30', now: utc), isTrue);
    final lastSlot = DateTime.utc(2026, 12, 17, 14);
    final thursday = DateTime(2026, 12, 17);
    expect(meetsBookingLeadTime(thursday, '20:00', now: lastSlot), isTrue);
    expect(
      meetsBookingLeadTime(
        thursday,
        '20:00',
        now: lastSlot.add(const Duration(minutes: 27)),
      ),
      isFalse,
    );
    expect(meetsBookingLeadTime(day, '25:00', now: utc), isFalse);
    expect(meetsBookingLeadTime(day, 'morning', now: utc), isFalse);
  });

  test(
    'package appointments respect the exact Dubai cutoff across midnight',
    () {
      final monday = DateTime(2026, 12, 14);
      final tuesday = DateTime(2026, 12, 15);
      final afternoon = DateTime.utc(2026, 12, 14, 11); // 15:00 in Dubai
      final evening = DateTime.utc(2026, 12, 14, 16); // 20:00 in Dubai
      expect(firstPackageBookingDay(laterVisit: false, now: afternoon), monday);
      expect(firstPackageBookingDay(laterVisit: true, now: afternoon), tuesday);
      bool allowed(DateTime now, String time, {bool first = false}) =>
          meetsPackageLeadTime(
            first ? monday : tuesday,
            time,
            laterVisit: !first,
            now: now,
          );
      expect(allowed(afternoon, '16:59', first: true), isFalse);
      expect(allowed(afternoon, '17:00', first: true), isTrue);
      expect(allowed(afternoon, '11:59-12:59'), isFalse);
      expect(allowed(afternoon, '12:00-13:00'), isTrue);
      expect(allowed(evening, '16:30'), isFalse);
      expect(allowed(evening, '5:00 PM'), isTrue);
      expect(allowed(evening, '5:00 AM'), isFalse);
      expect(allowed(evening, '24:00'), isFalse);
      final beforeMidnight = DateTime.utc(2026, 12, 14, 19, 50);
      expect(
        meetsPackageLeadTime(
          tuesday,
          '00:30',
          laterVisit: false,
          now: beforeMidnight,
        ),
        isTrue,
      );
      expect(
        firstPackageBookingDay(
          laterVisit: true,
          now: DateTime.utc(2026, 12, 13, 22, 30),
        ),
        monday,
      );
    },
  );

  test('native checkout rejects mismatched and malformed intent secrets', () {
    expect(
      stripeIntentId(const PaymentLaunch(clientSecret: 'pi_ABC_secret_test')),
      'pi_ABC',
    );
    expect(
      stripeIntentId(
        const PaymentLaunch(clientSecret: 'seti_ABC_secret_test', setup: true),
      ),
      'seti_ABC',
    );
    expect(
      stripeIntentId(const PaymentLaunch(clientSecret: 'seti_ABC_secret_test')),
      isNull,
    );
    expect(
      stripeIntentId(
        const PaymentLaunch(clientSecret: 'pi_ABC_secret_test', setup: true),
      ),
      isNull,
    );
    expect(
      stripeIntentId(const PaymentLaunch(clientSecret: 'pi_ABC_secret_')),
      isNull,
    );
  });

  test('package purchase requires valid options without a single-first-service selection', () {
    final plan = PackagePurchasePlan.parse({
      'displaySalePrice': '100.00',
      'items': [
        {
          'packageItemId': 11,
          'spuId': 101,
          'redeemTimes': 2,
          'spuNameI18n': {'en': 'Cleaning'},
          'skuId': 1001,
        },
        {
          'packageItemId': 12,
          'spuId': 102,
          'redeemTimes': 1,
          'skuOptions': [
            {'skuId': 1002},
            {'skuId': 1003},
          ],
        },
      ],
    })!;
    expect(plan.subtotal, 100);
    // Catalog price is indicative; it cannot invent a tax-inclusive bill.
    expect(plan.choiceFor({'11': '1001'}), isNull);
    expect(plan.choiceFor({'11': '1001', '12': '9999'}), isNull);
    final choice = plan.choiceFor({'11': '1001', '12': '1003'})!;
    expect(choice.selections, [
      {'packageItemId': 12, 'spuId': 102, 'skuId': 1003},
    ]);
  });

  test('package quote uses the exact server bill without a fixed VAT rate', () {
    final quote = PackagePriceQuote.parse({
      'salePrice': '111.10',
      'taxPrice': '7.77',
      'totalPriceWithTax': '118.87',
    })!;
    expect(quote.subtotal, 111.10);
    expect(quote.tax, 7.77);
    expect(quote.total, 118.87);
    expect(PackagePriceQuote.parse({'salePrice': 100}), isNull);
    expect(
      PackagePriceQuote.parse({
        'salePrice': 100,
        'taxPrice': -1,
        'totalPriceWithTax': 99,
      }),
      isNull,
    );
    expect(
      PackagePriceQuote.parse({
        'salePrice': 100,
        'taxPrice': 7,
        'totalPriceWithTax': 999,
      }),
      isNull,
    );
    expect(
      quote.samePrice(
        PackagePriceQuote.parse({
          'salePrice': 111.10,
          'taxPrice': 7.77,
          'totalPriceWithTax': 118.87,
        })!,
      ),
      isTrue,
    );
    expect(
      quote.samePrice(
        const PackagePriceQuote(subtotal: 111.10, tax: 8.77, total: 119.87),
      ),
      isFalse,
    );
  });

  test(
    'packages reject missing prices and unsupported first-visit services',
    () {
      expect(PackagePurchasePlan.parse({'items': []}), isNull);
      expect(
        PackagePurchasePlan.parse({'displaySalePrice': '-1', 'items': []}),
        isNull,
      );
      expect(
        PackagePurchasePlan.parse({
          'displaySalePrice': 99,
          'items': [
            {'spuId': 1, 'redeemTimes': 1},
          ],
        }),
        isNull,
      );
      final cards = parsePackageGroups([
        {
          'id': 1,
          'displaySalePrice': '249.50',
          'nameI18n': {'en': 'Plan'},
        },
      ]);
      expect(cards.single.cards.single.price, 249.5);
      expect(
        parsePackageGroups([
          {'id': 1, 'salePrice': 'bad'},
        ]),
        isEmpty,
      );
    },
  );
}
