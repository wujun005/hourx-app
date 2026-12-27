import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/booking/booking_policy_panel.dart';
import 'package:hourx_app/features/orders/order_repository.dart';

typedef CancellationChoice = ({RefundReason reason, String remark});

class OrderCancellationDialog extends StatefulWidget {
  const OrderCancellationDialog({
    super.key,
    required this.quote,
    required this.reasons,
  });

  final CancellationQuote quote;
  final List<RefundReason> reasons;

  @override
  State<OrderCancellationDialog> createState() =>
      _OrderCancellationDialogState();
}

class _OrderCancellationDialogState extends State<OrderCancellationDialog> {
  late RefundReason _selected = widget.reasons.first;
  final _reasonField = GlobalKey();
  bool _agreed = false;
  String _remark = '';

  void _select(RefundReason reason) {
    if (_selected.code == reason.code) return;
    setState(() => _selected = reason);
    if (!reason.remarkRequired) return;
    // On a short screen the new field can appear below the scrollable viewport.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final field = _reasonField.currentContext;
      if (field != null) {
        Scrollable.ensureVisible(
          field,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          duration: const Duration(milliseconds: 180),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final quote = widget.quote;
    final note = _selected.remarkRequired ? _remark.trim() : '';
    final missing = _selected.remarkRequired && note.isEmpty;
    return Dialog(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('orders.cancelTitle'.tr, style: AppText.title),
            const SizedBox(height: 16),
            if (quote.refund) ...[
              HourxAmountRow(
                label: 'orders.handlingFee'.tr,
                amount: formatAed(quote.handlingFee!),
              ),
              const SizedBox(height: 8),
              HourxAmountRow(
                label: 'orders.estimatedRefund'.tr,
                amount: formatAed(quote.amount!),
              ),
              const SizedBox(height: 12),
            ],
            for (final reason in widget.reasons) _reasonOption(reason),
            if (_selected.remarkRequired)
              _ReasonField(
                key: _reasonField,
                value: _remark,
                missing: missing,
                onChanged: (text) => setState(() => _remark = text),
              ),
            if (!quote.refund) ...[
              const SizedBox(height: 8),
              Text(
                'orders.noRefundCancel'.tr,
                style: AppText.body.copyWith(fontSize: 13, height: 1.4),
              ),
            ],
            const SizedBox(height: 12),
            BookingPolicyConsent(
              compact: true,
              agreed: _agreed,
              onAgreed: (value) => setState(() => _agreed = value),
            ),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () => Navigator.pop(context),
              child: Text('orders.keepBooking'.tr, textAlign: TextAlign.center),
            ),
            const SizedBox(height: 8),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.danger,
                disabledBackgroundColor: AppColors.line,
                foregroundColor: Colors.white,
                disabledForegroundColor: AppColors.mist,
              ),
              onPressed: !_agreed || missing
                  ? null
                  : () => Navigator.pop(context, (
                      reason: _selected,
                      remark: note,
                    )),
              child: Text(
                'orders.confirmCancel'.tr,
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _reasonOption(RefundReason reason) {
    final selected = _selected.code == reason.code;
    return Semantics(
      checked: selected,
      inMutuallyExclusiveGroup: true,
      child: ListTile(
        minTileHeight: 44,
        minLeadingWidth: 22,
        horizontalTitleGap: 12,
        contentPadding: EdgeInsets.zero,
        leading: Icon(
          selected ? Icons.radio_button_checked : Icons.radio_button_off,
          color: selected ? const Color(0xFF086946) : AppColors.mist,
          size: 22,
        ),
        title: Text(reason.label, style: AppText.label.copyWith(fontSize: 15)),
        onTap: () => _select(reason),
      ),
    );
  }
}

class _ReasonField extends StatelessWidget {
  const _ReasonField({
    super.key,
    required this.value,
    required this.missing,
    required this.onChanged,
  });

  final String value;
  final bool missing;
  final ValueChanged<String> onChanged;

  static const _red = Color(0xFFB42318);

  @override
  Widget build(BuildContext context) {
    final title = 'orders.reason'.tr;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(
        color: missing ? _red : AppColors.success,
        width: 1.3,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 4),
        ExcludeSemantics(
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text.rich(
                TextSpan(
                  text: title,
                  children: const [
                    TextSpan(
                      text: ' *',
                      style: TextStyle(color: _red),
                    ),
                  ],
                ),
                style: AppText.label.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xFFFEE4E2),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  child: Text(
                    'orders.reasonRequired'.tr,
                    style: AppText.label.copyWith(fontSize: 12, color: _red),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Semantics(
          label: title,
          isRequired: true,
          child: TextFormField(
            key: const ValueKey('refund-reason-input'),
            initialValue: value,
            onChanged: onChanged,
            minLines: 2,
            maxLines: 4,
            keyboardType: TextInputType.multiline,
            textInputAction: TextInputAction.done,
            textCapitalization: TextCapitalization.sentences,
            scrollPadding: const EdgeInsets.all(40),
            style: AppText.body.copyWith(color: AppColors.ink, fontSize: 15),
            decoration: InputDecoration(
              hintText: 'orders.reasonHint'.tr,
              hintMaxLines: 3,
              hintStyle: AppText.body,
              fillColor: AppColors.paper,
              contentPadding: const EdgeInsets.all(12),
              enabledBorder: border,
              focusedBorder: border.copyWith(
                borderSide: border.borderSide.copyWith(width: 2),
              ),
            ),
          ),
        ),
        if (missing)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Semantics(
              liveRegion: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.error_outline, color: _red, size: 18),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'orders.reasonMissing'.tr,
                      style: AppText.label.copyWith(color: _red),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
