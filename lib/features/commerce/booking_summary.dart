import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/ui/links.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/commerce/zero_price.dart';
import 'package:hourx_app/features/commerce/voucher_quote.dart';
import 'package:hourx_app/features/booking/visit_flow.dart';

List<CheckoutSelection> describeBookingSelection(VisitFlow flow) {
  final product = flow.product;
  if (product == null) return const [];
  return [
    for (final group in product.specs)
      for (final option in group.options)
        if (option.id == flow.specChoice[group.id])
          CheckoutSelection(label: group.label, value: option.label),
    for (final addon in product.addons)
      if ((flow.qty[addon.id] ?? 0) > 0)
        CheckoutSelection(label: addon.label, value: '× ${flow.qty[addon.id]}'),
  ];
}

class BookingPriceSummary extends StatelessWidget {
  const BookingPriceSummary({
    super.key,
    required this.title,
    required this.subtotal,
    required this.tax,
    required this.total,
    this.originalTotal,
    this.selections = const [],
    this.showPolicy = true,
    this.showAmounts = true,
    this.voucher,
    this.promo,
  });
  final String title;
  final num? subtotal;
  final num? tax;
  final num? total;
  final num? originalTotal;
  final List<CheckoutSelection> selections;
  final bool showPolicy;
  final bool showAmounts;
  final VoucherQuote? voucher;
  final Widget? promo;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title.isNotEmpty) ...[
          Text(title, style: AppText.title.copyWith(fontSize: 17)),
          const SizedBox(height: 12),
        ],
        for (final selection in selections)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    selection.label,
                    style: AppText.body.copyWith(fontSize: 12),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    selection.value,
                    textDirection:
                        RegExp(r'[\u0600-\u06ff\u0750-\u077f]')
                            .hasMatch(selection.value)
                        ? TextDirection.rtl
                        : TextDirection.ltr,
                    textAlign: Directionality.of(context) == TextDirection.rtl
                        ? TextAlign.left
                        : TextAlign.right,
                    style: AppText.label.copyWith(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        if (showAmounts) ...[
          if (selections.isNotEmpty) const Divider(height: 22),
          if (subtotal != null) _row('summary.beforeTax'.tr, subtotal!),
          if (promo != null && total != 0) ...[
            const SizedBox(height: 8),
            promo!,
            const SizedBox(height: 8),
          ],
          if (tax != null) _row('confirm.vat'.tr, tax!),
          const SizedBox(height: 5),
          if (total == 0)
            ZeroPriceTotal(
              label: 'summary.totalInclTax'.tr,
              original: originalTotal,
            )
          else if (total != null)
            _row('summary.totalInclTax'.tr, total!, strong: true),
          if (total != 0 && (subtotal == null || tax == null))
            Text(
              'cart.taxPending'.tr,
              style: AppText.body.copyWith(fontSize: 11),
            ),
        ],
        if (voucher case final applied?)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: HourxAmountRow(
              label: '${'voucher.discount'.tr} (${applied.code})',
              amount: '−AED ${applied.discount.toStringAsFixed(2)}',
              labelStyle: AppText.label.copyWith(
                color: const Color(0xFF086946),
                fontSize: 12,
              ),
              amountStyle: AppText.label.copyWith(
                color: const Color(0xFF086946),
                fontSize: 12,
              ),
            ),
          ),
        if (showPolicy) ...[
          const SizedBox(height: 12),
          Text(
            total == 0 ? 'receipt.freePolicy'.tr : 'receipt.policySummary'.tr,
            style: AppText.body.copyWith(fontSize: 11),
          ),
          TextButton.icon(
            onPressed: openBookingPolicy,
            icon: const Icon(Icons.open_in_new, size: 14),
            label: Text('flow.policy'.tr),
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              textStyle: AppText.label.copyWith(fontSize: 12),
            ),
          ),
        ],
      ],
    );
  }

  Widget _row(String label, num amount, {bool strong = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: HourxAmountRow(
      label: label,
      amount: 'AED ${amount.toStringAsFixed(2)}',
      labelStyle: strong ? AppText.label : AppText.body.copyWith(fontSize: 12),
      amountStyle: strong
          ? AppText.price.copyWith(fontSize: 20)
          : AppText.label.copyWith(fontSize: 12),
    ),
  );
}

({num subtotal, num tax, num total})? parseBookingQuote(dynamic value) {
  if (value is! Map || !offeredSkuFlag(value['valid'])) return null;
  num? amount(dynamic value) {
    final parsed = value is num ? value : num.tryParse('$value');
    return parsed != null && parsed.isFinite && parsed >= 0 ? parsed : null;
  }

  final subtotal = amount(value['totalPrice']);
  final tax = amount(value['totalTaxPrice']);
  final total = amount(value['totalPriceWithTax']);
  if (subtotal == null ||
      tax == null ||
      total == null ||
      (total == 0 && (subtotal != 0 || tax != 0)) ||
      (subtotal + tax - total).abs() > 0.02) {
    return null;
  }
  return (subtotal: subtotal, tax: tax, total: total);
}
