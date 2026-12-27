import 'package:flutter/material.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/ui/links.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/commerce/zero_price.dart';

class BookingPolicyLine {
  const BookingPolicyLine({
    required this.title,
    this.meta = '',
    required this.amount,
  });

  final String title;
  final String meta;
  final String amount;
}

/// The same confirmation card the website shows before payment.
class BookingPolicyPanel extends StatelessWidget {
  const BookingPolicyPanel({
    super.key,
    required this.agreed,
    required this.onAgreed,
    this.lines = const [],
    this.subtotal,
    this.tax,
    this.total,
    this.free = false,
    this.originalTotal,
    this.showSummary = true,
    this.showHeader = true,
    this.packageVisit = false,
    this.includesPackage = false,
    this.continueLabel,
    this.onContinue,
  });

  final bool agreed;
  final ValueChanged<bool> onAgreed;
  final List<BookingPolicyLine> lines;
  final String? subtotal;
  final String? tax;
  final String? total;
  final bool free;
  final num? originalTotal;
  final bool showSummary;
  final bool showHeader;
  final bool packageVisit;

  /// A cart checkout that contains both a package and a regular service.
  final bool includesPackage;
  final String? continueLabel;
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) {
    final language = Localizations.localeOf(context).languageCode;
    final copy = _PolicyCopy.of(language);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showHeader) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  packageVisit ? copy.packageTitle : copy.title,
                  style: AppText.title.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                onPressed: () => Navigator.pop(context, false),
                icon: const Icon(Icons.close_rounded, size: 20),
                style: IconButton.styleFrom(backgroundColor: AppColors.canvas),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            packageVisit ? copy.packageGuide : copy.subtitle,
            style: AppText.body.copyWith(fontSize: 13),
          ),
        ],
        if (showSummary &&
            (lines.isNotEmpty || subtotal != null || total != null)) ...[
          const SizedBox(height: 16),
          _Summary(
            lines: lines,
            subtotal: subtotal,
            tax: tax,
            total: total,
            free: free,
            originalTotal: originalTotal,
            subtotalLabel: copy.subtotal,
            vatLabel: copy.vat,
            totalLabel: copy.total,
          ),
        ],
        const SizedBox(height: 8),
        if (free) ...[
          if (packageVisit || includesPackage)
            Text(
              copy.packageForfeit,
              style: AppText.body.copyWith(fontSize: 13, height: 1.45),
            ),
          Text(
            copy.noticeReschedule,
            style: AppText.body.copyWith(fontSize: 13, height: 1.45),
          ),
        ] else if (packageVisit)
          Text(
            copy.packageForfeit,
            style: AppText.body.copyWith(fontSize: 14, height: 1.45),
          )
        else ...[
          if (includesPackage) ...[
            _RuleRow(
              rule: _PolicyRule(
                Icons.inventory_2_outlined,
                copy.packagePurchaseLabel,
                [_PolicyStatus(copy.packageNoRefund, refund: false)],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                copy.mixedServiceScope,
                style: AppText.body.copyWith(fontSize: 12, height: 1.4),
              ),
            ),
          ],
          for (final rule in copy.rules) _RuleRow(rule: rule),
          const SizedBox(height: 16),
          _Notice(fee: copy.noticeFee, reschedule: copy.noticeReschedule),
        ],
        const SizedBox(height: 12),
        BookingPolicyConsent(
          agreed: agreed,
          onAgreed: onAgreed,
          packageVisit: packageVisit && !free,
          includesPackage: includesPackage && !free,
        ),
        if (continueLabel != null) ...[
          const SizedBox(height: 8),
          SizedBox(
            key: const ValueKey('booking-policy-continue'),
            width: double.infinity,
            child: FilledButton(
              onPressed: agreed ? onContinue : null,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.ink,
                minimumSize: const Size(48, 52),
                disabledBackgroundColor: const Color(0xFF8A8A8A),
                foregroundColor: Colors.white,
                disabledForegroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                textStyle: AppText.button,
              ),
              child: Text(continueLabel!, textAlign: TextAlign.center),
            ),
          ),
        ],
      ],
    );
  }
}

/// Highlighted agreement row. The checkbox stays a [CheckboxListTile] so the
/// confirmation sheet can be toggled by tests and by a large tap target.
class BookingPolicyConsent extends StatelessWidget {
  const BookingPolicyConsent({
    super.key,
    required this.agreed,
    required this.onAgreed,
    this.compact = false,
    this.packageVisit = false,
    this.includesPackage = false,
  });

  final bool agreed;
  final bool compact;
  final ValueChanged<bool> onAgreed;
  final bool packageVisit;
  final bool includesPackage;

