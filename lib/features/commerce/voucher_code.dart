import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/features/commerce/voucher_quote.dart';
import 'package:hourx_app/features/promotions/popup_promotions.dart';

export 'package:hourx_app/features/commerce/voucher_quote.dart';

const _green = Color(0xFF086946);
const _ink = Color(0xFF112434);
const _ticketLine = Color(0xFFB8DFC9);
const _checkoutFill = Color(0xFFFFF3D8);
const _checkoutLine = Color(0xFFDEBF80);
const _checkoutInk = Color(0xFF664511);

class VoucherCode extends StatefulWidget {
  const VoucherCode({
    super.key,
    required this.verify,
    required this.quote,
    required this.onChanged,
    this.enabled = true,
    this.selectionKey,
    this.beforeOpen,
    this.notice,
    this.checkout = false,
    this.compactCheckout = false,
  });

  final Future<VoucherQuote> Function(String code) verify;
  final VoucherQuote? quote;
  final ValueChanged<VoucherQuote?> onChanged;
  final bool enabled;
  final Object? selectionKey;
  final Future<bool> Function()? beforeOpen;
  final String? notice;
  final bool checkout;
  final bool compactCheckout;

  @override
  State<VoucherCode> createState() => _VoucherCodeState();
}

class _VoucherCodeState extends State<VoucherCode> {
  bool _opening = false;
  bool _showInline = false;
  String? _inlineCode;

