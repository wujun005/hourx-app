import 'package:flutter_test/flutter_test.dart';
import 'package:hourx_app/features/commerce/booking_summary.dart';

void main() {
  test(
    'booking quote accepts server amounts without a fixed tax assumption',
    () {
      final quote = parseBookingQuote({
        'totalPrice': '100.00',
        'totalTaxPrice': '0.00',
        'totalPriceWithTax': '100.00',
      });
      expect(quote, (subtotal: 100, tax: 0, total: 100));
    },
  );

  test('incomplete or inconsistent quotes cannot reach payment', () {
    for (final value in [
      null,
      {'totalPrice': 100, 'totalPriceWithTax': 105},
      {'totalPrice': 100, 'totalTaxPrice': 5, 'totalPriceWithTax': 120},
      {'totalPrice': 0.01, 'totalTaxPrice': 0, 'totalPriceWithTax': 0},
      {'totalPrice': 0, 'totalTaxPrice': 0.01, 'totalPriceWithTax': 0},
      {'totalPrice': -100, 'totalTaxPrice': 5, 'totalPriceWithTax': -95},
      {'totalPrice': 'NaN', 'totalTaxPrice': 5, 'totalPriceWithTax': 105},
      {
        'totalPrice': 100,
        'totalTaxPrice': 5,
        'totalPriceWithTax': double.infinity,
      },
    ]) {
      expect(parseBookingQuote(value), isNull, reason: '$value');
    }
  });
}
