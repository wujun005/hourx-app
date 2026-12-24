import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';

/// Only verified checkouts should supply a payment amount. A local booking
/// or a receipt opened by ID alone can present its own non-payment title.
class PaymentReceipt extends StatelessWidget {
  const PaymentReceipt({
    super.key,
    required this.children,
    this.amountPaid,
    this.title,
    this.message,
  });

  final List<Widget> children;
  final num? amountPaid;
  final String? title;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final paid = amountPaid;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
                decoration: BoxDecoration(
                  color: AppColors.paper,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: AppColors.line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: CircleAvatar(
                        radius: 30,
                        backgroundColor: AppColors.successSoft,
                        foregroundColor: AppColors.success,
                        child: Icon(
                          title == null
                              ? Icons.check_rounded
                              : Icons.event_note_outlined,
                          size: 36,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Semantics(
                      header: true,
                      liveRegion: true,
                      child: Text(
                        title ??
                            (paid == 0
                                    ? 'pay.noPaymentRequired'
                                    : 'pay.success')
                                .tr,
                        textAlign: TextAlign.center,
                        style: AppText.screen,
                      ),
                    ),
                    if (paid != null && paid > 0) ...[
                      const SizedBox(height: 14),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: HourxAmountRow(
                          label: 'pay.receiptAmount'.tr,
                          amount: 'AED ${paid.toStringAsFixed(2)}',
                          amountStyle: AppText.price,
                        ),
                      ),
                    ],
                    if (message != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        message!,
                        textAlign: TextAlign.center,
                        style: AppText.body,
                      ),
                    ],
                    const SizedBox(height: 16),
                    ...children,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ReceiptSummaryCard extends StatelessWidget {
  const ReceiptSummaryCard({
    super.key,
    required this.title,
    required this.children,
    this.reference,
    this.serviceLabel,
    this.when,
    this.address,
    this.amount,
  });

  final String title;
  final String? reference;
  final String? serviceLabel;
  final String? when;
  final String? address;
  final String? amount;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[
      if (reference case final number?)
        _ReceiptRow(label: 'pay.receiptOrder'.tr, value: number),
      _ReceiptRow(label: serviceLabel ?? 'pay.receiptService'.tr, value: title),
      if (when case final date? when date.isNotEmpty)
        _ReceiptRow(label: 'pay.receiptSchedule'.tr, value: date),
      if (address case final place? when place.isNotEmpty)
        _ReceiptRow(label: 'confirm.serviceAddress'.tr, value: place),
      if (amount case final paid?)
        _ReceiptRow(
          label: 'pay.receiptAmount'.tr,
          value: paid,
          emphasized: true,
        ),
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var index = 0; index < rows.length; index++) ...[
            if (index > 0) const Divider(height: 1, color: Color(0xFFE8EDF2)),
            rows[index],
          ],
          ...children,
        ],
      ),
    );
  }
}

class _ReceiptRow extends StatelessWidget {
  const _ReceiptRow({
    required this.label,
    required this.value,
    this.emphasized = false,
  });

  final String label;
  final String value;
  final bool emphasized;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: emphasized
        ? HourxAmountRow(
            label: label,
            amount: value,
            labelStyle: AppText.label.copyWith(
              fontSize: 12,
              color: AppColors.mist,
            ),
            amountStyle: AppText.label.copyWith(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                flex: 5,
                child: Text(
                  label,
                  style: AppText.label.copyWith(
                    fontSize: 12,
                    color: AppColors.mist,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 7,
                child: Text(
                  value,
                  textAlign: TextAlign.end,
                  style: AppText.label.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                  ),
                ),
              ),
            ],
          ),
  );
}