  Future<void> _open() async {
    if (_opening) return;
    final route = ModalRoute.of(context);
    setState(() => _opening = true);
    try {
      final beforeOpen = widget.beforeOpen;
      if (beforeOpen != null && !await beforeOpen()) return;
      if (!mounted || route?.isCurrent != true) return;
      final selection = widget.selectionKey;
      final promotedCode = Get.isRegistered<PopupPromotions>()
          ? Get.find<PopupPromotions>().takeVoucher()
          : null;
      if (widget.checkout) {
        setState(() {
          _inlineCode = promotedCode;
          _showInline = true;
        });
        return;
      }
      final next = await showDialog<VoucherQuote>(
        context: context,
        builder: (_) =>
            _VoucherEntry(verify: widget.verify, initialCode: promotedCode),
      );
      if (mounted &&
          route!.isCurrent &&
          next != null &&
          selection == widget.selectionKey) {
        widget.onChanged(next);
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  void _closeInline() {
    setState(() {
      _inlineCode = null;
      _showInline = false;
    });
  }

  Widget _checkoutCard() {
    final quote = widget.quote;
    final enabled = widget.enabled && !_opening;
    final selection = widget.selectionKey;
    final highlighted = !widget.compactCheckout;
    final actionInk = highlighted ? _checkoutInk : const Color(0xFF17375C);
    Widget content;
    if (quote != null) {
      content = Padding(
        padding: highlighted
            ? const EdgeInsets.symmetric(horizontal: 12, vertical: 6)
            : EdgeInsets.zero,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('checkout.promo'.tr, style: AppText.label),
                  Text(
                    quote.code,
                    style: AppText.label.copyWith(
                      color: actionInk,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (quote.discount > 0)
              Expanded(
                child: Text(
                  '−AED ${quote.discount.toStringAsFixed(2)}',
                  textDirection: TextDirection.ltr,
                  textAlign: Directionality.of(context) == TextDirection.rtl
                      ? TextAlign.left
                      : TextAlign.right,
                  style: AppText.label.copyWith(color: _green, fontSize: 12),
                ),
              ),
            TextButton(
              onPressed: enabled ? () => widget.onChanged(null) : null,
              style: TextButton.styleFrom(
                foregroundColor: actionInk,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: const Size(44, 44),
              ),
              child: Text(
                'checkout.promoRemove'.tr,
                style: AppText.label.copyWith(
                  color: enabled ? actionInk : actionInk.withAlpha(112),
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
      );
    } else if (_showInline) {
      content = _VoucherEntry(
        key: ValueKey(selection),
        verify: widget.verify,
        initialCode: _inlineCode,
        onCancel: _closeInline,
        onApplied: (quote) {
          if (selection != widget.selectionKey) return;
          _closeInline();
          widget.onChanged(quote);
        },
      );
    } else {
      content = InkWell(
        onTap: enabled ? _open : null,
        child: Padding(
          padding: highlighted
              ? const EdgeInsetsDirectional.fromSTEB(10, 7, 9, 7)
              : EdgeInsets.zero,
          child: Row(
            children: [
              if (highlighted) ...[
                const _TicketBadge(checkout: true),
                const SizedBox(width: 8),
              ],
              Expanded(
                flex: 4,
                child: Text('checkout.promo'.tr, style: AppText.label),
              ),
              const SizedBox(width: 8),
              Flexible(
                flex: 5,
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 7,
                    ),
                    decoration: highlighted
                        ? BoxDecoration(
                            color: const Color(0xFFFFFDFA),
                            border: Border.all(color: _checkoutLine),
                            borderRadius: BorderRadius.circular(8),
                          )
                        : null,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            'checkout.promoEnter'.tr,
                            textAlign: TextAlign.center,
                            style: AppText.label.copyWith(
                              color: actionInk,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        const SizedBox(width: 3),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: actionInk,
                          size: 15,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Material(
      color: highlighted ? _checkoutFill : Colors.transparent,
      shape: highlighted
          ? RoundedRectangleBorder(
              side: const BorderSide(color: _checkoutLine),
              borderRadius: BorderRadius.circular(11),
            )
          : null,
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: highlighted ? 52 : 44),
        child: content,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.checkout) return _checkoutCard();
    final quote = widget.quote;
    final active = quote != null;
    final canTap = widget.enabled && !_opening;
    final radius = BorderRadius.circular(13);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: radius),
          clipBehavior: Clip.antiAlias,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: _ticketLine),
              gradient: const LinearGradient(
                begin: AlignmentDirectional.centerStart,
                end: AlignmentDirectional.centerEnd,
                colors: [Color(0xFFF2FBF5), Color(0xFFE8F7EF)],
              ),
            ),
            child: InkWell(
              onTap: canTap && !active ? _open : null,
              child: Opacity(
                opacity: widget.enabled ? 1 : .63,
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(10, 7, 4, 7),
                  child: Row(
                    children: [
                      const _TicketBadge(),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              quote?.code ?? 'voucher.add'.tr,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.label.copyWith(
                                color: _ink,
                                fontSize: 14,
                                height: 1.25,
                              ),
                            ),
                            if (active)
                              Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.check_circle_outline_rounded,
                                      color: _green,
                                      size: 13,
                                    ),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        'voucher.applied'.tr,
                                        style: AppText.label.copyWith(
                                          color: _green,
                                          fontSize: 11,
                                          height: 1.25,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 9),
                      const CustomPaint(
                        size: Size(1, 30),
                        painter: _PerforationPainter(),
                      ),
                      if (active)
                        IconButton(
                          onPressed: canTap
                              ? () => widget.onChanged(null)
                              : null,
                          tooltip: 'voucher.remove'.tr,
                          icon: const Icon(Icons.close_rounded, size: 19),
                          color: _green,
                        )
                      else
                        SizedBox(
                          width: 43,
                          child: Center(
                            child: Icon(
                              Icons.chevron_right_rounded,
                              color: _green,
                              size: 24,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (widget.notice case final notice?)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 2, top: 6),
            child: Semantics(
              liveRegion: true,
              child: Text(notice, style: AppText.body.copyWith(fontSize: 12)),
            ),
          ),
      ],
    );
  }
}

class _VoucherEntry extends StatefulWidget {
  const _VoucherEntry({
    super.key,
    required this.verify,
    this.initialCode,
    this.onApplied,
    this.onCancel,
  });

  final Future<VoucherQuote> Function(String code) verify;
  final String? initialCode;
  final ValueChanged<VoucherQuote>? onApplied;
  final VoidCallback? onCancel;

  @override
  State<_VoucherEntry> createState() => _VoucherEntryState();
}

class _VoucherEntryState extends State<_VoucherEntry> {
  late final _code = TextEditingController(text: widget.initialCode);
  var _loading = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _apply() async {
    final route = ModalRoute.of(context);
    final code = _code.text.trim();
    if (_loading || code.isEmpty || route?.isCurrent != true) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final quote = await widget.verify(code);
      if (mounted && route!.isCurrent) {
        final applied = widget.onApplied;
        if (applied == null) {
          Navigator.of(context).pop(quote);
        } else {
          applied(quote);
        }
      }
    } catch (error) {
      if (mounted && route!.isCurrent) {
        setState(() {
          _loading = false;
          _error = error is ApiException
              ? error.message
              : 'voucher.unavailable'.tr;
        });
      }
    }
  }

  Widget _inlineEntry() => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(10, 9, 10, 3),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('checkout.promo'.tr, style: AppText.label),
        const SizedBox(height: 7),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                controller: _code,
                autofocus: true,
                autocorrect: false,
                enableSuggestions: false,
                textCapitalization: TextCapitalization.characters,
                textDirection: TextDirection.ltr,
                textInputAction: TextInputAction.done,
                readOnly: _loading,
                onChanged: (_) => setState(() => _error = null),
                onSubmitted: (_) => _apply(),
                decoration: InputDecoration(
                  hintText: 'checkout.promoPlaceholder'.tr,
                  errorText: _error,
                  errorMaxLines: 5,
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 11,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(9),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(9),
                    borderSide: const BorderSide(color: _checkoutLine),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            FilledButton(
              onPressed: _loading || _code.text.trim().isEmpty ? null : _apply,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.ink,
                minimumSize: const Size(48, 44),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
              child: _loading
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text('voucher.apply'.tr, textAlign: TextAlign.center),
            ),
          ],
        ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton(
            onPressed: _loading ? null : widget.onCancel,
            style: TextButton.styleFrom(foregroundColor: _checkoutInk),
            child: Text('account.cancel'.tr),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => widget.onApplied != null
      ? _inlineEntry()
      : AlertDialog(
          scrollable: true,
          backgroundColor: const Color(0xFFFCFFFD),
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 24,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          titlePadding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          contentPadding: const EdgeInsets.all(16),
          actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          actionsOverflowButtonSpacing: 8,
          title: Row(
            children: [
              const _TicketBadge(),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  'voucher.add'.tr,
                  style: AppText.title.copyWith(color: _ink),
                ),
              ),
            ],
          ),
          content: TextField(
            controller: _code,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.characters,
            textDirection: TextDirection.ltr,
            textInputAction: TextInputAction.done,
            readOnly: _loading,
            onChanged: (_) => setState(() => _error = null),
            onSubmitted: (_) => _apply(),
            decoration: InputDecoration(
              labelText: 'voucher.code'.tr,
              errorText: _error,
              errorMaxLines: 3,
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(11),
                borderSide: const BorderSide(color: _ticketLine),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(11),
                borderSide: const BorderSide(color: _green, width: 2),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text('account.cancel'.tr),
            ),
            FilledButton(
              onPressed: _loading || _code.text.trim().isEmpty ? null : _apply,
              style: FilledButton.styleFrom(backgroundColor: _green),
              child: _loading
                  ? SizedBox.square(
                      dimension: 19,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        semanticsLabel: 'voucher.apply'.tr,
                      ),
                    )
                  : Text('voucher.apply'.tr, textAlign: TextAlign.center),
            ),
          ],
        );
}

class _TicketBadge extends StatelessWidget {
  const _TicketBadge({this.checkout = false});

  final bool checkout;

  @override
  Widget build(BuildContext context) => Container(
    width: checkout ? 34 : 38,
    height: checkout ? 34 : 38,
    alignment: Alignment.center,
    decoration: checkout
        ? BoxDecoration(
            color: const Color(0xFFF9E5B5),
            borderRadius: BorderRadius.circular(8),
          )
        : null,
    child: CustomPaint(
      size: checkout ? const Size(20, 15) : const Size(27, 20),
      painter: _TicketPainter(checkout: checkout),
    ),
  );
}

class _TicketPainter extends CustomPainter {
  const _TicketPainter({required this.checkout});

  final bool checkout;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 17);
    if (!checkout) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(6, 3, 12, 11),
          const Radius.circular(3),
        ),
        Paint()..color = const Color(0xFFCFF0DC),
      );
    }
    final paint = Paint()
      ..color = checkout ? _checkoutInk : _green
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 1.45;
    final outline = Path()
      ..moveTo(3, 1)
      ..lineTo(21, 1)
      ..quadraticBezierTo(23, 1, 23, 3)
      ..lineTo(23, 6)
      ..cubicTo(19.5, 6, 19.5, 11, 23, 11)
      ..lineTo(23, 14)
      ..quadraticBezierTo(23, 16, 21, 16)
      ..lineTo(3, 16)
      ..quadraticBezierTo(1, 16, 1, 14)
      ..lineTo(1, 11)
      ..cubicTo(4.5, 11, 4.5, 6, 1, 6)
      ..lineTo(1, 3)
      ..quadraticBezierTo(1, 1, 3, 1)
      ..close();
    canvas.drawPath(outline, paint);
    paint.strokeWidth = 1.25;
    canvas.drawLine(const Offset(9.5, 12), const Offset(14.5, 5), paint);
    canvas.drawCircle(const Offset(9.25, 6.25), 1.15, paint);
    canvas.drawCircle(const Offset(14.75, 10.75), 1.15, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _TicketPainter oldDelegate) =>
      oldDelegate.checkout != checkout;
}

class _PerforationPainter extends CustomPainter {
  const _PerforationPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xFF91C6AA);
    for (var y = 0.0; y < size.height; y += 5) {
      canvas.drawLine(Offset(.5, y), Offset(.5, y + 2.5), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _PerforationPainter oldDelegate) => false;
}