  @override
  Widget build(BuildContext context) {
    final copy = _PolicyCopy.of(Localizations.localeOf(context).languageCode);
    final border = agreed ? const Color(0xFF086946) : const Color(0xFFE2A322);
    final fill = agreed ? const Color(0xFFEAF6EF) : const Color(0xFFFFF6DE);
    return Material(
      color: fill,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: border, width: 1.5),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(
          checkboxTheme: CheckboxThemeData(
            side: const BorderSide(color: Color(0xFF111111), width: 2.2),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
            ),
            fillColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected)
                  ? (compact ? border : const Color(0xFF111111))
                  : Colors.white,
            ),
            checkColor: const WidgetStatePropertyAll(Colors.white),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CheckboxListTile(
              contentPadding: compact
                  ? const EdgeInsetsDirectional.fromSTEB(4, 0, 10, 0)
                  : const EdgeInsetsDirectional.fromSTEB(8, 4, 12, 0),
              minTileHeight: compact ? 44 : null,
              minLeadingWidth: 40,
              horizontalTitleGap: compact ? 4 : 8,
              controlAffinity: ListTileControlAffinity.leading,
              visualDensity: VisualDensity.standard,
              value: agreed,
              onChanged: (value) => onAgreed(value == true),
              title: Text(
                packageVisit
                    ? copy.packageAgree
                    : includesPackage
                    ? copy.mixedAgree
                    : copy.agreeLead,
                style: AppText.label.copyWith(
                  fontSize: compact ? 14 : 15,
                  height: 1.3,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF1A1A1A),
                ),
              ),
            ),
            if (!packageVisit)
              Padding(
                padding: EdgeInsetsDirectional.only(
                  start: compact ? 48 : 56,
                  end: 12,
                  bottom: compact ? 4 : 10,
                ),
                child: TextButton(
                  onPressed: openBookingPolicy,
                  style: TextButton.styleFrom(
                    padding: compact
                        ? const EdgeInsets.only(top: 3)
                        : EdgeInsets.zero,
                    alignment: compact
                        ? AlignmentDirectional.topStart
                        : AlignmentDirectional.centerStart,
                    minimumSize: const Size(44, 44),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    foregroundColor: const Color(0xFF30302E),
                    textStyle: AppText.body.copyWith(
                      fontSize: compact ? 13 : 14,
                      fontWeight: compact ? FontWeight.w600 : FontWeight.w800,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                  child: Text(copy.policyName),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({
    required this.lines,
    required this.subtotal,
    required this.tax,
    required this.total,
    required this.subtotalLabel,
    required this.vatLabel,
    required this.totalLabel,
    required this.free,
    required this.originalTotal,
  });

  final List<BookingPolicyLine> lines;
  final String? subtotal;
  final String? tax;
  final String? total;
  final String subtotalLabel;
  final String vatLabel;
  final String totalLabel;
  final bool free;
  final num? originalTotal;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F9FC),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE6EEF6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final line in lines) ...[
            if (line.amount.isNotEmpty)
              HourxAmountRow(
                label: line.title,
                amount: line.amount,
                labelStyle: AppText.label.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
                amountStyle: AppText.label,
              )
            else
              Text(
                line.title,
                style: AppText.label.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            if (line.meta.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(line.meta, style: AppText.body.copyWith(fontSize: 12)),
            ],
            const SizedBox(height: 10),
          ],
          if (lines.isNotEmpty &&
              (subtotal != null || tax != null || total != null))
            const Divider(height: 16),
          if (subtotal != null) _amount(subtotalLabel, subtotal!),
          if (tax != null) _amount(vatLabel, tax!),
          if (total != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: free
                  ? ZeroPriceTotal(label: totalLabel, original: originalTotal)
                  : _amount(totalLabel, total!, emphasize: true),
            ),
        ],
      ),
    );
  }

  Widget _amount(String label, String value, {bool emphasize = false}) {
    final style = AppText.label.copyWith(
      fontSize: emphasize ? 16 : 14,
      fontWeight: emphasize ? FontWeight.w800 : FontWeight.w600,
      color: emphasize ? const Color(0xFF0D5FAA) : const Color(0xFF262626),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: HourxAmountRow(
        label: label,
        amount: value,
        labelStyle: style,
        amountStyle: style,
      ),
    );
  }
}

class _RuleRow extends StatelessWidget {
  const _RuleRow({required this.rule});
  final _PolicyRule rule;

