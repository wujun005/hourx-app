import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';

/// [original] must describe the same selection and VAT basis as the zero price.
class ZeroPriceLabel extends StatelessWidget {
  const ZeroPriceLabel({super.key, this.original, this.style});

  final num? original;
  final TextStyle? style;

  static const green = Color(0xFF087561);

  @override
  Widget build(BuildContext context) {
    final current = style ?? AppText.price;
    final old = original;
    final compare = old != null && old.isFinite && old >= 0.005
        ? 'AED ${old.toStringAsFixed(2)}'
        : null;
    return Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 2,
      children: [
        if (compare != null)
          Text(
            compare,
            semanticsLabel: '${'pkg.originalPrice'.tr} $compare',
            textDirection: TextDirection.ltr,
            style: current.copyWith(
              color: const Color(0xFF657384),
              decoration: TextDecoration.lineThrough,
              decorationThickness: 1.4,
              fontWeight: FontWeight.w500,
              fontSize: ((current.fontSize ?? 18) * .76)
                  .clamp(12, 16)
                  .toDouble(),
            ),
          ),
        Text(
          'AED 0.00',
          textDirection: TextDirection.ltr,
          style: current.copyWith(color: green, fontWeight: FontWeight.w800),
        ),
      ],
    );
  }
}

class ZeroPriceTotal extends StatelessWidget {
  const ZeroPriceTotal({
    super.key,
    required this.label,
    this.original,
    this.showHint = true,
  });
  final String label;
  final num? original;
  final bool showHint;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: AppText.label.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              flex: 2,
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: ZeroPriceLabel(
                  original: original,
                  style: AppText.price.copyWith(fontSize: 20),
                ),
              ),
            ),
          ],
        ),
        if (showHint) ...[
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(
              color: const Color(0xFFEAF7F1),
              borderRadius: BorderRadius.circular(10),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                const Icon(
                  Icons.check_circle_outline_rounded,
                  size: 18,
                  color: ZeroPriceLabel.green,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'pay.noPaymentRequired'.tr,
                    style: AppText.label.copyWith(
                      color: ZeroPriceLabel.green,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