  @override
  Widget build(BuildContext context) {
    final label = Text(
      rule.label,
      style: AppText.label.copyWith(fontSize: 15, height: 1.3),
    );
    const iconGap = 10.0;
    const iconSize = 22.0;
    final icon = Icon(rule.icon, size: iconSize, color: AppColors.mist);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.line)),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final stacked =
              box.maxWidth < 320 ||
              MediaQuery.textScalerOf(context).scale(13) > 15;
          final statuses = Wrap(
            alignment: stacked ? WrapAlignment.start : WrapAlignment.end,
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final status in rule.statuses)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: status.refund
                        ? const Color(0xFFDFF6DF)
                        : const Color(0xFFFFE1E3),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    status.text,
                    textAlign: TextAlign.center,
                    style: AppText.label.copyWith(
                      color: status.refund
                          ? const Color(0xFF166534)
                          : const Color(0xFFA82F3A),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          );
          return Row(
            crossAxisAlignment: stacked
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
            children: [
              icon,
              const SizedBox(width: iconGap),
              if (stacked)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [label, const SizedBox(height: 8), statuses],
                  ),
                )
              else ...[
                Expanded(child: label),
                const SizedBox(width: 8),
                Expanded(child: statuses),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.fee, required this.reschedule});
  final String fee;
  final String reschedule;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE1E1DE)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(Icons.info_outline, size: 18, color: Color(0xFF777771)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  fee,
                  style: AppText.body.copyWith(
                    fontSize: 13,
                    height: 1.45,
                    color: const Color(0xFF484844),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  reschedule,
                  style: AppText.body.copyWith(
                    fontSize: 13,
                    height: 1.45,
                    color: const Color(0xFF484844),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PolicyStatus {
  const _PolicyStatus(this.text, {required this.refund});
  final String text;
  final bool refund;
}

class _PolicyRule {
  const _PolicyRule(this.icon, this.label, this.statuses);
  final IconData icon;
  final String label;
  final List<_PolicyStatus> statuses;
}

class _PolicyCopy {
  const _PolicyCopy({
    required this.title,
    required this.subtitle,
    required this.rules,
    required this.noticeFee,
    required this.noticeReschedule,
    required this.agreeLead,
    required this.policyName,
    required this.packageTitle,
    required this.packageGuide,
    required this.packageForfeit,
    required this.packageAgree,
    required this.packagePurchaseLabel,
    required this.packageNoRefund,
    required this.mixedServiceScope,
    required this.mixedAgree,
    required this.subtotal,
    required this.vat,
    required this.total,
  });

  final String title;
  final String subtitle;
  final List<_PolicyRule> rules;
  final String noticeFee;
  final String noticeReschedule;
  final String agreeLead;
  final String policyName;
  final String packageTitle;
  final String packageGuide;
  final String packageForfeit;
  final String packageAgree;
  final String packagePurchaseLabel;
  final String packageNoRefund;
  final String mixedServiceScope;
  final String mixedAgree;
  final String subtotal;
  final String vat;
  final String total;

  static _PolicyCopy of(String language) {
    if (language == 'zh') return _zh;
    if (language == 'ar') return _ar;
    return _en;
  }

  static final _en = _PolicyCopy(
    title: 'Before you confirm',
    subtitle: 'Here’s what happens if your plans change.',
    subtotal: 'Subtotal',
    vat: 'VAT (5%)',
    total: 'Total',
    noticeFee: 'A refundable customer cancellation deducts a 3.9% + AED 1 processing fee from the amount paid. There is no extra platform cancellation fee. The fee and estimated refund are shown before you confirm, and the refund cannot be below AED 0.',
    noticeReschedule: 'Free rescheduling depends on open time slots and staffing. A new time applies only after HourX confirms it.',
    agreeLead: 'I’ve read & agree to HourX’s',
    policyName: 'cancellation, rescheduling & refund policy',
    packageTitle: 'Change this visit',
    packageGuide: 'If the time no longer works, reschedule this visit.',
    packageForfeit: 'Cancelling this visit forfeits it. It counts as used, is not refunded, and cannot be booked again. Your other visits are not affected.',
    packageAgree:
        'I understand I can reschedule, and cancelling this visit forfeits it.',
    packagePurchaseLabel: 'Package',
    packageNoRefund: 'No refund after purchase',
    mixedServiceScope: 'The reschedule and refund rules below apply only to the regular services checked out with the package.',
    mixedAgree: 'I understand the package is not refundable, and the regular service follows',
    rules: [
      _PolicyRule(
        Icons.schedule_outlined,
        'Within 3 hours before the service starts',
        [
          _PolicyStatus('Free reschedule', refund: true),
          _PolicyStatus('Refund*', refund: true),
        ],
      ),
      _PolicyRule(
        Icons.alarm_outlined,
        'Within 2 hours before the service starts',
        [
          _PolicyStatus('Free reschedule', refund: true),
          _PolicyStatus('No refund', refund: false),
        ],
      ),
      _PolicyRule(Icons.block, 'Service has already started', [
        _PolicyStatus('No refund', refund: false),
      ]),
    ],
  );

  static final _zh = _PolicyCopy(
    title: '确认前请知悉',
    subtitle: '如果您的计划有变，以下规则将适用。',
    subtotal: '小计',
    vat: '增值税（VAT 5%）',
    total: '订单总计（含税）',
    noticeFee: '符合退款的客户取消，按实付金额扣除 3.9% + AED 1 的支付处理费，不另收平台取消费。确认取消前会展示处理费和预计退款金额，退款不低于 AED 0。',
    noticeReschedule: '免费改期取决于可预约时段和人员安排。新服务时间经 HourX 确认后才生效。',
    agreeLead: '我已阅读并同意 HourX 的',
    policyName: '取消、改期与退款政策',
    packageTitle: '改这次上门',
    packageGuide: '时间不合适，请直接改期。',
    packageForfeit: '如果取消这次上门，次数作废，视为已使用，不退回，也不退款，取消后不能再预约这一次。其他剩余次数不受影响。',
    packageAgree: '我已了解：可以改期；取消这次上门将作废。',
    packagePurchaseLabel: '套餐',
    packageNoRefund: '购买后不退款',
    mixedServiceScope: '下面的改期和退款规则只适用于一起结算的普通服务。',
    mixedAgree: '我已了解：套餐购买后不退款；普通服务适用',
    rules: [
      _PolicyRule(Icons.schedule_outlined, '服务开始前 3 小时内', [
        _PolicyStatus('免费改期', refund: true),
        _PolicyStatus('可退款*', refund: true),
      ]),
      _PolicyRule(Icons.alarm_outlined, '服务开始前 2 小时内', [
        _PolicyStatus('免费改期', refund: true),
        _PolicyStatus('不退款', refund: false),
      ]),
      _PolicyRule(Icons.block, '服务已经开始', [_PolicyStatus('不退款', refund: false)]),
    ],
  );

  static final _ar = _PolicyCopy(
    title: 'قبل التأكيد',
    subtitle: 'هذا ما يحدث إذا تغيّرت خططك.',
    subtotal: 'المجموع الفرعي',
    vat: 'ضريبة القيمة المضافة (5%)',
    total: 'الإجمالي',
    noticeFee: 'عند إلغاء العميل القابل للاسترداد، تُخصم رسوم معالجة 3.9% + 1 د.إ من المبلغ المدفوع. لا توجد رسوم إلغاء إضافية للمنصة. تُعرض الرسوم والاسترداد المتوقع قبل التأكيد، ولا يقل الاسترداد عن 0 د.إ.',
    noticeReschedule: 'تعتمد إعادة الجدولة المجانية على الأوقات المتاحة وتوفر الفريق. يسري الوقت الجديد فقط بعد تأكيد HourX.',
    agreeLead: 'لقد قرأت وأوافق على',
    policyName: 'سياسة الإلغاء وإعادة الجدولة والاسترداد',
    packageTitle: 'تغيير هذه الزيارة',
    packageGuide: 'إذا لم يعد الوقت مناسباً، غيّر موعد هذه الزيارة.',
    packageForfeit: 'إلغاء هذه الزيارة يُسقطها. تُحتسب مستخدمة، ولا تُسترد، ولا يمكن حجزها مرة أخرى. الزيارات الأخرى لا تتأثر.',
    packageAgree:
        'أفهم أنه يمكنني تغيير الموعد، وأن إلغاء هذه الزيارة يُسقطها.',
    packagePurchaseLabel: 'الباقة',
    packageNoRefund: 'لا استرداد بعد الشراء',
    mixedServiceScope: 'قواعد إعادة الجدولة والاسترداد أدناه تنطبق فقط على الخدمات العادية التي تُدفع مع الباقة.',
    mixedAgree:
        'أفهم أن الباقة غير قابلة للاسترداد، وأن الخدمة العادية تخضع لـ',
    rules: [
      _PolicyRule(Icons.schedule_outlined, 'خلال 3 ساعات قبل بدء الخدمة', [
        _PolicyStatus('إعادة جدولة مجانية', refund: true),
        _PolicyStatus('استرداد*', refund: true),
      ]),
      _PolicyRule(Icons.alarm_outlined, 'خلال ساعتين قبل بدء الخدمة', [
        _PolicyStatus('إعادة جدولة مجانية', refund: true),
        _PolicyStatus('بلا استرداد', refund: false),
      ]),
      _PolicyRule(Icons.block, 'بدأت الخدمة', [
        _PolicyStatus('بلا استرداد', refund: false),
      ]),
    ],
  );
}
